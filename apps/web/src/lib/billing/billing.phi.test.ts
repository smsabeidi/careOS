/**
 * THE PHI CANARY for the revenue-cycle layer — `src/lib/billing/*` and migrations 0063–0069.
 *
 * WHAT IS BEING DEFENDED. D-034 §5.3 is a field-level egress table, and it says of itself
 * that it "is asserted by a canary, not by review". Two of its rows are the reason this
 * file exists, and both are marked ✗ in every channel except the artifact:
 *
 *     Authorisation reference    outbox ✗   audit ✗   notification ✗   telemetry ✗   AI ✗
 *     Amount                     outbox ✗   audit ✗   notification ✗   telemetry ✗
 *
 * The authorisation reference is the payer's own string for a named person's grant — the
 * thing a biller reads back down a phone line — and migration 0064 says of the column, in
 * as many words, "Never enters a payload". The amount is the one number in this layer
 * whose disclosure has independent value and which no subscriber needs. Both are
 * legitimate on an AAL2, permission-gated screen. Neither may travel anywhere else.
 *
 * ─────────────────────────────────────────────────────────────────────────────────────
 * WHY THIS CANARY HAS TWO HALVES, AND WHY A RUNTIME TEST ALONE WOULD BE A DECORATION
 *
 * The channels the story names are not all reachable from TypeScript. `audit_event.payload`
 * and `domain_event.payload` are built by PLPGSQL triggers and RPCs inside the migrations —
 * `app.audit_service_authorization`, `app.audit_billable_charge`,
 * `app.client_coverage_domain_events`, `app.derive_charge` — and a Vitest process never
 * executes one. A canary that only exercised the web read paths would report green while
 * saying nothing at all about the two channels most likely to leak, because those are the
 * channels where a future editor reaches for `new.authorization_ref` to make an audit
 * trail "more useful", or drops `v_amount::text` into an outbox payload so a subscriber
 * does not have to refetch it.
 *
 * HOW THAT HALF FAILED ONCE ALREADY, WHICH IS WHY IT LOOKS THE WAY IT DOES NOW. The outbox
 * scan named a single emitter function, `app.emit_event_internal`. Migration 0067 — the one
 * file in the wave that builds a payload anywhere near an amount — reaches the outbox
 * through `app.emit_event`. Five payloads, none of them scanned, and the aggregate "did we
 * find any payloads at all" guard stayed green on audit payloads from four other files. So
 * the coverage floor is now per migration AND per channel, every function that reaches a
 * channel is enumerated in one table, and the matcher is proved able to fail before any
 * absence is asserted.
 *
 * So:
 *   HALF A (runtime)  the real read paths run against a fake database whose rows are
 *                     salted, and every outbound channel is captured and searched.
 *   HALF B (static)   the migrations themselves are read, every audit and outbox payload
 *                     is extracted, and the forbidden columns are proven absent from it.
 *   HALF C (static)   D-030 on this layer's own source: no coordinate, no accuracy and no
 *                     distance in metres has a route into a billing screen.
 *
 * EVERY HALF ASSERTS ITS OWN FIXTURE FIRST. That is the difference between a canary and a
 * decoration. A salt that was never planted, a read path that returned nothing, an
 * extraction regex that matched no payloads — each of those makes "the value appears
 * nowhere" true for the worst possible reason, and each is checked explicitly before the
 * absence assertions run.
 *
 * Runs anywhere Node runs — no server, no database, no network, no model.
 *
 * @trace ST-266, D-034 §5.3, migrations 0063–0069, invariants 5, 6, 9, 10, D-030
 */

import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

/* ══ The salt ════════════════════════════════════════════════════════════════
 * Every string below must never leave a row. They are shaped like the real
 * things so a substring match cannot pass by luck: the reference carries the
 * letters and digits a payer's document would, and the amount is a decimal
 * string exactly as PostgREST hands over a `numeric(12,2)`.
 */
const SALT = {
  authorizationRef: "MD-AUTH-88213-Z",
  amount: "1284.75",
  rate: "42.75",
  clientFirst: "Rosalind",
  clientLast: "Alvarez",
  clientName: "Rosalind Alvarez",
  payerName: "Chesapeake Care Plan",
  changeReason: "payer reissued the grant after the hospital stay",
  approvalNote: "family asked for the extra hour on Tuesdays",
} as const;

/** Location values that must not reach a billing screen at all (D-030). */
const FORBIDDEN_LOCATION = ["39.2904", "-76.6122", "312.5", "distance_m", "accuracy_m"];

/* ══ Captured channels ═══════════════════════════════════════════════════════ */

type Outbound = { op: string; args: unknown[] };

let outbound: Outbound[] = [];
let logged: string[] = [];
let prompts: { key: string; system: string; user: string }[] = [];

/** The one chokepoint every model call goes through (invariant 10), mocked. */
vi.mock("@/lib/ai/client", () => ({
  digest: (s: string) => s,
  runCapability: vi.fn(async (_s: unknown, key: string, opts: { system: string; user: string }) => {
    prompts.push({ key, system: opts.system, user: opts.user });
    return { status: "abstained" as const, text: "", provider: "mock" as const, model: "test" };
  }),
}));

