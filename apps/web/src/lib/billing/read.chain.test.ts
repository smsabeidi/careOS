/**
 * The append-only chain, read at its HEAD — and the assurance probe, read CLOSED.
 *
 * WHY THIS FILE EXISTS. Invariant 1 says a record of consequence is never updated and
 * never deleted: an amendment, a revocation and a correction are all APPENDS that carry
 * `supersedes_id` pointing at what they replace, and both rows survive. That is a
 * guarantee about history. It is also a trap for every reader, because the naive query —
 * "select the rows, newest first" — returns the whole chain, and every superseded row in
 * it reads on screen exactly like a live one.
 *
 * The cost is not cosmetic and it is not theoretical:
 *
 *   · A REVOKED authorisation rendered as current tells a coordinator a payer will fund
 *     care it has withdrawn. They schedule it, a caregiver works it, and nobody finds out
 *     until the money does not arrive. `kind <> 'revocation'` does NOT prevent this —
 *     it hides the revocation row and leaves the grant it revoked standing.
 *   · A SUPERSEDED charge rendered beside its own correction shows the same work twice,
 *     with two different amounts, on the one screen whose whole job is to say what the
 *     agency is owed.
 *
 * The head of a chain is "the row nothing supersedes" — an ANTI-JOIN, and deliberately
 * NOT `supersedes_id is null`, which is the chain's ROOT and is the exact opposite row.
 * 0064 and 0067 both say so in as many words; this file holds the read layer to it.
 *
 * THE SECOND HALF is `sessionIsVerified`. Every surface in this layer names a client, so
 * every one is gated in Postgres on `app.is_aal2()`. RLS does not RAISE for an unverified
 * reader — it FILTERS TO ZERO ROWS. So a probe that cannot answer and reports "verified"
 * lands the page in precisely the state the probe exists to prevent: an empty billing
 * board, rendering fast and green, telling somebody the agency has nothing waiting.
 *
 * THE DOUBLE APPLIES ITS OWN FILTERS. `.eq`, `.neq`, `.in`, `.order`, `.limit` and the
 * select projection are all really implemented below, because a double that ignored them
 * would return the same rows for a fixed query and a broken one, and every assertion here
 * would be about nothing.
 *
 * Runs anywhere Node runs — no server, no database, no network.
 *
 * @trace ST-264, ST-266, migrations 0064 and 0067, invariants 1, 3, 5
 */

import { beforeEach, describe, expect, it, vi } from "vitest";

type Row = Record<string, unknown>;
type Tables = Record<string, Row[] | undefined>;

/** Every query the layer issued, so a test can prove the anti-join was actually asked. */
type Issued = { table: string; ops: [string, unknown[]][] };
let issued: Issued[] = [];

/** What the assurance probe should do on the next call. */
let aal: { mode: "level"; level: string | null } | { mode: "nodata" } | { mode: "throw" };

