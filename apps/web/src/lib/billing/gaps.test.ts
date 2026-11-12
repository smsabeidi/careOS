/**
 * The hold-reason map is complete, is in the product's voice, and agrees with the gate.
 *
 * THE TEST THAT MATTERS IS THE LAST DESCRIBE BLOCK. The gap vocabulary lives in two
 * places that ship on different schedules: `app.billing_readiness` in migration 0065
 * emits the codes, and `GAP_COPY` in this bundle renders them. Nothing in TypeScript can
 * see across that gap, so a code added to the gate lands on an operator's screen as
 * silence — a visit visibly held for a reason the page cannot spell.
 *
 * So this file reads the migration itself, extracts every `app.billing_gap('…')` literal,
 * and asserts the map covers all of them. When the schema lane adds a rule, this test
 * fails in the web package with the missing code named, which is the cheapest possible
 * moment to find out.
 *
 * It also asserts the reverse direction is a deliberate list rather than an accident:
 * copy for a code the gate does not emit yet is allowed, but only for codes the
 * migration's own header records as RESERVED.
 *
 * Runs anywhere Node runs — no server, no database, no network.
 *
 * @trace ST-264, D-034 §7.3, migration 0065, invariant 14, docs/10 voice
 */

import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { describe, expect, it } from "vitest";
import {
  describeGap,
  GAP_CODES,
  GAP_COPY,
  isKnownGap,
  primaryGap,
  tallyByPrimaryGap,
  type Gap,
  type GapCode,
  type ReadinessVerdict,
} from "./gaps";

const MIGRATION = fileURLToPath(
  new URL("../../../../../supabase/migrations/0065_billing_readiness.sql", import.meta.url)
);

describe("the map is complete and typed", () => {
  it("carries copy for every code it declares", () => {
    for (const code of GAP_CODES) {
      const copy = GAP_COPY[code];
      expect(copy, `no copy for ${code}`).toBeTruthy();
      expect(copy.what.length, `${code}.what is empty`).toBeGreaterThan(0);
      expect(copy.fix.length, `${code}.fix is empty`).toBeGreaterThan(0);
      expect(copy.owner.length, `${code}.owner is empty`).toBeGreaterThan(0);
    }
  });

  it("gives every link a label, so no reader meets a bare URL", () => {
    for (const code of GAP_CODES) {
      const copy = GAP_COPY[code];
      expect(Boolean(copy.href), `${code} href/label disagree`).toBe(Boolean(copy.hrefLabel));
    }
  });

  it("links only to surfaces that exist in this product today", () => {
    // A link to a route that has not been built is worse than no link: it teaches an
    // operator that the fix path is broken. `/settings/billing` is a later wave, so
    // `no_rate` deliberately carries no href.
    const BUILT = [
      "/operations",
      "/operations/exceptions",
      "/operations/timesheets",
      "/operations/evv",
      "/operations/authorizations",
      "/schedule",
      "/office/forms",
      "/office/credentials",
    ];
    for (const code of GAP_CODES) {
      const { href } = GAP_COPY[code];
      if (href) expect(BUILT, `${code} links to an unbuilt route`).toContain(href);
    }
    expect(GAP_COPY.no_rate.href).toBeUndefined();
  });
});

describe("the voice (docs/10, invariant 14)", () => {
  const allCopy = GAP_CODES.flatMap((c) => [GAP_COPY[c].what, GAP_COPY[c].fix, GAP_COPY[c].owner]);

  it("bans the four money words the DOM sweep also guards", () => {
    // The closest control in this product is `Correct`, and its confirmation always names
    // what survives. Nothing on a billing surface edits, deletes, voids or overwrites.
    for (const text of allCopy) {
      expect(text).not.toMatch(/\b(Edit|Delete|Void|Overwrite)\b/i);
    }
  });

  it("makes no compliance claim and cites no regulation", () => {
    for (const text of allCopy) {
      expect(text).not.toMatch(/\b(compliant|compliance|audit-ready|guaranteed|clean claim)\b/i);
      expect(text).not.toMatch(/\b(COMAR|CFR|HIPAA|Medicaid|ISAS)\b/);
    }
  });

  it("never says the product did something automatically", () => {
    // "Automatically" is banned on these surfaces: it is the word that turns a gate a
    // person owns into a machine nobody is accountable for.
    for (const text of allCopy) {
      expect(text).not.toMatch(/\bautomatic(ally)?\b/i);
    }
  });

  it("does not use the claim vocabulary on an operator's hold reason", () => {
    for (const text of allCopy) {
      expect(text).not.toMatch(/\bclaim\b/i);
    }
  });

  it("keeps sentences plain: no exclamation marks, no shouting", () => {
    for (const text of allCopy) {
      expect(text).not.toContain("!");
      expect(text).not.toMatch(/\b[A-Z]{4,}\b/);
    }
  });

  it("says what happened and what to do next, as sentences", () => {
    for (const code of GAP_CODES) {
      expect(GAP_COPY[code].what, `${code}.what`).toMatch(/[.?]$/);
      expect(GAP_COPY[code].fix, `${code}.fix`).toMatch(/[.?]$/);
    }
  });
});