/* ══ A recording Supabase double ═════════════════════════════════════════════
 * Chainable and thenable like the real client, and it writes down EVERY method
 * and EVERY argument. That record is the outbound channel: whatever this layer
 * sends to the database is exactly what a queue payload, an RPC argument or a
 * URL would carry, and invariant 5 says only ids travel.
 */

type Tables = Record<string, unknown[] | undefined>;
type Rpcs = Record<string, unknown>;

function makeSupabase(tables: Tables, rpcs: Rpcs) {
  const builderFor = (table: string): unknown => {
    const rows = tables[table];
    const missing = { code: "PGRST205", message: `relation ${table} missing` };
    /**
     * PostgREST returns ONLY the columns the caller selected, and that is load-bearing
     * here: the whole D-030 claim is that a coordinate never reaches the trail because
     * the trail never asks for it. A double that returned whole rows regardless of the
     * select would make that assertion untestable — it would fail on a correct
     * implementation, and it would pass on a widened one for the wrong reason. So the
     * projection is modelled.
     */
    let projection: string[] | null = null;
    const project = (row: unknown): unknown => {
      if (!projection || typeof row !== "object" || row === null) return row;
      const out: Record<string, unknown> = {};
      for (const key of projection) {
        if (key in (row as Record<string, unknown>)) out[key] = (row as Record<string, unknown>)[key];
      }
      return out;
    };

    const proxy: unknown = new Proxy(
      {},
      {
        get(_t, prop) {
          if (prop === "then") {
            const result = rows
              ? { data: rows.map(project), error: null, count: rows.length }
              : { data: null, error: missing, count: null };
            return (res: (v: unknown) => unknown, rej: (e: unknown) => unknown) =>
              Promise.resolve(result).then(res, rej);
          }
          return (...args: unknown[]) => {
            outbound.push({ op: `${table}.${String(prop)}`, args });
            if (prop === "select" && typeof args[0] === "string") {
              // Embedded resources (`service_authorization_line(...)`) are passed through
              // whole: the nested select is the related table's own projection.
              const spec = args[0] as string;
              const top = spec.replace(/\([^)]*\)/g, "");
              projection = top
                .split(",")
                .map((c) => c.trim())
                .filter(Boolean);
              for (const m of spec.matchAll(/([a-z_]+)\(/g)) projection.push(m[1]);
            }
            if (prop === "maybeSingle") {
              return Promise.resolve({
                data: rows ? (rows[0] === undefined ? null : project(rows[0])) : null,
                error: rows ? null : missing,
              });
            }
            return proxy;
          };
        },
      }
    );
    return proxy;
  };

  return {
    from(table: string) {
      outbound.push({ op: "from", args: [table] });
      return builderFor(table) as never;
    },
    schema() {
      return {
        rpc(name: string, args: unknown) {
          outbound.push({ op: `rpc:${name}`, args: [args] });
          return Promise.resolve(
            name in rpcs
              ? { data: rpcs[name], error: null }
              : { data: null, error: { code: "PGRST202", message: `function ${name} missing` } }
          );
        },
      } as never;
    },
    auth: {
      mfa: {
        getAuthenticatorAssuranceLevel: async () => ({ data: { currentLevel: "aal2" } }),
      },
    },
  };
}

let currentSupabase: ReturnType<typeof makeSupabase>;

vi.mock("@/lib/supabase/server", () => ({
  supabaseServer: async () => currentSupabase,
}));

const read = await import("./read");

/* ══ The salted universe ═════════════════════════════════════════════════════ */

const AUTH_ID = "3f2504e0-4f89-41d3-9a0c-0305e82c3301";
const LINE_ID = "9c858901-8a57-4791-81fe-4c455b099bc9";
const CHARGE_ID = "7d793037-a076-4d1b-84e5-4b2f1cd10bb2";
const SEGMENT_ID = "b1e0f0aa-2f6f-4a17-9f28-1a2b3c4d5e6f";
const VISIT_ID = "c2f1a3b4-5d6e-4f70-8192-a3b4c5d6e7f8";
const CLIENT_ID = "d3a2b4c5-6e7f-4081-92a3-b4c5d6e7f809";
const PAYER_ID = "e4b3c5d6-7f80-4192-a3b4-c5d6e7f8091a";

