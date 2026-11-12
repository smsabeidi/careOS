-- ═══════════════════════════════════════════════════════════════════════════════════════
-- ST-259 · Migration 0061 — the agency gets a time zone, and history keeps its dates
-- ═══════════════════════════════════════════════════════════════════════════════════════
-- Two migrations have already written this story's problem statement for it, in prose, and
-- then declined to fix it because neither had the mandate:
--
--   0050 §8, at the derivation itself: "Calendar date of the work, pinned to UTC so the
--   same visit lands on the same day on every machine. There is no agency-timezone column
--   on public.tenant today; when one lands this becomes a one-line change."
--
--   0051 §1, at the analytics view: "CareOS has no per-tenant time zone column
--   (public.tenant is id/name/status/created_at) … Inventing a tenant.time_zone column
--   here would be a schema decision this slice has no mandate to make."
--
-- This is that column, and this is that one line. The defect it closes is not theoretical.
-- A caregiver works an evening shift ending at 8:00pm in Maryland; that instant is
-- 00:00 UTC the following day; `(actual_start at time zone 'UTC')::date` therefore dates
-- the shift to a day the caregiver was asleep. Payroll aggregates by work_date and billing
-- aggregates by work_date, so the error is not cosmetic — it moves paid minutes across a
-- period boundary, splits one shift's week in two for the overtime comparison in
-- app.compute_overtime, and puts a line on a payroll file under a date a bookkeeper
-- reconciling against a schedule cannot find. Every evening visit in an agency west of
-- Greenwich is exposed; for Maryland that is every visit clocking in after 8:00pm EDT
-- or 7:00pm EST.
--
-- THE SPEC CORPUS IS SILENT. `timezone` appears nowhere in docs/07 (the physical schema),
-- nowhere in docs/17 (the verified-visit and workforce spec that shapes 0050), and nowhere
-- in the decision log. So this file is not diverging from a ratified position — it is
-- filling a gap the corpus never addressed, in the direction two migration authors already
-- pointed. The cutover semantics below are a genuine product decision and are proposed as
-- a decision-log entry in the ST-259 result; no D-nnn is cited for them here, because
-- citing an ID that does not yet exist in docs/00 §3 is exactly what scripts/
-- spec-drift-gate.sh Rule 2 exists to catch.
--
-- ── WHY THIS IS NOT A COLUMN ADD ──────────────────────────────────────────────────────
--
-- app.export_payroll_period (0050 §13) hashes a canonical serialisation whose second field
-- is `work_date=YYYY-MM-DD`. The hash is the artifact's identity: it is what makes "is this
-- the file we sent?" answerable, it is what the idempotency branch compares to decide
-- whether a re-export is the SAME export or a new one, and it is the value a bookkeeper
-- may already be holding. So the question this file has to answer is not "what is the
-- right time zone" but "what happens to a date that has already been asserted".
--
-- Two facts make the answer safe, and both are worth stating because they are the whole
-- reason this migration is additive:
--
--   1. work_date is a STORED column on public.approved_work_segment, not a computed one,
--      and the export reads that stored column (`s.work_date between v_starts and v_ends`,
--      then `to_char(l.work_date, 'YYYY-MM-DD')` in the canonical line). Changing the
--      derivation therefore cannot reach backwards into a row that already exists.
--   2. It could not reach backwards even if it wanted to. approved_work_segment carries
--      trg_approved_work_segment_ao (`before update or delete … app.forbid_mutation()`).
--      A backfill is refused by the database, which is invariant 1 doing its job.
--
-- THIS FILE THEREFORE BACKFILLS NOTHING, RECOMPUTES NOTHING, AND REWRITES NO DATE. Every
-- segment written before today keeps the date it was written with, so every period that is
-- already locked or already exported re-exports to a byte-identical content_sha256. That
-- is asserted, not assumed: see the fixture in the companion pgTAP file, which locks and
-- exports a period, records the hash, applies the time-zone configuration, and demands the
-- same 64 hex characters back.
--
-- ── THE CUTOVER, AND THE ONE THING IT PROTECTS ────────────────────────────────────────
--
-- Leaving history alone at migration time is necessary but nowhere near sufficient,
-- because a segment is not the last word on a visit. A correction SUPERSEDES a segment and
-- appends a new one (0050 §3, the D-024 posture), and that new row is written by today's
-- code with today's rules. Naively switching the derivation to "always agency time" would
-- mean a supervisor correcting an August visit in October writes a segment dated one day
-- earlier than the segment it corrects — and then:
--
--   * if both dates fall inside the period, the payroll LINE MOVES from one date to
--     another for work whose minutes did not change, and the period's hash changes;
--   * if the corrected date falls outside the period window, the head-of-chain filter
--     drops the superseded row and the window filter drops the replacement, and the
--     caregiver's hours DISAPPEAR from the file entirely.
--
-- The second failure is the serious one. It pays somebody nothing for work everybody
-- agrees they did, silently, as a side effect of a configuration change, which is the
-- precise shape of harm invariant 1 exists to prevent.
--
-- So the derivation cuts over on the WORK INSTANT, never on when the row was written:
--
--     work before timezone_effective_from  →  UTC, forever, no matter when it is derived
--     work on or after it                  →  agency time
--
-- Read that as the load-bearing sentence in this file. It makes app.tenant_work_date a
-- PURE FUNCTION of (tenant configuration, work instant): the same instant yields the same
-- date on the first call and on the thousandth, in August and in October, in an approval
-- and in a correction of a correction. Keying the cutover on `now()` or on the segment's
-- created_at would have produced a derivation whose answer depended on when you asked,
-- and a date that depends on when you ask is not a date — it is a rewrite waiting for a
-- supervisor to trigger it.
--
-- THE BOUNDARY ITSELF IS DECIDED CONSERVATIVELY: the new rule applies only where the UTC
-- date and the agency date AGREE that the work is on or after timezone_effective_from, and
-- the old rule wins wherever they disagree. The two readings straddle each other for a few
-- hours either side of the cutover, and which one runs ahead depends on the sign of the
-- zone's offset, so a single comparison would protect one hemisphere and leave the other
-- open — the detail is argued at the comparison in §3. What it buys is the statement this
-- file wants to be able to make without qualification: no segment written after the
-- cutover can land on a date inside a period that was already closed before it. The cost
-- is one transitional evening dated by the old rule, and an agency that aligns the
-- effective date to a period boundary never pays even that.
--
-- OPERATIONAL GUIDANCE THAT IS NOT ENFORCED HERE, AND WHY. An agency should set
-- timezone_effective_from to the first day of a payroll period that has not opened yet.
-- Set mid-period, the cutover is still correct per segment — every row is stable and no
-- hash moves — but one period will contain lines derived under two rules, and the person
-- reconciling it deserves to be told that rather than to discover it. This file does not
-- enforce the alignment: a CHECK constraint cannot see public.payroll_period, and a
-- trigger that refused a configuration change on the strength of another table's contents
-- would be a rule invented here rather than ratified anywhere. It belongs in the
-- provisioning surface, with the sentence a human reads.
--
-- ── NULL, AND WHY BOTH COLUMNS ARE NULLABLE ───────────────────────────────────────────
--
-- Both columns are nullable and arrive as a pair. NULL/NULL means "this agency has not
-- declared a time zone", and it derives in UTC — bit-for-bit the behaviour 0050 shipped.
-- That is what makes this migration a no-op for every tenant currently in the database and
-- for every hash they have already been handed.
--
-- NOT NULL DEFAULT 'UTC' was considered and rejected. It would assert a fact about an
-- agency nobody has established, and it would destroy the distinction between "we have not
-- configured this yet" and "this agency genuinely runs on UTC" — a distinction an operator
-- needs precisely when a payroll date looks wrong. An undeclared time zone should read as
-- undeclared.
--
-- chk_tenant_timezone_paired makes the third state unrepresentable rather than
-- interpretable. A zone with no effective date would have to mean either "effective for
-- all time" (which re-dates history, the failure this whole file is built to prevent) or
-- "not effective yet" (a configuration that silently does nothing, which is a trap). Both
-- readings are bad, so neither is allowed to exist. Same instinct as
-- chk_approved_work_segment_rejection_zero in 0050 §3: when two readings of a state are
-- both wrong, the fix is a constraint, not a convention.
--
-- ── PRECEDENTS COPIED RATHER THAN REINVENTED ──────────────────────────────────────────
-- The stored-canonical-plus-derivation split and "a correction appends, never rewrites"
-- (0049); append-only [AO] reasoning and the content-hash idiom this file is built to
-- protect (0050); the expand-only, every-existing-row-still-legal posture and the
-- "constraint is the structural floor" note (0059); the paired revoke/grant form on every
-- new function (0011 onward); D-029 — this file uses `create or replace` on the two
-- payroll RPCs, which is correct ONLY because their signatures are unchanged; a signature
-- change would have to be a DROP and CREATE or it would overload and break PostgREST's
-- named-argument resolution.
--
-- ── WHAT THIS FILE IS NOT ALLOWED TO DECIDE ───────────────────────────────────────────
-- It does not create a write path to public.tenant. Across 60 migrations that table has
-- exactly one policy (tenant_select_own, SELECT) and exactly one writer (`postgres`);
-- authenticated holds SELECT and service_role holds no INSERT or UPDATE at all. Adding the
-- first-ever tenant mutation RPC — deciding who may change an agency's time zone, whether
-- the effective date may move backwards, and what an audit event for that act looks like —
-- is a security decision with its own story, not a side effect of a derivation fix. Until
-- it lands, these two columns are provisioning-time configuration, set where the tenant row
-- itself is set.
--
-- It does not touch public.workforce_visit_fact (0051), whose work_date, day_of_week and
-- week_start are still evaluated in the database session time zone. That view is an
-- analytics surface, no content hash depends on it, and rewriting it is ST-209's follow-up
-- rather than this file's; it is named in the ST-259 result so it is not lost.
--
-- It does not touch app.export_payroll_period. The export must keep reading the stored
-- work_date and must never recompute it — a recomputing export is precisely the design in
-- which changing this file's rules would rewrite a hash a bookkeeper is holding.
--
-- It does not touch app.close_payroll_period, which carries a THIRD date derivation —
-- `(v.scheduled_start at time zone 'UTC')::date between v_starts and v_ends`, the readiness
-- gate that counts completed-but-unapproved visits before a period may lock. That one is
-- deliberately left alone and is named in the ST-259 result. It derives no stored value and
-- feeds no content hash, so it cannot corrupt history or move an artifact; what it decides
-- is which visits BLOCK a close, and moving that boundary changes whether a period an
-- agency can close today still closes tomorrow. That is a workflow decision rather than a
-- derivation fix, and it belongs to whoever owns the period lifecycle — not to a story
-- scoped to how a segment gets its date.
-- @trace: ST-259, ST-208, ST-209, D-024, D-027, D-029, D-030, docs/17 §4.7, §5
-- ═══════════════════════════════════════════════════════════════════════════════════════

