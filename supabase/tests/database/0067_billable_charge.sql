-- pgTAP · billable_charge (0067): that a monetary assertion about a named person's care
-- is tenant-scoped, AAL2-gated and append-only in BOTH layers; that a charge whose amount
-- is not its own multiplication and a units value that is not its own conversion are
-- UNREPRESENTABLE by any writer, not merely refused by an RPC; that a charge cannot point
-- at a segment nobody approved, at a visit that is not the segment's visit, or at the
-- caregiver who did the work; that deriving twice is idempotent and never an error; that a
-- correction preserves its antecedent and the draws net to the truth; that a charge
-- re-derives identically after the rate row changes; that the money arithmetic is half
-- away from zero in numeric at every boundary; that visit.row_version is not consumed by a
-- back-office projection; that the projection agrees with the ledger; and that no amount,
-- no rate and no correction reason reaches an audit payload, an outbox payload or a queue
-- message (invariant 5, D-034 §5.3).
--
-- READ THIS BEFORE DEBUGGING A FAILURE IN THE RPC HALF. Everything from "Structural
-- guards" down to "Access matrix" exercises the constraint layer and needs nothing from
-- outside 0067. The RPC half additionally needs app.billing_readiness to return
-- `ready:true` AND an `authorization_line_id` for the fixture visit. The fixture below
-- builds the visit spine, the authorisation and the rate; if the readiness gate grows a
-- requirement this fixture does not satisfy, the FIRST assertion in that section fails and
-- prints the gap codes. That is deliberate: a money test that quietly skips when its
-- precondition is unmet is a fail-open control, and D-034 §3.2 rejects those by name.
-- @trace: ST-268, D-014, D-020, D-023, D-024, D-027, D-029, D-030, D-034
begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

-- ── Fixtures (synthetic only — Meadowbrook conventions, two tenants) ────────
insert into auth.users (id, email) values
  ('aaaaaaaa-0000-0000-0000-0000000000ad', 'bill.admin.a@meadowbrook.test'),
  ('aaaaaaaa-0000-0000-0000-0000000000b1', 'bill.owner.a@meadowbrook.test'),
  ('aaaaaaaa-0000-0000-0000-0000000000c1', 'bill.cg1.a@meadowbrook.test'),
  ('aaaaaaaa-0000-0000-0000-0000000000d1', 'bill.nurse.a@meadowbrook.test'),
  ('bbbbbbbb-0000-0000-0000-0000000000b1', 'bill.owner.b@brookmead.test');

insert into public.tenant (id, name) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'Billing Tenant A'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'Billing Tenant B');

insert into public.app_user (id, tenant_id, full_name, work_email, kind) values
  ('aaaaaaaa-0000-0000-0000-0000000000ad', 'aaaaaaaa-0000-0000-0000-000000000001',
   'Billing Admin A', 'bill.admin.a@meadowbrook.test', 'staff'),
  ('aaaaaaaa-0000-0000-0000-0000000000b1', 'aaaaaaaa-0000-0000-0000-000000000001',
   'Billing Owner A', 'bill.owner.a@meadowbrook.test', 'staff'),
  ('aaaaaaaa-0000-0000-0000-0000000000c1', 'aaaaaaaa-0000-0000-0000-000000000001',
   'Caregiver A1', 'bill.cg1.a@meadowbrook.test', 'staff'),
  ('aaaaaaaa-0000-0000-0000-0000000000d1', 'aaaaaaaa-0000-0000-0000-000000000001',
   'Nurse A', 'bill.nurse.a@meadowbrook.test', 'staff'),
  ('bbbbbbbb-0000-0000-0000-0000000000b1', 'bbbbbbbb-0000-0000-0000-000000000001',
   'Billing Owner B', 'bill.owner.b@brookmead.test', 'staff');

-- The two keys 0067 seeds, re-stated so this file reads alone.
insert into public.permission (key, description) values
  ('billing.amounts', 'test'), ('billing.manage', 'test'),
  ('visit.approve', 'test'), ('schedule.read', 'test'),
  ('authorization.read', 'test')
on conflict (key) do nothing;

-- Four principal classes on purpose:
--   billing_owner  — holds both billing keys (the desk)
--   approver       — holds visit.approve and NO billing key (the probe that proves
--                    approving hours is not the same as billing for them)
--   caregiver A1   — holds nothing; also the self-billing probe
--   nurse          — on the care team and holding nothing billing-related, because
--                    clinical access is not money access
insert into public.role (id, tenant_id, key, name) values
  ('aaaaaaaa-0000-0000-0000-00000000e0b1', 'aaaaaaaa-0000-0000-0000-000000000001',
   'billing_owner', 'Billing Owner'),
  ('aaaaaaaa-0000-0000-0000-00000000e0ad', 'aaaaaaaa-0000-0000-0000-000000000001',
   'approver', 'Approver'),
  ('bbbbbbbb-0000-0000-0000-00000000e0b1', 'bbbbbbbb-0000-0000-0000-000000000001',
   'billing_owner', 'Billing Owner');
-- authorization.read (0064) is on the tenant-A desk and NOT on tenant B's, deliberately.
-- public.authorization_draw's SELECT policy is gated on authorization.read OR
-- authorization.manage — a DIFFERENT pair from the billing keys, because the draw ledger
-- is the authorisation lane's row, not this one's. The draw assertions below read that
-- ledger as this principal, so the principal must actually hold the key the product would
-- give a desk that draws authorised time down; without it those assertions read NULL
-- through RLS and would "pass" only where they are written as counts. Tenant B is left
-- without it because its only job here is the isolation probe over billable_charge.
insert into public.role_permission (role_id, permission_key) values
  ('aaaaaaaa-0000-0000-0000-00000000e0b1', 'billing.amounts'),
  ('aaaaaaaa-0000-0000-0000-00000000e0b1', 'billing.manage'),
  ('aaaaaaaa-0000-0000-0000-00000000e0b1', 'schedule.read'),
  ('aaaaaaaa-0000-0000-0000-00000000e0b1', 'authorization.read'),
  ('aaaaaaaa-0000-0000-0000-00000000e0ad', 'visit.approve'),
  ('bbbbbbbb-0000-0000-0000-00000000e0b1', 'billing.amounts'),
  ('bbbbbbbb-0000-0000-0000-00000000e0b1', 'billing.manage');
insert into public.user_role (user_id, role_id) values
  ('aaaaaaaa-0000-0000-0000-0000000000b1', 'aaaaaaaa-0000-0000-0000-00000000e0b1'),
  ('aaaaaaaa-0000-0000-0000-0000000000ad', 'aaaaaaaa-0000-0000-0000-00000000e0ad'),
  ('bbbbbbbb-0000-0000-0000-0000000000b1', 'bbbbbbbb-0000-0000-0000-00000000e0b1');

insert into public.client (id, tenant_id, first_name, last_name) values
  ('aaaaaaaa-0000-0000-0000-00000000c001', 'aaaaaaaa-0000-0000-0000-000000000001',
   'Billing', 'ClientA'),
  ('bbbbbbbb-0000-0000-0000-00000000c001', 'bbbbbbbb-0000-0000-0000-000000000001',
   'Billing', 'ClientB');
insert into public.care_team_assignment (tenant_id, client_id, user_id, role_on_case)
values ('aaaaaaaa-0000-0000-0000-000000000001', 'aaaaaaaa-0000-0000-0000-00000000c001',
        'aaaaaaaa-0000-0000-0000-0000000000d1', 'rn_case_manager');

insert into public.service_type
  (id, tenant_id, code, name, payer_kind, billable) values
  ('aaaaaaaa-0000-0000-0000-000000005700', 'aaaaaaaa-0000-0000-0000-000000000001',
   'PCA', 'Personal care', 'medicaid', true);

-- Two visits, both delivered. b001 carries the whole happy path; b002 exists so the
-- referential probes have a segment and a visit that do NOT belong together, and so the
-- uniqueness indexes cannot mask a foreign-key assertion (which is exactly what happened
-- the first time these probes were written against a single visit).
insert into public.visit
  (id, tenant_id, client_id, caregiver_id, service_type_id, scheduled_start,
   scheduled_end, status, note)
values
  ('aaaaaaaa-0000-0000-0000-00000000b001', 'aaaaaaaa-0000-0000-0000-000000000001',
   'aaaaaaaa-0000-0000-0000-00000000c001', 'aaaaaaaa-0000-0000-0000-0000000000c1',
   'aaaaaaaa-0000-0000-0000-000000005700',
   '2026-06-01 13:00:00+00', '2026-06-01 14:35:00+00', 'completed', 'bill-happy'),
  ('aaaaaaaa-0000-0000-0000-00000000b002', 'aaaaaaaa-0000-0000-0000-000000000001',
   'aaaaaaaa-0000-0000-0000-00000000c001', 'aaaaaaaa-0000-0000-0000-0000000000c1',
   'aaaaaaaa-0000-0000-0000-000000005700',
   '2026-06-02 13:00:00+00', '2026-06-02 14:00:00+00', 'completed', 'bill-probe'),
  ('bbbbbbbb-0000-0000-0000-00000000b001', 'bbbbbbbb-0000-0000-0000-000000000001',
   'bbbbbbbb-0000-0000-0000-00000000c001', null, null,
   '2026-06-01 13:00:00+00', '2026-06-01 14:00:00+00', 'completed', 'bill-tenant-b');

-- The clock ledger says 95 minutes. The APPROVER said 90. Every assertion below that
-- touches money must read 90 — this is the single easiest way for a billing build to be
-- silently and expensively wrong, and it is invisible except on corrected visits.
insert into public.visit_event
  (tenant_id, visit_id, caregiver_id, event_type, occurred_at, method) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'aaaaaaaa-0000-0000-0000-00000000b001',
   'aaaaaaaa-0000-0000-0000-0000000000c1', 'clock_in',  '2026-06-01 13:00:00+00', 'web'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'aaaaaaaa-0000-0000-0000-00000000b001',
   'aaaaaaaa-0000-0000-0000-0000000000c1', 'clock_out', '2026-06-01 14:35:00+00', 'web'),
  -- b002's clock pair. The readiness gate holds a visit with no clock-in or clock-out
  -- (`clock_in_missing` / `clock_out_missing`), and the overdraw assertions at the foot of
  -- this file need b002 to be genuinely billable so that the only thing standing between it
  -- and a charge is the authorisation balance.
  ('aaaaaaaa-0000-0000-0000-000000000001', 'aaaaaaaa-0000-0000-0000-00000000b002',
   'aaaaaaaa-0000-0000-0000-0000000000c1', 'clock_in',  '2026-06-02 13:00:00+00', 'web'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'aaaaaaaa-0000-0000-0000-00000000b002',
   'aaaaaaaa-0000-0000-0000-0000000000c1', 'clock_out', '2026-06-02 14:00:00+00', 'web');