describe("describeGap", () => {
  it("returns the mapped copy for a known code", () => {
    const out = describeGap({ code: "hours_not_approved" });
    expect(out.known).toBe(true);
    expect(out.what).toBe("Nobody has approved these hours yet.");
    expect(out.href).toBe("/operations/timesheets");
  });

  it("answers honestly for a code from a gate newer than this bundle", () => {
    // The database can take a migration before the bundle ships. A held visit must still
    // read as held, and the code must reach whoever supports the system.
    const out = describeGap({ code: "some_future_rule" });
    expect(out.known).toBe(false);
    expect(out.what).toContain("on hold");
    expect(out.fix).toContain("some_future_rule");
    expect(out.fix).toContain("not being billed");
  });

  it("adds the balance sentence only when the caller could refetch it", () => {
    const bare = describeGap({ code: "authorization_exhausted" });
    expect(bare.what).toBe("This authorisation has no time left.");
    expect(bare.what).not.toMatch(/\d/);

    const withBalance = describeGap(
      { code: "authorization_exhausted", params: { authorization_line_id: "l-1" } },
      { usedHours: "40", authorizedHours: "40" }
    );
    expect(withBalance.what).toBe("This authorisation has no time left. 40 of 40 hours have been used.");
  });

  it("never renders a gap's params, which are the only place an id could travel", () => {
    const out = describeGap({
      code: "credential_invalid_at_service",
      params: { credential_type_id: "b1e0f0aa-2f6f-4a17-9f28-1a2b3c4d5e6f" },
    });
    const rendered = `${out.what} ${out.fix} ${out.owner}`;
    expect(rendered).not.toContain("b1e0f0aa");
  });
});

describe("primaryGap and the tally", () => {
  it("leads with the hold somebody can act on first", () => {
    // Hours cannot be approved on a visit that is not finished, so sending a reader to
    // the timesheet would send them to a screen with nothing yet to do.
    const gaps: Gap[] = [{ code: "hours_not_approved" }, { code: "visit_not_completed" }];
    expect(primaryGap(gaps)?.code).toBe("visit_not_completed");
  });

  it("puts an unrecognised code last but never drops it", () => {
    const gaps: Gap[] = [{ code: "some_future_rule" }, { code: "no_authorization" }];
    expect(primaryGap(gaps)?.code).toBe("no_authorization");
    expect(primaryGap([{ code: "some_future_rule" }])?.code).toBe("some_future_rule");
  });

  it("returns null for a ready visit", () => {
    expect(primaryGap([])).toBeNull();
  });

  it("counts each visit once, under its leading hold", () => {
    const verdict = (id: string, codes: string[]): ReadinessVerdict => ({
      visit_id: id,
      ready: codes.length === 0,
      gaps: codes.map((code) => ({ code })),
      authorization_line_id: null,
      gate_version: "0065_billing_readiness",
      checked_at: "2026-08-28T00:00:00Z",
    });
    const tally = tallyByPrimaryGap([
      verdict("a", ["hours_not_approved"]),
      verdict("b", ["hours_not_approved", "no_authorization"]),
      verdict("c", ["no_authorization"]),
      verdict("d", []),
    ]);
    // "b" is counted under hours_not_approved only — never twice.
    expect(tally).toEqual([
      { code: "hours_not_approved", count: 2 },
      { code: "no_authorization", count: 1 },
    ]);
  });
});

/* ══════════════════════════════════════════════════════════════════════════════
 * The cross-artifact check: this bundle against the gate that actually ships.
 * ═══════════════════════════════════════════════════════════════════════════ */

describe("the map agrees with app.billing_readiness (migration 0065)", () => {
  const sql = readFileSync(MIGRATION, "utf8");

  /** Every `app.billing_gap('code'…)` literal the gate can emit. */
  const emitted = [...sql.matchAll(/app\.billing_gap\(\s*'([a-z][a-z0-9_]*)'/g)].map((m) => m[1]);
  const emittedUnique = [...new Set(emitted)].sort();

  it("found the gate's codes at all — the guard against a vacuous pass", () => {
    // If the migration is renamed, restructured, or the helper is called differently, the
    // extraction silently finds nothing and every assertion below passes for the worst
    // possible reason. This is the check that makes the rest of this block mean something.
    expect(emittedUnique.length, "extracted no gap codes from the migration").toBeGreaterThan(8);
    expect(emittedUnique).toContain("hours_not_approved");
    expect(emittedUnique).toContain("visit_not_found");
  });

  it("has copy for every code the gate emits", () => {
    const missing = emittedUnique.filter((code) => !isKnownGap(code));
    expect(
      missing,
      `the gate emits ${missing.join(", ")} and this bundle has no words for it — ` +
        "add an entry to GAP_COPY before the migration reaches an operator"
    ).toEqual([]);
  });

  it("declares copy only for codes the gate emits or its header reserves", () => {
    const reservedBlock = sql.slice(sql.indexOf("RESERVED"), sql.indexOf("NOT RESERVED"));
    const extra = GAP_CODES.filter((code) => !emittedUnique.includes(code));
    for (const code of extra) {
      expect(
        reservedBlock,
        `${code} is neither emitted nor reserved by the migration — it may be a typo`
      ).toContain(code);
    }
  });

  it("keeps the gate's own PHI refusal visible in this file's expectations", () => {
    // `app.billing_gap` raises CAREOS_PHI_LEAK on a param that is not a uuid or a number,
    // which is what lets `describeGap` treat params as unrenderable without checking.
    expect(sql).toContain("CAREOS_PHI_LEAK");
  });
});

describe("the type is closed", () => {
  it("rejects a code that is not in the vocabulary", () => {
    // Compile-time proof, kept honest at runtime: `isKnownGap` is the only widening.
    const candidate = "not_a_gap";
    expect(isKnownGap(candidate)).toBe(false);
    const known: GapCode = "no_rate";
    expect(GAP_CODES).toContain(known);
  });
});
