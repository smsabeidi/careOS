import { supabaseServer } from "@/lib/supabase/server";
import type { Gap, ReadinessVerdict } from "./gaps";

/**
 * The billing surfaces' read layer — and the place the four states are actually decided.
 *
 * SERVER-ONLY BY CONSTRUCTION, not by a marker package. `supabaseServer()` imports
 * `next/headers`, which Next refuses to bundle into a client component — so importing
 * this module from the browser fails the build. That is the same mechanism
 * `lib/i18n/server.ts` relies on, and it is stronger than a convention because it is
 * enforced by the compiler rather than by review.
 *
 * EVERY READ IS USER-SCOPED. `supabaseServer()` builds a client from the caller's own
 * cookies, so RLS and `app.is_aal2()` are the perimeter on the server exactly as they are
 * in the browser (invariant 6). There is no `service_role` in this file and there is none
 * anywhere in this layer — D-034 clause 3 says so in as many words.
 *
 * EXPLICIT COLUMNS, ALWAYS. Not one `select("*")`. On `visit_event` that is not a style
 * preference: the table carries `latitude`, `longitude`, `accuracy_m` and `distance_m`,
 * and D-030 closes those out of every screen and every prompt. A `select("*")` on the
 * provenance trail would put a caregiver's coordinates one render away from a billing
 * screen. The column list below is the allowlist, and `billing.phi.test.ts` asserts it.
 *
 * WHY EVERY FUNCTION RETURNS A `problem` INSTEAD OF THROWING. A billing screen that
 * throws is a blank screen, and a blank screen in front of somebody trying to find out
 * why an agency has not billed for three weeks is worse than a partial one. So each read
 * reports what it managed to learn *and* what it could not, and the surfaces render both.
 * The three problems are genuinely different and are told apart deliberately:
 *
 *   `not_provisioned` — the table or function is not in this database yet. Migrations
 *       0063–0067 exist as files and have not been applied here; until the integrator
 *       applies them, this is the ordinary state of these screens and it is NOT an error.
 *       Rendering it red would teach an operator that red means nothing.
 *   `unauthorized`   — the read was refused, or RLS filtered it to nothing. Never
 *       reported as "nothing to bill": an empty list from a closed door is the single
 *       most dangerous false statement these screens could make.
 *   `unavailable`    — anything else. The retry path is offered and the copy says what
 *       is preserved, which on read-only surfaces is everything.
 *
 * @trace ST-264, D-034 §7.2, migrations 0063–0067, invariants 3, 5, 6, 9, D-030
 */

export type Problem = "not_provisioned" | "unauthorized" | "unavailable";

export type Read<T> = { data: T; problem: Problem | null };

function ok<T>(data: T): Read<T> {
  return { data, problem: null };
}

/**
 * Classify a PostgREST error without letting its message reach a screen or a log.
 *
 * PostgREST reports an absent relation as `PGRST205`/`42P01` and an absent function as
 * `PGRST202`/`42883`; RLS and the AAL2 gate arrive as `42501`. The message itself is
 * never returned to the caller — it can name a column, a constraint or a row, and an
 * error string is one of the six channels invariant 5 closes.
 */
function classify(error: { code?: string | null; message?: string | null } | null): Problem | null {
  if (!error) return null;
  const code = error.code ?? "";
  if (code === "PGRST205" || code === "PGRST202" || code === "42P01" || code === "42883") {
    return "not_provisioned";
  }
  if (code === "42501" || code === "PGRST301") return "unauthorized";
  // A `CAREOS_AAL2_REQUIRED` raise arrives as P0001 with the code in the message. The
  // code prefix is a literal this codebase wrote, so matching on it leaks nothing.
  if (typeof error.message === "string" && error.message.startsWith("CAREOS_AAL2_REQUIRED")) {
    return "unauthorized";
  }
  return "unavailable";
}

/** The worst problem among several reads — what the page as a whole should say. */
export function worstProblem(...problems: (Problem | null)[]): Problem | null {
  const order: Problem[] = ["unavailable", "unauthorized", "not_provisioned"];
  for (const p of order) if (problems.includes(p)) return p;
  return null;
}

/* ══ Is this session verified? ═══════════════════════════════════════════════ */