insert into public.approved_work_segment
  (id, tenant_id, visit_id, caregiver_id, work_date, verified_minutes, approved_minutes,
   decision, approved_by) values
  ('aaaaaaaa-0000-0000-0000-000000005001', 'aaaaaaaa-0000-0000-0000-000000000001',
   'aaaaaaaa-0000-0000-0000-00000000b001', 'aaaaaaaa-0000-0000-0000-0000000000c1',
   '2026-06-01', 95, 90, 'approved', 'aaaaaaaa-0000-0000-0000-0000000000ad'),
  ('aaaaaaaa-0000-0000-0000-000000005002', 'aaaaaaaa-0000-0000-0000-000000000001',
   'aaaaaaaa-0000-0000-0000-00000000b002', 'aaaaaaaa-0000-0000-0000-0000000000c1',
   '2026-06-02', 60, 60, 'approved', 'aaaaaaaa-0000-0000-0000-0000000000ad');

-- Approving hours is TWO writes in one transaction: the segment, and the projection onto
-- the two axes that act moves (0050 §11 — approval_status := 'approved', payroll_status
-- := 'ready', and row_version deliberately NOT bumped). The segments above are written
-- raw because approved_work_segment has no INSERT grant at all and this test may not hold
-- one, but a raw insert only performs the first half; left there the fixture would show a
-- visit whose hours are approved and whose payroll axis never moved, which is a state the
-- product cannot produce. The second half is replayed here verbatim rather than by calling
-- app.approve_work_segment, because the segment ids above are pinned and named by the FK
-- probes, and the RPC assigns its own.
--
-- This matters to an assertion below rather than being tidiness: 'axes +' proves billing
-- did not touch payroll_status, and a payroll axis still sitting at its 'not_ready' floor
-- could not tell a projection that stayed put from one that never moved.
update public.visit
   set approval_status = 'approved', payroll_status = 'ready'
 where id in ('aaaaaaaa-0000-0000-0000-00000000b001',
              'aaaaaaaa-0000-0000-0000-00000000b002');

-- ── The finalised, signed visit note ───────────────────────────────────────
-- app.billing_readiness (0065 §3.3) holds a visit that has no note somebody finished:
-- `note_not_final` fires on the absence of a form_instance in status 'final', and
-- `signature_missing` fires when the TEMPLATE asks for a signature and the final
-- instance's current version carries none. Both are the gate doing its job — a claim
-- resting on care nobody wrote up, or on a note the nurse never put her name to, is
-- exactly what a money control exists to stop — so the fixture satisfies them rather
-- than dodging them.
--
-- Deliberately built the DEMANDING way, mirroring the worked example in
-- tests/0065_billing_readiness.sql: the template REQUIRES an rn signature and the
-- fixture supplies one. A template with an empty requires_signature_roles would also
-- clear the gate, by making §3.3's signature branch vacuous — that would leave the
-- happy path passing a check it never actually met, which is the fail-open shape D-034
-- §3.2 rejects by name. The caregiver who did the work authors the note; Nurse A, the
-- rn_case_manager already on this client's care team above, signs it at aal2.
--
-- Nothing here is money and nothing here is a payer fact: it is the visit spine 0050
-- already defines, completed to the point the gate asks for. (D-034 clause 1.)
insert into public.form_template
  (id, tenant_id, key, title, schema, requires_signature_roles) values
  ('aaaaaaaa-0000-0000-0000-00000000f001', 'aaaaaaaa-0000-0000-0000-000000000001',
   'bill_visit_note', 'Visit Note', '{}', '{rn}');
insert into public.form_instance
  (id, tenant_id, template_id, client_id, visit_id, status, created_by) values
  ('aaaaaaaa-0000-0000-0000-00000000f101', 'aaaaaaaa-0000-0000-0000-000000000001',
   'aaaaaaaa-0000-0000-0000-00000000f001', 'aaaaaaaa-0000-0000-0000-00000000c001',
   'aaaaaaaa-0000-0000-0000-00000000b001', 'final',
   'aaaaaaaa-0000-0000-0000-0000000000c1');
insert into public.form_version
  (id, tenant_id, instance_id, version_no, content, content_hash, author_id, kind) values
  ('aaaaaaaa-0000-0000-0000-00000000f201', 'aaaaaaaa-0000-0000-0000-000000000001',
   'aaaaaaaa-0000-0000-0000-00000000f101', 1, '{"a":1}',
   extensions.digest(convert_to('{"a":1}', 'utf8'), 'sha256'),
   'aaaaaaaa-0000-0000-0000-0000000000c1', 'create');
update public.form_instance
   set current_version_id = 'aaaaaaaa-0000-0000-0000-00000000f201'
 where id = 'aaaaaaaa-0000-0000-0000-00000000f101';
insert into public.signature
  (tenant_id, form_version_id, signer_id, signer_role, content_hash, session_aal) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'aaaaaaaa-0000-0000-0000-00000000f201',
   'aaaaaaaa-0000-0000-0000-0000000000d1', 'rn',
   extensions.digest(convert_to('{"a":1}', 'utf8'), 'sha256'), 'aal2');

-- b002 gets the same finished, signed note. It used to be a referential-probe visit only,
-- and a probe cannot clear the readiness gate — but the OVERDRAW assertions at the foot of
-- this file need a SECOND billable visit on the same authorisation, because the boundary
-- they probe is "this visit's minutes against what the grant has left", and a visit that
-- already carries a live charge can only reach app.correct_charge. Everything else about
-- b002 is unchanged, and the FK probes above still use it exactly as they did.
insert into public.form_instance
  (id, tenant_id, template_id, client_id, visit_id, status, created_by) values
  ('aaaaaaaa-0000-0000-0000-00000000f102', 'aaaaaaaa-0000-0000-0000-000000000001',
   'aaaaaaaa-0000-0000-0000-00000000f001', 'aaaaaaaa-0000-0000-0000-00000000c001',
   'aaaaaaaa-0000-0000-0000-00000000b002', 'final',
   'aaaaaaaa-0000-0000-0000-0000000000c1');
insert into public.form_version
  (id, tenant_id, instance_id, version_no, content, content_hash, author_id, kind) values
  ('aaaaaaaa-0000-0000-0000-00000000f202', 'aaaaaaaa-0000-0000-0000-000000000001',
   'aaaaaaaa-0000-0000-0000-00000000f102', 1, '{"a":2}',
   extensions.digest(convert_to('{"a":2}', 'utf8'), 'sha256'),
   'aaaaaaaa-0000-0000-0000-0000000000c1', 'create');
update public.form_instance
   set current_version_id = 'aaaaaaaa-0000-0000-0000-00000000f202'
 where id = 'aaaaaaaa-0000-0000-0000-00000000f102';
insert into public.signature
  (tenant_id, form_version_id, signer_id, signer_role, content_hash, session_aal) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'aaaaaaaa-0000-0000-0000-00000000f202',
   'aaaaaaaa-0000-0000-0000-0000000000d1', 'rn',
   extensions.digest(convert_to('{"a":2}', 'utf8'), 'sha256'), 'aal2');

-- ── The sibling-lane fixture — THE ONE BLOCK TO RECONCILE AT INTEGRATION ───
-- payer, service_authorization, service_authorization_line and billing_policy are created
-- by the wave-2/wave-3 migrations that land ahead of 0067. The column names below are the
-- interface 0067's own precondition block asserts at apply time, so if this block needs
-- editing then 0067 §0 will have refused to apply first and named the same columns. It is
-- deliberately the only place in this file that touches those tables directly; everything
-- else reads pg_temp.billing_fixture.
--
-- The grain: a 15-minute unit under a 'floor' partial-unit rule, 1200 authorised minutes.
-- Whether a 7-minute visit against a 15-minute grain consumes one unit, zero or a fraction
-- is a PAYER RULE carried as data on this row, never an engineering default — which is
-- why partial_unit_rule has no default and a human must choose it.
insert into public.payer (id, tenant_id, name, kind, intake_payer_type, created_by) values
  ('aaaaaaaa-0000-0000-0000-0000000009a0', 'aaaaaaaa-0000-0000-0000-000000000001',
   'Billing Payer A', 'medicaid', 'medicaid',
   (select u.id from public.app_user u where u.tenant_id='aaaaaaaa-0000-0000-0000-000000000001' order by u.id limit 1));
insert into public.service_authorization
  (id, tenant_id, payer_id, client_id, authorization_ref, effective_from, effective_to,
   kind, source, attested_by, attested_at, created_by) values
  ('aaaaaaaa-0000-0000-0000-0000000000a0', 'aaaaaaaa-0000-0000-0000-000000000001',
   'aaaaaaaa-0000-0000-0000-0000000009a0', 'aaaaaaaa-0000-0000-0000-00000000c001',
   'SYNTHETIC-A-1', '2026-01-01', '2026-12-31', 'grant', 'transcribed',
   'aaaaaaaa-0000-0000-0000-0000000000ad', '2025-12-15 10:00:00+00',
   'aaaaaaaa-0000-0000-0000-0000000000ad');
-- The GRANT's shape: 80 units of 15 minutes = 1200 authorised minutes.
insert into public.service_authorization_line
  (id, tenant_id, authorization_id, service_type_id, unit_grain, minutes_per_unit,
   partial_unit_rule, authorized_units, authorized_minutes, created_by) values
  ('aaaaaaaa-0000-0000-0000-00000000010e', 'aaaaaaaa-0000-0000-0000-000000000001',
   'aaaaaaaa-0000-0000-0000-0000000000a0', 'aaaaaaaa-0000-0000-0000-000000005700',
   '15_minutes', 15, 'floor', 80, 1200, 'aaaaaaaa-0000-0000-0000-0000000000ad');
-- The RATE's shape, DELIBERATELY DIFFERENT FROM THE GRANT'S, and that is the whole point
-- of this fixture. The payer GRANTED in 15-minute units; the agency's rate is quoted PER
-- HOUR. DN-0067f: the charge must convert through the RATE's grain, because that is the
-- grain the rate is priced in.
--   correct   — 90 approved minutes / 60 = 1 unit (floor) x 24.60 = 24.60
--   regressed — 90 / 15 = 6 units x 24.60 = 147.60, a SIXFOLD overbill
-- Both rows would satisfy every CHECK in 0067, because each is internally consistent
-- about its own numbers. Only a fixture whose two grains differ can tell them apart, so
-- if anyone ever repoints the conversion at the authorisation line, the amount assertions
-- below fail loudly instead of the agency quietly over-billing a state Medicaid programme.
--
-- CORRECTED FIXTURE ACT — `effective_from` is now stated instead of defaulted, and no
-- assertion below is touched by the change. The row previously took the column default of
-- now(), which modelled an agency that authored its rate ladder in August and billed June
-- work against it. app.derive_charge resolves the ladder AS OF THE DATE OF SERVICE
-- (0066 DN-0066e: "`p_at` IS THE DATE THE WORK WAS DONE, NOT now()"), so under the
-- defaulted row the happy path answers CAREOS_RATE_MISSING — correctly, because on
-- 2026-06-01 this agency had no rate on file. An agency bills work at the rate that was in
-- force when the work was done, so the fixture states when the rate came into force.
insert into public.billing_policy
  (id, tenant_id, scope_kind, version_no, bill_rate, unit_grain, minutes_per_unit,
   unit_rounding, effective_from, created_by) values
  ('aaaaaaaa-0000-0000-0000-0000000000b0', 'aaaaaaaa-0000-0000-0000-000000000001',
   'tenant', 1, 24.60, 'hour', 60, 'floor', '2026-01-01 00:00:00+00',
   'aaaaaaaa-0000-0000-0000-0000000000b1');