-- ══ 1 · app.is_known_timezone — a typo is unrepresentable ═════════════════════════════
-- Validation against pg_timezone_names rather than a hand-kept list: the catalog is the
-- same table the AT TIME ZONE operator resolves against, so "the constraint accepts it"
-- and "the derivation can use it" are the same statement rather than two lists that drift.
--
-- STRICT ON SPELLING, deliberately. AT TIME ZONE resolves zone names case-insensitively,
-- so 'america/new_york' would work at runtime; this refuses it anyway and demands the
-- catalog's canonical 'America/New_York'. The column is a configuration value that will be
-- read by humans, compared as a string, and eventually rendered in a settings screen, and
-- two tenants storing two spellings of one zone is a difference with no meaning. One zone,
-- one spelling.
--
-- STABLE, not IMMUTABLE, and the distinction is honest: pg_timezone_names is itself STABLE
-- because the zone database is loaded by the server and can change across a server
-- upgrade. Postgres permits a non-immutable function inside a CHECK and does not re-verify
-- existing rows afterwards, which is the documented caveat and is acceptable here for the
-- reason it is usually not: the value under test is a single scalar in the current row,
-- and the only event that could invalidate a stored value is a zone being REMOVED from the
-- tz database — which is something an operator should discover, not something the
-- constraint should have quietly tolerated.
create or replace function app.is_known_timezone(p_name text) returns boolean
language sql stable strict set search_path = pg_catalog, public as $$
  select exists (select 1 from pg_catalog.pg_timezone_names z where z.name = p_name);