/**
 * The answer to "has this reader verified their session", and whether we KNOW it.
 *
 * `certain` exists so the stop can be truthful. "You have not verified" and "we could not
 * find out whether you verified" are different sentences to a person, and telling a
 * reader who has verified to go and verify is a small lie the copy does not need to tell.
 */
export type Verification = { verified: boolean; certain: boolean };

/**
 * THIS PROBE FAILS CLOSED, AND THE REASON IS THE WHOLE POINT OF THE LAYER.
 *
 * Every surface here names a client, so every one is gated in Postgres on `app.is_aal2()`.
 * RLS does not RAISE for an unverified reader — it FILTERS TO ZERO ROWS. So a probe that
 * cannot answer and reports "verified" does not render a neutral page: it renders a
 * complete, fast, green billing board with every count at zero, which tells the person
 * deciding whether the agency has been paid that there is nothing waiting. That is the
 * single most expensive false statement available in this product, and it is exactly the
 * state this probe exists to prevent.
 *
 * The costs are not symmetric. Failing open, when the probe fails on a session that
 * really is unverified — which is the correlated case, because the probe fails on session
 * and user errors — produces a silent, wrong answer about money that nobody can see is
 * wrong. Failing closed, when the probe fails on a session that really is verified,
 * produces a visible stop with a working action and a refresh that recovers. A recoverable
 * inconvenience beats an invisible falsehood, so the tie is broken toward the door.
 *
 * DELIBERATELY DIFFERENT FROM THE `inbox` AND `visit-policy` PROBES, which resolve an
 * unanswerable probe to "verified" and carry a comment saying the page must never be
 * blocked on it. That posture is defensible where the consequence is a narrowed list;
 * here the consequence is a financial statement, so this layer takes the opposite default
 * on purpose rather than by copying the nearest precedent.
 */
export async function sessionIsVerified(): Promise<Verification> {
  try {
    const supabase = await supabaseServer();
    const { data, error } = await supabase.auth.mfa.getAuthenticatorAssuranceLevel();
    if (error || !data) return { verified: false, certain: false };
    return { verified: data.currentLevel === "aal2", certain: true };
  } catch {
    return { verified: false, certain: false };
  }
}

/* ══ Head of chain — the row nothing supersedes ══════════════════════════════ */

/**
 * Which of these ids has been superseded by a later row on the same table?
 *
 * THE HEAD OF A CHAIN IS AN ANTI-JOIN, NOT `supersedes_id is null`. 0064 and 0067 both
 * say so in as many words, and the distinction is not pedantry: `supersedes_id is null`
 * selects the chain's ROOT — the original grant, the first charge — which is the exact
 * row a correction was written to replace. Reading the root and calling it current is the
 * same defect as having no filter at all, with a filter's air of correctness.
 *
 * WHY A SECOND ROUND TRIP RATHER THAN ONE CLEVER QUERY. PostgREST has no `not exists`.
 * The alternatives are a self-referential embed, whose relationship name depends on the
 * constraint name and the PostgREST version and which fails silently into "no successor
 * found" when it drifts, or filtering against the page of rows already in hand, which
 * cannot see a successor that fell outside the limit. Asking the database directly which
 * of these exact ids has a successor is neither: it is one indexed lookup
 * (`idx_service_authorization_supersedes`, `uq_billable_charge_supersedes`) against the
 * ids we care about, under the caller's own JWT, and it is exact.
 *
 * IT RUNS AS THE USER, like everything else here. RLS on both tables is tenant + AAL2 +
 * permission and narrows nothing by `kind`, so a reader who can see a grant can see the
 * revocation that ended it. There is no privileged read here and there must never be.
 */
async function supersededAmong(
  table: "service_authorization" | "billable_charge",
  ids: string[]
): Promise<Read<Set<string>>> {
  if (ids.length === 0) return ok(new Set());
  const supabase = await supabaseServer();
  const { data, error } = await supabase
    .from(table)
    .select("supersedes_id")
    .in("supersedes_id", ids);
  const problem = classify(error);
  const set = new Set<string>();
  for (const row of (data ?? []) as { supersedes_id: string | null }[]) {
    if (row.supersedes_id) set.add(row.supersedes_id);
  }
  return { data: set, problem };
}