-- THE RATE ROSE AFTER THE VISIT, AND THE VISIT IS BILLED LATE. This row is the fixture
-- that makes the date-of-service resolution falsifiable rather than merely asserted: it is
-- in force TODAY (2026-07-01 onwards) and was NOT in force on the service date
-- (2026-06-01). A derivation that resolves the ladder at now() prices the happy path at
-- 99.99 and every amount assertion below fails; one that resolves at the work date prices
-- it at 24.60 and they pass. Before that fix both answers were 24.60 and no assertion in
-- this file could tell the two implementations apart.
--   at the service date  → version 1, 24.60/hour  → 90 min = 1 unit = 24.60
--   at now()             → version 2, 99.99/hour  → 90 min = 1 unit = 99.99
insert into public.billing_policy
  (id, tenant_id, scope_kind, version_no, bill_rate, unit_grain, minutes_per_unit,
   unit_rounding, effective_from, supersedes_id, change_reason, created_by) values
  ('aaaaaaaa-0000-0000-0000-0000000000b2', 'aaaaaaaa-0000-0000-0000-000000000001',
   'tenant', 2, 99.99, 'hour', 60, 'floor', '2026-07-01 00:00:00+00',
   'aaaaaaaa-0000-0000-0000-0000000000b0', 'Mid-year rate increase.',
   'aaaaaaaa-0000-0000-0000-0000000000b1');

-- One indirection so no assertion below has to know a sibling table's column names.
create view pg_temp.billing_fixture as
  select 'aaaaaaaa-0000-0000-0000-0000000009a0'::uuid as payer_id,
         'aaaaaaaa-0000-0000-0000-0000000000a0'::uuid as authorization_id,
         'aaaaaaaa-0000-0000-0000-00000000010e'::uuid as line_id,
         'aaaaaaaa-0000-0000-0000-0000000000b0'::uuid as policy_id;
-- Readable from inside a `set local role authenticated` block: several assertions below
-- run as the billing desk and still need to name the fixture's ids.
grant select on pg_temp.billing_fixture to public;

-- Session simulator (identical to 002/003/0011/0049/0050).
create function pg_temp.login(p_user uuid, p_aal text) returns void
language plpgsql as $$
begin
  execute 'set local role authenticated';
  perform set_config('request.jwt.claims',
    json_build_object('sub', p_user, 'role', 'authenticated', 'aal', p_aal)::text, true);
end $$;

-- The head-of-chain charge for a visit, so the assertions below read the chain the same
-- way the RPCs do rather than each inventing their own walk.
create function pg_temp.head_charge(p_visit uuid) returns public.billable_charge
language sql stable as $$
  select c.id, c.tenant_id, c.segment_id, c.visit_id, c.caregiver_id, c.client_id, c.kind,
         c.payer_id, c.authorization_line_id, c.policy_id, c.policy_version_no,
         c.resolved_rate, c.approved_minutes, c.unit_grain, c.minutes_per_unit,
         c.unit_rounding, c.units, c.amount, c.basis, c.supersedes_id, c.change_reason,
         c.created_by, c.created_at, c.seq
    from public.billable_charge c
   where c.visit_id = p_visit
     and not exists (select 1 from public.billable_charge t where t.supersedes_id = c.id)
   order by c.created_at desc, c.seq desc
   limit 1
$$;

-- ═══ Posture: RLS enabled AND forced (docs/07 §1 convention 4) ══════════════
select is(
  (select count(*)::int from pg_class c join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public' and c.relkind = 'r' and c.relname = 'billable_charge'
      and (not c.relrowsecurity or not c.relforcerowsecurity)),
  0, 'posture: RLS is enabled + forced on billable_charge');

-- ═══ Grants: read-only for humans, definer-only for every write ═════════════
select ok(has_table_privilege('authenticated', 'public.billable_charge', 'select'),
  'grant +: authenticated may read charges (RLS gates the rows)');
select ok(not has_table_privilege('authenticated', 'public.billable_charge', 'insert'),
  'grant -: no INSERT on billable_charge — a forgeable charge is a forged debt');
select ok(not has_table_privilege('authenticated', 'public.billable_charge', 'update'),
  'grant -: no UPDATE on billable_charge (append-only)');
select ok(not has_table_privilege('authenticated', 'public.billable_charge', 'delete'),
  'grant -: no DELETE on billable_charge (append-only)');
select ok(not has_table_privilege('anon', 'public.billable_charge', 'select'),
  'grant -: anon may not read charges at all');
-- The fifth axis is definer-only. D-024's whole claim is that the projection columns move
-- only through RPCs; a client that could write billing_status could say a visit was billed.
select ok(not has_column_privilege('authenticated', 'public.visit', 'billing_status',
                                   'update'),
  'grant -: authenticated cannot write visit.billing_status (D-024, fifth axis)');
-- The anti-fraud spine, asserted here as well as in 0050, because 0067's entire claim
-- rests on it and a future re-grant must break THIS file too.
select ok(not has_table_privilege('authenticated', 'public.approved_work_segment',
                                  'insert'),
  'spine: approved_work_segment still has no INSERT grant — billing for unapproved work '
  'would require forging a row on a table with no write path');

-- ═══ The permission keys shipped granted to somebody (the ST-238 lesson) ════
select isnt_empty($$
  select 1 from public.role_permission rp join public.role r on r.id = rp.role_id
   where rp.permission_key = 'billing.manage' and r.is_system
$$, 'perm +: billing.manage is granted to at least one system role, not orphaned');
select isnt_empty($$
  select 1 from public.role_permission rp join public.role r on r.id = rp.role_id
   where rp.permission_key = 'billing.amounts' and r.is_system
$$, 'perm +: billing.amounts is granted to at least one system role, not orphaned');
-- D-034 §5.1: "billing.submit exists and is granted to NOBODY, which is how 'we do not
-- transmit' becomes a fact about the database rather than a promise in a document."
-- 0067 does not create it; if a later migration does, it must stay ungranted.
select is(
  (select count(*)::int from public.role_permission
    where permission_key = 'billing.submit'),
  0, 'perm -: billing.submit is granted to nobody (clause 1 does not transmit)');

-- ═══ D-034 by CONCEPT: no money-movement value is representable ═════════════
-- An enum value named cash on a ledger table satisfies a table-name refusal and defeats
-- its entire purpose. This is the assertion that makes the refusal mechanical.
select is(
  (select count(*)::int
     from pg_constraint pc
     join pg_class c on c.oid = pc.conrelid
    where c.relname = 'billable_charge'
      and pg_get_constraintdef(pc.oid) ~*
          '(cash|payment|receipt|remittance|write_off|writeoff|refund|receivable|deposit)'),
  0, 'D-034: no constraint on billable_charge names a money-movement concept');
select is(
  (select count(*)::int from information_schema.columns
    where table_schema = 'public' and table_name = 'billable_charge'
      and column_name ~* '(payment|remittance|receivable|write_off|balance|posting|ledger_account)'),
  0, 'D-034: no column on billable_charge names a money-movement concept');
-- Condition 7: NO retention behaviour until V14 and V21 rule.
select is(
  (select count(*)::int from information_schema.columns
    where table_schema = 'public' and table_name = 'billable_charge'
      and column_name ~* '(retain|retention|purge|expire|expires|delete_after|ttl)'),
  0, 'D-034 condition 7: no retention column ships on this table — V14/V21 are unruled');
-- Clause 2: no Maryland specific may enter a schema, a migration, a seed or a fixture.
select is(
  (select count(*)::int from information_schema.columns
    where table_schema = 'public' and table_name = 'billable_charge'
      and column_name ~* '(isas|procedure_code|modifier|hcpcs|cpt|taxonomy|npi|837|filing)'),
  0, 'D-034 clause 2: no Maryland field name or transaction-set concept is in the schema');

-- ═══ Structural guards — CHECKs hold for every writer that will ever exist ══
-- 90 minutes on a 15-minute grain under 'floor' is 6 units; 6 x 6.15 is 36.90. Each probe
-- below breaks exactly one of those and asserts the database refuses the row outright.
select throws_like($$
  insert into public.billable_charge
    (tenant_id, segment_id, visit_id, caregiver_id, client_id, kind, payer_id,
     authorization_line_id, policy_id, policy_version_no, resolved_rate, approved_minutes,
     unit_grain, minutes_per_unit, unit_rounding, units, amount, basis, created_by)
  select 'aaaaaaaa-0000-0000-0000-000000000001',
         'aaaaaaaa-0000-0000-0000-000000005002',
         'aaaaaaaa-0000-0000-0000-00000000b002',
         'aaaaaaaa-0000-0000-0000-0000000000c1',
         'aaaaaaaa-0000-0000-0000-00000000c001', 'charge', p.payer_id, p.line_id,
         p.policy_id, 1, 6.15, 60, '15_minutes', 15, 'floor', 4, 999.99,
         '{"rung":"tenant"}'::jsonb, 'aaaaaaaa-0000-0000-0000-0000000000b1'
    from pg_temp.billing_fixture p
$$, '%chk_billable_charge_amount_is_the_product%',
  'CHECK -: an amount that is not units x rate is UNREPRESENTABLE '
  '(chk_billable_charge_amount_is_the_product)');
select throws_like($$
  insert into public.billable_charge
    (tenant_id, segment_id, visit_id, caregiver_id, client_id, kind, payer_id,
     authorization_line_id, policy_id, policy_version_no, resolved_rate, approved_minutes,
     unit_grain, minutes_per_unit, unit_rounding, units, amount, basis, created_by)
  select 'aaaaaaaa-0000-0000-0000-000000000001',
         'aaaaaaaa-0000-0000-0000-000000005002',
         'aaaaaaaa-0000-0000-0000-00000000b002',
         'aaaaaaaa-0000-0000-0000-0000000000c1',
         'aaaaaaaa-0000-0000-0000-00000000c001', 'charge', p.payer_id, p.line_id,
         p.policy_id, 1, 6.15, 60, '15_minutes', 15, 'floor', 6, 36.90,
         '{"rung":"tenant"}'::jsonb, 'aaaaaaaa-0000-0000-0000-0000000000b1'
    from pg_temp.billing_fixture p
$$, '%chk_billable_charge_units_is_the_conversion%',
  'CHECK -: 60 minutes on a 15-minute floor grain is 4 units, not 6 — a units value that '
  'is not its own conversion is UNREPRESENTABLE');
select throws_like($$
  insert into public.billable_charge
    (tenant_id, segment_id, visit_id, caregiver_id, client_id, kind, payer_id,
     authorization_line_id, policy_id, policy_version_no, resolved_rate, approved_minutes,
     unit_grain, minutes_per_unit, unit_rounding, units, amount, basis, created_by)
  select 'aaaaaaaa-0000-0000-0000-000000000001',
         'aaaaaaaa-0000-0000-0000-000000005002',
         'aaaaaaaa-0000-0000-0000-00000000b002',
         'aaaaaaaa-0000-0000-0000-0000000000c1',
         'aaaaaaaa-0000-0000-0000-00000000c001', 'charge', p.payer_id, p.line_id,
         p.policy_id, 1, 6.15, 60, '15_minutes', 15, 'floor', 4, 24.60,
         '{"rung":"tenant"}'::jsonb, 'aaaaaaaa-0000-0000-0000-0000000000c1'
    from pg_temp.billing_fixture p
$$, '%chk_billable_charge_no_self%',
  'CHECK -: billing your own work is refused by CHECK, not just by the RPC '
  '(chk_billable_charge_no_self, total because caregiver_id is NOT NULL)');