$$;
revoke all on function app.is_known_timezone(text) from public, anon, authenticated;

-- ══ 2 · The columns (expand-only — invariant 12) ══════════════════════════════════════
-- Additive, nullable, no default, no backfill, no rewrite. Every row that exists is still
-- legal the instant this runs, and every date already asserted still means what it meant.
alter table public.tenant
  add column timezone text,
  add column timezone_effective_from date;

comment on column public.tenant.timezone is
  'IANA zone name (pg_timezone_names canonical spelling) the agency''s calendar days are '
  'derived in. NULL means undeclared, and undeclared derives in UTC exactly as migration '
  '0050 shipped. Paired with timezone_effective_from.';
comment on column public.tenant.timezone_effective_from is
  'The first calendar day, as the OLD UTC rule dates it, on which work is dated in '
  'agency time. Work before this day derives in UTC forever, so a correction can never '
  're-date the segment it supersedes and a locked or exported payroll period can never '
  'change its content hash. Paired with timezone.';

-- Two constraints, both total over existing rows (every current row is NULL/NULL).
alter table public.tenant
  add constraint chk_tenant_timezone_known
    check (timezone is null or app.is_known_timezone(timezone));

-- The pair arrives together or not at all. See the header: a zone without an effective
-- date has two possible readings and both of them are wrong.
alter table public.tenant
  add constraint chk_tenant_timezone_paired
    check ((timezone is null) = (timezone_effective_from is null));