/**
 * Keep only the rows nothing supersedes — and return NOTHING if that cannot be decided.
 *
 * The failure mode matters more than the happy path. If the successor probe cannot be
 * answered, the rows in hand are of unknown status: some of them may be revoked grants or
 * superseded charges. Returning them unfiltered is the defect this function exists to
 * remove, dressed up as resilience. So an unanswerable probe returns the empty list with
 * the problem attached, the surface renders its degraded state, and the screen says it
 * could not read rather than showing something that might be a withdrawn authorisation.
 */
async function headsOnly<T extends { id: string }>(
  table: "service_authorization" | "billable_charge",
  rows: T[]
): Promise<Read<T[]>> {
  if (rows.length === 0) return ok(rows);
  const superseded = await supersededAmong(
    table,
    rows.map((r) => r.id)
  );
  if (superseded.problem) return { data: [], problem: superseded.problem };
  return ok(rows.filter((r) => !superseded.data.has(r.id)));
}

/* ══ 1 · The three buckets — the headline metric ═════════════════════════════
 * D-034 §9.1. Bucket A is the important one and is the one every earlier draft
 * of this metric was blind to: a visit whose hours were NEVER APPROVED cannot
 * appear in a count filtered on `approval_status = 'approved'`, and unapproved
 * delivered care is the largest real revenue leak in home care. The metric that
 * was designed to measure the leak could not see it.
 *
 * These are counts and ages. They are deliberately NOT dollar totals: a total
 * assembled from rows in a render pass is a number nobody can reproduce, and
 * summing money in JavaScript is refused outright (see `money.ts`). A dollar
 * total belongs to a Postgres aggregate, and no such aggregate exists yet — so
 * this screen reports what is true rather than what would look impressive.
 */
export type Buckets = {
  /** A — delivered, completed, and nobody has approved the hours. The leak. */
  deliveredUnapproved: number | null;
  /** B — approved and the gate found a gap. The queue. */
  held: number | null;
  /** C — approved, the gate passed, not yet billed. The backlog. */
  ready: number | null;
  /** Approved but never assessed — the gate has not run on these at all. */
  notChecked: number | null;
  /** Context: work that did reach a charge. */
  charged: number | null;
  /** The oldest completed-but-unapproved visit, as an ISO date, for the age line. */
  oldestUnapproved: string | null;
};

export async function readBuckets(): Promise<Read<Buckets>> {
  const supabase = await supabaseServer();

  /**
   * Five `count: exact, head: true` probes and one date. Counts only — never a sum and
   * never money: `money.ts` has no `sum` at all, and a dollar total belongs to a Postgres
   * aggregate that does not exist yet.
   */
  const visits = () => supabase.from("visit").select("id", { count: "exact", head: true });

  const [unapproved, held, ready, notChecked, charged, oldest] = await Promise.all([
    // Bucket A. This is the one bucket `idx_visit_billing_open` cannot serve — by
    // construction, because it is the bucket about work that was never approved.
    visits().eq("status", "completed").in("approval_status", ["pending", "rejected"]),
    visits().eq("approval_status", "approved").eq("billing_status", "held"),
    visits().eq("approval_status", "approved").eq("billing_status", "ready"),
    visits().eq("approval_status", "approved").eq("billing_status", "not_ready"),
    visits().eq("billing_status", "charged"),
    supabase
      .from("visit")
      .select("scheduled_start")
      .eq("status", "completed")
      .in("approval_status", ["pending", "rejected"])
      .order("scheduled_start", { ascending: true })
      .limit(1)
      .maybeSingle(),
  ]);

  const problem = worstProblem(
    ...[unapproved, held, ready, notChecked, charged, oldest].map((r) =>
      classify(r.error as { code?: string | null; message?: string | null } | null)
    )
  );

  return {
    problem,
    data: {
      deliveredUnapproved: unapproved.count,
      held: held.count,
      ready: ready.count,
      notChecked: notChecked.count,
      charged: charged.count,
      oldestUnapproved: (oldest.data as { scheduled_start: string } | null)?.scheduled_start ?? null,
    },
  };
}

/* ══ 2 · The ready/held worklist ═════════════════════════════════════════════ */

/** A visit on the worklist, with only the columns the screen needs. */
export type WorklistVisit = {
  id: string;
  scheduled_start: string;
  scheduled_end: string;
  client_id: string | null;
  caregiver_id: string | null;
  billing_status: string;
};