select throws_like($$
  insert into public.billable_charge
    (tenant_id, segment_id, visit_id, caregiver_id, client_id, kind, payer_id,
     authorization_line_id, policy_id, policy_version_no, resolved_rate, approved_minutes,
     unit_grain, minutes_per_unit, unit_rounding, units, amount, basis, change_reason,
     created_by)
  select 'aaaaaaaa-0000-0000-0000-000000000001',
         'aaaaaaaa-0000-0000-0000-000000005002',
         'aaaaaaaa-0000-0000-0000-00000000b002',
         'aaaaaaaa-0000-0000-0000-0000000000c1',
         'aaaaaaaa-0000-0000-0000-00000000c001', 'reversal', p.payer_id, p.line_id,
         p.policy_id, 1, 6.15, 60, '15_minutes', 15, 'floor', 4, 24.60,
         '{"rung":"tenant"}'::jsonb, 'A reason, so that the REASON check is not what fires.',
         'aaaaaaaa-0000-0000-0000-0000000000b1'
    from pg_temp.billing_fixture p
$$, '%chk_billable_charge_reversal_zero%',
  'CHECK -: a reversal carrying money is UNREPRESENTABLE (units and amount must be zero)');
select throws_like($$
  insert into public.billable_charge
    (tenant_id, segment_id, visit_id, caregiver_id, client_id, kind, payer_id,
     authorization_line_id, policy_id, policy_version_no, resolved_rate, approved_minutes,
     unit_grain, minutes_per_unit, unit_rounding, units, amount, basis, created_by)
  select 'aaaaaaaa-0000-0000-0000-000000000001',
         'aaaaaaaa-0000-0000-0000-000000005002',
         'aaaaaaaa-0000-0000-0000-00000000b002',
         'aaaaaaaa-0000-0000-0000-0000000000c1',
         'aaaaaaaa-0000-0000-0000-00000000c001', 'reversal', p.payer_id, p.line_id,
         p.policy_id, 1, 6.15, 60, '15_minutes', 15, 'floor', 0, 0,
         '{"rung":"tenant"}'::jsonb, 'aaaaaaaa-0000-0000-0000-0000000000b1'
    from pg_temp.billing_fixture p
$$, '%chk_billable_charge_reversal_reason%',
  'CHECK -: a reversal with no reason is UNREPRESENTABLE — withdrawing a charge must say '
  'why, and the reason lives on this AAL2-gated column, never in a payload');
select throws_like($$
  insert into public.billable_charge
    (tenant_id, segment_id, visit_id, caregiver_id, client_id, kind, payer_id,
     authorization_line_id, policy_id, policy_version_no, resolved_rate, approved_minutes,
     unit_grain, minutes_per_unit, unit_rounding, units, amount, basis, created_by)
  select 'aaaaaaaa-0000-0000-0000-000000000001',
         'aaaaaaaa-0000-0000-0000-000000005002',
         'aaaaaaaa-0000-0000-0000-00000000b002',
         'aaaaaaaa-0000-0000-0000-0000000000c1',
         'aaaaaaaa-0000-0000-0000-00000000c001', 'charge', p.payer_id, p.line_id,
         p.policy_id, 1, 6.15, 60, '15_minutes', 15, 'floor', 4, 24.60,
         '{"no_rung":true}'::jsonb, 'aaaaaaaa-0000-0000-0000-0000000000b1'
    from pg_temp.billing_fixture p
$$, '%chk_billable_charge_basis_names_a_rung%',
  'CHECK -: a basis that does not name the ladder rung that fired is UNREPRESENTABLE');
-- THE ANTI-FRAUD SPINE. A segment id nothing approved is refused by the foreign key.
select throws_like($$
  insert into public.billable_charge
    (tenant_id, segment_id, visit_id, caregiver_id, client_id, kind, payer_id,
     authorization_line_id, policy_id, policy_version_no, resolved_rate, approved_minutes,
     unit_grain, minutes_per_unit, unit_rounding, units, amount, basis, created_by)
  select 'aaaaaaaa-0000-0000-0000-000000000001',
         'dddddddd-0000-0000-0000-0000000050ff',
         'aaaaaaaa-0000-0000-0000-00000000b002',
         'aaaaaaaa-0000-0000-0000-0000000000c1',
         'aaaaaaaa-0000-0000-0000-00000000c001', 'charge', p.payer_id, p.line_id,
         p.policy_id, 1, 6.15, 60, '15_minutes', 15, 'floor', 4, 24.60,
         '{"rung":"tenant"}'::jsonb, 'aaaaaaaa-0000-0000-0000-0000000000b1'
    from pg_temp.billing_fixture p
$$, '%billable_charge_segment_id_fkey%',
  'FK -: a charge cannot reference an approved segment that does not exist — billing for '
  'work nobody approved is refused by the database');
-- The denormalisation cannot lie: segment 5002 belongs to visit b002, not b001.
select throws_like($$
  insert into public.billable_charge
    (tenant_id, segment_id, visit_id, caregiver_id, client_id, kind, payer_id,
     authorization_line_id, policy_id, policy_version_no, resolved_rate, approved_minutes,
     unit_grain, minutes_per_unit, unit_rounding, units, amount, basis, created_by)
  select 'aaaaaaaa-0000-0000-0000-000000000001',
         'aaaaaaaa-0000-0000-0000-000000005002',
         'aaaaaaaa-0000-0000-0000-00000000b001',
         'aaaaaaaa-0000-0000-0000-0000000000c1',
         'aaaaaaaa-0000-0000-0000-00000000c001', 'charge', p.payer_id, p.line_id,
         p.policy_id, 1, 6.15, 60, '15_minutes', 15, 'floor', 4, 24.60,
         '{"rung":"tenant"}'::jsonb, 'aaaaaaaa-0000-0000-0000-0000000000b1'
    from pg_temp.billing_fixture p
$$, '%fk_billable_charge_segment_visit%',
  'FK -: the composite key refuses a visit_id that is not the segment''s visit — the '
  'denormalised copy cannot disagree with its source');

-- ═══ The RPC half — needs the readiness gate green on the fixture ═══════════
-- If the next assertion fails, the fixture is short of what app.billing_readiness now
-- requires. The diag prints the gap codes; extend the fixture, never the gate.
select pg_temp.login('aaaaaaaa-0000-0000-0000-0000000000b1', 'aal2');
select diag('readiness gaps on the fixture visit: ' ||
  coalesce((app.billing_readiness('aaaaaaaa-0000-0000-0000-00000000b001')
              -> 'gaps')::text, 'none'));
select ok(
  coalesce((app.billing_readiness('aaaaaaaa-0000-0000-0000-00000000b001')
              ->> 'ready')::boolean, false),
  'fixture: the readiness gate says the happy-path visit is billable');
select isnt(
  app.billing_readiness('aaaaaaaa-0000-0000-0000-00000000b001')
    ->> 'authorization_line_id', null,
  'contract: the gate names the authorisation line it checked coverage against — '
  'app.derive_charge fails closed rather than guessing which authorisation to draw');

-- 95 on the clock, 90 approved. The charge must say 90.
select is(
  (app.derive_charge('aaaaaaaa-0000-0000-0000-00000000b001') ->> 'approved_minutes')::int,
  90, 'derive +: the charge reads the human decision (90), not the clock ledger (95)');
select is(
  (pg_temp.head_charge('aaaaaaaa-0000-0000-0000-00000000b001')).approved_minutes,
  90, 'derive +: and the row on disk says 90 too');
select isnt(
  (pg_temp.head_charge('aaaaaaaa-0000-0000-0000-00000000b001')).approved_minutes,
  (select vv.verified_minutes from public.verified_visit vv
    where vv.visit_id = 'aaaaaaaa-0000-0000-0000-00000000b001'),
  'derive +: and it DIFFERS from public.verified_visit, which does not fold corrections '
  'in — 0050 says app.compute_visit_minutes "is the one that feeds money", and this is '
  'the one that feeds the bill');

-- DN-0067f, pinned. The grant is in 15-minute units and the rate is per hour; the charge
-- must price 90 minutes as ONE hour, not as six quarter-hours.
select is(
  (pg_temp.head_charge('aaaaaaaa-0000-0000-0000-00000000b001')).units,
  1.0000::numeric,
  'grain +: units convert through the RATE''s grain (90 min / 60 = 1, floor), never the '
  'authorisation''s — pricing a 15-minute grant at an hourly rate through the grant''s '
  'grain would overbill sixfold and satisfy every CHECK while doing it');
select is(
  (pg_temp.head_charge('aaaaaaaa-0000-0000-0000-00000000b001')).amount,
  24.60::numeric, 'grain +: and the amount is 1 x 24.60, not 6 x 24.60');
select is(
  (pg_temp.head_charge('aaaaaaaa-0000-0000-0000-00000000b001')).unit_grain,
  'hour', 'grain +: the charge snapshots the RATE''s grain label, not the grant''s');

-- ── THE RATE IS RESOLVED AS OF THE DATE OF SERVICE, NOT AS OF now() ───────
-- 0066 DN-0066e states the contract: "`p_at` IS THE DATE THE WORK WAS DONE, NOT now() …
-- a charge derivation must always pass the work date … a visit-keyed helper defaulting to
-- now() is a trap that would price late-billed work at today's rate." The fixture puts a
-- 99.99 version in force from 2026-07-01 precisely so this is falsifiable: the visit was
-- worked on 2026-06-01 and is being billed on the day the suite runs, so an implementation
-- that resolves at now() writes 99.99 and the three assertions above (units, amount,
-- version) fail. The two below name the property directly rather than leaving it implicit
-- in an amount.
select is(
  (pg_temp.head_charge('aaaaaaaa-0000-0000-0000-00000000b001')).policy_version_no,
  1, 'date-of-service +: the charge took the rate version in force on 2026-06-01, not the '
     'one in force today — a January visit billed in March is priced in January');
select is(
  (pg_temp.head_charge('aaaaaaaa-0000-0000-0000-00000000b001')).basis ->> 'service_date',
  '2026-06-01', 'date-of-service +: and the row says WHICH instant the ladder was asked '
                'about, so the derivation is a closed question over stored values');
-- The control: the ladder really does answer differently today. Without this the two
-- assertions above could pass against a ladder that never changed.
select is(
  (app.resolve_billing_policy('aaaaaaaa-0000-0000-0000-00000000c001',
                              'aaaaaaaa-0000-0000-0000-000000005700', now())).bill_rate,
  99.99::numeric,
  'date-of-service +: and the live ladder answers 99.99 for this client today — the two '
  'assertions above are a real difference, not a ladder that never moved');

-- Money crosses the wire as a decimal STRING (D-034 §4.2, a ratified one-way door).
select is(
  jsonb_typeof(app.derive_charge('aaaaaaaa-0000-0000-0000-00000000b001') -> 'amount'),
  'string', 'wire +: amount crosses as a decimal string, never a JSON number');
