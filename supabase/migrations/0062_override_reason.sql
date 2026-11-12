-- ═══════════════════════════════════════════════════════════════════════════════════════
-- ST-256 · Migration 0062 — an upward override of approved minutes must say why
-- ═══════════════════════════════════════════════════════════════════════════════════════
-- 0050 built the payroll boundary and got almost all of it right: self-approval is
-- structurally impossible, a rejection must state a reason, a negative shift is not pay,
-- and every segment is append-only. It left one door open. `approve_visit_hours` accepts
-- `p_approved_minutes` from the caller, checks only that it is not negative, and writes
-- it. `p_note` defaults to null and is never required. So a supervisor — or a future RPC,
-- or anyone who reaches the definer function — can approve 480 minutes against a
-- 53-minute visit and leave no sentence behind saying why.
--
-- That is not a missing nicety. Approving more minutes than the clock verified is the
-- exact shape wage fraud takes, and once those hours reach a bill it is the exact shape a
-- False Claims Act problem takes. 0050's own header says the difference between
-- verified_minutes and approved_minutes "is exactly what a wage-and-hour review asks to
-- see" — and a review that is shown a 427-minute gap with no explanation has been shown
-- the problem, not the answer. This file makes the explanation part of the write.
--
-- ── THE RULE IS *NOT* "approved > verified", AND MEASURING SAID SO ────────────────────
-- The obvious predicate is wrong, and the data proves it before any argument does. Of the
-- 78 segments standing in the local universe, 29 already carry approved_minutes GREATER
-- than verified_minutes with no note at all — and every single one of them is honest:
--
--     verified 53 → approved 60 · verified 68 → approved 75 · verified 128 → approved 135
--
-- rounding_applied = 'nearest_15' on all 29, maximum upward delta 7 minutes, and each is
-- exactly round(verified/15)*15. These are the agency's own rounding policy doing the
-- thing the agency configured it to do. `app.round_minutes` rounds half away from zero,
-- so under any nearest_N policy roughly half of all visits round UP. A constraint on
-- "approved > verified" would therefore refuse a large fraction of ordinary approvals,
-- demand a written justification for arithmetic nobody performed, and teach every
-- supervisor to type "rounding" into the reason box until the field means nothing. A
-- fraud control whose alarm fires on half the honest traffic is not a fraud control.
--
-- The rule that survives contact with the data is: **more than the ROUNDING POLICY would
-- have produced needs a reason.** Under that predicate, 0 of the 78 existing rows
-- violate — measured, not assumed — which is what lets the constraint be added and
-- validated additively (invariant 12) instead of forcing anything.
--
-- ── WHY THE CHECK RESTATES THE ROUNDING LADDER INSTEAD OF CALLING app.round_minutes ────
-- The tempting form is `approved_minutes <= app.round_minutes(verified_minutes,
-- rounding_applied)`: one source of truth, no copy to drift. It was built and tested in a
-- throwaway container rather than argued about, and it is rejected on evidence:
--
--   1. A CHECK constraint that calls a function requires EXECUTE on that function from
--      whoever writes the row — proven, not assumed. `app.round_minutes` is
--      `{postgres=X/postgres}`; a role holding only INSERT was refused with
--      "permission denied for function round_minutes" on EVERY insert, including the
--      permitted ones. Today that is moot (nobody holds INSERT on this table; only the
--      definer RPCs write it), but it converts a future table-level grant into a silent
--      function-level prerequisite whose failure message says nothing about payroll.
--   2. It drifts FAIL-OPEN. If `round_minutes` is ever loosened, already-validated rows
--      are never rechecked and the constraint quietly starts permitting more than it
--      promised — with no error, ever. The restated ladder drifts FAIL-CLOSED: add
--      'nearest_30' to the column's enum and forget this CASE and legitimate round-ups
--      start being refused, loudly, in the first test that runs. For a fraud control that
--      is the correct direction to fail.
--   3. There is no precedent for it. Not one CHECK constraint in this schema references
--      an app.* function; a constraint here is a self-contained statement about the row.
--      This story is not the place to establish a first.
--
-- The copy is a real cost and it is paid down rather than waved at: the pgTAP file
-- asserts, across every policy in the enum and a spread of verified values, that a
-- segment carrying `approved_minutes = app.round_minutes(v, policy)` and NO note is
-- accepted. That test fails the moment the ladder and this CASE disagree, which turns a
-- silent duplicate into a checked equivalence. The RPC keeps calling `round_minutes`, so
-- there remains exactly one source of truth for what actually gets WRITTEN; the CASE only
-- has to agree with it about what is ALLOWED.
--
-- ── BOTH LAYERS, FOR THE TWO DIFFERENT REASONS 0050 ALREADY GAVE ──────────────────────
-- Copied verbatim from the reasoning behind `chk_approved_work_segment_no_self`: "the
-- legible error is for humans, the constraint is for time." The RPC raises first so a
-- supervisor meets a sentence they can act on; the constraint refuses again underneath so
-- a future RPC that forgets the discipline still cannot write the row. Neither layer is
-- redundant — they fail at different distances.
--
-- One PHI note in favour of that ordering (invariant 5). A raw constraint violation
-- prints `DETAIL: Failing row contains (...)`, the whole row. Here that is survivable by
-- construction: the ONLY way to violate this constraint is for approval_note to be blank
-- or whitespace, so the free-text column is necessarily empty in any DETAIL this
-- constraint ever emits, and what leaks is IDs and integers — the same shape 0050 already
-- deems safe for the audit payload. Survivable is not the same as intended, and it is a
-- further reason the legible RPC refusal must come first.
--
-- ── PLACEMENT INSIDE THE RPC: AFTER THE IDEMPOTENCY RETURN, NOT BEFORE IT ─────────────
-- The guard sits between step 9's head-of-chain early return and step 10's insert,
-- deliberately. 0050 inherits from 0023 the rule that "idempotency is a RETURN VALUE,
-- never an error", and a retry of an approval that already stands writes nothing — so it
-- needs no reason. Put the guard earlier and a caller replaying a decision whose reason
-- is already on the record starts getting refused for omitting a reason that is already
-- durably stored. The guard belongs where the write is, and only there.
--
-- ── SIGNATURE UNCHANGED, SO D-029 DOES NOT APPLY ──────────────────────────────────────
-- Checked against the live catalog, not assumed: `app.approve_visit_hours(uuid, integer,
-- text, text)`. The reason already has a home — `p_note`, which 0050 lands in
-- `approval_note`, a column on an AAL2-gated PHI table rather than in a payload. Nothing
-- new needs passing, no argument is added, renamed or retyped. D-029's drop-and-recreate
-- applies to signature changes and this is a body change, so `create or replace` is the
-- correct and non-overloading form. The body is otherwise byte-identical to 0050's; it is
-- restated whole rather than patched, the 0059 posture, "so the whole function reads as
-- one thing in one place."
--
-- No new error code is minted. `CAREOS_REASON_REQUIRED` (P0001) is already the
-- corpus-wide code for exactly this — docs/08 §2: "wherever a reason is mandatory" — and
-- is used in this shape by 0006, 0017, 0023, 0026, 0031, 0032, 0033, 0043 and by 0050's
-- own `reject_visit_hours`. Reusing it keeps the frozen CAREOS_* namespace from growing a
-- synonym.
--
-- WHAT THIS FILE IS NOT ALLOWED TO DECIDE. It does not decide how many minutes anyone is
-- owed, does not cap an override, and does not judge whether a stated reason is a good
-- one. It requires that a sentence exist and be attributable; a human still disposes
-- (invariant 8) and every number here stays arithmetic (invariant 13). Whether an
-- override ALSO needs a second approver is a policy question with money attached and is
-- not a migration's to answer unilaterally.
--
-- PRECEDENTS COPIED RATHER THAN REINVENTED: the belt-and-suspenders pairing and its
-- justification (0050 `chk_approved_work_segment_no_self`); the CHECK-plus-RPC-guard
-- "stated twice" posture and whole-function replacement (0059, itself citing 0054);
-- idempotency as a return value (0023 `assign_visit`, via 0050 §9); `btrim(coalesce(...))
-- <> ''` as the shape of "a non-empty reason" (0050
-- `chk_approved_work_segment_rejection_reason`).
-- @trace: ST-256, D-024, D-027, docs/07 §3.10, docs/08 §2, docs/17 §4.7
-- ═══════════════════════════════════════════════════════════════════════════════════════