/**
 * The queue is capped because the gate is re-asked per visit inside
 * `app.billing_readiness_batch` — deliberately one implementation of the rules called
 * in a loop, rather than a second set-based copy that could disagree with the scalar
 * gate about whether a visit is billable. 0065 caps the RPC at 500; this screen is a
 * working queue, not a report.
 */
export const WORKLIST_LIMIT = 50;

export async function readWorklist(
  billingStatuses: string[] = ["held", "ready", "not_ready"]
): Promise<Read<WorklistVisit[]>> {
  const supabase = await supabaseServer();
  const { data, error } = await supabase
    .from("visit")
    .select("id, scheduled_start, scheduled_end, client_id, caregiver_id, billing_status")
    .eq("approval_status", "approved")
    .in("billing_status", billingStatuses)
    .order("scheduled_start", { ascending: true })
    .limit(WORKLIST_LIMIT);
  const problem = classify(error);
  return { data: (data ?? []) as unknown as WorklistVisit[], problem };
}

/**
 * The gate's verdict for a page of visits, in one round trip.
 *
 * IDs travel and the verdicts come back under the caller's own JWT: the RPC re-derives
 * each answer under the same tenant filter the scalar gate uses, so a caller cannot widen
 * its own view by handing over ids it should not hold.
 */
export async function readReadiness(visitIds: string[]): Promise<Read<Map<string, ReadinessVerdict>>> {
  if (visitIds.length === 0) return ok(new Map());
  const supabase = await supabaseServer();
  const { data, error } = await supabase
    .schema("app")
    .rpc("billing_readiness_batch", { p_visits: visitIds });
  const problem = classify(error);
  const map = new Map<string, ReadinessVerdict>();
  for (const row of (data ?? []) as unknown[]) {
    const v = row as Partial<ReadinessVerdict> & { visit_id?: string };
    if (!v || typeof v.visit_id !== "string") continue;
    map.set(v.visit_id, {
      visit_id: v.visit_id,
      ready: v.ready === true,
      gaps: Array.isArray(v.gaps) ? (v.gaps as Gap[]) : [],
      authorization_line_id: v.authorization_line_id ?? null,
      gate_version: typeof v.gate_version === "string" ? v.gate_version : "unknown",
      checked_at: typeof v.checked_at === "string" ? v.checked_at : "",
    });
  }
  return { data: map, problem };
}

/* ══ 3 · Authorisations and their burn-down ══════════════════════════════════ */

export type AuthorizationLine = {
  id: string;
  service_type_id: string;
  unit_grain: string;
  minutes_per_unit: number;
  partial_unit_rule: string;
  authorized_units: number;
  authorized_minutes: number;
};

export type AuthorizationRecord = {
  id: string;
  client_id: string;
  payer_id: string;
  authorization_ref: string;
  effective_from: string;
  effective_to: string;
  kind: string;
  lines: AuthorizationLine[];
};

/**
 * The authorisations that are CURRENTLY IN FORCE, across clients or for one.
 *
 * TWO FILTERS, AND NEITHER IS SUFFICIENT ALONE — which is the trap this read fell into.
 *
 *   `kind <> 'revocation'` keeps the revocation ROW off the board. It does nothing at all
 *       about the grant that revocation ended: that row is still there, still says
 *       `kind = 'grant'`, and still reads as a live grant of funded time. A coordinator
 *       who believes it schedules care a payer has withdrawn, a caregiver works it, and
 *       nobody finds out until the money does not arrive.
 *   HEAD OF CHAIN drops every superseded row, so a revoked grant and a superseded
 *       antecedent both disappear and only the amendment nothing supersedes remains.
 *
 * Together they mean: a chain whose head is a revocation contributes nothing, and every
 * other chain contributes exactly its latest version. That is what "Current versions,
 * revocations excluded" on the board's tile actually claims, and now says truthfully.
 *
 * `limit` CAPS THE ROWS EXAMINED, not the rows returned. Superseded rows are drawn from
 * the same window and then removed, so a page whose newest authorisations include
 * amendments returns fewer than `limit`. That is the honest trade: never a stale grant,
 * occasionally a shorter list.
 */