-- ══ 3 · app.tenant_work_date — the derivation, in one place ═══════════════════════════
-- 0050 derived work_date inline, twice, in two RPCs. Replacing an inline expression with a
-- named function is not decoration here: the cutover rule is the kind of rule that must be
-- stated once or it will be stated twice and then differently, and "the approval path and
-- the rejection path date the same visit differently" is a bug nobody would find until a
-- caregiver's rejected shift reappeared on the wrong day.
--
-- PURE FUNCTION OF (tenant configuration, work instant). No now(), no created_at, no
-- session time zone, no session state of any kind. The same instant derives the same date
-- on every call and in every transaction, forever — which is the property the export's
-- content hash depends on and the property this whole migration exists to establish.
--
-- NULL IN, NULL OUT. app.reject_visit_hours can be called on a visit whose ledger is
-- broken and whose scheduled_start is the only timestamp available; the caller decides
-- what to fall back to (it coalesces), and this function refuses to invent a date from
-- nothing. approved_work_segment.work_date is NOT NULL, so a null here surfaces as a
-- constraint violation at the insert rather than as a silently wrong day.
--
-- SECURITY DEFINER because it reads public.tenant, which has force row level security and
-- one SELECT policy scoped to app.current_tenant_id(). The tenant id is passed in
-- explicitly by callers that have already established it as the caller's own tenant
-- (v_tenant := app.current_tenant_id() at the top of both RPCs), so the definer rights buy
-- reliability of the lookup and no widening of what anybody can see. It is granted to
-- nobody: an internal helper for the two definer RPCs below, not a catalog entry. The
-- approval and rejection RPCs already return work_date in their result JSON, so a surface
-- that needs to show an approver the date before they press the button has it without a
-- second grant.
create or replace function app.tenant_work_date(p_tenant uuid, p_instant timestamptz)
returns date
language plpgsql stable security definer set search_path = public as $$
declare
  v_zone  text;
  v_from  date;
  v_utc   date;
  v_local date;
begin
  if p_instant is null or p_tenant is null then
    return null;                                  -- the caller decides what to fall back to
  end if;

  -- The date the 0050 rule would have produced. Computed first because it is BOTH the
  -- fallback and the value the cutover comparison is made against (see the header: the
  -- boundary is decided by the old rule, or the test is circular).
  v_utc := (p_instant at time zone 'UTC')::date;

  select t.timezone, t.timezone_effective_from
    into v_zone, v_from
    from public.tenant t
   where t.id = p_tenant;

  -- Undeclared, or no such tenant: UTC, exactly as 0050 shipped. chk_tenant_timezone_paired
  -- means these two are null together, so this is one state and not two.
  if v_zone is null or v_from is null then
    return v_utc;
  end if;

  v_local := (p_instant at time zone v_zone)::date;

  -- THE OLD RULE WINS ANY DISAGREEMENT AT THE BOUNDARY, and this test is deliberately
  -- written as two comparisons rather than one. The two candidate dates disagree for a few
  -- hours either side of the cutover, and which of them is the LATER one depends on the
  -- sign of the zone's offset — so a single comparison protects one direction and leaves
  -- the other open:
  --
  --   America/New_York (-4/-5): work at 00:00 UTC on the effective date is 8:00pm the
  --   PREVIOUS evening in Maryland. Testing only `v_utc < v_from` would let agency time
  --   date that shift into the day before the cutover — and if the period covering that
  --   day is already locked and exported, the shift lands inside it and moves a hash a
  --   bookkeeper is already holding.
  --
  --   Asia/Tokyo (+9): the mirror image. Work at 16:00 UTC the day BEFORE the effective
  --   date is already 01:00 on the effective date locally, and testing only the local date
  --   would pull it forward across the same kind of boundary.
  --
  -- Requiring BOTH readings to be on or after the cutover makes the new rule apply only
  -- where it is unambiguous, in either hemisphere. The cost is a single transitional
  -- evening (or morning) whose work is dated by the old rule; the benefit is that no
  -- closed period can be reached backwards into by a segment written after the cutover.
  -- An agency that sets timezone_effective_from to the first day of a period that has not
  -- opened yet — the operational guidance in this file's header — never sees the cost at
  -- all, because there is no closed period on the far side of the boundary to protect.
  if v_utc < v_from or v_local < v_from then
    return v_utc;
  end if;

  -- Unambiguously on or after the cutover: agency time. An overnight visit belongs to the
  -- day it STARTED — callers pass the clock-in instant and never the clock-out, so a shift
  -- crossing local midnight lands whole on one date and one payroll line rather than being
  -- split across two.
  return v_local;