-- ══ 1 · The constraint — additive, in two statements ══════════════════════════════════
-- NOT VALID first, so the catalog change cannot fail against a single existing row and
-- the rule binds every NEW write from this statement onward. VALIDATE second and
-- separately, which scans under SHARE UPDATE EXCLUSIVE rather than holding ACCESS
-- EXCLUSIVE for the length of the scan. Measured before writing: 0 of 78 existing
-- segments violate this predicate, so the validation is expected to succeed rather than
-- hoped to — but the two-statement form is kept regardless, because it is the shape
-- invariant 12 asks for and because a production table is larger than a local one.
--
-- Reading the predicate: a segment is legal when the approved figure is no more than what
-- this row's own rounding policy would produce from its verified minutes, OR when a human
-- wrote down why it is more. `rounding_applied` values 'none', 'nearest_1' and 'manual'
-- all fall to the ELSE and compare against verified_minutes unrounded — 'manual' most
-- importantly, since that is precisely the value the RPC records when a human supplied the
-- number outright, and it is the case this whole file exists for.
--
-- Note what the CASE arm being a RECOMPUTATION buys: a writer that bypasses the RPC and
-- claims `rounding_applied = 'nearest_15'` while writing 480 approved minutes against 53
-- verified does not get away with it, because the constraint works out what nearest_15
-- would actually have produced (60) rather than trusting the label. Lying about the policy
-- does not launder the override. Verified in the container, not assumed.
alter table public.approved_work_segment
  add constraint chk_approved_work_segment_override_reason check (
    approved_minutes <= case rounding_applied
        when 'nearest_5'  then (round(verified_minutes::numeric /  5) *  5)::int
        when 'nearest_6'  then (round(verified_minutes::numeric /  6) *  6)::int
        when 'nearest_15' then (round(verified_minutes::numeric / 15) * 15)::int
        else verified_minutes
      end
    or btrim(coalesce(approval_note, '')) <> ''
  ) not valid;