export async function readAuthorizations(opts?: {
  clientId?: string;
  limit?: number;
}): Promise<Read<AuthorizationRecord[]>> {
  const supabase = await supabaseServer();
  let query = supabase
    .from("service_authorization")
    .select(
      "id, client_id, payer_id, authorization_ref, effective_from, effective_to, kind, " +
        "service_authorization_line(id, service_type_id, unit_grain, minutes_per_unit, " +
        "partial_unit_rule, authorized_units, authorized_minutes)"
    )
    .neq("kind", "revocation")
    .order("effective_from", { ascending: false })
    .limit(opts?.limit ?? 100);
  if (opts?.clientId) query = query.eq("client_id", opts.clientId);

  const { data, error } = await query;
  const problem = classify(error);
  const rows = ((data ?? []) as unknown[]).map((r) => {
    const row = r as Record<string, unknown>;
    const lines = (row.service_authorization_line ?? []) as AuthorizationLine[];
    return {
      id: row.id as string,
      client_id: row.client_id as string,
      payer_id: row.payer_id as string,
      authorization_ref: row.authorization_ref as string,
      effective_from: row.effective_from as string,
      effective_to: row.effective_to as string,
      kind: row.kind as string,
      lines: Array.isArray(lines) ? lines : [],
    } satisfies AuthorizationRecord;
  });

  const heads = await headsOnly("service_authorization", rows);
  return { data: heads.data, problem: worstProblem(problem, heads.problem) };
}

/**
 * Remaining minutes per authorisation line.
 *
 * THE SUM IS THE DATABASE'S, NOT OURS, AND THAT IS THE WHOLE POINT. "Remaining" is
 * `authorized_minutes + sum(minutes_delta)` over the append-only draw ledger — never a
 * stored counter that can disagree with its own history. `app.authorization_balance`
 * (ST-262) is the granted wrapper over the same inner body the readiness gate and the
 * shortfall detector share, which is what makes it structurally impossible for this
 * screen and that gate to disagree about a client's remaining minutes.
 *
 * This module deliberately does **not** reimplement that sum. A second implementation of
 * "remaining" is exactly the defect the ratified rule exists to prevent, and two engines
 * that can disagree about a client's remaining hours are strictly worse than one screen
 * that admits it does not know. So when the call cannot be answered — the migration is
 * not applied here, or the reader lacks `authorization.read` — the burn-down renders as
 * authorised-only with an honest line, and no bar is drawn.
 *
 * The argument name is `p_authorization_line`, and it is pinned against the migration by
 * `read.rpc.test.ts`. PostgREST resolves by argument name, so a near-miss returns
 * PGRST202, which this layer classifies as `not_provisioned` — a calm, non-red state that
 * would hide a permanently broken burn-down behind a sentence about migrations.
 */
export async function readBalances(
  lineIds: string[]
): Promise<Read<Map<string, number>>> {
  if (lineIds.length === 0) return ok(new Map());
  const supabase = await supabaseServer();
  const results = await Promise.all(
    lineIds.map(async (id) => {
      const { data, error } = await supabase
        .schema("app")
        // The argument name is `p_authorization_line`, matching the signature in
        // migration 0068 exactly. PostgREST resolves overloads BY ARGUMENT NAME, so a
        // near-miss here does not raise a type error anywhere — it returns PGRST202, the
        // page degrades to "time left not known", and the burn-down is quietly dead
        // forever. `money.test.ts`'s sibling assertion in `read.rpc.test.ts` pins these
        // names against the migrations so a rename fails a test rather than a screen.
        .rpc("authorization_balance", { p_authorization_line: id });
      return { id, minutes: typeof data === "number" ? data : null, error };
    })
  );
  const problem = worstProblem(...results.map((r) => classify(r.error)));
  const map = new Map<string, number>();
  for (const r of results) if (r.minutes !== null) map.set(r.id, r.minutes);
  return { data: map, problem };
}

/**
 * Authorisation lines by id — for the second sentence of the `authorization_exhausted`
 * hold, which reads "{used} of {authorized} hours have been used".
 *
 * Those numbers are deliberately NOT in the gap's params: putting them there would hand a
 * client's remaining minutes to any AAL2 reader of the readiness gate and quietly widen a
 * permission migration 0064 was careful to draw. The gate carries the line id and nothing
 * else, and the surface refetches under `authorization.read`. IDs travel; content is
 * refetched under RLS.
 *
 * One query for a whole page of holds, not one per row.
 */