select is(
  jsonb_typeof(app.derive_charge('aaaaaaaa-0000-0000-0000-00000000b001') -> 'units'),
  'string', 'wire +: units crosses as a decimal string too');

-- Idempotency is a RETURN VALUE, never an error (the 0023 / 0050 posture).
select is(
  (app.derive_charge('aaaaaaaa-0000-0000-0000-00000000b001') ->> 'unchanged')::boolean,
  true, 'derive +: a second identical derivation returns unchanged:true, not an error');
select is(
  (select count(*)::int from public.billable_charge
    where visit_id = 'aaaaaaaa-0000-0000-0000-00000000b001'),
  1, 'derive +: and it appended nothing the second time');

-- The projection moved; the scheduling token did NOT.
select is(
  (select billing_status from public.visit
    where id = 'aaaaaaaa-0000-0000-0000-00000000b001'),
  'charged', 'projection +: the fifth axis moved to charged (D-024)');
select is(
  (select row_version from public.visit
    where id = 'aaaaaaaa-0000-0000-0000-00000000b001'),
  1, 'projection +: visit.row_version is UNCHANGED — a back-office projection must not '
     'manufacture keep-both conflicts for schedulers who changed nothing');
select is(
  (select payroll_status from public.visit
    where id = 'aaaaaaaa-0000-0000-0000-00000000b001'),
  'ready', 'axes +: billing did not touch payroll_status — its terminal ''exported'' '
           'already means something else (D-024)');

-- The draw is signed minutes, negative, and linked to the charge that caused it.
select is(
  (select sum(d.minutes_delta)::int from public.authorization_draw d
    where d.charge_id = (pg_temp.head_charge('aaaaaaaa-0000-0000-0000-00000000b001')).id),
  -90, 'draw +: a charge consumes SIGNED MINUTES, negative, at the approved figure');
select ok(
  (select bool_and(d.charge_id is not null) from public.authorization_draw d),
  'draw +: every draw written by this layer names the charge that caused it');

-- THE SNAPSHOT TEST. The rate the agency charges changes; the charge does not.
--
-- CORRECTED FIXTURE ACT, and the assertion it serves is untouched. This read
-- `update public.billing_policy set bill_rate = bill_rate + 10`, run as the owner on the
-- stated grounds that "the billing desk has no write grant on the rate ladder". The table
-- grant half of that is still true — and the ladder is [AO] append-only besides
-- (0066), so trg_billing_policy_ao raises CAREOS_APPEND_ONLY on an UPDATE by ANY role,
-- superuser included. An UPDATE is not a way the agency can edit its rate; it is not a
-- way anything can. Editing a rate is APPENDING the next version, which is precisely what
-- 0066 ships app.upsert_billing_policy to do — a definer RPC gated on AAL2 +
-- billing.amounts, a key this desk holds. So the act runs as the desk, through the
-- product's own path, and needs no superuser at all.
--
-- STRENGTHENED, because the old form was tautological. It asserted only that a stored
-- `amount` column did not change when an unrelated row was appended — which is true of any
-- column on any append-only table, and would pass against a `billable_charge` carrying no
-- snapshot columns at all. "Re-derives identically" is a claim about REDOING THE
-- ARITHMETIC, so the three assertions below redo it: from the charge's own columns, and
-- from a fresh resolution at the charge's own recorded service date. Each names a snapshot
-- column explicitly, so a table without them does not compile; and each is falsifiable in
-- the direction that matters, because the live ladder now answers a different number.
select lives_ok($$
  select app.upsert_billing_policy('tenant', null, null,
                                   '{"bill_rate": 34.60}'::jsonb,
                                   'annual rate review')
$$, 'snapshot: the agency edits its rate (this happens at minimum annually)');
select is(
  (pg_temp.head_charge('aaaaaaaa-0000-0000-0000-00000000b001')).amount,
  24.60::numeric, 'snapshot +: the charge still says what it said — it re-derives '
                  'identically because it carries policy_id, version_no, rate, units, '
                  'grain, rounding and minutes, all NOT NULL (D-014 idiom)');
-- (1) The arithmetic redone from the row alone: minutes → units by the row's own rule,
--     units × the row's own rate → the row's own amount. Nothing here reads the ladder.
select is(
  (select round(c.units * c.resolved_rate, 2)
     from pg_temp.head_charge('aaaaaaaa-0000-0000-0000-00000000b001') c),
  24.60::numeric,
  'snapshot +: redone from the row alone — units x resolved_rate rounds to the stored '
  'amount, which is arithmetic a biller can reproduce on paper years later');
select is(
  (select case c.unit_rounding
            when 'floor' then floor(c.approved_minutes::numeric / c.minutes_per_unit)
            when 'ceil'  then ceil(c.approved_minutes::numeric / c.minutes_per_unit)
            else round(c.approved_minutes::numeric / c.minutes_per_unit, 4) end
     from pg_temp.head_charge('aaaaaaaa-0000-0000-0000-00000000b001') c),
  1.0000::numeric,
  'snapshot +: and the units redo from approved_minutes, minutes_per_unit and '
  'unit_rounding — the conversion is stored, not remembered');