alter table public.approved_work_segment
  validate constraint chk_approved_work_segment_override_reason;

-- ══ 2 · The legible refusal — app.approve_visit_hours ═════════════════════════════════
-- Body identical to 0050 §8 apart from the new step 9b. Restated whole (the 0059 posture)
-- rather than patched, and the signature is unchanged so this replaces rather than
-- overloads (D-029).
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
  -- "when [an agency-timezone column] lands this becomes a one-line change". 0061 §3 is
  -- that line. app.tenant_work_date reads UTC for work before the tenant's
  -- timezone_effective_from and agency time on or after it, so a correction appended today
  -- cannot re-date the segment it supersedes and an exported period keeps its hash.
  --
  -- INTEGRATION NOTE (ST-256 × ST-259, caught at integration, not by either test).
  -- 0061 and this file both `create or replace` app.approve_visit_hours at the SAME
  -- signature. This file applies second, so its body must be the SUPERSET: it carries
  -- 0061's work-date derivation as well as the override guard in §9b below. Restoring the
  -- old `(v_actual_start at time zone 'UTC')::date` here would silently revert ST-259
  -- while BOTH migrations still applied cleanly and reported success — which is precisely
  -- the failure mode that makes a two-writer function dangerous. If a later migration
  -- recreates this function again, it inherits the same obligation.
  v_work_date := app.tenant_work_date(v_tenant, v_actual_start);
  v_approved  := coalesce(p_approved_minutes, v_rounded, v_verified);

  -- `rounding_applied` records WHETHER A HUMAN SUPPLIED THE FIGURE, not which arithmetic
  -- produced it. 0050 §8 defined that semantic and its pgTAP pins it — test 87, "a
  -- human-supplied figure records 'manual', never a rounding rule". Do not widen it: the
  -- CHECK constraint below recomputes from this label, a CHECK cannot reach the tenant's
  -- configured policy, and so the label is the only thing standing between a bypassing
  -- writer and an unexplained override. Relabelling a re-typed policy figure as the policy's
  -- own answer was tried during integration and reverted — it made 0050's ratified
  -- assertion fail, which is the corpus saying no.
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

  -- 9b · ST-256: an upward override must say why. Only reached when a row is actually
  --      about to be written — a retry that returned 'unchanged' above wrote nothing and
  --      needs no reason (idempotency is a return value, never an error: 0023, §9).
  --
  --      The comparison is against what the ROUNDING POLICY would produce, not against
  --      verified minutes raw. Rounding half-away-from-zero sends roughly half of all
  --      visits UP by a few minutes; that is the agency's configured arithmetic, not an
  --      override, and demanding a justification for it would train everyone to type
  --      noise into the reason box.
  --
  --      `v_applied` is the right basis and `v_rounding` is not, which is the opposite of
  --      what it looks like. On the NULL path — the ordinary one — `v_applied` IS the
  --      tenant's policy, so the agency's own rounded figure sails through and nobody is
  --      asked to justify arithmetic they configured. On the supplied path `v_applied` is
  --      'manual', round_minutes is the identity, and the comparison lands on raw verified
  --      minutes: a human who types a number above the clock is asked why.
  --
  --      That asymmetry is deliberate and it is forced from below.
  --      chk_approved_work_segment_override_reason recomputes from `rounding_applied`, and
  --      a CHECK constraint cannot reach tenant configuration — the row's own label is all
  --      it has. Comparing here against `v_rounding` instead would let the RPC accept a
  --      write the constraint then refuses, so the caller would meet a raw constraint
  --      violation instead of a sentence, which is the one outcome the belt-and-suspenders
  --      split exists to prevent. Both layers must read the same column, and they do.
  --      (Integration tried `v_rounding` here; 0050's ratified test 87 caught it.)
  --
  --      Refused again underneath by chk_approved_work_segment_override_reason. Same
  --      belt-and-suspenders split 0050 drew for self-approval: the legible error is for
  --      humans, the constraint is for time.
  if v_approved > app.round_minutes(v_verified, v_applied)
     and btrim(coalesce(p_note, '')) = '' then
    raise exception
      'CAREOS_REASON_REQUIRED: approving % minutes when % were verified needs a reason',
      v_approved, v_verified using errcode = 'P0001';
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

-- `create or replace` preserves the existing ACL, so this pair is belt-and-suspenders
-- rather than repair — the same reasoning and the same paired form 0050 §14 and 0059 use.
revoke all on function app.approve_visit_hours(uuid, int, text, text) from public, anon;
grant execute on function app.approve_visit_hours(uuid, int, text, text) to authenticated;