function saltedTables(): Tables {
  return {
    service_authorization: [
      {
        id: AUTH_ID,
        client_id: CLIENT_ID,
        payer_id: PAYER_ID,
        // THE PLANTED REFERENCE.
        authorization_ref: SALT.authorizationRef,
        effective_from: "2026-01-01",
        effective_to: "2026-12-31",
        kind: "grant",
        change_reason: SALT.changeReason,
        service_authorization_line: [
          {
            id: LINE_ID,
            service_type_id: "aaaaaaaa-0000-4000-8000-000000000001",
            unit_grain: "hours",
            minutes_per_unit: 60,
            partial_unit_rule: "floor",
            authorized_units: 40,
            authorized_minutes: 2400,
          },
        ],
      },
    ],
    billable_charge: [
      {
        id: CHARGE_ID,
        visit_id: VISIT_ID,
        segment_id: SEGMENT_ID,
        client_id: CLIENT_ID,
        payer_id: PAYER_ID,
        kind: "charge",
        // THE PLANTED AMOUNT.
        amount: SALT.amount,
        resolved_rate: SALT.rate,
        units: "30.0000",
        unit_grain: "hours",
        minutes_per_unit: 60,
        unit_rounding: "floor",
        approved_minutes: 1800,
        policy_version_no: 1,
        basis: { rung: "payer", gate_version: "0065_billing_readiness" },
        supersedes_id: null,
        created_at: "2026-08-01T14:00:00Z",
      },
    ],
    approved_work_segment: [
      {
        id: SEGMENT_ID,
        visit_id: VISIT_ID,
        work_date: "2026-08-01",
        verified_minutes: 1810,
        approved_minutes: 1800,
        rounding_applied: "nearest_15",
        decision: "approved",
        approved_by: "f5c4d6e7-8091-42a3-b4c5-d6e7f8091a2b",
        created_at: "2026-08-01T15:00:00Z",
        // Salt in a column the trail does not select. A widened select picks this up.
        approval_note: SALT.approvalNote,
      },
    ],
    visit_event: [
      {
        id: "01234567-89ab-4cde-8f01-23456789abcd",
        event_type: "clock_in",
        occurred_at: "2026-08-01T13:00:00Z",
        method: "web",
        corrects_event_id: null,
        created_at: "2026-08-01T13:00:01Z",
        // Real columns on the real table, and every one of them closed out by D-030.
        latitude: 39.2904,
        longitude: -76.6122,
        accuracy_m: 12.5,
        distance_m: 312.5,
        note: "client's daughter met me at the door",
      },
    ],
    client: [{ id: CLIENT_ID, first_name: SALT.clientFirst, last_name: SALT.clientLast }],
    payer: [{ id: PAYER_ID, name: SALT.payerName }],
    service_type: [{ id: "aaaaaaaa-0000-4000-8000-000000000001", name: "Personal care" }],
    visit: [],
  };
}

beforeEach(() => {
  outbound = [];
  logged = [];
  prompts = [];
  currentSupabase = makeSupabase(saltedTables(), {
    billing_readiness_batch: [
      {
        visit_id: VISIT_ID,
        ready: false,
        // The gate's params are ids and numbers — the database refuses anything else.
        gaps: [{ code: "authorization_exhausted", params: { authorization_line_id: LINE_ID } }],
        authorization_line_id: LINE_ID,
        gate_version: "0065_billing_readiness",
        checked_at: "2026-08-28T00:00:00Z",
      },
    ],
    authorization_balance: 0,
    has_perm: true,
  });
  for (const level of ["log", "info", "warn", "error", "debug"] as const) {
    vi.spyOn(console, level).mockImplementation((...args: unknown[]) => {
      logged.push(args.map((a) => (typeof a === "string" ? a : JSON.stringify(a))).join(" "));
    });
  }
});

afterEach(() => {
  vi.restoreAllMocks();
});

/** Everything this layer sent outward, as one searchable string. */
function outboundText(): string {
  return JSON.stringify(outbound);
}

/* ══════════════════════════════════════════════════════════════════════════════
 * HALF A — the runtime paths
 * ═══════════════════════════════════════════════════════════════════════════ */

describe("Half A · the fixture really plants the salt, and the read paths really reach it", () => {
  /**
   * THE SELF-CHECK. Without this block every assertion in the next one passes on an empty
   * universe, and the canary becomes a decoration that reports green forever.
   */
  it("plants the authorisation reference in the source row and surfaces it on the screen", async () => {
    const rows = saltedTables().service_authorization as { authorization_ref: string }[];
    expect(rows[0].authorization_ref, "the fixture planted no reference").toBe(SALT.authorizationRef);

    const result = await read.readAuthorizations();
    expect(result.problem, "the read path failed, so it proved nothing about egress").toBeNull();
    expect(result.data.length).toBeGreaterThan(0);
    // The screen legitimately renders it: AAL2, permission-gated, and it is the string a
    // biller reads back to a payer. This assertion is what makes the absence assertions
    // below meaningful rather than vacuous.
    expect(result.data[0].authorization_ref).toBe(SALT.authorizationRef);
  });

  it("plants the amount in the source row and surfaces it as an unparsed decimal string", async () => {
    const rows = saltedTables().billable_charge as { amount: string }[];
    expect(rows[0].amount, "the fixture planted no amount").toBe(SALT.amount);

    const result = await read.readRecentCharges();
    expect(result.problem).toBeNull();
    expect(result.data.length).toBeGreaterThan(0);
    expect(result.data[0].amount).toBe(SALT.amount);
    // Still a string. The moment this becomes a number the value has already been through
    // a double and the digits are no longer guaranteed to be the ones Postgres sent.
    expect(typeof result.data[0].amount).toBe("string");
  });
});