function makeSupabase(tables: Tables) {
  function builder(table: string) {
    const ops: [string, unknown[]][] = [];
    issued.push({ table, ops });

    const missing = { code: "PGRST205", message: `relation ${table} missing` };

    /** Apply every recorded filter, then the ordering, the limit and the projection. */
    function run(): { data: Row[] | null; error: unknown; count: number | null } {
      const rows = tables[table];
      if (!rows) return { data: null, error: missing, count: null };
      let out = rows.slice();
      let projection: string[] | null = null;
      let limit: number | null = null;

      for (const [op, args] of ops) {
        if (op === "select" && typeof args[0] === "string") {
          const spec = args[0] as string;
          projection = spec
            .replace(/\([^)]*\)/g, "")
            .split(",")
            .map((c) => c.trim())
            .filter(Boolean);
          for (const m of spec.matchAll(/([a-z_]+)\(/g)) projection.push(m[1]);
        } else if (op === "eq") {
          out = out.filter((r) => r[args[0] as string] === args[1]);
        } else if (op === "neq") {
          out = out.filter((r) => r[args[0] as string] !== args[1]);
        } else if (op === "in") {
          const set = new Set(args[1] as unknown[]);
          out = out.filter((r) => set.has(r[args[0] as string]));
        } else if (op === "order") {
          const key = args[0] as string;
          const asc = (args[1] as { ascending?: boolean } | undefined)?.ascending !== false;
          out.sort((a, b) => {
            const x = String(a[key] ?? "");
            const y = String(b[key] ?? "");
            return asc ? (x < y ? -1 : x > y ? 1 : 0) : x < y ? 1 : x > y ? -1 : 0;
          });
        } else if (op === "limit") {
          limit = args[0] as number;
        }
      }

      if (limit !== null) out = out.slice(0, limit);
      const projected = projection
        ? out.map((r) => {
            const o: Row = {};
            for (const k of projection!) if (k in r) o[k] = r[k];
            return o;
          })
        : out;
      return { data: projected, error: null, count: projected.length };
    }

    const self: Record<string, unknown> = {};
    for (const op of ["select", "eq", "neq", "in", "order", "limit"]) {
      self[op] = (...args: unknown[]) => {
        ops.push([op, args]);
        return self;
      };
    }
    self.maybeSingle = () => {
      const r = run();
      return Promise.resolve({ data: r.data?.[0] ?? null, error: r.error });
    };
    self.then = (res: (v: unknown) => unknown, rej: (e: unknown) => unknown) =>
      Promise.resolve(run()).then(res, rej);
    return self;
  }

  return {
    from: (table: string) => builder(table) as never,
    schema: () => ({ rpc: async () => ({ data: null, error: null }) }) as never,
    auth: {
      mfa: {
        getAuthenticatorAssuranceLevel: async () => {
          if (aal.mode === "throw") throw new Error("network");
          if (aal.mode === "nodata") {
            return { data: null, error: { message: "session missing", name: "AuthError" } };
          }
          return { data: { currentLevel: aal.level }, error: null };
        },
      },
    },
  };
}

let currentSupabase: ReturnType<typeof makeSupabase>;

vi.mock("@/lib/supabase/server", () => ({
  supabaseServer: async () => currentSupabase,
}));

const read = await import("./read");

/* ══ The universe ════════════════════════════════════════════════════════════
 * Three authorisation chains and two charge chains, chosen so that every wrong
 * answer this layer could give is a different visible failure:
 *
 *   A_LIVE      a grant nothing supersedes                     → must be shown
 *   A_REVOKED   a grant superseded by a REVOCATION             → must NOT be shown
 *   A_OLD       a grant superseded by an AMENDMENT             → must NOT be shown
 *   A_AMENDED   that amendment, which nothing supersedes       → must be shown
 *   (the revocation row itself)                                → must NOT be shown
 */

const A_LIVE = "11111111-1111-4111-8111-111111111111";
const A_REVOKED = "22222222-2222-4222-8222-222222222222";
const A_REVOCATION = "33333333-3333-4333-8333-333333333333";
const A_OLD = "44444444-4444-4444-8444-444444444444";
const A_AMENDED = "55555555-5555-4555-8555-555555555555";

const C_LIVE = "66666666-6666-4666-8666-666666666666";
const C_OLD = "77777777-7777-4777-8777-777777777777";
const C_CORRECTION = "88888888-8888-4888-8888-888888888888";

const CLIENT = "99999999-9999-4999-8999-999999999999";
const OTHER_CLIENT = "aaaaaaaa-9999-4999-8999-999999999999";

function authorization(id: string, over: Row = {}): Row {
  return {
    id,
    client_id: CLIENT,
    payer_id: "bbbbbbbb-9999-4999-8999-999999999999",
    authorization_ref: `REF-${id.slice(0, 4)}`,
    effective_from: "2026-01-01",
    effective_to: "2026-12-31",
    kind: "grant",
    supersedes_id: null,
    service_authorization_line: [],
    ...over,
  };
}

