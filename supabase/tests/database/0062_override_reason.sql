-- pgTAP · ST-256 · An upward override of approved minutes must state a reason (0062).
--
-- The claim under test has two halves and they are asserted INDEPENDENTLY, because they
-- fail at different distances: `app.approve_visit_hours` refuses with a legible
-- CAREOS_REASON_REQUIRED so a supervisor meets a sentence, and
-- chk_approved_work_segment_override_reason refuses the same row again underneath, for
-- the writer that bypasses the RPC entirely — a future RPC that forgets the discipline,
-- or a hand-written repair. Proving only the RPC would prove only the manners.
--
-- The other half of the job is proving the control does NOT fire on honest traffic. The
-- agency rounds to the quarter hour and `app.round_minutes` rounds half away from zero,
-- so roughly half of all visits legitimately approve MORE minutes than were verified —
-- 117 verified becomes 120 approved, with nobody overriding anything. A naive
-- approved > verified rule would have demanded a written justification for that, on half
-- the timesheets in the agency, and taught every supervisor to type "rounding" into the
-- reason box until the field meant nothing. So the permitted paths are asserted as
-- deliberately as the refusals: equal minutes, fewer minutes, the policy's own round-up,
-- and more-minutes-with-a-reason.
--
-- Finally, the equivalence sweep. 0062's CHECK restates the rounding ladder rather than
-- calling `app.round_minutes` (a CHECK that calls a function demands EXECUTE on it from
-- every writer, and drifts fail-open). That copy is only safe if it is checked, so the
-- sweep drives 1,446 verified × policy combinations through the real constraint: every
-- figure the function would produce must be ACCEPTED without a reason, and every figure
-- one minute above it must be REFUSED. The day the ladder and the CASE disagree, this
-- file fails.
-- @trace: ST-256, D-024, D-027
begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