export async function readAuthorizationLines(
  ids: string[]
): Promise<Read<Map<string, { authorized_minutes: number }>>> {
  const unique = [...new Set(ids.filter(Boolean))];
  if (unique.length === 0) return ok(new Map());
  const supabase = await supabaseServer();
  const { data, error } = await supabase
    .from("service_authorization_line")
    .select("id, authorized_minutes")
    .in("id", unique);
  const map = new Map<string, { authorized_minutes: number }>();
  for (const row of (data ?? []) as { id: string; authorized_minutes: number }[]) {
    map.set(row.id, { authorized_minutes: row.authorized_minutes });
  }
  return { data: map, problem: classify(error) };
}

/* ══ 4 · The drill-down: charge → approved segment → the clock ═══════════════
 * The differentiator, and the reason the foreign keys are shaped the way they are.
 * `billable_charge.segment_id` is NOT NULL against `approved_work_segment`, a table with
 * no INSERT grant to `authenticated` that refuses self-approval by CHECK — so billing for
 * work nobody approved requires forging a row on a table nobody can write to.
 *
 * THREE RULES THIS TRAIL OBEYS.
 *  1. It renders facts ABOUT clinical records, never their content. A dollar is never a
 *     back door into a chart.
 *  2. No coordinate, no accuracy and no distance in metres has a route into it — the
 *     `visit_event` column list below omits `latitude`, `longitude`, `accuracy_m` and
 *     `distance_m` on purpose (D-030), and the canary asserts the omission.
 *  3. It reads the clock ledger with corrections folded in, the same way the money did.
 */

export type ChargeRow = {
  id: string;
  visit_id: string;
  segment_id: string;
  client_id: string;
  payer_id: string;
  kind: string;
  /** numeric(12,2) as a decimal string. Never parsed, never summed. */
  amount: string;
  resolved_rate: string;
  /** numeric(12,4) as a decimal string. */
  units: string;
  unit_grain: string;
  minutes_per_unit: number;
  unit_rounding: string;
  approved_minutes: number;
  policy_version_no: number;
  basis: Record<string, unknown> | null;
  supersedes_id: string | null;
  created_at: string;
};

export type SegmentRow = {
  id: string;
  visit_id: string;
  work_date: string;
  verified_minutes: number;
  approved_minutes: number;
  rounding_applied: string;
  decision: string;
  approved_by: string;
  created_at: string;
};

/** Clock events, with every location column deliberately absent. */
export type ClockRow = {
  id: string;
  event_type: string;
  occurred_at: string;
  method: string;
  corrects_event_id: string | null;
  created_at: string;
};

/**
 * The columns the trail may read from `visit_event`.
 *
 * Kept as an exported constant so the canary can assert on the literal rather than on a
 * copy of it. `latitude`, `longitude`, `accuracy_m`, `distance_m`, `location_status` and
 * `note` all exist on this table and none of them belongs on a money screen.
 */
export const CLOCK_COLUMNS = "id, event_type, occurred_at, method, corrects_event_id, created_at";

export type Provenance = {
  charge: ChargeRow | null;
  segment: SegmentRow | null;
  clock: ClockRow[];
};

export async function readProvenance(chargeId: string): Promise<Read<Provenance>> {
  const supabase = await supabaseServer();

  const { data: chargeData, error: chargeError } = await supabase
    .from("billable_charge")
    .select(
      "id, visit_id, segment_id, client_id, payer_id, kind, amount, resolved_rate, units, " +
        "unit_grain, minutes_per_unit, unit_rounding, approved_minutes, policy_version_no, " +
        "basis, supersedes_id, created_at"
    )
    .eq("id", chargeId)
    .maybeSingle();

  const charge = (chargeData ?? null) as unknown as ChargeRow | null;
  if (!charge) {
    return { data: { charge: null, segment: null, clock: [] }, problem: classify(chargeError) };
  }

  const [{ data: segmentData, error: segmentError }, { data: clockData, error: clockError }] =
    await Promise.all([
      supabase
        .from("approved_work_segment")
        .select(
          "id, visit_id, work_date, verified_minutes, approved_minutes, rounding_applied, " +
            "decision, approved_by, created_at"
        )
        .eq("id", charge.segment_id)
        .maybeSingle(),
      supabase
        .from("visit_event")
        .select(CLOCK_COLUMNS)
        .eq("visit_id", charge.visit_id)
        .in("event_type", ["clock_in", "clock_out"])
        .order("occurred_at", { ascending: true }),
    ]);

  return {
    data: {
      charge,
      segment: (segmentData ?? null) as unknown as SegmentRow | null,
      clock: (clockData ?? []) as unknown as ClockRow[],
    },
    problem: worstProblem(classify(chargeError), classify(segmentError), classify(clockError)),
  };
}