end $$;
revoke all on function app.tenant_work_date(uuid, timestamptz)
  from public, anon, authenticated;

-- ══ 4 · The two RPCs, re-declared with the derivation swapped ═════════════════════════
-- Both bodies are 0050's verbatim, with one line changed in each and the comment above it
-- rewritten. Everything else — the AAL2 gate, the D-027 self-approval refusal, the
-- CAREOS_* vocabulary, the advisory lock, the head-of-chain query, idempotency as a return
-- value, the projection, the audit and outbox emissions — is byte-identical, because this
-- story has no mandate over any of it and a re-declaration is the only way Postgres lets a
-- forward-only migration chain change a function body.
--
-- D-029: `create or replace` is correct here ONLY because neither signature changes.
-- app.approve_visit_hours(uuid, int, text, text) and app.reject_visit_hours(uuid, text)
-- keep their exact argument lists, so nothing overloads and PostgREST's named-argument
-- resolution is untouched. Existing EXECUTE grants survive a replace; they are re-stated
-- in §5 in the paired revoke/grant form every migration since 0011 uses.
create or replace function app.approve_visit_hours(
  p_visit uuid, p_approved_minutes int default null,
  p_pay_code text default 'regular', p_note text default null
) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_tenant         uuid := app.current_tenant_id();
  v_caregiver      uuid;
  v_client         uuid;
  v_status         text;
  v_payroll        text;
  v_blocking       int;
  v_minutes        jsonb;
  v_verified       int;
  v_rounded        int;
  v_rounding       text;
  v_actual_start   timestamptz;
  v_work_date      date;
  v_approved       int;
  v_applied        text;
  v_prior_id       uuid;
  v_prior_minutes  int;
  v_prior_pay      text;
  v_prior_decision text;
  v_segment_id     uuid;