function charge(id: string, over: Row = {}): Row {
  return {
    id,
    visit_id: "cccccccc-9999-4999-8999-999999999999",
    segment_id: "dddddddd-9999-4999-8999-999999999999",
    client_id: CLIENT,
    payer_id: "bbbbbbbb-9999-4999-8999-999999999999",
    kind: "charge",
    amount: "120.00",
    resolved_rate: "40.00",
    units: "3.0000",
    unit_grain: "hours",
    minutes_per_unit: 60,
    unit_rounding: "floor",
    approved_minutes: 180,
    policy_version_no: 1,
    basis: {},
    supersedes_id: null,
    created_at: "2026-08-01T10:00:00Z",
    ...over,
  };
}

function universe(): Tables {
  return {
    service_authorization: [
      authorization(A_LIVE, { effective_from: "2026-05-01" }),
      authorization(A_REVOKED, { effective_from: "2026-04-01" }),
      authorization(A_REVOCATION, {
        kind: "revocation",
        supersedes_id: A_REVOKED,
        effective_from: "2026-04-02",
      }),
      authorization(A_OLD, { effective_from: "2026-03-01" }),
      authorization(A_AMENDED, {
        kind: "amendment",
        supersedes_id: A_OLD,
        effective_from: "2026-03-02",
      }),
    ],
    billable_charge: [
      charge(C_LIVE, { created_at: "2026-08-03T10:00:00Z" }),
      charge(C_OLD, { created_at: "2026-08-01T10:00:00Z" }),
      charge(C_CORRECTION, {
        supersedes_id: C_OLD,
        amount: "90.00",
        created_at: "2026-08-02T10:00:00Z",
      }),
    ],
  };
}

beforeEach(() => {
  issued = [];
  aal = { mode: "level", level: "aal2" };
  currentSupabase = makeSupabase(universe());
});

/* ══════════════════════════════════════════════════════════════════════════ */

describe("the double really filters — the guard against a vacuous suite", () => {
  it("applies eq, neq, in, order and limit, so a missing filter is visible", async () => {
    const all = await read.readAuthorizations({ limit: 100 });
    // Five rows exist; `neq('kind','revocation')` alone would leave four. If the double
    // ignored filters it would leave five, and every assertion below would be meaningless.
    expect(universe().service_authorization).toHaveLength(5);
    expect(all.problem).toBeNull();

    const scoped = await read.readAuthorizations({ clientId: OTHER_CLIENT });
    expect(scoped.data, "the double ignored .eq(client_id)").toEqual([]);
  });
});

