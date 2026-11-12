/**
 * The closed hold-reason map — every gap code the readiness gate can return, in words.
 *
 * WHAT A GAP IS. `app.billing_readiness(visit)` (migration 0065) returns
 * `{ ready, gaps: [{ code, params }], authorization_line_id, gate_version, checked_at }`.
 * `app.billing_gap` refuses any param that is not a uuid or a number, so a gap is
 * STRUCTURALLY incapable of carrying a name, an address or a note — the database raises
 * `CAREOS_PHI_LEAK` and the gate fails closed rather than letting one through. This file
 * is the other half of that decision: the English lives here, in the bundle, keyed by
 * code, and the payload carries no English at all.
 *
 * That split is a review finding made permanent. The gate this replaced composed its
 * reasons at runtime — `'A required credential was not valid for the visit window: ' ||
 * v_blocker_names` — which is both unmappable and the exact route by which a client's
 * name reaches a log, a notification and a model prompt (invariant 5).
 *
 * WHO EACH HOLD BELONGS TO. Every entry routes to the person who can actually clear it
 * and to the surface they already work in — never to the biller, and never to a
 * duplicate control bolted onto a billing screen. A missing signature is an RN's task in
 * RN language on the RN's own surface. The billing queue is allowed to be empty because
 * somebody else already fixed everything: that is the success case, not an idle screen.
 *
 * VOICE (docs/10, invariant 14). `what` is what happened, `fix` is what to do next, in
 * plain words. No regulatory jargon, no compliance claim, no COMAR or CFR citation, and
 * none of the banned money vocabulary — the words Edit, Delete, Void and Overwrite do not
 * appear on any billing surface and `no-void-control.spec.ts` sweeps the DOM to prove it.
 *
 * FORWARD COMPATIBILITY, WHICH IS A REAL CASE HERE. The gate's `gate_version` is a
 * migration id, and the database can take a migration that adds a gap code while the
 * deployed bundle is older — that is the normal ordering, not an edge case. So the map is
 * exhaustive over the codes this bundle knows (a missing entry is a TypeScript error) and
 * `describeGap` still answers for a code it has never seen, naming the code rather than
 * rendering blank. A held visit whose reason the screen cannot spell is still visibly
 * held.
 *
 * @trace ST-264, D-034 §7.3, migration 0065, invariants 5 and 14, docs/10
 */

/** Codes `app.billing_readiness` emits at gate_version `0065_billing_readiness`. */
export const GAP_CODES = [
  "visit_not_found",
  "visit_not_completed",
  "no_caregiver",
  "service_type_missing",
  "clock_in_missing",
  "clock_out_missing",
  "note_not_final",
  "signature_missing",
  "hours_not_approved",
  "evv_incomplete",
  "credential_invalid_at_service",
  "no_authorization",
  "authorization_exhausted",
  /**
   * RESERVED in the ratified vocabulary and not emitted at this gate_version: migration
   * 0065's header lists it against `public.billing_policy`, and today an absent rate
   * surfaces from `app.derive_charge` as `CAREOS_RATE_MISSING` at the moment somebody
   * bills rather than as a hold beforehand. Its copy ships now so the day the gate starts
   * emitting it, the screen already has the sentence.
   */
  "no_rate",
] as const;

export type GapCode = (typeof GAP_CODES)[number];

/** One gap exactly as the gate returns it. Params are ids and numbers, never content. */
export type Gap = {
  code: string;
  params?: Record<string, string | number> | null;
};

/** The gate's whole verdict for one visit. */
export type ReadinessVerdict = {
  visit_id: string;
  ready: boolean;
  gaps: Gap[];
  authorization_line_id: string | null;
  gate_version: string;
  checked_at: string;
};

export type GapCopy = {
  /** What happened, in one sentence, in the reader's language. */
  what: string;
  /** What to do next — the single action that would clear this hold. */
  fix: string;
  /** Who clears it. Named as a role, because the billing screen is not the fixer. */
  owner: string;
  /** The surface that owner already works in, when one exists in the product today. */
  href?: string;
  /** The link's label. Present whenever `href` is. */
  hrefLabel?: string;
};