-- (2) The ladder, re-asked at the charge's OWN recorded service date, hands back the exact
--     version the charge snapshotted — after TWO later versions have landed on top of it.
--     This is the property D-034 §4.2 names ("a charge re-derives identically after the
--     policy row changes") and it is the one the old assertion could not see.
select is(
  (select (app.resolve_billing_policy(
             c.client_id, 'aaaaaaaa-0000-0000-0000-000000005700',
             ((c.basis ->> 'service_date')::date::timestamp at time zone 'UTC')
           )).bill_rate
     from pg_temp.head_charge('aaaaaaaa-0000-0000-0000-00000000b001') c),
  24.60::numeric,
  'snapshot +: re-resolving the ladder at the charge''s own service date returns the rate '
  'the charge snapshotted — two rate changes later');
-- (3) The control, in both directions: the ladder HAS moved, twice, and a derivation that
--     re-read it at now() would answer 34.60 rather than 24.60.
select is(
  (app.resolve_billing_policy('aaaaaaaa-0000-0000-0000-00000000c001',
                              'aaaaaaaa-0000-0000-0000-000000005700', now())).bill_rate,
  34.60::numeric,
  'snapshot +: while the live ladder says 34.60 today — so the four assertions above are a '
  'real difference and not a ladder that never moved');

-- Corrections: append, never overwrite. The approver corrects 90 to 120.
-- Owner again for the fixture write: approved_work_segment has NO insert grant to
-- `authenticated` at all, which is the whole anti-fraud claim, so the test may not hold
-- one either.
reset role;
-- 120 approved against 95 on the clock is an UPWARD override, and
-- chk_approved_work_segment_override_reason (0062) refuses one that does not say why:
-- approving more time than the ledger verified is the single most expensive thing an
-- approver can do by accident, so the note is structural rather than advisory. The
-- fixture supplies it. The text is deliberately plain — an approval note is free text
-- about a named person's care, its lawful home is this AAL2-gated column (DN-0050a), and
-- the canary block at the foot of this file proves it does not travel; it therefore
-- carries no marker that would confuse the CANARY-REASON assertions, which are about the
-- charge's own change_reason.
insert into public.approved_work_segment
  (id, tenant_id, visit_id, caregiver_id, work_date, verified_minutes, approved_minutes,
   decision, approval_note, approved_by, supersedes_id) values
  ('aaaaaaaa-0000-0000-0000-000000005003', 'aaaaaaaa-0000-0000-0000-000000000001',
   'aaaaaaaa-0000-0000-0000-00000000b001', 'aaaaaaaa-0000-0000-0000-0000000000c1',
   '2026-06-01', 95, 120, 'approved',
   'Supervisor approved the full scheduled block after reviewing the shift.',
   'aaaaaaaa-0000-0000-0000-0000000000ad',
   'aaaaaaaa-0000-0000-0000-000000005001');
select pg_temp.login('aaaaaaaa-0000-0000-0000-0000000000b1', 'aal2');
select throws_like($$
  select app.derive_charge('aaaaaaaa-0000-0000-0000-00000000b001')
$$, '%CAREOS_CHARGE_EXISTS%',
  'derive -: a second derivation over a live charge that differs is refused — that is a '
  'correction, and a correction must say why');
select throws_like($$
  select app.correct_charge('aaaaaaaa-0000-0000-0000-00000000b001', '   ')
$$, '%CAREOS_REASON_REQUIRED%',
  'correct -: a blank reason is refused (CAREOS_REASON_REQUIRED)');
select lives_ok($$
  select app.correct_charge('aaaaaaaa-0000-0000-0000-00000000b001',
                            'CANARY-REASON supervisor corrected the approved minutes')
$$, 'correct +: a correction with a reason appends');
select is(
  (select count(*)::int from public.billable_charge
    where visit_id = 'aaaaaaaa-0000-0000-0000-00000000b001'),
  2, 'correct +: BOTH rows survive — nothing is rewritten (invariant 1)');
select is(
  (pg_temp.head_charge('aaaaaaaa-0000-0000-0000-00000000b001')).approved_minutes,
  120, 'correct +: the head of chain carries the corrected figure');
select isnt(
  (pg_temp.head_charge('aaaaaaaa-0000-0000-0000-00000000b001')).supersedes_id, null,
  'correct +: and it names the antecedent it corrects');
-- The draws net to the truth: -90, +90 (release), -120 => 120 consumed, not 210.
select is(
  (select sum(d.minutes_delta)::int from public.authorization_draw d
    where d.authorization_line_id in (select line_id from pg_temp.billing_fixture)),
  -120, 'correct +: the draws net to 120 consumed — release the antecedent, draw the '
        'new figure; "remaining" is a sum() over the ledger, never a stored counter');

-- Reversal: this should never have been billed.
select lives_ok($$
  select app.reverse_charge('aaaaaaaa-0000-0000-0000-00000000b001',
                            'CANARY-REASON billed against the wrong authorisation')
$$, 'reverse +: a reversal with a reason appends');
select is(
  (pg_temp.head_charge('aaaaaaaa-0000-0000-0000-00000000b001')).kind,
  'reversal', 'reverse +: the head of chain is a reversal');
select is(
  (pg_temp.head_charge('aaaaaaaa-0000-0000-0000-00000000b001')).amount,
  0::numeric, 'reverse +: it asserts nothing owed');
select is(
  (select sum(d.minutes_delta)::int from public.authorization_draw d
    where d.authorization_line_id in (select line_id from pg_temp.billing_fixture)),
  0, 'reverse +: the released minutes bring the line back to where it started');
select is(
  (select billing_status from public.visit
    where id = 'aaaaaaaa-0000-0000-0000-00000000b001'),
  'not_ready', 'reverse +: the fifth axis returns to its floor');
select is(
  (app.reverse_charge('aaaaaaaa-0000-0000-0000-00000000b001', 'again')
     ->> 'unchanged')::boolean,
  true, 'reverse +: reversing an already-reversed chain returns unchanged:true, not an '
        'error (idempotency is a return value)');
select is(
  (select count(*)::int from public.billable_charge
    where visit_id = 'aaaaaaaa-0000-0000-0000-00000000b001'),
  3, 'reverse +: three rows, all of them still there');

-- The projection is legal because it is FALSIFIABLE. If it and the ledger ever disagree,
-- the ledger wins. If this assertion is weakened, the projection stops being legal.
select is(
  (app.rebuild_billing_status('aaaaaaaa-0000-0000-0000-000000000001')
     ->> 'repaired')::int,
  0, 'projection +: rebuilding from the ledger finds nothing to repair — the column and '
     'the append-only ledger agree');

-- ═══ A REVERSAL IS NOT A DEAD END — the visit can be billed again ═══════════
-- Reversing a charge in error is an ordinary mistake at a billing desk. Before this
-- section existed the two RPCs pointed at each other over it: app.derive_charge saw a
-- reversal at the head of the chain and said "correct it with a reason rather than deriving
-- a second one", while app.correct_charge saw the same row and said "derive a new one
-- rather than correcting the reversal". The visit was unbillable forever, by every path in
-- the product, with no error naming the trap. The fix keeps append-only intact: nothing is
-- updated and no status moves — a NEW charge is appended, naming the reversal it supersedes.
select throws_like($$
  select app.derive_charge('aaaaaaaa-0000-0000-0000-00000000b001')
$$, '%CAREOS_CHARGE_REVERSED%',
  're-bill -: deriving over a reversed chain is still refused, and now says WHY in its own '
  'code rather than reporting a live charge that is not there');
select lives_ok($$
  select app.correct_charge('aaaaaaaa-0000-0000-0000-00000000b001',
                            'CANARY-REASON the reversal was entered against the wrong visit')
$$, 're-bill +: a visit reversed in error can be billed again, with a reason');
select is(
  (pg_temp.head_charge('aaaaaaaa-0000-0000-0000-00000000b001')).kind,
  'charge', 're-bill +: the head of chain is a charge again');
select is(
  (pg_temp.head_charge('aaaaaaaa-0000-0000-0000-00000000b001')).approved_minutes,
  120, 're-bill +: at the currently approved figure, re-derived from the head segment');
select is(
  (select c.kind from public.billable_charge c
    where c.id = (pg_temp.head_charge('aaaaaaaa-0000-0000-0000-00000000b001')).supersedes_id),
  'reversal', 're-bill +: and it NAMES the reversal it supersedes — a correction is a new '
              'row referencing what it corrects, never an update (invariant 1)');
select is(
  (select count(*)::int from public.billable_charge
    where visit_id = 'aaaaaaaa-0000-0000-0000-00000000b001'),
  4, 're-bill +: four rows now, and all four are still there');
-- THE DOUBLE-RELEASE PROBE. app.reverse_charge already released the 120 minutes; a
-- correction that released them a second time would leave the ledger claiming this grant
-- has MORE time on it than the payer ever granted (+120 instead of -120), which is the
-- exact failure "remaining is a sum(), never a stored counter" exists to make impossible.
select is(
  (select sum(d.minutes_delta)::int from public.authorization_draw d
    where d.authorization_line_id in (select line_id from pg_temp.billing_fixture)),
  -120, 're-bill +: the line is drawn 120 and no more — a reversal consumed nothing, so '
        're-billing releases nothing and the ledger cannot credit the same minutes twice');
select is(
  (select billing_status from public.visit
    where id = 'aaaaaaaa-0000-0000-0000-00000000b001'),
  'charged', 're-bill +: and the fifth axis is back on charged');

-- ═══ Invariant 7 on the repair path: audit AND outbox, or neither ═══════════
-- app.rebuild_billing_status WRITES to public.visit on a column the schedule and queue
-- surfaces read, at the request of a named principal holding billing.manage. It shipped
-- emitting only the outbox half. The outbox tells subscribers what happened; the audit
-- ledger is what answers a surveyor asking who changed this visit's billing state and when.
-- A projection repair with no audit row is a state change with no author.
reset role;
update public.visit set billing_status = 'not_ready'
 where id = 'aaaaaaaa-0000-0000-0000-00000000b001';
select pg_temp.login('aaaaaaaa-0000-0000-0000-0000000000b1', 'aal2');
select is(
  (app.rebuild_billing_status('aaaaaaaa-0000-0000-0000-000000000001')
     ->> 'repaired')::int,
  1, 'rebuild +: the ledger and the column disagree, and the LEDGER WINS');
-- The audit schema is owner-only to read, exactly as the canary block below reads it.
reset role;
select is(
  (select count(*)::int from audit.audit_event
    where action = 'billing.status_repaired'
      and entity_type = 'visit'
      and entity_id = 'aaaaaaaa-0000-0000-0000-00000000b001'),
  1, 'rebuild +: the repair is on the AUDIT ledger (invariant 7, the half that was missing)');
select is(
  (select count(*)::int from public.domain_event
    where event_type = 'billing.status_changed'
      and entity_id = 'aaaaaaaa-0000-0000-0000-00000000b001'
      and payload ->> 'source' = 'rebuild'),
  1, 'rebuild +: and on the outbox, in the same transaction');
select is(
  (select billing_status from public.visit
    where id = 'aaaaaaaa-0000-0000-0000-00000000b001'),
  'charged', 'rebuild +: and the column now agrees with the ledger');

-- The other half of the standing acceptance criterion: NEITHER row exists after a raised
-- exception. The DO block below repairs, emits both rows, then raises — and PL/pgSQL's
-- exception handler rolls the whole subtransaction back, taking the UPDATE, the audit row
-- and the outbox row with it. All three move together or none of them does.
reset role;
update public.visit set billing_status = 'not_ready'
 where id = 'aaaaaaaa-0000-0000-0000-00000000b001';
create table pg_temp.rb_before as select
  (select count(*)::int from audit.audit_event
    where action = 'billing.status_repaired') as audits,
  (select count(*)::int from public.domain_event
    where event_type = 'billing.status_changed') as events;
select pg_temp.login('aaaaaaaa-0000-0000-0000-0000000000b1', 'aal2');
do $rb$
begin
  perform app.rebuild_billing_status('aaaaaaaa-0000-0000-0000-000000000001');
  raise exception 'CAREOS_TEST_ABORT: unwinding a repair that had already emitted both rows';
exception when others then
  null;   -- swallowed on purpose; the subtransaction unwinds with it
end
$rb$;
reset role;
select is(
  (select count(*)::int from audit.audit_event
    where action = 'billing.status_repaired'),
  (select audits from pg_temp.rb_before),
  'rebuild -: a repair that raises leaves NO audit row behind');
select is(
  (select count(*)::int from public.domain_event
    where event_type = 'billing.status_changed'),
  (select events from pg_temp.rb_before),
  'rebuild -: nor an outbox row — invariant 7 means the same transaction, in both '
  'directions');
select is(
  (select billing_status from public.visit
    where id = 'aaaaaaaa-0000-0000-0000-00000000b001'),
  'not_ready', 'rebuild -: and the column it was repairing is still unrepaired, so the '
               'three writes really are one act');
-- Put the projection back where the ledger says it belongs before the sections below read
-- it: this block deliberately left the column disagreeing.
select pg_temp.login('aaaaaaaa-0000-0000-0000-0000000000b1', 'aal2');
select is(
  (app.rebuild_billing_status('aaaaaaaa-0000-0000-0000-000000000001')
     ->> 'repaired')::int,
  1, 'rebuild +: and running it again repairs what the aborted run did not');

-- ═══ THE OVERDRAW REFUSAL — a grant cannot go negative ══════════════════════
-- The defect, reproduced before it was fixed: app.billing_readiness asked only whether
-- ANYTHING was left, app.derive_charge then wrote a draw of every approved minute, and
-- nothing anywhere compared the two — so a line holding one minute cleared an eight-hour
-- visit and the burn-down went NEGATIVE, with the agency asserting it was owed for care the
-- payer never authorised and the evidence sitting in its own ledger. 0064's own index
-- comment expected the check to exist: "'What has this approved segment already consumed?'
-- — the question app.derive_charge (ST-269) and every correction path asks before writing."
--
-- IT IS NOW REFUSED IN TWO PLACES, AND THE ASSERTIONS BELOW ARE ABOUT THE OUTCOME, NOT
-- ABOUT WHICH LAYER SAID NO. app.billing_readiness (0065) holds the visit with
-- `authorization_exhausted` — that is the reachable refusal and it carries the coordinator's
-- plain-language hold copy. app.derive_charge and app.correct_charge additionally re-read
-- the balance under the `careos_auth:<client>` lock, atomically with the draw, because the
-- visit-keyed lock does not serialise two visits drawing the SAME line and two gate
-- verdicts can both be right and still overdraw between them. Both use the same
-- app.authorization_balance_internal, and both draw the boundary in the same place.
--
-- The fixture act: earlier visits on this authorisation consumed most of the grant. The
-- draws are written raw, as the owner, for the same reason the segments above are — this is
-- history the RPCs would have written over months, and the assertions need it on the line
-- rather than a plausible story about it. The line stands at 1080 minutes here (1200
-- granted, 120 drawn by b001's live charge); -1021 leaves it at 59, one minute short of
-- b002's 60 approved minutes. The off-by-one is the point: an inclusive boundary written
-- exclusively would hold the last visit of every grant for nothing.
reset role;
insert into public.authorization_draw
  (tenant_id, authorization_line_id, segment_id, minutes_delta, kind, created_by) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'aaaaaaaa-0000-0000-0000-00000000010e',
   'aaaaaaaa-0000-0000-0000-000000005002', -1021, 'draw',
   'aaaaaaaa-0000-0000-0000-0000000000ad');
select pg_temp.login('aaaaaaaa-0000-0000-0000-0000000000b1', 'aal2');
select is(
  app.authorization_balance('aaaaaaaa-0000-0000-0000-00000000010e'), 59,
  'overdraw: the grant has 59 minutes left and the next visit approved 60');
-- Layer one: the gate holds the visit and says which line it is short on. Falsifiable —
-- against the "is there anything left at all" gate this replaced, 59 minutes clears a
-- 60-minute visit and this gap is simply absent.
select is(
  (select count(*)::int
     from jsonb_array_elements(app.billing_readiness(
            'aaaaaaaa-0000-0000-0000-00000000b002') -> 'gaps') g
    where g ->> 'code' = 'authorization_exhausted'),
  1, 'overdraw -: the readiness gate holds the visit — 59 minutes does not cover 60');
-- Layer two: and the charge is refused. THE WORDING IS ASSERTED, and the description says
-- which layer refuses, because the previous version of this assertion did neither: it
-- accepted any P0001 while its description claimed the guard inside app.derive_charge was
-- what said no. It is not — the gate refuses first on every path a test can build, and a
-- probe that disabled both overdraw guards left all 115 assertions in this file green. The
-- guard is pinned on its own terms in the section below; this one pins the gate, and now
-- says so.
select throws_like($$
  select app.derive_charge('aaaaaaaa-0000-0000-0000-00000000b002')
$$, '%CAREOS_NOT_BILLABLE%authorization_exhausted%',
  'overdraw -: a charge that would take the authorisation NEGATIVE is refused BY THE GATE, '
  'naming the gap — an agency may not assert it is owed for care a payer never authorised');
select is(
  app.authorization_balance('aaaaaaaa-0000-0000-0000-00000000010e'), 59,
  'overdraw -: and the refusal wrote nothing — no charge, no draw, no half-act');
select is(
  (select count(*)::int from public.billable_charge
    where visit_id = 'aaaaaaaa-0000-0000-0000-00000000b002'),
  0, 'overdraw -: the visit still has no charge');

-- ONE MORE MINUTE, and the same visit bills. The boundary is inclusive on BOTH sides of it,
-- and an off-by-one either way is its own defect: refuse at exactly-remaining and the last
-- visit of every grant is held for nothing; allow at one-short and the ledger goes negative.
reset role;
insert into public.authorization_draw
  (tenant_id, authorization_line_id, segment_id, minutes_delta, kind, change_reason,
   created_by) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'aaaaaaaa-0000-0000-0000-00000000010e',
   'aaaaaaaa-0000-0000-0000-000000005002', 1, 'release',
   'The payer restored a minute that had been drawn twice.',
   'aaaaaaaa-0000-0000-0000-0000000000ad');