describe("Half A · neither value leaves through any runtime channel", () => {
  async function exerciseEveryReadPath() {
    await read.readAuthorizations();
    await read.readAuthorizations({ clientId: CLIENT_ID });
    await read.readBalances([LINE_ID]);
    await read.readRecentCharges();
    await read.readProvenance(CHARGE_ID);
    await read.readWorklist();
    await read.readReadiness([VISIT_ID]);
    await read.readClientNames([CLIENT_ID]);
    await read.readPayerNames([PAYER_ID]);
    await read.readBuckets();
    await read.sessionIsVerified();
  }

  it("sends no reference and no amount to the database — only ids and enums travel", async () => {
    await exerciseEveryReadPath();
    const sent = outboundText();

    // The guard against a vacuous pass: the paths really did talk to the database.
    expect(outbound.length, "no outbound calls were recorded").toBeGreaterThan(10);

    expect(sent).not.toContain(SALT.authorizationRef);
    expect(sent).not.toContain(SALT.amount);
    expect(sent).not.toContain(SALT.clientName);
    expect(sent).not.toContain(SALT.clientFirst);
    expect(sent).not.toContain(SALT.payerName);
    expect(sent).not.toContain(SALT.changeReason);
    expect(sent).not.toContain(SALT.approvalNote);
  });

  it("logs nothing at all — a billing read path is not a place to print a row", async () => {
    await exerciseEveryReadPath();
    // Deliberately stricter than "no salt in the logs". The read layer classifies errors
    // by code and never forwards a database message, precisely because a message can name
    // a column, a constraint or a value. Silence is the design.
    expect(logged).toEqual([]);
  });

  it("never reaches a model — no billing read path is a prompt path", async () => {
    await exerciseEveryReadPath();
    // Invariant 13: money is rules-engine work. No model computes a rate, decides units,
    // adjudicates, or decides whether a visit is billable — so no billing read has any
    // business calling the AI client at all. The strongest form of "no PHI in the prompt"
    // is that there is no prompt.
    expect(prompts).toEqual([]);
  });

  it("keeps the salt out of a failed read, where a message would normally carry it", async () => {
    // The tables are absent, which is the ordinary state before the migrations land, and
    // is also exactly when a naive implementation forwards `error.message` to the surface.
    currentSupabase = makeSupabase({}, {});
    const charges = await read.readRecentCharges();
    const auths = await read.readAuthorizations();

    expect(charges.problem).toBe("not_provisioned");
    expect(auths.problem).toBe("not_provisioned");
    // The classified problem is an enum. There is no field on it that could carry a
    // message, which is the point: the type makes the leak unrepresentable.
    expect(Object.keys(charges)).toEqual(["data", "problem"]);
    expect(JSON.stringify(charges)).not.toContain("relation");
    expect(logged).toEqual([]);
  });
});

describe("Half A · D-030 — no coordinate has a route into the trail", () => {
  it("does not even ask for the location columns", async () => {
    await read.readProvenance(CHARGE_ID);
    const selects = outbound.filter((o) => o.op === "visit_event.select");
    expect(selects.length, "the trail never read visit_event").toBeGreaterThan(0);

    const requested = JSON.stringify(selects);
    for (const column of ["latitude", "longitude", "accuracy_m", "distance_m", "location_status", "note"]) {
      expect(requested, `the trail asked visit_event for ${column}`).not.toContain(column);
    }
  });

  it("holds the allowlist as a constant, so a widened select is a visible diff", () => {
    expect(read.CLOCK_COLUMNS).toBe(
      "id, event_type, occurred_at, method, corrects_event_id, created_at"
    );
    for (const column of ["latitude", "longitude", "accuracy_m", "distance_m"]) {
      expect(read.CLOCK_COLUMNS).not.toContain(column);
    }
  });

  it("returns no location value to the caller even though the row carries one", async () => {
    const result = await read.readProvenance(CHARGE_ID);
    const returned = JSON.stringify(result.data.clock);
    for (const value of FORBIDDEN_LOCATION) {
      expect(returned, `a location value reached the trail: ${value}`).not.toContain(value);
    }
  });
});

/* ══════════════════════════════════════════════════════════════════════════════
 * HALF B — the audit and outbox payloads, which only exist in SQL
 * ═══════════════════════════════════════════════════════════════════════════ */

/**
 * Every migration in D-034 clause 1's wave — all seven, not the five this file was first
 * written against. 0068 (the balance and its shortfall notice) and 0069 (the batch) build
 * audit and outbox payloads of their own, and a payload the canary does not read is a
 * payload nobody is checking.
 */
const MIGRATIONS = [
  "0063_payer_coverage",
  "0064_service_authorization",
  "0065_billing_readiness",
  "0066_billing_policy",
  "0067_billable_charge",
  "0068_authorization_balance",
  "0069_billing_batch",
] as const;

function migrationSource(name: string): string {
  return readFileSync(
    fileURLToPath(new URL(`../../../../../supabase/migrations/${name}.sql`, import.meta.url)),
    "utf8"
  );
}

/**
 * Pull out the full argument text of every call to `fn`, brace-balanced.
 *
 * A regex alone cannot do this: an audit payload is a nested `jsonb_build_object` and a
 * lazy match would stop at the first `)`, silently examining a fragment and reporting it
 * clean. Counting parentheses is the whole reason this helper exists.
 */
function callArguments(sql: string, fn: string): string[] {
  const out: string[] = [];
  const needle = `${fn}(`;
  let from = 0;
  for (;;) {
    const start = sql.indexOf(needle, from);
    if (start === -1) break;
    let depth = 0;
    let i = start + needle.length - 1;
    for (; i < sql.length; i += 1) {
      if (sql[i] === "(") depth += 1;
      else if (sql[i] === ")") {
        depth -= 1;
        if (depth === 0) break;
      }
    }
    out.push(sql.slice(start + needle.length, i));
    from = i + 1;
  }
  return out;
}