/**
 * The map. Exhaustive by type: adding a code to `GAP_CODES` without copy fails the build,
 * which is the only mechanism that reliably keeps a shipped hold from rendering blank.
 */
export const GAP_COPY: Record<GapCode, GapCopy> = {
  visit_not_found: {
    // Not in the ratified table, because it is not a hold on real work — the gate
    // deliberately answers the same way for a visit in another agency and a visit that
    // never existed, so that a uuid cannot be probed for whose it is. The reader needs to
    // know the screen is not hiding something from them.
    what: "This visit can't be found.",
    fix: "It may have been recorded under another agency, or the link may be out of date. Open the board and search for the visit again.",
    owner: "Whoever sent the link",
    href: "/operations",
    hrefLabel: "Open the board",
  },
  visit_not_completed: {
    what: "The visit isn't finished yet.",
    fix: "It will be checked again on its own once the visit is closed out. Nothing needs doing here.",
    owner: "The caregiver on the visit",
    href: "/operations",
    hrefLabel: "Open the board",
  },
  no_caregiver: {
    what: "Nobody is assigned to this visit.",
    fix: "Assign someone on the schedule. Care that has already happened still needs the person who gave it named on the visit.",
    owner: "The coordinator",
    href: "/schedule",
    hrefLabel: "Open the schedule",
  },
  service_type_missing: {
    what: "This visit doesn't say what service it was, so we can't tell what it would bill as.",
    fix: "Set the service on the visit in the schedule. Everything else about the visit is already recorded and stays as it is.",
    owner: "The coordinator",
    href: "/schedule",
    hrefLabel: "Open the schedule",
  },
  clock_in_missing: {
    what: "The clock-in is missing.",
    fix: "Add the missing time in the findings queue, with the reason it was added by hand. The original record is kept alongside it.",
    owner: "The coordinator",
    href: "/operations/exceptions",
    hrefLabel: "Open findings",
  },
  clock_out_missing: {
    what: "The clock-out is missing.",
    fix: "Add the missing time in the findings queue, with the reason it was added by hand. The original record is kept alongside it.",
    owner: "The coordinator",
    href: "/operations/exceptions",
    hrefLabel: "Open findings",
  },
  note_not_final: {
    what: "The visit note isn't finished.",
    fix: "The nurse or caregiver on the visit finishes and files the note on their own surface.",
    owner: "The RN or caregiver on the visit",
    href: "/office/forms",
    hrefLabel: "Open notes",
  },
  signature_missing: {
    what: "A signature the form asks for is still missing.",
    fix: "The person the form asks to sign signs it. Nothing else about the visit changes.",
    owner: "The signer named on the form",
    href: "/office/forms",
    hrefLabel: "Open notes",
  },
  hours_not_approved: {
    what: "Nobody has approved these hours yet.",
    fix: "Approve the hours on the timesheet, or send them back with a reason. Both decisions are kept.",
    owner: "The approver",
    href: "/operations/timesheets",
    hrefLabel: "Open timesheets",
  },
  evv_incomplete: {
    what: "The visit record isn't complete enough to bill from.",
    fix: "Open the visit record and fill in what's missing. What's already recorded stays exactly as it is.",
    owner: "The coordinator",
    href: "/operations/evv",
    hrefLabel: "Open visit records",
  },
  credential_invalid_at_service: {
    // The gate emits one of these per failing credential type, carrying
    // `{credential_type_id}` and nothing else — the type is named by refetching it under
    // RLS, never by interpolating a name into the payload.
    what: "A credential this visit needed wasn't valid on the day it was worked.",
    fix: "Check the record on the credentials screen. If it was valid and the file is wrong, correcting the file clears this on the next check.",
    owner: "Whoever keeps credentials",
    href: "/office/credentials",
    hrefLabel: "Open credentials",
  },
  no_authorization: {
    what: "Nothing on file authorises this service on that date.",
    fix: "Record the authorisation from the payer's own document, or check whether the date falls outside the one already on file.",
    owner: "The coordinator",
    href: "/operations/authorizations",
    hrefLabel: "Open authorisations",
  },
  authorization_exhausted: {
    // §7.3 renders "{used} of {authorized} hours have been used" as a second sentence.
    // Those numbers are NOT in `params` — deliberately, because putting them there would
    // hand a client's remaining minutes to any reader of the gate. The surface refetches
    // them through `app.authorization_balance`, which enforces `authorization.read`, and
    // renders this sentence alone when it cannot. See `describeGap`.
    what: "This authorisation has no time left.",
    fix: "Ask the payer for more time, then record the new authorisation. The care that has already been given stays on the record either way.",
    owner: "The coordinator",
    href: "/operations/authorizations",
    hrefLabel: "Open authorisations",
  },
  no_rate: {
    what: "There's no rate on file for this service and payer.",
    fix: "Set the rate in the billing rules. Until then this visit waits here rather than being billed at a guess.",
    owner: "Whoever keeps the billing rules",
    // No href: /settings/billing is a later wave and does not exist yet. A link to a
    // 404 is worse than no link, and a made-up route is worse than both.
  },
};