select pg_temp.login('aaaaaaaa-0000-0000-0000-0000000000b1', 'aal2');
select lives_ok($$
  select app.derive_charge('aaaaaaaa-0000-0000-0000-00000000b002')
$$, 'overdraw +: with exactly 60 minutes left, a 60-minute visit bills — an exclusive '
    'boundary here would hold the last visit of every grant for nothing');
select is(
  app.authorization_balance('aaaaaaaa-0000-0000-0000-00000000010e'), 0,
  'overdraw +: and the grant lands exactly on zero, which is authorised time used exactly');
-- The whole-ledger form of the same invariant, read as the owner because the ungranted
-- inner body is deliberately not callable by `authenticated` (0068 §2).
reset role;
select is(
  (select min(app.authorization_balance_internal(l.id))
     from public.service_authorization_line l
    where l.tenant_id = 'aaaaaaaa-0000-0000-0000-000000000001'),
  0, 'overdraw +: no authorisation line in this tenant is negative — the invariant this '
     'whole section exists to hold');
select pg_temp.login('aaaaaaaa-0000-0000-0000-0000000000b1', 'aal2');

-- The correction path carries the refusal too. The approver raises b001 from 120 to 180 on
-- a line that has nothing left; 180 wanted against 120 this correction would release is
-- still 60 short however the arithmetic is arranged, and it is refused.
reset role;
insert into public.approved_work_segment
  (id, tenant_id, visit_id, caregiver_id, work_date, verified_minutes, approved_minutes,
   decision, approval_note, approved_by, supersedes_id) values
  ('aaaaaaaa-0000-0000-0000-000000005004', 'aaaaaaaa-0000-0000-0000-000000000001',
   'aaaaaaaa-0000-0000-0000-00000000b001', 'aaaaaaaa-0000-0000-0000-0000000000c1',
   '2026-06-01', 95, 180, 'approved',
   'Supervisor approved the extended block after reviewing the shift.',
   'aaaaaaaa-0000-0000-0000-0000000000ad',
   'aaaaaaaa-0000-0000-0000-000000005003');
select pg_temp.login('aaaaaaaa-0000-0000-0000-0000000000b1', 'aal2');
select throws_like($$
  select app.correct_charge('aaaaaaaa-0000-0000-0000-00000000b001',
                            'CANARY-REASON the approver raised the minutes')
$$, '%CAREOS_NOT_BILLABLE%authorization_exhausted%',
  'overdraw -: a CORRECTION that cannot be covered is refused too, and by the same layer '
  '— the gate re-asked at app.correct_charge §7');
select is(
  app.authorization_balance('aaaaaaaa-0000-0000-0000-00000000010e'), 0,
  'overdraw -: and it wrote neither the release nor the draw — no half-act on a money '
  'ledger, ever');
select is(
  (pg_temp.head_charge('aaaaaaaa-0000-0000-0000-00000000b001')).approved_minutes,
  120, 'overdraw -: the head of chain still carries the figure that was affordable');

-- ═══ THE OVERDRAW GUARD ITSELF — app.assert_authorization_covers ════════════
-- WHY THIS SECTION EXISTS. Everything above asserts an OUTCOME, and on every path a
-- pgTAP file can construct the outcome is delivered by app.billing_readiness, not by the
-- check inside the two writing RPCs: both take the `careos_auth:<client>` lock BEFORE
-- they re-ask the gate, and READ COMMITTED hands the gate a fresh snapshot once the lock
-- is granted, so gate-passes implies guard-passes in every single-session state. A
-- re-review disabled both guards with `if false then` and this file still reported 115 of
-- 115 green, while the descriptions claimed the guard was what refused. Nothing was weak;
-- the coverage was imaginary.
--
-- The guard is not decoration. It is the only check that runs in the same transaction as
-- the draw, and it is what a writer that never asks the gate — a repair script, an
-- amendment path, a third RPC written next year — collides with. So it is now ONE body
-- (migration §6b) called from both RPCs, and this section asserts that body directly: the
-- refusal, the boundary on BOTH sides, the fail-closed branch, the correction credit, and
-- that the message carries neither minutes nor an id. Every assertion here goes red if the
-- comparison is deleted, inverted, or loosened by one.
--
-- Read as the OWNER: app.assert_authorization_covers is ungranted to `authenticated` on
-- purpose (the RPCs are definers and call it as such), exactly like
-- app.authorization_balance_internal above.
reset role;
-- The line stands at exactly 0 here: 1200 granted, 1200 drawn (see the two sections
-- above). That is the interesting balance — it is the boundary.
select is(
  app.authorization_balance_internal('aaaaaaaa-0000-0000-0000-00000000010e'), 0,
  'guard: the line under test has exactly zero minutes left');

-- 1 · THE REFUSAL. One minute against nothing left.
select throws_like($$
  select app.assert_authorization_covers('aaaaaaaa-0000-0000-0000-00000000010e', 1, 0,
                                         'derive')
$$, '%CAREOS_AUTHORIZATION_SHORTFALL%',
  'guard -: a draw the authorisation cannot cover is refused, and by ITS OWN code — the '
  'gate is not in this call and cannot satisfy this assertion');

-- 2 · THE BOUNDARY, BOTH SIDES OF IT, expressed through the correction credit so both
--     sides are reachable against one balance. A correction that releases 120 and draws
--     120 lands exactly on zero: authorised time used exactly, and refusing it would hold
--     the last visit of every grant for nothing. One minute more is the ledger going
--     negative. `>` and not `>=` is the whole difference, and it is one character.
select lives_ok($$
  select app.assert_authorization_covers('aaaaaaaa-0000-0000-0000-00000000010e', 120, 120,
                                         'correct')
$$, 'guard +: landing EXACTLY on zero is allowed (the comparison is `>`, not `>=`)');
select throws_like($$
  select app.assert_authorization_covers('aaaaaaaa-0000-0000-0000-00000000010e', 121, 120,
                                         'correct')
$$, '%CAREOS_AUTHORIZATION_SHORTFALL%',
  'guard -: one minute past exactly-zero is refused — the off-by-one either way is its '
  'own defect');

-- 3 · THE CREDIT IS THE CORRECTION TERM AND NOTHING ELSE. The same 120 minutes with no
--     credit — which is what a move to a DIFFERENT authorisation line passes, and what
--     app.derive_charge always passes — is refused.
select throws_like($$
  select app.assert_authorization_covers('aaaaaaaa-0000-0000-0000-00000000010e', 120, 0,
                                         'derive')
$$, '%CAREOS_AUTHORIZATION_SHORTFALL%',
  'guard -: without the antecedent''s release there is no room — a charge moved to another '
  'line must find the minutes on the line it moved to');

-- 4 · FAIL CLOSED. A money control that cannot compute its own precondition says no. A
--     null line, a null figure, and a line the balance engine returns no row for (it does
--     not exist) are all refusals, never a pass-through.
select throws_like($$
  select app.assert_authorization_covers(null, 1, 0, 'derive')
$$, '%CAREOS_AUTHORIZATION_SHORTFALL%',
  'guard -: a null authorisation line FAILS CLOSED');
select throws_like($$
  select app.assert_authorization_covers('aaaaaaaa-0000-0000-0000-00000000010e', null, 0,
                                         'derive')
$$, '%CAREOS_AUTHORIZATION_SHORTFALL%',
  'guard -: a null figure of minutes FAILS CLOSED');
select throws_like($$
  select app.assert_authorization_covers('dddddddd-0000-0000-0000-0000000001ff', 1, 0,
                                         'derive')
$$, '%CAREOS_AUTHORIZATION_SHORTFALL%',
  'guard -: a line whose balance cannot be computed FAILS CLOSED — nothing is billed '
  'against an authorisation nobody can measure');

-- 5 · THE ACT IS A CLOSED SET. No caller composes this error message (invariant 5).
select throws_like($$
  select app.assert_authorization_covers('aaaaaaaa-0000-0000-0000-00000000010e', 1, 0,
                                         'Client Meadowbrook has 0 minutes left')
$$, '%CAREOS_BAD_INPUT%',
  'guard -: the act is validated against a closed set, so free text cannot reach an error '
  'string through this parameter');

-- 6 · THE MESSAGE CARRIES NO MINUTES AND NO IDS (invariant 5). 0065 keeps remaining
--     minutes out of its gap params because they would hand a client''s remaining minutes
--     to any AAL2 reader; an error string is read by strictly more eyes than a gap param.
create or replace function pg_temp.refusal(p_line uuid, p_minutes int, p_credit int,
                                           p_act text) returns text
language plpgsql as $f$
begin
  perform app.assert_authorization_covers(p_line, p_minutes, p_credit, p_act);
  return '(did not raise)';
exception when others then
  return sqlerrm;
end $f$;
select doesnt_match(
  pg_temp.refusal('aaaaaaaa-0000-0000-0000-00000000010e', 1, 0, 'derive'), '[0-9]',
  'guard: the refusal carries NO DIGITS — not the minutes wanted, not the minutes left');
-- THE SQLSTATE, KEPT. Tightening the assertions in this file from `throws_ok(…,'P0001')`
-- to `throws_like(…,'%CAREOS_*%')` pinned the code that fires and stopped pinning the
-- SQLSTATE it fires with, and pgTAP has no single assertion for both. docs/08 §2 maps
-- SQLSTATE to HTTP status, so 42501 vs P0001 is the difference between a surface showing
-- "you do not have access" and "that request was malformed". Where it is load-bearing it
-- is asserted separately, through this helper.
create or replace function pg_temp.sqlstate_of(p_sql text) returns text
language plpgsql as $f$
begin
  execute p_sql;
  return '(did not raise)';
exception when others then
  return sqlstate;
end $f$;
select is(
  pg_temp.sqlstate_of($$select app.assert_authorization_covers(
                          'aaaaaaaa-0000-0000-0000-00000000010e', 1, 0, 'derive')$$),
  'P0001', 'guard: the overdraw refusal raises P0001 — a refused act, not a denied one');
select doesnt_match(
  pg_temp.refusal('aaaaaaaa-0000-0000-0000-00000000010e', 1, 0, 'derive'),
  '[0-9a-f]{8}-[0-9a-f]{4}', 'guard: and no id of any kind');