/**
 * Charges on the board, newest first — head of chain only (nothing supersedes them).
 *
 * THE FILTER IS THE FEATURE. A correction is an APPEND: the new charge supersedes the
 * live head and both rows survive, which is invariant 1 working exactly as designed. Read
 * without the anti-join, the two arrive together and the board shows the same visit twice
 * with two different amounts — on the one screen whose job is to say what the agency is
 * owed, and in a way that reads like two pieces of work rather than one restated. A
 * reversal is the same shape: a `kind='reversal'` row at zero superseding the charge it
 * withdraws, so without the filter the withdrawn amount stays on the board beside its own
 * withdrawal.
 *
 * `limit` CAPS THE ROWS EXAMINED, not the rows returned — a corrected charge spends two
 * slots in the window and returns one. The list is therefore sometimes shorter than
 * asked, and never wrong.
 */
export async function readRecentCharges(limit = 10): Promise<Read<ChargeRow[]>> {
  const supabase = await supabaseServer();
  const { data, error } = await supabase
    .from("billable_charge")
    .select(
      "id, visit_id, segment_id, client_id, payer_id, kind, amount, resolved_rate, units, " +
        "unit_grain, minutes_per_unit, unit_rounding, approved_minutes, policy_version_no, " +
        "basis, supersedes_id, created_at"
    )
    .order("created_at", { ascending: false })
    .limit(limit);
  const problem = classify(error);
  const heads = await headsOnly("billable_charge", (data ?? []) as unknown as ChargeRow[]);
  return { data: heads.data, problem: worstProblem(problem, heads.problem) };
}

/* ══ 5 · Names, refetched under RLS ══════════════════════════════════════════
 * IDs travel; content is refetched. These surfaces name a client because a
 * coordinator cannot act on a uuid — which is exactly why every one of them is
 * AAL2-gated and permission-gated. A name that RLS hides reads as "(restricted)"
 * rather than as a blank, so a narrowed view is visible as a narrowed view.
 */
export async function readClientNames(ids: string[]): Promise<Read<Map<string, string>>> {
  const unique = [...new Set(ids.filter(Boolean))];
  if (unique.length === 0) return ok(new Map());
  const supabase = await supabaseServer();
  const { data, error } = await supabase
    .from("client")
    .select("id, first_name, last_name")
    .in("id", unique);
  const map = new Map<string, string>();
  for (const row of (data ?? []) as { id: string; first_name: string; last_name: string }[]) {
    map.set(row.id, `${row.first_name} ${row.last_name}`.trim());
  }
  return { data: map, problem: classify(error) };
}

export async function readPayerNames(ids: string[]): Promise<Read<Map<string, string>>> {
  const unique = [...new Set(ids.filter(Boolean))];
  if (unique.length === 0) return ok(new Map());
  const supabase = await supabaseServer();
  const { data, error } = await supabase.from("payer").select("id, name").in("id", unique);
  const map = new Map<string, string>();
  for (const row of (data ?? []) as { id: string; name: string }[]) map.set(row.id, row.name);
  return { data: map, problem: classify(error) };
}

export async function readServiceTypeNames(ids: string[]): Promise<Read<Map<string, string>>> {
  const unique = [...new Set(ids.filter(Boolean))];
  if (unique.length === 0) return ok(new Map());
  const supabase = await supabaseServer();
  const { data, error } = await supabase.from("service_type").select("id, name").in("id", unique);
  const map = new Map<string, string>();
  for (const row of (data ?? []) as { id: string; name: string }[]) map.set(row.id, row.name);
  return { data: map, problem: classify(error) };
}

/** What a name reads as when RLS hid it. Never a blank, never a guess. */
export const RESTRICTED_NAME = "(restricted)";

export function nameOf(map: Map<string, string>, id: string | null): string {
  if (!id) return RESTRICTED_NAME;
  return map.get(id) ?? RESTRICTED_NAME;
}