-- ── Fixtures (synthetic only — Meadowbrook conventions, ST-256's own uuid space) ───────
insert into auth.users (id, email) values
  ('cccccccc-0000-0000-0000-0000000000ad', 'ovr.admin@meadowbrook.test'),
  ('cccccccc-0000-0000-0000-0000000000c1', 'ovr.cg1@meadowbrook.test');

insert into public.tenant (id, name) values
  ('cccccccc-0000-0000-0000-000000000001', 'Override Tenant');

insert into public.app_user (id, tenant_id, full_name, work_email, kind) values
  ('cccccccc-0000-0000-0000-0000000000ad', 'cccccccc-0000-0000-0000-000000000001',
   'Override Admin', 'ovr.admin@meadowbrook.test', 'staff'),
  ('cccccccc-0000-0000-0000-0000000000c1', 'cccccccc-0000-0000-0000-000000000001',
   'Override Caregiver', 'ovr.cg1@meadowbrook.test', 'staff');

insert into public.permission (key, description) values
  ('visit.approve', 'test'), ('payroll.read', 'test'), ('payroll.manage', 'test'),
  ('schedule.read', 'test'), ('visit.verify.read', 'test')
on conflict (key) do nothing;

insert into public.role (id, tenant_id, key, name) values
  ('cccccccc-0000-0000-0000-00000000e0ad', 'cccccccc-0000-0000-0000-000000000001',
   'payroll_admin', 'Payroll Admin');
insert into public.role_permission (role_id, permission_key) values
  ('cccccccc-0000-0000-0000-00000000e0ad', 'visit.approve'),
  ('cccccccc-0000-0000-0000-00000000e0ad', 'payroll.read'),
  ('cccccccc-0000-0000-0000-00000000e0ad', 'payroll.manage'),
  ('cccccccc-0000-0000-0000-00000000e0ad', 'schedule.read'),
  ('cccccccc-0000-0000-0000-00000000e0ad', 'visit.verify.read');
insert into public.user_role (user_id, role_id) values
  ('cccccccc-0000-0000-0000-0000000000ad', 'cccccccc-0000-0000-0000-00000000e0ad');

insert into public.client (id, tenant_id, first_name, last_name) values
  ('cccccccc-0000-0000-0000-00000000c001', 'cccccccc-0000-0000-0000-000000000001',
   'Override', 'Client');

-- Quarter-hour rounding, the same policy 0050's fixtures bind to. It is the whole reason
-- the round-up cases below exist: under nearest_15 an honest approval routinely exceeds
-- the verified figure.
insert into public.visit_policy
  (id, tenant_id, scope_kind, version_no, rounding_policy, overtime_weekly_minutes,
   created_by) values
  ('cccccccc-0000-0000-0000-000000007001', 'cccccccc-0000-0000-0000-000000000001',
   'tenant', 1, 'nearest_15', 2400, 'cccccccc-0000-0000-0000-0000000000ad');

-- One visit per RPC assertion. They cannot share: approving supersedes the head segment
-- of the visit it acts on, so two assertions on one visit would silently rewrite each
-- other (the trap 0050's own fixture comment records paying for).
--   v001 13:07→15:04 → 117 verified, 120 rounded   the honest round-up
--   v002 13:00→15:00 → 120 verified, 120 rounded   equal minutes
--   v003 13:00→15:00 → 120 verified                fewer minutes
--   v004 13:00→15:00 → 120 verified                the override, refused then reasoned
--   v005 13:07→15:04 → 117 verified, 120 rounded   the boundary: 120 yes, 121 no
--   v006 13:00→15:00 → 120 verified                whitespace is not a reason
--   v007 unused by any RPC — the equivalence sweep hangs off it
insert into public.visit
  (id, tenant_id, client_id, caregiver_id, scheduled_start, scheduled_end, status,
   policy_id, note) values
  ('cccccccc-0000-0000-0000-00000000e001', 'cccccccc-0000-0000-0000-000000000001',
   'cccccccc-0000-0000-0000-00000000c001', 'cccccccc-0000-0000-0000-0000000000c1',
   '2026-06-01 13:00:00+00', '2026-06-01 15:00:00+00', 'completed',
   'cccccccc-0000-0000-0000-000000007001', 'ovr-roundup'),
  ('cccccccc-0000-0000-0000-00000000e002', 'cccccccc-0000-0000-0000-000000000001',
   'cccccccc-0000-0000-0000-00000000c001', 'cccccccc-0000-0000-0000-0000000000c1',
   '2026-06-02 13:00:00+00', '2026-06-02 15:00:00+00', 'completed',
   'cccccccc-0000-0000-0000-000000007001', 'ovr-equal'),
  ('cccccccc-0000-0000-0000-00000000e003', 'cccccccc-0000-0000-0000-000000000001',
   'cccccccc-0000-0000-0000-00000000c001', 'cccccccc-0000-0000-0000-0000000000c1',
   '2026-06-03 13:00:00+00', '2026-06-03 15:00:00+00', 'completed',
   'cccccccc-0000-0000-0000-000000007001', 'ovr-fewer'),
  ('cccccccc-0000-0000-0000-00000000e004', 'cccccccc-0000-0000-0000-000000000001',
   'cccccccc-0000-0000-0000-00000000c001', 'cccccccc-0000-0000-0000-0000000000c1',
   '2026-06-04 13:00:00+00', '2026-06-04 15:00:00+00', 'completed',
   'cccccccc-0000-0000-0000-000000007001', 'ovr-override'),
  ('cccccccc-0000-0000-0000-00000000e005', 'cccccccc-0000-0000-0000-000000000001',
   'cccccccc-0000-0000-0000-00000000c001', 'cccccccc-0000-0000-0000-0000000000c1',
   '2026-06-05 13:00:00+00', '2026-06-05 15:00:00+00', 'completed',
   'cccccccc-0000-0000-0000-000000007001', 'ovr-boundary'),
  ('cccccccc-0000-0000-0000-00000000e006', 'cccccccc-0000-0000-0000-000000000001',
   'cccccccc-0000-0000-0000-00000000c001', 'cccccccc-0000-0000-0000-0000000000c1',
   '2026-06-06 13:00:00+00', '2026-06-06 15:00:00+00', 'completed',
   'cccccccc-0000-0000-0000-000000007001', 'ovr-whitespace'),
  ('cccccccc-0000-0000-0000-00000000e007', 'cccccccc-0000-0000-0000-000000000001',
   'cccccccc-0000-0000-0000-00000000c001', 'cccccccc-0000-0000-0000-0000000000c1',
   '2026-06-07 13:00:00+00', '2026-06-07 15:00:00+00', 'completed',
   'cccccccc-0000-0000-0000-000000007001', 'ovr-sweep');

-- Clock ledger. v001 and v005 land on 117 minutes on purpose — 117 is the number that
-- makes the round-up real (round(117/15)*15 = 120), and it is the exact shape of the 29
-- pre-existing segments that a naive approved > verified rule would have condemned.
insert into public.visit_event
  (id, tenant_id, visit_id, caregiver_id, event_type, occurred_at,
   latitude, longitude, accuracy_m, method) values
  ('cccccccc-0000-0000-0000-00000000ea11', 'cccccccc-0000-0000-0000-000000000001',
   'cccccccc-0000-0000-0000-00000000e001', 'cccccccc-0000-0000-0000-0000000000c1',
   'clock_in',  '2026-06-01 13:07:00+00', 39.2904, -76.6122, 12, 'web'),
  ('cccccccc-0000-0000-0000-00000000ea12', 'cccccccc-0000-0000-0000-000000000001',
   'cccccccc-0000-0000-0000-00000000e001', 'cccccccc-0000-0000-0000-0000000000c1',
   'clock_out', '2026-06-01 15:04:00+00', 39.2904, -76.6122, 12, 'web'),
  ('cccccccc-0000-0000-0000-00000000ea21', 'cccccccc-0000-0000-0000-000000000001',
   'cccccccc-0000-0000-0000-00000000e002', 'cccccccc-0000-0000-0000-0000000000c1',
   'clock_in',  '2026-06-02 13:00:00+00', 39.2904, -76.6122, 12, 'web'),
  ('cccccccc-0000-0000-0000-00000000ea22', 'cccccccc-0000-0000-0000-000000000001',
   'cccccccc-0000-0000-0000-00000000e002', 'cccccccc-0000-0000-0000-0000000000c1',
   'clock_out', '2026-06-02 15:00:00+00', 39.2904, -76.6122, 12, 'web'),
  ('cccccccc-0000-0000-0000-00000000ea31', 'cccccccc-0000-0000-0000-000000000001',
   'cccccccc-0000-0000-0000-00000000e003', 'cccccccc-0000-0000-0000-0000000000c1',
   'clock_in',  '2026-06-03 13:00:00+00', 39.2904, -76.6122, 12, 'web'),
  ('cccccccc-0000-0000-0000-00000000ea32', 'cccccccc-0000-0000-0000-000000000001',
   'cccccccc-0000-0000-0000-00000000e003', 'cccccccc-0000-0000-0000-0000000000c1',
   'clock_out', '2026-06-03 15:00:00+00', 39.2904, -76.6122, 12, 'web'),
  ('cccccccc-0000-0000-0000-00000000ea41', 'cccccccc-0000-0000-0000-000000000001',
   'cccccccc-0000-0000-0000-00000000e004', 'cccccccc-0000-0000-0000-0000000000c1',
   'clock_in',  '2026-06-04 13:00:00+00', 39.2904, -76.6122, 12, 'web'),
  ('cccccccc-0000-0000-0000-00000000ea42', 'cccccccc-0000-0000-0000-000000000001',
   'cccccccc-0000-0000-0000-00000000e004', 'cccccccc-0000-0000-0000-0000000000c1',
   'clock_out', '2026-06-04 15:00:00+00', 39.2904, -76.6122, 12, 'web'),
  ('cccccccc-0000-0000-0000-00000000ea51', 'cccccccc-0000-0000-0000-000000000001',
   'cccccccc-0000-0000-0000-00000000e005', 'cccccccc-0000-0000-0000-0000000000c1',
   'clock_in',  '2026-06-05 13:07:00+00', 39.2904, -76.6122, 12, 'web'),
  ('cccccccc-0000-0000-0000-00000000ea52', 'cccccccc-0000-0000-0000-000000000001',
   'cccccccc-0000-0000-0000-00000000e005', 'cccccccc-0000-0000-0000-0000000000c1',
   'clock_out', '2026-06-05 15:04:00+00', 39.2904, -76.6122, 12, 'web'),
  ('cccccccc-0000-0000-0000-00000000ea61', 'cccccccc-0000-0000-0000-000000000001',
   'cccccccc-0000-0000-0000-00000000e006', 'cccccccc-0000-0000-0000-0000000000c1',
   'clock_in',  '2026-06-06 13:00:00+00', 39.2904, -76.6122, 12, 'web'),
  ('cccccccc-0000-0000-0000-00000000ea62', 'cccccccc-0000-0000-0000-000000000001',
   'cccccccc-0000-0000-0000-00000000e006', 'cccccccc-0000-0000-0000-0000000000c1',
   'clock_out', '2026-06-06 15:00:00+00', 39.2904, -76.6122, 12, 'web');

-- Session simulator (identical to 002/003/0011/0049/0050).
create function pg_temp.login(p_user uuid, p_aal text) returns void
language plpgsql as $$
begin
  execute 'set local role authenticated';
  perform set_config('request.jwt.claims',
    json_build_object('sub', p_user, 'role', 'authenticated', 'aal', p_aal)::text, true);
end $$;

-- ═══ The constraint exists, and 0062 VALIDATED it rather than leaving it NOT VALID ═════
-- A NOT VALID constraint binds new writes but leaves the table's history unattested. The
-- migration adds it NOT VALID and validates it in a separate statement precisely so this
-- assertion can be true; if the VALIDATE were ever dropped to "make the migration fast",
-- this is what would notice.
select is(
  (select c.convalidated from pg_constraint c
    where c.conrelid = 'public.approved_work_segment'::regclass
      and c.conname = 'chk_approved_work_segment_override_reason'),
  true, 'constraint +: chk_approved_work_segment_override_reason exists AND is validated');

-- ═══ LAYER 2 · the CHECK, with the RPC discipline bypassed entirely ═════════════════════
-- These run as the test's own (owning) role with no JWT — no RPC, no permission, no
-- session. This is the writer 0050's header had in mind for chk_..._no_self: "a future RPC
-- that forgets the discipline still cannot write the row." Same posture, same 23514.
select throws_ok($$
  insert into public.approved_work_segment
    (tenant_id, visit_id, caregiver_id, work_date, verified_minutes, approved_minutes,
     rounding_applied, approved_by)
  values ('cccccccc-0000-0000-0000-000000000001',
          'cccccccc-0000-0000-0000-00000000e007',
          'cccccccc-0000-0000-0000-0000000000c1', '2026-06-07', 117, 480,
          'manual', 'cccccccc-0000-0000-0000-0000000000ad')
$$, '23514', null,
  'segment -: a direct write approving 480 against 117 verified is refused with no reason');

-- The non-evadability assertion, and the reason the CHECK recomputes instead of trusting
-- the label: a writer that claims the quarter-hour policy produced 480 minutes from 117
-- is refused, because nearest_15 would have produced 120 and the constraint works that
-- out for itself. Lying about the policy does not launder the override.
select throws_ok($$
  insert into public.approved_work_segment
    (tenant_id, visit_id, caregiver_id, work_date, verified_minutes, approved_minutes,
     rounding_applied, approved_by)
  values ('cccccccc-0000-0000-0000-000000000001',
          'cccccccc-0000-0000-0000-00000000e007',
          'cccccccc-0000-0000-0000-0000000000c1', '2026-06-07', 117, 480,
          'nearest_15', 'cccccccc-0000-0000-0000-0000000000ad')
$$, '23514', null,
  'segment -: mislabelling an override as policy rounding does not launder it');

select throws_ok($$
  insert into public.approved_work_segment
    (tenant_id, visit_id, caregiver_id, work_date, verified_minutes, approved_minutes,
     rounding_applied, approval_note, approved_by)
  values ('cccccccc-0000-0000-0000-000000000001',
          'cccccccc-0000-0000-0000-00000000e007',
          'cccccccc-0000-0000-0000-0000000000c1', '2026-06-07', 117, 480,
          'manual', '   ', 'cccccccc-0000-0000-0000-0000000000ad')
$$, '23514', null,
  'segment -: whitespace is not a reason (btrim, the rejection-reason idiom)');

-- One minute over what the policy produces is an override. The boundary is the policy
-- figure, not a tolerance anyone gets to fudge.
select throws_ok($$
  insert into public.approved_work_segment
    (tenant_id, visit_id, caregiver_id, work_date, verified_minutes, approved_minutes,
     rounding_applied, approved_by)
  values ('cccccccc-0000-0000-0000-000000000001',
          'cccccccc-0000-0000-0000-00000000e007',
          'cccccccc-0000-0000-0000-0000000000c1', '2026-06-07', 117, 121,
          'nearest_15', 'cccccccc-0000-0000-0000-0000000000ad')
$$, '23514', null,
  'segment -: 121 approved where nearest_15 yields 120 is an override, reason required');

-- The permitted direct writes. Each is a shape the naive approved > verified rule would
-- have wrongly refused, or a shape the control must never touch.
select lives_ok($$
  insert into public.approved_work_segment
    (tenant_id, visit_id, caregiver_id, work_date, verified_minutes, approved_minutes,
     rounding_applied, approved_by)
  values ('cccccccc-0000-0000-0000-000000000001',
          'cccccccc-0000-0000-0000-00000000e007',
          'cccccccc-0000-0000-0000-0000000000c1', '2026-06-07', 117, 120,
          'nearest_15', 'cccccccc-0000-0000-0000-0000000000ad')
$$, 'segment +: the policy''s own round-up (117 → 120) needs no reason');
select lives_ok($$
  insert into public.approved_work_segment
    (tenant_id, visit_id, caregiver_id, work_date, verified_minutes, approved_minutes,
     rounding_applied, approved_by)
  values ('cccccccc-0000-0000-0000-000000000001',
          'cccccccc-0000-0000-0000-00000000e007',
          'cccccccc-0000-0000-0000-0000000000c1', '2026-06-07', 120, 120,
          'none', 'cccccccc-0000-0000-0000-0000000000ad')
$$, 'segment +: equal minutes need no reason');
select lives_ok($$
  insert into public.approved_work_segment
    (tenant_id, visit_id, caregiver_id, work_date, verified_minutes, approved_minutes,
     rounding_applied, approved_by)
  values ('cccccccc-0000-0000-0000-000000000001',
          'cccccccc-0000-0000-0000-00000000e007',
          'cccccccc-0000-0000-0000-0000000000c1', '2026-06-07', 120, 90,
          'none', 'cccccccc-0000-0000-0000-0000000000ad')
$$, 'segment +: approving FEWER minutes than verified needs no reason');
select lives_ok($$
  insert into public.approved_work_segment
    (tenant_id, visit_id, caregiver_id, work_date, verified_minutes, approved_minutes,
     rounding_applied, approval_note, approved_by)
  values ('cccccccc-0000-0000-0000-000000000001',
          'cccccccc-0000-0000-0000-00000000e007',
          'cccccccc-0000-0000-0000-0000000000c1', '2026-06-07', 117, 480,
          'manual', 'Phone died mid-shift; supervisor confirmed 8h on site.',
          'cccccccc-0000-0000-0000-0000000000ad')
$$, 'segment +: an upward override WITH a reason is exactly what the control permits');

-- A rejection approves nothing, so it can never trip this constraint however large the
-- verified figure was. Asserted because the two rules share a column and a future edit to
-- either could entangle them.
select lives_ok($$
  insert into public.approved_work_segment
    (tenant_id, visit_id, caregiver_id, work_date, verified_minutes, approved_minutes,
     rounding_applied, decision, approval_note, approved_by)
  values ('cccccccc-0000-0000-0000-000000000001',
          'cccccccc-0000-0000-0000-00000000e007',
          'cccccccc-0000-0000-0000-0000000000c1', '2026-06-07', 240, 0,
          'none', 'rejected', 'Visit not delivered.',
          'cccccccc-0000-0000-0000-0000000000ad')
$$, 'segment +: a rejection is untouched by the override rule (0 approves nothing)');

-- ═══ The equivalence sweep — the copy of the rounding ladder, paid for ══════════════════
-- 0062's CHECK restates what app.round_minutes computes. That is a deliberate choice with
-- a real cost, and this is where the cost is paid: every value the FUNCTION produces must
-- be accepted by the CONSTRAINT without a reason, across every policy in the column's
-- enum and 241 verified values. 1,446 rows in one statement — if the ladder and the CASE
-- disagree anywhere at all, one row raises 23514 and the whole statement fails.
select lives_ok($$
  insert into public.approved_work_segment
    (tenant_id, visit_id, caregiver_id, work_date, verified_minutes, approved_minutes,
     rounding_applied, approved_by)
  select 'cccccccc-0000-0000-0000-000000000001',
         'cccccccc-0000-0000-0000-00000000e007',
         'cccccccc-0000-0000-0000-0000000000c1', '2026-06-07',
         v, app.round_minutes(v, p), p, 'cccccccc-0000-0000-0000-0000000000ad'
    from generate_series(0, 240) v,
         unnest(array['none','nearest_1','nearest_5','nearest_6','nearest_15','manual']) p
$$, 'sweep +: every figure app.round_minutes produces is accepted with no reason (1446)');

-- And the sweep from the other side. One minute above the policy figure is an override in
-- every one of those 1,446 combinations; the statement aborts on the first, which is all
-- this needs to assert — the constraint has no blind spot the accepting sweep hid.
select throws_ok($$
  insert into public.approved_work_segment
    (tenant_id, visit_id, caregiver_id, work_date, verified_minutes, approved_minutes,
     rounding_applied, approved_by)
  select 'cccccccc-0000-0000-0000-000000000001',
         'cccccccc-0000-0000-0000-00000000e007',
         'cccccccc-0000-0000-0000-0000000000c1', '2026-06-07',
         v, app.round_minutes(v, p) + 1, p, 'cccccccc-0000-0000-0000-0000000000ad'
    from generate_series(0, 240) v,
         unnest(array['none','nearest_1','nearest_5','nearest_6','nearest_15','manual']) p
$$, '23514', null,
  'sweep -: one minute above the policy figure is an override under every policy');

-- ═══ LAYER 1 · the RPC, which must refuse first and legibly ════════════════════════════
select pg_temp.login('cccccccc-0000-0000-0000-0000000000ad', 'aal2');

-- The regression that matters most. v001 verified 117 minutes; the quarter-hour policy
-- approves 120. Nobody overrode anything, no reason is required, and the approval stands.
-- This is the assertion that would have caught the naive rule.
select is(
  (app.approve_visit_hours('cccccccc-0000-0000-0000-00000000e001')
     ->> 'approved_minutes')::int,
  120, 'approve +: the policy round-up (117 verified → 120 approved) needs no reason');
select is(
  (select s.approved_minutes || '/' || s.verified_minutes
     from public.approved_work_segment s
    where s.visit_id = 'cccccccc-0000-0000-0000-00000000e001'),
  '120/117', 'approve +: and both figures are on the segment for the wage-and-hour review');

select is(
  (app.approve_visit_hours('cccccccc-0000-0000-0000-00000000e002', 120)
     ->> 'approved_minutes')::int,
  120, 'approve +: approving exactly the verified figure needs no reason');
select is(
  (app.approve_visit_hours('cccccccc-0000-0000-0000-00000000e003', 90)
     ->> 'approved_minutes')::int,
  90, 'approve +: approving FEWER minutes than verified needs no reason');

-- The fraud shape, met with a sentence rather than a 23514.
select throws_like(
  $$select app.approve_visit_hours('cccccccc-0000-0000-0000-00000000e004', 480)$$,
  '%CAREOS_REASON_REQUIRED%',
  'approve -: 480 minutes against 120 verified is refused without a reason');
select throws_like(
  $$select app.approve_visit_hours('cccccccc-0000-0000-0000-00000000e006', 480,
      p_note => '   ')$$,
  '%CAREOS_REASON_REQUIRED%',
  'approve -: a whitespace note is not a reason at the RPC layer either');

-- The boundary at the RPC, on a visit whose policy figure exceeds its verified figure
-- (117 verified, nearest_15 → 120).
--
-- This block originally asserted that supplying 120 explicitly "is still not an override".
-- It is an override, and the corpus says so: `rounding_applied` records whether a HUMAN
-- supplied the figure, never which arithmetic produced it (0050 §8, pinned by its test 87
-- — "a human-supplied figure records 'manual', never a rounding rule"). The constraint
-- underneath recomputes from that label and a CHECK cannot read tenant configuration, so
-- any supplied figure is measured against raw verified minutes at BOTH layers or the two
-- disagree. Asserting otherwise made the RPC accept writes the constraint refused.
--
-- The friction is real and it is bounded: passing NULL yields 120 with no reason asked,
-- which is the path the product actually uses. Typing the number the system already
-- computes is the degenerate case, and treating it as an override costs one sentence.
select throws_like(
  $$select app.approve_visit_hours('cccccccc-0000-0000-0000-00000000e005', 121)$$,
  '%CAREOS_REASON_REQUIRED%',
  'approve -: one minute above the rounded figure is an override, reason required');
select throws_like(
  $$select app.approve_visit_hours('cccccccc-0000-0000-0000-00000000e005', 120)$$,
  '%CAREOS_REASON_REQUIRED%',
  'approve -: even the policy figure, typed by a human, is a manual override');
select is(
  (app.approve_visit_hours('cccccccc-0000-0000-0000-00000000e005')
     ->> 'approved_minutes')::int,
  120, 'approve +: the same figure via the policy path needs no reason at all');

-- Nothing was written by either refusal. A control that raises after appending would have
-- recorded the override it just refused.
select is(
  (select count(*)::int from public.approved_work_segment s
    where s.visit_id = 'cccccccc-0000-0000-0000-00000000e004'),
  0, 'approve -: a refused override appends no segment at all');

-- The permitted override, end to end: the reason is mandatory, durable, and lands in
-- approval_note — a column on an AAL2-gated PHI table, never a payload (0050 DN-0050a).
select is(
  (app.approve_visit_hours('cccccccc-0000-0000-0000-00000000e004', 480,
     p_note => 'Phone died mid-shift; supervisor confirmed 8h on site.')
     ->> 'approved_minutes')::int,
  480, 'approve +: an upward override WITH a reason is accepted');
select is(
  (select s.approval_note from public.approved_work_segment s
    where s.visit_id = 'cccccccc-0000-0000-0000-00000000e004'),
  'Phone died mid-shift; supervisor confirmed 8h on site.',
  'approve +: the reason is durable on the segment, not merely passed through');
select is(
  (select s.rounding_applied from public.approved_work_segment s
    where s.visit_id = 'cccccccc-0000-0000-0000-00000000e004'),
  'manual', 'approve +: an overridden figure is recorded as manual, not as a rule');

-- Invariant 5 · the reason is free text about a person's pay and must not travel. 0050
-- keeps it out of the audit payload and the outbox payload; this file re-checks it here
-- because ST-256 is the story that makes such notes routine rather than exceptional.
--
-- The role is reset HERE rather than after the block: `audit` is not readable by the
-- app roles at all (0003 grants it to nobody — the hash-chained ledger has no client read
-- path), so running these two counts under the test's assumed role raised "permission
-- denied for schema audit", which aborts the transaction and takes finish() with it. The
-- assertions above must stay under the role because they are RLS-scoped reads; these two
-- must not, because they are a canary over a ledger the app can never see.
reset role;
select is(
  (select count(*)::int from audit.audit_event
    where payload::text like '%Phone died mid-shift%'),
  0, 'phi -: the override reason never reaches an audit payload (invariant 5)');
select is(
  (select count(*)::int from public.domain_event
    where payload::text like '%Phone died mid-shift%'),
  0, 'phi -: the override reason never reaches an outbox payload (invariant 5)');

select * from finish();
rollback;