select doesnt_match(
  pg_temp.refusal('aaaaaaaa-0000-0000-0000-00000000010e', 121, 120, 'correct'), '[0-9]',
  'guard: the correction wording is clean the same way');
-- Both sentences exist and differ — a coordinator is told to bill what is covered, a
-- corrector to correct to what is covered. Losing one to a single generic string is a
-- copy regression this pins.
select isnt(
  pg_temp.refusal('aaaaaaaa-0000-0000-0000-00000000010e', 1, 0, 'derive'),
  pg_temp.refusal('aaaaaaaa-0000-0000-0000-00000000010e', 121, 120, 'correct'),
  'guard: deriving and correcting say different next steps');

-- 7 · AND BOTH RPCs STILL CALL IT, before they write. A behavioural assertion cannot
--     reach these call sites (see the top of this section), so they are pinned in the
--     catalog: the call must be present, and it must sit before the draw. A guard that
--     runs after the insert is a comment.
select ok(
  (select strpos(p.prosrc, 'assert_authorization_covers') > 0
     from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'app' and p.proname = 'derive_charge'),
  'guard: app.derive_charge calls the overdraw refusal');
select ok(
  (select strpos(p.prosrc, 'assert_authorization_covers') > 0
     from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'app' and p.proname = 'correct_charge'),
  'guard: app.correct_charge calls it too');
select ok(
  (select strpos(p.prosrc, 'assert_authorization_covers')
          < strpos(p.prosrc, 'insert into public.authorization_draw')
     from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'app' and p.proname = 'derive_charge'),
  'guard: and it runs BEFORE the draw it protects, not after it');
select ok(
  (select strpos(p.prosrc, 'assert_authorization_covers')
          < strpos(p.prosrc, 'insert into public.authorization_draw')
     from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'app' and p.proname = 'correct_charge'),
  'guard: same in the correction path');
-- ONE BODY. A second copy inlined back into either RPC is how two engines come to
-- disagree about one client, which is the reasoning 0065 and 0068 already put in words.
select is(
  (select count(*)::int from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'app' and p.proname in ('derive_charge', 'correct_charge')
      and p.prosrc like '%CAREOS_AUTHORIZATION_SHORTFALL%'),
  0, 'guard: neither RPC carries its own copy of the refusal — one body, two call sites');
-- Internal only, like every other ungranted inner body in this lane.
select is(
  has_function_privilege('authenticated',
    'app.assert_authorization_covers(uuid,int,int,text)', 'execute'),
  false, 'guard: and `authenticated` cannot call it directly');

-- ═══ Append-only, in BOTH directions ════════════════════════════════════════
reset role;
select throws_like($$
  update public.billable_charge set amount = 1.00
$$, '%CAREOS_APPEND_ONLY%', 'AO -: a charge cannot be UPDATEd, by anyone, ever');
select throws_like($$
  delete from public.billable_charge
$$, '%CAREOS_APPEND_ONLY%', 'AO -: a charge cannot be DELETEd, by anyone, ever');

-- ═══ Access matrix ══════════════════════════════════════════════════════════
select pg_temp.login('aaaaaaaa-0000-0000-0000-0000000000b1', 'aal1');
select is(
  (select count(*)::int from public.billable_charge), 0,
  'RLS -: an AAL1 session sees ZERO charges — a monetary assertion about a named person '
  'is PHI and takes a verified session (invariant 3)');
select throws_like($$
  select app.derive_charge('aaaaaaaa-0000-0000-0000-00000000b001')
$$, '%CAREOS_AAL2_REQUIRED%', 'RPC -: and it cannot derive one either');
select is(
  pg_temp.sqlstate_of($$select app.derive_charge(
                          'aaaaaaaa-0000-0000-0000-00000000b001')$$),
  '42501', 'RPC -: and it raises 42501, which docs/08 §2 maps to a denial and not a '
           'malformed request');

reset role;
select pg_temp.login('aaaaaaaa-0000-0000-0000-0000000000ad', 'aal2');
select is(
  (select count(*)::int from public.billable_charge), 0,
  'RLS -: an approver holding visit.approve and no billing key sees ZERO — approving '
  'hours is not the same job as billing for them (D-034 §5.1)');

reset role;
select pg_temp.login('aaaaaaaa-0000-0000-0000-0000000000d1', 'aal2');
select is(
  (select count(*)::int from public.billable_charge), 0,
  'RLS -: a nurse ON THE CARE TEAM sees ZERO — clinical access to a client is not access '
  'to what the agency charges for her');

reset role;
select pg_temp.login('aaaaaaaa-0000-0000-0000-0000000000c1', 'aal2');
select is(
  (select count(*)::int from public.billable_charge), 0,
  'RLS -: the caregiver who did the work sees ZERO charges');
-- This principal holds NO billing key, so the permission gate is what stops them and the
-- self-dealing branch is never reached. The description used to claim CAREOS_SELF_BILLING;
-- it accepted any 42501 and the code that actually fired was CAREOS_FORBIDDEN, which left
-- app.derive_charge §4 with no coverage at all. Both are now asserted, separately, by the
-- principal each one actually refuses.
select throws_like($$
  select app.derive_charge('aaaaaaaa-0000-0000-0000-00000000b002')
$$, '%CAREOS_FORBIDDEN%',
  'RPC -: a caregiver holding no billing key is refused for the KEY, before self-dealing '
  'is even considered');

-- CAREOS_SELF_BILLING, by a principal who actually reaches it: the billing desk itself,
-- rostered as the caregiver on a visit. app.derive_charge §4 refuses before any lock, so
-- this visit needs no segment, no authorisation and no rate — the refusal is the point.
-- Nobody held both the key and the shift in this fixture before, which is why §4 had no
-- coverage and the assertion that claimed it was satisfied by CAREOS_FORBIDDEN instead.
reset role;
insert into public.visit
  (id, tenant_id, client_id, caregiver_id, service_type_id, scheduled_start,
   scheduled_end, status, note)
values
  ('aaaaaaaa-0000-0000-0000-00000000b003', 'aaaaaaaa-0000-0000-0000-000000000001',
   'aaaaaaaa-0000-0000-0000-00000000c001', 'aaaaaaaa-0000-0000-0000-0000000000b1',
   'aaaaaaaa-0000-0000-0000-000000005700',
   '2026-06-03 13:00:00+00', '2026-06-03 14:00:00+00', 'completed', 'bill-self');
select pg_temp.login('aaaaaaaa-0000-0000-0000-0000000000b1', 'aal2');
select throws_like($$
  select app.derive_charge('aaaaaaaa-0000-0000-0000-00000000b003')
$$, '%CAREOS_SELF_BILLING%',
  'RPC -: the billing desk cannot bill a shift IT worked — self-dealing is refused by the '
  'RPC before the CHECK ever has to, and before any lock is taken');
select is(
  pg_temp.sqlstate_of($$select app.derive_charge(
                          'aaaaaaaa-0000-0000-0000-00000000b003')$$),
  '42501', 'RPC -: self-dealing is a DENIAL (42501), not a malformed request');

reset role;
select pg_temp.login('bbbbbbbb-0000-0000-0000-0000000000b1', 'aal2');
select is(
  (select count(*)::int from public.billable_charge), 0,
  'RLS -: tenant B holds both billing keys at AAL2 and still sees ZERO of tenant A');

-- ═══ Canary: what must NOT have travelled (invariant 5, D-034 §5.3) ═════════
-- The egress table marks Amount ✗ for the outbox, the audit ledger, notifications and
-- telemetry: it is the one number whose disclosure has independent value and which no
-- subscriber needs. IDs travel; money is refetched under RLS.
reset role;
select is(
  (select count(*)::int from audit.audit_event
    where entity_type = 'billable_charge'
      and (payload ? 'amount' or payload ? 'resolved_rate')),
  0, 'canary -: no amount and no rate reaches an audit payload (D-034 §5.3)');
select is(
  (select count(*)::int from public.domain_event
    where event_type like 'charge.%'
      and (payload ? 'amount' or payload ? 'resolved_rate')),
  0, 'canary -: nor an outbox payload — consumers refetch under RLS');
select is(
  (select count(*)::int from audit.audit_event where payload::text like '%24.60%'),
  0, 'canary -: nor the literal figure, by any other key name');
select is(
  (select count(*)::int from public.domain_event where payload::text like '%24.60%'),
  0, 'canary -: nor in the outbox, by any other key name');
select is(
  (select count(*)::int from pgmq.q_q_events q where q.message::text like '%24.60%'),
  0, 'canary -: nor in a queue message');
select is(
  (select count(*)::int from audit.audit_event
    where payload::text like '%CANARY-REASON%'),
  0, 'canary -: a change reason is free text about a person''s care — never in an audit '
     'payload; its lawful home is the AAL2-gated column');
select is(
  (select count(*)::int from public.domain_event
    where payload::text like '%CANARY-REASON%'),
  0, 'canary -: nor in an outbox payload');
select is(
  (select count(*)::int from audit.audit_event
    where entity_type = 'billable_charge' and payload::text like '%ClientA%'),
  0, 'canary -: no client name reaches a billing audit payload (IDs travel, not names)');

-- The other half of the canary: the value really WAS in the source row, so none of the
-- assertions above can pass by accident.
--
-- THE ACTS THIS FILE PERFORMS, ENUMERATED, because every count below is exact and an
-- emission that appears or goes missing must move one of them:
--   1 · derive b001            → charge, 90 min, 24.60
--   2 · correct b001 90 → 120  → correction, 49.20, CANARY-REASON
--   3 · reverse b001           → reversal, 0.00,  CANARY-REASON
--   4 · re-bill b001 over the reversal → correction, 49.20, CANARY-REASON
--   5 · derive b002            → charge, 60 min, 24.60
-- So: two charges created, two corrections, one reversal, three reason-bearing rows, and
-- two rows at 24.60. Acts 4 and 5 are new with the reversal-is-not-a-dead-end and overdraw
-- sections above; the expected totals move with them, and nothing here is loosened — every
-- number is still exact and still fails on one emission too many or too few.
select is(
  (select count(*)::int from public.billable_charge where amount = 24.60),
  2, 'canary +: 24.60 really is on a charge row — the absences above are real');
select is(
  (select count(*)::int from public.billable_charge
    where change_reason like '%CANARY-REASON%'),
  3, 'canary +: and all three correction reasons really are on their rows');

-- ═══ The ledgers DID record what happened (invariant 7) ═════════════════════
select is(
  (select count(*)::int from audit.audit_event
    where action = 'billing.charge_created'),
  2, 'audit +: the first assertion on each visit is on the chain');
select is(
  (select count(*)::int from audit.audit_event
    where action = 'billing.charge_corrected'),
  2, 'audit +: a correction is a different act from a creation, and says so');
select is(
  (select count(*)::int from audit.audit_event
    where action = 'billing.charge_reversed'),
  1, 'audit +: and so is a reversal');
select is(
  (select count(*)::int from public.domain_event where event_type = 'charge.created'),
  2, 'outbox +: one event per charge, none for the idempotent replays');
select is(
  (select count(*)::int from public.domain_event where event_type = 'charge.superseded'),
  3, 'outbox +: the two corrections and the reversal each emitted one');

reset role;
select * from finish();
rollback;