/** Is this string one of the codes this bundle carries copy for? */
export function isKnownGap(code: string): code is GapCode {
  return (GAP_CODES as readonly string[]).includes(code);
}

/**
 * Copy for one gap, including the codes this bundle has never seen.
 *
 * `balance` is the optional second sentence for `authorization_exhausted`, refetched by
 * the caller under `authorization.read`. Omit it and the reader gets the first sentence
 * only — which is true, complete and gives away nothing.
 */
export function describeGap(
  gap: Gap,
  balance?: { usedHours: string; authorizedHours: string } | null
): GapCopy & { code: string; known: boolean } {
  if (!isKnownGap(gap.code)) {
    return {
      code: gap.code,
      known: false,
      // Honest rather than blank: this reader is looking at a real hold whose reason was
      // added to the database after this screen was built.
      what: "This visit is on hold for a reason this screen doesn't have words for yet.",
      fix: `The hold is real and the visit is not being billed. Pass the code “${gap.code}” to whoever supports this system.`,
      owner: "Support",
    };
  }
  const copy = GAP_COPY[gap.code];
  if (gap.code === "authorization_exhausted" && balance) {
    return {
      ...copy,
      code: gap.code,
      known: true,
      what: `${copy.what} ${balance.usedHours} of ${balance.authorizedHours} hours have been used.`,
    };
  }
  return { ...copy, code: gap.code, known: true };
}

/**
 * The one hold to lead with when a visit has several.
 *
 * Ordering is by who can act first, not by severity — there is no severity here, because
 * every one of these stops the visit equally. A visit that is not finished cannot have
 * its hours approved, and hours nobody approved cannot draw on an authorisation, so
 * presenting the downstream hold first sends somebody to a screen where there is nothing
 * yet to do. Codes this bundle does not know sort last: they are real, but a reader can
 * act on a hold they can read.
 */
const GAP_ORDER: readonly string[] = [
  "visit_not_found",
  "visit_not_completed",
  "no_caregiver",
  "service_type_missing",
  "clock_in_missing",
  "clock_out_missing",
  "note_not_final",
  "signature_missing",
  "credential_invalid_at_service",
  "hours_not_approved",
  "evv_incomplete",
  "no_authorization",
  "authorization_exhausted",
  "no_rate",
];

export function primaryGap(gaps: Gap[]): Gap | null {
  if (!gaps.length) return null;
  const ranked = [...gaps].sort((a, b) => {
    const ia = GAP_ORDER.indexOf(a.code);
    const ib = GAP_ORDER.indexOf(b.code);
    return (ia === -1 ? GAP_ORDER.length : ia) - (ib === -1 ? GAP_ORDER.length : ib);
  });
  return ranked[0] ?? null;
}

/** Count visits by their leading hold, for the queue's "what is holding us up" summary. */
export function tallyByPrimaryGap(verdicts: ReadinessVerdict[]): { code: string; count: number }[] {
  const counts = new Map<string, number>();
  for (const v of verdicts) {
    const lead = primaryGap(v.gaps);
    if (!lead) continue;
    counts.set(lead.code, (counts.get(lead.code) ?? 0) + 1);
  }
  return [...counts.entries()]
    .map(([code, count]) => ({ code, count }))
    .sort((a, b) => b.count - a.count || a.code.localeCompare(b.code));
}