/**
 * Strip SQL comments, so a payload scan reads CODE rather than prose.
 *
 * THIS IS A NARROWING, NOT A LOOSENING, and it is the same distinction Half C draws when
 * it says an explanation of a rule is not a breach of it. A comment cannot put a column
 * into a payload; it can only put a WORD next to one. 0069 proves the point in the live
 * source: its batch-status audit payload carries the line
 *
 *     -- total_amount is DELIBERATELY ABSENT (DN-0069d).
 *
 * which is the migration documenting its own compliance with the very rule this canary
 * enforces — and which a raw scan reports as a violation. A canary that fires on the
 * sentence explaining why it should not fire teaches people to delete the sentence.
 *
 * Single-quoted strings are honoured, because a `'…'` literal may legitimately contain a
 * dash pair and must not be truncated mid-payload.
 */
function stripSqlComments(sql: string): string {
  let out = "";
  let i = 0;
  let inString = false;
  while (i < sql.length) {
    const ch = sql[i];
    if (inString) {
      out += ch;
      if (ch === "'") {
        if (sql[i + 1] === "'") {
          out += "'";
          i += 2;
          continue;
        }
        inString = false;
      }
      i += 1;
      continue;
    }
    if (ch === "'") {
      inString = true;
      out += ch;
      i += 1;
      continue;
    }
    if (ch === "-" && sql[i + 1] === "-") {
      while (i < sql.length && sql[i] !== "\n") i += 1;
      continue;
    }
    if (ch === "/" && sql[i + 1] === "*") {
      let depth = 1;
      i += 2;
      while (i < sql.length && depth > 0) {
        if (sql.startsWith("/*", i)) {
          depth += 1;
          i += 2;
        } else if (sql.startsWith("*/", i)) {
          depth -= 1;
          i += 2;
        } else i += 1;
      }
      continue;
    }
    out += ch;
    i += 1;
  }
  return out;
}

/**
 * The four egress channels D-034 §5.3 marks ✗, and EVERY function this codebase uses to
 * reach each one.
 *
 * THE BUG THIS TABLE EXISTS TO PREVENT, WHICH WAS LIVE IN THIS FILE. The outbox row used
 * to list `app.emit_event_internal` alone. Migration 0067 — the one migration in the wave
 * that actually builds a payload around an amount — reaches the outbox through
 * `app.emit_event`, its five-argument sibling. So the canary scanned ZERO of 0067's five
 * outbox payloads while reporting green, and ST-266's central claim ("an amount reaches no
 * outbox payload") was asserted about nothing at all. The aggregate `found > 4` guard did
 * not catch it, because six audit payloads elsewhere in the wave kept the total above the
 * floor. That is why the counts below are PER MIGRATION AND PER CHANNEL: a floor summed
 * across seven files can be met entirely by the files that were never at risk.
 *
 * `app.emit_audit(` does not match `app.emit_audit_system(` — the needle carries its own
 * open parenthesis — so the two are counted separately and both are scanned.
 */
const CHANNELS = {
  audit: ["app.emit_audit", "app.emit_audit_system"],
  outbox: ["app.emit_event", "app.emit_event_internal"],
  notification: ["app.queue_notification"],
  exception: ["app.raise_visit_exception"],
} as const;

type Channel = keyof typeof CHANNELS;

/**
 * The MINIMUM number of payloads each migration must hand to each channel.
 *
 * A floor, asserted per migration and per channel, so that a rename, a refactor or a
 * deleted emitter turns into a failing test with a sentence in it rather than into a scan
 * that quietly examines nothing. Adding an emitter is fine and is scanned automatically —
 * every payload the extractor finds is checked, whether or not the floor knew about it.
 *
 * These are floors and not an inventory ON PURPOSE. The migrations are being edited in
 * parallel with this file, and a canary that failed every time a lane legitimately merged
 * two audit emitters would be a canary people learn to edit rather than to read. What must
 * never happen is the number reaching ZERO for a channel a migration really uses, which is
 * the failure this table was written after.
 */
const PAYLOAD_FLOOR: Record<string, Partial<Record<Channel, number>>> = {
  "0063_payer_coverage": { audit: 3, outbox: 1 },
  "0064_service_authorization": { audit: 3 },
  "0065_billing_readiness": {},
  "0066_billing_policy": { audit: 1, outbox: 1 },
  // The five that were scanned zero times. `charge.created`, two `charge.superseded`
  // (correct and reverse) and two `billing.status_changed` from the rebuild.
  "0067_billable_charge": { audit: 1, outbox: 5 },
  "0068_authorization_balance": { audit: 1, outbox: 1 },
  "0069_billing_batch": { audit: 4, outbox: 2 },
};

/**
 * Columns that may never appear inside an audit, outbox, notification or exception
 * payload built by this layer. Every one of them is a ✗ row in D-034 §5.3.
 */
/*
 * NOT ON THIS LIST, DELIBERATELY: `unit_grain`. It is human-typed free text — the payer's
 * own word for the quantity — and `app.audit_billable_charge` includes it. D-034 §5.3
 * marks "Minutes / units" ✓ (counts) for the audit payload, and a grain is a unit label
 * about a payer's contract rather than content about a person, so the ratified table
 * permits it and this canary does not overrule a ratified table from a test file.
 *
 * The tension is real and is recorded rather than silently decided: ✓ (counts) is about
 * numbers, and a free-text label is not a number. If the schema lane or the founder
 * decides a typed label is content, add it here and the migration fails immediately.
 */