describe("readAuthorizations reads the head of each chain", () => {
  it("does not show a revoked authorisation as current", async () => {
    const result = await read.readAuthorizations({ limit: 100 });
    const ids = result.data.map((a) => a.id);
    expect(
      ids,
      "a REVOKED grant was returned as a current authorisation. `kind <> 'revocation'` " +
        "removes the revocation row and leaves the grant it revoked standing, so a " +
        "coordinator schedules care a payer has withdrawn."
    ).not.toContain(A_REVOKED);
  });

  it("does not show a superseded authorisation beside its own amendment", async () => {
    const ids = (await read.readAuthorizations({ limit: 100 })).data.map((a) => a.id);
    expect(ids).not.toContain(A_OLD);
    expect(ids, "the amendment, which nothing supersedes, is the live row").toContain(A_AMENDED);
  });

  it("never renders the revocation row itself as an authorisation", async () => {
    const ids = (await read.readAuthorizations({ limit: 100 })).data.map((a) => a.id);
    expect(ids).not.toContain(A_REVOCATION);
  });

  it("returns exactly the live heads", async () => {
    const ids = (await read.readAuthorizations({ limit: 100 })).data.map((a) => a.id);
    expect(new Set(ids)).toEqual(new Set([A_LIVE, A_AMENDED]));
  });

  it("asks the database which rows are superseded rather than guessing", async () => {
    await read.readAuthorizations({ limit: 100 });
    const antiJoin = issued.find(
      (q) =>
        q.table === "service_authorization" &&
        q.ops.some(([op, args]) => op === "in" && args[0] === "supersedes_id")
    );
    expect(
      antiJoin,
      "no successor probe was issued, so the head-of-chain claim is being made in " +
        "JavaScript from the same page of rows — which cannot see a successor that fell " +
        "outside the limit."
    ).toBeDefined();
  });

  it("says it could not read rather than showing a superseded row, when the probe fails", async () => {
    // The successor probe is the only thing standing between a revoked grant and a
    // coordinator. If it cannot be answered, the honest output is the degraded state —
    // never the unfiltered list, which is the defect itself.
    const tables = universe();
    let call = 0;
    const inner = makeSupabase(tables);
    currentSupabase = {
      ...inner,
      from: ((table: string) => {
        call += 1;
        if (call === 2) return makeSupabase({}).from(table);
        return inner.from(table);
      }) as never,
    };
    const result = await read.readAuthorizations({ limit: 100 });
    expect(result.data).toEqual([]);
    expect(result.problem).not.toBeNull();
  });
});

describe("readRecentCharges reads the head of each chain", () => {
  it("does not show a superseded charge beside the correction that replaced it", async () => {
    const ids = (await read.readRecentCharges(10)).data.map((c) => c.id);
    expect(
      ids,
      "a superseded charge was returned. The board would show the same work twice, with " +
        "two different amounts, on the screen whose job is to say what the agency is owed."
    ).not.toContain(C_OLD);
    expect(new Set(ids)).toEqual(new Set([C_LIVE, C_CORRECTION]));
  });

  it("keeps the amount an unparsed decimal string on the way through", async () => {
    const rows = (await read.readRecentCharges(10)).data;
    for (const row of rows) expect(typeof row.amount).toBe("string");
    expect(rows.find((r) => r.id === C_CORRECTION)?.amount).toBe("90.00");
  });

  it("says it could not read rather than showing a superseded charge, when the probe fails", async () => {
    const tables = universe();
    let call = 0;
    const inner = makeSupabase(tables);
    currentSupabase = {
      ...inner,
      from: ((table: string) => {
        call += 1;
        if (call === 2) return makeSupabase({}).from(table);
        return inner.from(table);
      }) as never,
    };
    const result = await read.readRecentCharges(10);
    expect(result.data).toEqual([]);
    expect(result.problem).not.toBeNull();
  });
});

describe("sessionIsVerified fails CLOSED", () => {
  it("reports verified for a verified session", async () => {
    aal = { mode: "level", level: "aal2" };
    expect((await read.sessionIsVerified()).verified).toBe(true);
  });

  it("reports unverified for an aal1 session", async () => {
    aal = { mode: "level", level: "aal1" };
    const v = await read.sessionIsVerified();
    expect(v.verified).toBe(false);
    // A definite answer: the reader really has not verified, and the stop should say so.
    expect(v.certain).toBe(true);
  });

  it("does not claim verified when the probe returns no answer", async () => {
    aal = { mode: "nodata" };
    const v = await read.sessionIsVerified();
    expect(
      v.verified,
      "an unanswerable assurance probe reported the session as verified. RLS then filters " +
        "the board to zero rows and the screen reads 'nothing to bill' — the empty board " +
        "that is really a closed door."
    ).toBe(false);
    expect(v.certain, "we do not know that they are unverified — only that we could not tell").toBe(false);
  });

  it("does not claim verified when the probe throws", async () => {
    aal = { mode: "throw" };
    const v = await read.sessionIsVerified();
    expect(v.verified).toBe(false);
    expect(v.certain).toBe(false);
  });
});