begin
  -- 1 · Gate.
  if not app.is_aal2() then
    raise exception
      'CAREOS_AAL2_REQUIRED: a verified session is required to approve hours'
      using errcode = '42501';
  end if;
  if not app.has_perm('visit.approve') then
    raise exception 'CAREOS_FORBIDDEN: visit.approve is required' using errcode = '42501';
  end if;
  if not exists (select 1 from public.app_user u
                  where u.id = auth.uid() and u.kind = 'staff' and u.status = 'active') then
    raise exception
      'CAREOS_HUMAN_REQUIRED: hours are approved by people — agents only propose'
      using errcode = '42501';
  end if;

  -- 2 · Input sanity.
  if p_pay_code not in
     ('regular','overtime','holiday','training','travel','adjustment') then
    raise exception 'CAREOS_BAD_PAY_CODE: % is not a pay code', p_pay_code
      using errcode = 'P0001';
  end if;
  if p_approved_minutes is not null and p_approved_minutes < 0 then
    raise exception 'CAREOS_BAD_MINUTES: approved minutes cannot be negative'
      using errcode = 'P0001';
  end if;

  -- 3 · Existence, inside the caller's tenant.
  select v.caregiver_id, v.client_id, v.status
    into v_caregiver, v_client, v_status
    from public.visit v
   where v.id = p_visit and v.tenant_id = v_tenant;
  if v_status is null then
    raise exception 'CAREOS_NOT_FOUND: visit' using errcode = 'P0001';
  end if;
  if v_caregiver is null then
    raise exception 'CAREOS_BAD_STATE: an unassigned visit has nobody to pay'
      using errcode = 'P0001';
  end if;

  -- 4 · D-027: self-approval is structurally impossible. Checked before any lock so the
  --     refusal is cheap and unambiguous; the CHECK constraint refuses it again.
  if v_caregiver = auth.uid() then
    raise exception
      'CAREOS_SELF_APPROVAL: a caregiver cannot approve or reject their own hours'
      using errcode = '42501';
  end if;

  -- 5 · Serialize every payroll act on this visit, so two approvals cannot both append
  --     against the same antecedent and fork the supersession chain (the 0049 posture).
  perform pg_advisory_xact_lock(hashtextextended('careos_payroll:' || p_visit::text, 0));
  select v.status, v.payroll_status into v_status, v_payroll
    from public.visit v where v.id = p_visit for update;

  -- 6 · State: only delivered work has hours to approve.
  if v_status <> 'completed' then
    raise exception
      'CAREOS_BAD_STATE: only a completed visit can have its hours approved (is %)',
      v_status using errcode = 'P0001';
  end if;

  -- 7 · An OPEN critical finding blocks approval (§4.7). Read through
  --     public.visit_exception_state so "open" means exactly what 0047 defined it to
  --     mean — no disposition yet, or the latest one reopened it — rather than a second
  --     copy of that rule drifting here. The view is security_invoker, which inside this
  --     definer body evaluates as the owner: the block must consider EVERY critical
  --     finding on the visit, including ones this approver cannot personally read.
  select count(*)::int into v_blocking
    from public.visit_exception_state s
   where s.visit_id = p_visit and s.tenant_id = v_tenant
     and s.severity = 'critical' and s.open;
  if v_blocking > 0 then
    raise exception
      'CAREOS_APPROVAL_BLOCKED: % unresolved critical exception(s) on this visit',
      v_blocking using errcode = 'P0001';
  end if;

  -- 8 · The arithmetic (§7). Deterministic, and the same function the timesheet surface
  --     shows the approver before they press the button.
  v_minutes      := app.compute_visit_minutes(p_visit);
  v_verified     := (v_minutes ->> 'verified_minutes')::int;
  v_rounded      := (v_minutes ->> 'rounded_minutes')::int;
  v_rounding     :=  v_minutes ->> 'rounding_policy';
  v_actual_start := (v_minutes ->> 'actual_start')::timestamptz;
  if v_verified is null then
    raise exception
      'CAREOS_NO_HOURS: the visit has no clock-in and clock-out pair to approve'
      using errcode = 'P0001';
  end if;
  if v_verified < 0 then
    raise exception
      'CAREOS_INCOHERENT_LEDGER: the clock-out precedes the clock-in — correct it first'
      using errcode = 'P0001';
  end if;

  -- Calendar date of the work. 0050 pinned this to UTC and said what would replace it:
  -- "when [an agency-timezone column] lands this becomes a one-line change". This is that
  -- line. app.tenant_work_date (0061 §3) reads UTC for work before the tenant's
  -- timezone_effective_from and agency time on or after it, so a correction appended today
  -- cannot re-date the segment it supersedes and an exported period keeps its hash.
  v_work_date := app.tenant_work_date(v_tenant, v_actual_start);
  v_approved  := coalesce(p_approved_minutes, v_rounded, v_verified);
  v_applied   := case when p_approved_minutes is null then v_rounding else 'manual' end;

  -- 9 · Head of chain: the segment nothing supersedes. Idempotency is a RETURN VALUE,
  --     never an error (the 0023 assign_visit posture) — a double-submitted approval of
  --     the same minutes under the same pay code is the same approval, not a second one.
  select s.id, s.approved_minutes, s.pay_code, s.decision
    into v_prior_id, v_prior_minutes, v_prior_pay, v_prior_decision
    from public.approved_work_segment s
   where s.visit_id = p_visit and s.tenant_id = v_tenant
     and not exists (select 1 from public.approved_work_segment t
                      where t.supersedes_id = s.id)
   order by s.created_at desc, s.seq desc      -- seq, not id: see the column's note
   limit 1;
  if v_prior_decision = 'approved'
     and v_prior_minutes = v_approved and v_prior_pay = p_pay_code then
    return jsonb_build_object('ok', true, 'unchanged', true,
                              'visit_id', p_visit,
                              'segment_id', v_prior_id,
                              'approved_minutes', v_prior_minutes,
                              'pay_code', v_prior_pay);
  end if;

  -- 10 · Append (never update — invariant 1). The audit row rides the insert trigger.
  insert into public.approved_work_segment
    (tenant_id, visit_id, caregiver_id, work_date, verified_minutes, approved_minutes,
     rounding_applied, pay_code, decision, approval_note, approved_by, supersedes_id)
  values
    (v_tenant, p_visit, v_caregiver, v_work_date, v_verified, v_approved,
     v_applied, p_pay_code, 'approved', p_note, auth.uid(), v_prior_id)
  returning id into v_segment_id;

  -- 11 · Project onto the two axes this act moves (D-024). payroll_status returns to
  --      'ready' even from 'exported': a correction after an export IS a payroll delta
  --      and belongs back in the queue, where the next export picks it up and produces a
  --      new content hash. row_version is deliberately not bumped — it is the scheduling
  --      surface's optimistic-concurrency token, and a back-office projection consuming
  --      it would manufacture keep-both conflicts out of nothing (the 0049 reasoning).
  update public.visit
     set approval_status = 'approved',
         payroll_status  = 'ready',
         updated_at      = now()
   where id = p_visit;

  -- 12 · Outbox (invariant 7, §8). IDs, enums and integers — consumers refetch under RLS.
  perform app.emit_event('visit.hours.approved', 'visit', p_visit,
    jsonb_build_object('visit_id', p_visit,
                       'segment_id', v_segment_id,
                       'caregiver_id', v_caregiver,
                       'client_id', v_client,
                       'work_date', v_work_date,
                       'approved_minutes', v_approved,
                       'pay_code', p_pay_code,
                       'supersedes_id', v_prior_id));

  return jsonb_build_object('ok', true, 'unchanged', false,
                            'visit_id', p_visit,
                            'segment_id', v_segment_id,
                            'work_date', v_work_date,
                            'verified_minutes', v_verified,
                            'approved_minutes', v_approved,
                            'rounding_applied', v_applied,
                            'pay_code', p_pay_code,
                            'supersedes_id', v_prior_id,
                            'approval_status', 'approved',
                            'payroll_status', 'ready');