const FORBIDDEN_IN_PAYLOAD = [
  "authorization_ref",
  "amount",
  "resolved_rate",
  "change_reason",
  "approval_note",
  "first_name",
  "last_name",
  "full_name",
];

describe("Half B · the payload builders in the migrations", () => {
  const sources = new Map(MIGRATIONS.map((m) => [m, migrationSource(m)]));
  /** The same files with the prose removed — see `stripSqlComments`. */
  const code = new Map(MIGRATIONS.map((m) => [m, stripSqlComments(migrationSource(m))]));

  /** Every payload one migration hands to one channel, across all of that channel's functions. */
  function payloadsOf(name: (typeof MIGRATIONS)[number], channel: Channel): string[] {
    const sql = code.get(name)!;
    return CHANNELS[channel].flatMap((fn) => callArguments(sql, fn));
  }

  const CHANNEL_NAMES = Object.keys(CHANNELS) as Channel[];

  /* ── The fixture, asserted before anything is asserted about it ─────────────
   * Three separate ways this half could pass while defending nothing, each closed
   * explicitly: the columns could have been renamed, the extraction could match no
   * payloads, or the matcher could be incapable of failing.
   */

  it("finds the columns it is about — the guard against a rename making this vacuous", () => {
    // If `authorization_ref` is renamed and this canary is not updated, the scan below
    // still passes while defending nothing. So the columns are asserted to exist first.
    expect(sources.get("0064_service_authorization")).toContain("authorization_ref text not null");
    expect(sources.get("0067_billable_charge")).toContain("amount numeric(12,2) not null");
    expect(sources.get("0067_billable_charge")).toContain("resolved_rate numeric(12,2) not null");
  });

  it("searches for words that are really column names in this wave", () => {
    // A forbidden list is only as good as its spelling. Every name on it that this wave
    // actually declares is proved to be a real column here, so the scan is never hunting
    // a string that could not have appeared however careless a future editor was.
    const all = [...sources.values()].join("\n");
    for (const column of ["authorization_ref", "amount", "resolved_rate", "change_reason"]) {
      expect(all, `${column} is not declared anywhere in this wave`).toContain(`${column} `);
    }
  });

  it.each(CHANNEL_NAMES)("extracts every %s payload this wave builds, per migration", (channel) => {
    for (const name of MIGRATIONS) {
      const floor = PAYLOAD_FLOOR[name]?.[channel] ?? 0;
      expect(
        payloadsOf(name, channel).length,
        `${name}: expected at least ${floor} ${channel} payload(s) and found fewer. Either an ` +
          "emitter was removed, or it now reaches this channel through a function name " +
          `CHANNELS.${channel} does not list — which is how this canary once scanned none of ` +
          "0067's five outbox payloads while reporting green."
      ).toBeGreaterThanOrEqual(floor);
    }
  });

  it("would actually fail on a leak — the guard against a matcher that cannot fire", () => {
    // The extraction and the comparison are exercised against a payload built exactly the
    // way the migrations build one, carrying exactly the thing that is forbidden. If this
    // ever stops flagging, every green result in this half means nothing.
    const planted = `
      perform app.emit_event('charge.created', 'billable_charge', v_charge_id,
        jsonb_build_object('charge_id', v_charge_id, 'amount', v_amount::text));
    `;
    const payloads = CHANNELS.outbox.flatMap((fn) => callArguments(stripSqlComments(planted), fn));
    expect(payloads.length, "the extractor did not find the planted call").toBe(1);
    expect(FORBIDDEN_IN_PAYLOAD.some((c) => payloads[0].includes(c))).toBe(true);

    // And the comment stripper does not hide a real leak by mistaking it for prose.
    expect(stripSqlComments(planted)).toContain("'amount', v_amount::text");
  });

  /* ── The claim itself, now over every channel and every migration ───────────── */

  it.each(MIGRATIONS)("%s builds no audit payload carrying a forbidden column", (name) => {
    for (const payload of payloadsOf(name, "audit")) {
      for (const column of FORBIDDEN_IN_PAYLOAD) {
        expect(
          payload,
          `${name}: an audit payload references ${column}. D-034 §5.3 marks it ✗ for audit — ` +
            "ids travel, content is refetched under RLS."
        ).not.toContain(column);
      }
    }
  });

  it.each(MIGRATIONS)("%s builds no outbox payload carrying a forbidden column", (name) => {
    for (const payload of payloadsOf(name, "outbox")) {
      for (const column of FORBIDDEN_IN_PAYLOAD) {
        expect(
          payload,
          `${name}: an outbox payload references ${column}. An amount tied to a named ` +
            "client is never emitted in an outbox payload — no subscriber needs it. " +
            "Consumers refetch it under RLS with billing.amounts."
        ).not.toContain(column);
      }
    }
  });

  it.each(MIGRATIONS)("%s queues no notification carrying a forbidden column", (name) => {
    // Nothing in this layer queues a notification today — 0068's three `queue_notification`
    // mentions are all inside comments describing a notice that has not been built. This is
    // therefore a FORWARD GUARD: the moment somebody adds `billing.authorization_low` or
    // `billing.hold_raised`, its payload is scanned by the same rule. "Claim denied for
    // Evelyn M." must stay structurally unreachable rather than merely discouraged.
    for (const payload of payloadsOf(name, "notification")) {
      for (const column of FORBIDDEN_IN_PAYLOAD) {
        expect(payload, `${name}: a notification payload references ${column}`).not.toContain(column);
      }
    }
  });

  it.each(MIGRATIONS)("%s writes no exception evidence carrying a forbidden column", (name) => {
    // Same forward guard for the exception engine's one genuinely open-shaped field.
    for (const payload of payloadsOf(name, "exception")) {
      for (const column of FORBIDDEN_IN_PAYLOAD) {
        expect(payload, `${name}: exception evidence references ${column}`).not.toContain(column);
      }
    }
  });

  it("keeps the gate's structural refusal in place, which is what makes gaps safe to render", () => {
    // `app.billing_gap` raises CAREOS_PHI_LEAK on any param that is not a uuid or a
    // number, so a gap cannot carry a name even if somebody wants it to. The surface
    // relies on that when it renders a gap without inspecting its params.
    const gate = sources.get("0065_billing_readiness")!;
    expect(gate).toContain("CAREOS_PHI_LEAK");
    expect(gate).toMatch(/jsonb_typeof\(v\)\s*=\s*'number'/);
  });

  it("keeps the amount out of the readiness gate's own vocabulary", () => {
    // The gate returns codes, ids and a version. If a rate or an amount ever enters it,
    // every consumer of a verdict — including a future notification — inherits the leak.
    const gate = sources.get("0065_billing_readiness")!;
    const returns = callArguments(gate, "jsonb_build_object");
    const returned = returns.join("\n");
    for (const column of ["amount", "resolved_rate", "authorization_ref"]) {
      expect(returned, `the readiness gate returns ${column}`).not.toContain(column);
    }
  });
});