end $$;

-- app.reject_visit_hours — 0050 §9 verbatim, same one-line change.
create or replace function app.reject_visit_hours(p_visit uuid, p_reason text)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_tenant         uuid := app.current_tenant_id();
  v_caregiver      uuid;
  v_client         uuid;
  v_status         text;
  v_minutes        jsonb;
  v_verified       int;
  v_actual_start   timestamptz;
  v_sched_start    timestamptz;
  v_work_date      date;
  v_prior_id       uuid;
  v_prior_decision text;
  v_segment_id     uuid;
begin
  -- 1 · Gate — identical to approval: rejecting somebody's hours is as consequential as
  --     approving them, and it is equally a human act (D-020).
  if not app.is_aal2() then
    raise exception
      'CAREOS_AAL2_REQUIRED: a verified session is required to reject hours'
      using errcode = '42501';
  end if;
  if not app.has_perm('visit.approve') then
    raise exception 'CAREOS_FORBIDDEN: visit.approve is required' using errcode = '42501';
  end if;
  if not exists (select 1 from public.app_user u
                  where u.id = auth.uid() and u.kind = 'staff' and u.status = 'active') then
    raise exception
      'CAREOS_HUMAN_REQUIRED: hours are ruled on by people — agents only propose'
      using errcode = '42501';
  end if;

  -- 2 · Input sanity: the reason is the entire point of this RPC.
  if p_reason is null or btrim(p_reason) = '' then
    raise exception 'CAREOS_REASON_REQUIRED: a rejection needs a reason'
      using errcode = 'P0001';
  end if;

  -- 3 · Existence.
  select v.caregiver_id, v.client_id, v.status, v.scheduled_start
    into v_caregiver, v_client, v_status, v_sched_start
    from public.visit v
   where v.id = p_visit and v.tenant_id = v_tenant;
  if v_status is null then
    raise exception 'CAREOS_NOT_FOUND: visit' using errcode = 'P0001';
  end if;
  if v_caregiver is null then
    raise exception 'CAREOS_BAD_STATE: an unassigned visit has no hours to rule on'
      using errcode = 'P0001';
  end if;

  -- 4 · Self-action is barred on this side too. A caregiver declining their own pay is
  --     not the fraud vector D-027 names, but the segment a rejection writes carries
  --     approved_by, and chk_approved_work_segment_no_self would refuse it as a raw
  --     constraint violation. One legible error beats a 23514 (same code as approval:
  --     the rule is "nobody rules on their own hours", stated once).
  if v_caregiver = auth.uid() then
    raise exception
      'CAREOS_SELF_APPROVAL: a caregiver cannot approve or reject their own hours'
      using errcode = '42501';
  end if;

  perform pg_advisory_xact_lock(hashtextextended('careos_payroll:' || p_visit::text, 0));
  select v.status into v_status from public.visit v where v.id = p_visit for update;

  -- 5 · State.
  if v_status <> 'completed' then
    raise exception
      'CAREOS_BAD_STATE: only a completed visit can have its hours rejected (is %)',
      v_status using errcode = 'P0001';
  end if;

  -- 6 · The arithmetic, best-effort. A rejection must be recordable PRECISELY when the
  --     ledger is broken — a missing clock-out is the single most common reason to send
  --     a timesheet back — so unlike approval this path does not refuse on a missing or
  --     negative interval. verified_minutes is clamped to 0 in those cases (the column
  --     is NOT NULL >= 0 by §3.10); the authoritative figure stays derivable from the
  --     ledger through app.compute_visit_minutes, which reports null and negative
  --     honestly. The segment's copy is a snapshot a rejection cannot always take.
  v_minutes      := app.compute_visit_minutes(p_visit);
  v_verified     := greatest(coalesce((v_minutes ->> 'verified_minutes')::int, 0), 0);
  v_actual_start := (v_minutes ->> 'actual_start')::timestamptz;
  -- The same derivation the approval path uses (0061 §3), over the same fallback 0050
  -- chose: a rejection must stay recordable when the ledger is broken, so the scheduled
  -- start stands in for a missing clock-in. Stated once, in one function, so the two paths
  -- cannot date the same visit differently.
  v_work_date    := app.tenant_work_date(v_tenant,
                                         coalesce(v_actual_start, v_sched_start));

  -- 7 · Idempotency as a return value: a double-submitted rejection is one rejection.
  select s.id, s.decision into v_prior_id, v_prior_decision
    from public.approved_work_segment s
   where s.visit_id = p_visit and s.tenant_id = v_tenant
     and not exists (select 1 from public.approved_work_segment t
                      where t.supersedes_id = s.id)
   order by s.created_at desc, s.seq desc      -- seq, not id: see the column's note
   limit 1;
  if v_prior_decision = 'rejected' then
    return jsonb_build_object('ok', true, 'unchanged', true,
                              'visit_id', p_visit, 'segment_id', v_prior_id,
                              'decision', 'rejected');
  end if;

  -- 8 · Append. approved_minutes = 0 and decision = 'rejected' are both enforced by
  --     chk_approved_work_segment_rejection_zero, so the export can never pick this up.
  insert into public.approved_work_segment
    (tenant_id, visit_id, caregiver_id, work_date, verified_minutes, approved_minutes,
     rounding_applied, pay_code, decision, approval_note, approved_by, supersedes_id)
  values
    (v_tenant, p_visit, v_caregiver, v_work_date, v_verified, 0,
     'none', 'regular', 'rejected', p_reason, auth.uid(), v_prior_id)
  returning id into v_segment_id;

  -- 9 · Project. 'not_ready' is the honest payroll state for work nobody will pay for
  --     until it is fixed, including a visit that had already been exported.
  update public.visit
     set approval_status = 'rejected',
         payroll_status  = 'not_ready',
         updated_at      = now()
   where id = p_visit;

  -- 10 · Outbox. The reason is NOT carried — it is free text about a person's work, and
  --      consumers refetch it under their own RLS from the segment (invariant 5).
  perform app.emit_event('visit.hours.rejected', 'visit', p_visit,
    jsonb_build_object('visit_id', p_visit,
                       'segment_id', v_segment_id,
                       'caregiver_id', v_caregiver,
                       'client_id', v_client,
                       'work_date', v_work_date,
                       'verified_minutes', v_verified,
                       'supersedes_id', v_prior_id));

  return jsonb_build_object('ok', true, 'unchanged', false,
                            'visit_id', p_visit,
                            'segment_id', v_segment_id,
                            'work_date', v_work_date,
                            'verified_minutes', v_verified,
                            'decision', 'rejected',
                            'approval_status', 'rejected',
                            'payroll_status', 'not_ready');
end $$;

-- ══ 5 · Grants — unchanged from 0050, re-stated ══════════════════════════════════════
-- `create or replace` preserves an existing ACL, so these lines change nothing; they are
-- written anyway in the paired revoke/grant form so a reader of this file can see the
-- final privilege state of every function it touches without opening 0050. The two new
-- helpers in §1 and §3 are granted to nobody and appear only in their own revokes above:
-- one is a constraint's validator, the other is an internal derivation, and neither is a
-- catalog entry anybody calls. service_role appears nowhere — invariant 6.
revoke all on function
  app.approve_visit_hours(uuid, int, text, text),
  app.reject_visit_hours(uuid, text)
from public, anon;
grant execute on function
  app.approve_visit_hours(uuid, int, text, text),
  app.reject_visit_hours(uuid, text)
to authenticated;