/* ══════════════════════════════════════════════════════════════════════════════
 * HALF C — D-034 clause 1's forbidden vocabulary, and clause 2's silence
 * ═══════════════════════════════════════════════════════════════════════════ */

describe("Half C · the boundary this layer must not cross", () => {
  const surfaceFiles = [
    "src/lib/billing/read.ts",
    "src/lib/billing/money.ts",
    "src/lib/billing/gaps.ts",
    "src/components/billing.tsx",
    "src/app/operations/billing/page.tsx",
    "src/app/operations/billing/ready/page.tsx",
    "src/app/operations/authorizations/page.tsx",
    "src/app/office/clients/[id]/authorizations/page.tsx",
  ];

  function sourceOf(rel: string): string {
    return readFileSync(fileURLToPath(new URL(`../../../${rel}`, import.meta.url)), "utf8");
  }

  /** Comments removed — an explanation of a rule is not a breach of it. */
  function withoutComments(src: string): string {
    return src.replace(/\/\*[\s\S]*?\*\//g, " ").replace(/(^|[^:])\/\/.*$/gm, "$1");
  }

  /**
   * Every string literal in the file, comments excluded.
   *
   * THIS IS THE RIGHT UNIT TO SCAN, and choosing it correctly is what makes these
   * assertions trustworthy rather than theatrical. In these files a database identifier —
   * a table, a column, an RPC name, a select list — is ALWAYS a string literal, because
   * that is how the Supabase client takes one. User-visible prose, by contrast, is a JSX
   * text node. So scanning literals catches exactly the thing D-034 forbids (a column, an
   * enum value or an account name expressing money movement) and cannot be tripped by the
   * screen's own required sentence explaining that this product records no payment.
   *
   * That sentence is not a loophole to be closed. It is the honest answer to "why is
   * there no collections figure here", and a canary that forced it off the screen would
   * be a test that made the software less truthful.
   *
   * Hand-scanned rather than regex-matched: a naive /"([^"]*)"/ pattern matches the CODE
   * BETWEEN two literals as readily as the literals themselves, which is how a scan like
   * this quietly starts examining the wrong text.
   */
  function literalsOf(rel: string): string[] {
    const src = withoutComments(sourceOf(rel));
    const out: string[] = [];
    let i = 0;
    while (i < src.length) {
      const ch = src[i];
      if (ch === '"' || ch === "'" || ch === "`") {
        const quote = ch;
        let j = i + 1;
        let value = "";
        while (j < src.length) {
          if (src[j] === "\\") {
            value += src[j + 1] ?? "";
            j += 2;
            continue;
          }
          if (src[j] === quote) break;
          value += src[j];
          j += 1;
        }
        out.push(value);
        i = j + 1;
        continue;
      }
      i += 1;
    }
    return out;
  }

  it("reads every file it claims to check", () => {
    for (const file of surfaceFiles) {
      expect(sourceOf(file).length, `${file} is empty`).toBeGreaterThan(200);
    }
  });

  it("extracts real literals, and only literals — the guard against a vacuous scan", () => {
    // A extractor that found nothing would make every scan below pass for the worst
    // possible reason, so it is proved to find the exact select list this layer depends on.
    const literals = literalsOf("src/lib/billing/read.ts");
    expect(literals, "no string literals were extracted").toContain(
      "id, event_type, occurred_at, method, corrects_event_id, created_at"
    );
    expect(literals).toContain("visit_event");
    // And it does not drag comments or code in with them.
    expect(literals.join(" "), "a comment leaked into the literals").not.toContain("service_role");

    // Meanwhile the screen really does still explain itself, in prose, where a reader
    // can see it. Both halves of the distinction are asserted.
    const visible = withoutComments(sourceOf("src/app/operations/billing/page.tsx"));
    expect(visible, "the screen no longer explains why there is no collections figure")
      .toContain("records no payment");
  });

  it.each(["latitude", "longitude", "accuracy_m", "distance_m"])(
    "no billing surface mentions %s (D-030)",
    (column) => {
      for (const file of surfaceFiles) {
        const literals = literalsOf(file).join(" ");
        expect(literals, `${file} asks the database for ${column}`).not.toContain(column);
      }
    }
  );

  it.each([
    "payment",
    "remittance",
    "receivable",
    "write_off",
    "writeoff",
    "trial_balance",
    "general_ledger",
  ])("no billing surface expresses %s — money movement is out of scope by concept", (word) => {
    // D-034 states the boundary BY CONCEPT rather than by table name, because an enum
    // value named `cash` satisfies a table-name refusal and defeats its whole purpose.
    // The refusal is checked against this layer's code, not just its schema.
    // Identifiers only — see `literalsOf`. A UI sentence saying this product records no
    // payment is required copy, not a breach of the boundary it describes.
    for (const file of surfaceFiles) {
      const literals = literalsOf(file).join(" ").toLowerCase();
      expect(literals, `${file} names a ${word} field`).not.toContain(word);
    }
  });

  it("names no Maryland field, transaction set or procedure code (clause 2 is held open)", () => {
    // Clause 2 is unresolved, and answering it from memory inside a UI string would be
    // the same mistake as seeding `billing_adapter.target='isas'` inside a migration.
    const banned = /\b(isas|ltssmaryland|837|835|x12|hcpcs|cpt|modifier\s+u[0-9]|t1019|s5125)\b/i;
    for (const file of surfaceFiles) {
      expect(banned.test(sourceOf(file)), `${file} names a clause-2 detail`).toBe(false);
    }
  });

  it("makes no compliance claim on a money screen", () => {
    const banned = /\b(compliant|audit-ready|guaranteed|clean claim|COMAR|CFR)\b/;
    // Scanned against the whole comment-stripped file, code and copy alike: none of
    // these words has a legitimate home in an identifier either.
    for (const file of surfaceFiles) {
      const found = withoutComments(sourceOf(file)).match(banned);
      expect(found?.[0] ?? null, `${file} makes a compliance claim`).toBeNull();
    }
  });

  /* ── Money never becomes a number, anywhere on a surface ──────────────────── */

  it("no surface coerces, rounds or sums money — the string is the value", () => {
    /**
     * `money.test.ts` proves `money.ts` itself contains no coercion. That is necessary and
     * NOT sufficient: the module can be immaculate while a page writes
     * `Number(charge.amount) + Number(other.amount)` two directories away, and the defect
     * is invisible because it type-checks, renders and looks right.
     *
     * PostgREST hands a `numeric(12,2)` over as a decimal STRING precisely so the digits
     * survive — a double cannot hold 1284.75 exactly, and `Number("1.005").toFixed(2)` is
     * "1.00" where Postgres says 1.01. So the display layer's rule is total: no `Number(`,
     * no `parseFloat`, no `toFixed`, no `Intl.NumberFormat`. A total is a Postgres
     * aggregate or it is nobody's.
     *
     * `Number.isNaN` and `Number.isInteger` are deliberately not matched — they are
     * predicates, they coerce nothing, and the date helpers use them legitimately.
     */
    const banned: [string, RegExp][] = [
      ["parseFloat(", /parseFloat\s*\(/],
      ["Number( as a cast", /(?<![.\w])Number\s*\(/],
      [".toFixed(", /\.toFixed\s*\(/],
      ["Intl.NumberFormat", /Intl\.NumberFormat/],
    ];
    for (const file of surfaceFiles) {
      const code = withoutComments(sourceOf(file));
      for (const [label, pattern] of banned) {
        expect(
          pattern.test(code),
          `${file} uses ${label}. Money crosses the wire as a decimal string so the digits ` +
            "are the ones Postgres sent; a round trip through a double silently changes them."
        ).toBe(false);
      }
    }
  });

  it("reaches money only through the formatters that never coerce it", () => {
    // The positive half of the rule above: an amount, a rate and a unit count are read off
    // a row and handed straight to `Money` / `formatUnits`, which do string arithmetic or
    // none. If a surface ever starts doing something else with `.amount`, the assertion
    // above fires — and this one records what the intended path is.
    const trail = withoutComments(sourceOf("src/components/billing.tsx"));
    expect(trail).toContain("value={charge.amount}");
    expect(trail).toContain("formatUnits(charge.units)");
    expect(trail, "an amount was combined with something").not.toMatch(/amount\s*[+\-*/]/);
  });

  it("uses no service_role anywhere in the layer (D-034 clause 3)", () => {
    for (const file of surfaceFiles) {
      const literals = literalsOf(file).join(" ");
      expect(literals).not.toContain("service_role");
      expect(literals).not.toContain("SERVICE_ROLE");
    }
  });
});
