-- pgTAP · billing_batch, billing_batch_line, billing_adapter (0069): that closing a batch
-- freezes its membership and fingerprints it in ONE transaction, and that the fingerprint
-- is stable across every later read; that the fingerprint actually covers the content, so
-- a one-cent difference on a line or a different charge behind it produces a different
-- digest and app.verify_billing_batch detects a line injected after the close; that
-- membership is head-of-chain, single-payer, in-window, charge-not-reversal and
-- never-already-batched, and that each of those five clauses excludes something in this
-- fixture; that a post-close correction CANNOT rewrite the closed batch — it is refused by
-- CAREOS_CHARGE_FROZEN and lands in a LATER batch over the SAME window (DN-0069a, which is
-- why the uniqueness key is one OPEN batch per payer and not one batch per window); that
-- the header/line PHI split is real in both directions — an AAL1 billing desk reads the
-- header and sees ZERO lines, and an AAL2 one reads both; that `billing_adapter` ships
-- target='none', mode='disabled', enabled=false, that an enabled adapter is
-- UNREPRESENTABLE rather than merely unseeded, and that a secret-looking config key is
-- refused by CHECK; that billing_batch_line refuses UPDATE and DELETE while billing_batch
-- refuses only DELETE and moves its status in place (D-019, and the difference the matrix
-- manifest must not be able to lie about); that no amount — per-line or aggregate — and no
-- client name reaches an audit payload, an outbox payload or a queue message, proven
-- AFTER proving the planted figures really are on the source rows; and that a cross-tenant
-- reader and an AAL1 session both see exactly zero.
--
-- @trace: ST-269, D-014, D-019, D-024, D-029, D-030, D-034
--
-- READ THIS BEFORE DEBUGGING A FAILURE. This file deliberately does NOT drive
-- app.derive_charge: the charges are inserted directly, under the constraint layer 0067
-- ships, so the batch fixture pins exact amounts (47.50 / 23.75 / 23.75 → 95.00) that the
-- canary can then hunt for. Every CHECK on public.billable_charge still applies to those
-- inserts — units are their own conversion and amount is its own product — so the fixture
-- cannot express a charge the product could not. What it does not exercise is the
-- readiness gate, which is 0067's test's job and is asserted there.
--
-- ONE THING THIS FILE REPORTS RATHER THAN RESOLVES. 0069's §1 prose says "this file
-- enforces `billing.amounts` on both tables" and DN-0069c argues the header is gated on
-- `billing.amounts` and not `billing.read`. The POLICY ACTUALLY SHIPPED is
-- `billing.amounts OR billing.manage` on all three tables. The assertions below pin the
-- code — a `billing.read`-only principal sees zero, a `billing.manage`-only principal sees
-- the header — and the prose's shorthand is noted here so nobody reads the gap as drift.
-- The substantive contradiction DN-0069c names (D-034 §5.1 lists batches under
-- `billing.read`, which the shipped policy does not honour) is REAL and is the decision
-- log's to settle; this file asserts the code and says so.
begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

-- ── Before any fixture touches the catalog: what 0069 must NOT have seeded ──
-- §1: `billing.read` is deliberately not seeded here (it would be orphaned — the ST-238
-- defect), and neither is `billing.submit` (it gates a release this file does not ship).
-- Asserted FIRST, because the fixture below inserts `billing.read` for the DN-0069c probe
-- and would otherwise make this unfalsifiable.
select is(
  (select count(*)::int from public.permission where key = 'billing.read'),
  0, 'catalog -: 0069 does not seed billing.read — this file enforces billing.amounts / '
     'billing.manage, and a key with no enforcement point is the ST-238 defect');
select is(
  (select count(*)::int from public.permission where key = 'billing.submit'),
  0, 'catalog -: nor billing.submit — it gates app.release_billing_batch, which header '
     '(d) deliberately does not ship');
select is(
  (select count(*)::int from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'app' and p.proname = 'release_billing_batch'),
  0, 'header (d) -: no app.release_billing_batch exists — release is the act closest to '
     'clause 3 and arrives with its maker-checker, not before it');

-- ── Fixtures (synthetic only — Meadowbrook conventions, two tenants) ────────
-- The 6969… uuid space is this file''s alone, so nothing here can collide with a sibling.
insert into auth.users (id, email) values
  ('69690000-0000-0000-0000-0000000000b1', 'batch.owner.a@meadowbrook.test'),
  ('69690000-0000-0000-0000-0000000000e6', 'batch.manage.a@meadowbrook.test'),
  ('69690000-0000-0000-0000-0000000000cd', 'batch.reader.a@meadowbrook.test'),
  ('69690000-0000-0000-0000-0000000000ad', 'batch.approver.a@meadowbrook.test'),
  ('69690000-0000-0000-0000-0000000000c1', 'batch.cg1.a@meadowbrook.test'),
  ('69690000-0000-0000-0000-0000000000b2', 'batch.owner.b@brookmead.test');

insert into public.tenant (id, name) values
  ('69690000-0000-0000-0000-00000000000a', 'Batch Tenant A'),
  ('69690000-0000-0000-0000-00000000000b', 'Batch Tenant B');

insert into public.app_user (id, tenant_id, full_name, work_email, kind) values
  ('69690000-0000-0000-0000-0000000000b1', '69690000-0000-0000-0000-00000000000a',
   'Batch Owner A', 'batch.owner.a@meadowbrook.test', 'staff'),
  ('69690000-0000-0000-0000-0000000000e6', '69690000-0000-0000-0000-00000000000a',
   'Batch Manager A', 'batch.manage.a@meadowbrook.test', 'staff'),
  ('69690000-0000-0000-0000-0000000000cd', '69690000-0000-0000-0000-00000000000a',
   'Batch Reader A', 'batch.reader.a@meadowbrook.test', 'staff'),
  ('69690000-0000-0000-0000-0000000000ad', '69690000-0000-0000-0000-00000000000a',
   'Batch Approver A', 'batch.approver.a@meadowbrook.test', 'staff'),
  ('69690000-0000-0000-0000-0000000000c1', '69690000-0000-0000-0000-00000000000a',
   'Caregiver A1', 'batch.cg1.a@meadowbrook.test', 'staff'),
  ('69690000-0000-0000-0000-0000000000b2', '69690000-0000-0000-0000-00000000000b',
   'Batch Owner B', 'batch.owner.b@brookmead.test', 'staff');

-- 0069 §1 re-seeds 0067's two keys; `billing.read` is inserted HERE, by the test, purely
-- so a principal holding only it can be shown seeing nothing (DN-0069c).
insert into public.permission (key, description) values
  ('billing.amounts', 'test'), ('billing.manage', 'test'),
  ('billing.read', 'test'), ('visit.approve', 'test')
on conflict (key) do nothing;

-- Five principal classes on purpose:
--   owner A     — both billing keys (the desk)
--   manager A   — billing.manage ONLY, the probe for the OR branch the policy really ships
--   reader A    — billing.read ONLY, the DN-0069c probe
--   approver A  — visit.approve and no billing key
--   caregiver   — nothing
insert into public.role (id, tenant_id, key, name) values
  ('69690000-0000-0000-0000-00000000e0b1', '69690000-0000-0000-0000-00000000000a',
   'batch_owner', 'Batch Owner'),
  ('69690000-0000-0000-0000-00000000e0e6', '69690000-0000-0000-0000-00000000000a',
   'batch_manager', 'Batch Manager'),
  ('69690000-0000-0000-0000-00000000e0cd', '69690000-0000-0000-0000-00000000000a',
   'batch_reader', 'Batch Reader'),
  ('69690000-0000-0000-0000-00000000e0ad', '69690000-0000-0000-0000-00000000000a',
   'batch_approver', 'Batch Approver'),
  ('69690000-0000-0000-0000-00000000e0b2', '69690000-0000-0000-0000-00000000000b',
   'batch_owner', 'Batch Owner');
insert into public.role_permission (role_id, permission_key) values
  ('69690000-0000-0000-0000-00000000e0b1', 'billing.amounts'),
  ('69690000-0000-0000-0000-00000000e0b1', 'billing.manage'),
  ('69690000-0000-0000-0000-00000000e0e6', 'billing.manage'),
  ('69690000-0000-0000-0000-00000000e0cd', 'billing.read'),
  ('69690000-0000-0000-0000-00000000e0ad', 'visit.approve'),
  ('69690000-0000-0000-0000-00000000e0b2', 'billing.amounts'),
  ('69690000-0000-0000-0000-00000000e0b2', 'billing.manage');
insert into public.user_role (user_id, role_id) values
  ('69690000-0000-0000-0000-0000000000b1', '69690000-0000-0000-0000-00000000e0b1'),
  ('69690000-0000-0000-0000-0000000000e6', '69690000-0000-0000-0000-00000000e0e6'),
  ('69690000-0000-0000-0000-0000000000cd', '69690000-0000-0000-0000-00000000e0cd'),
  ('69690000-0000-0000-0000-0000000000ad', '69690000-0000-0000-0000-00000000e0ad'),
  ('69690000-0000-0000-0000-0000000000b2', '69690000-0000-0000-0000-00000000e0b2');

-- Two clients, because the canonical order is (client, service_date, charge) and a
-- single-client fixture cannot tell a content-ordered hash from an insertion-ordered one.
insert into public.client (id, tenant_id, first_name, last_name) values
  ('69690000-0000-0000-0000-00000000c001', '69690000-0000-0000-0000-00000000000a',
   'Batch', 'Alpha'),
  ('69690000-0000-0000-0000-00000000c002', '69690000-0000-0000-0000-00000000000a',
   'Batch', 'Bravo');

insert into public.service_type (id, tenant_id, code, name, payer_kind, billable) values
  ('69690000-0000-0000-0000-000000005700', '69690000-0000-0000-0000-00000000000a',
   'PCA', 'Personal care', 'medicaid', true),
  -- A second service on the grant. `uq_sal_authorization_service` keys an authorisation
  -- line by (authorisation, service type), so "two authorisation lines" — the split
  -- DN-0067b says its index deliberately allows — necessarily means two services.
  ('69690000-0000-0000-0000-000000005701', '69690000-0000-0000-0000-00000000000a',
   'RESP', 'Respite', 'medicaid', true);

-- Six visits. b001/b002/b005 are the batch; b003 is out of window, b004 is reversed and
-- b006 belongs to a different payer — one visit per exclusion clause, so a regression that
-- drops a clause shows up as a line count, not as silence.
insert into public.visit
  (id, tenant_id, client_id, caregiver_id, service_type_id, scheduled_start,
   scheduled_end, status, billing_status, note) values
  ('69690000-0000-0000-0000-00000000b001', '69690000-0000-0000-0000-00000000000a',
   '69690000-0000-0000-0000-00000000c001', '69690000-0000-0000-0000-0000000000c1',
   '69690000-0000-0000-0000-000000005700',
   '2026-06-01 13:00:00+00', '2026-06-01 15:00:00+00', 'completed', 'charged', 'batch-1'),
  ('69690000-0000-0000-0000-00000000b002', '69690000-0000-0000-0000-00000000000a',
   '69690000-0000-0000-0000-00000000c002', '69690000-0000-0000-0000-0000000000c1',
   '69690000-0000-0000-0000-000000005700',
   '2026-06-02 13:00:00+00', '2026-06-02 14:00:00+00', 'completed', 'charged', 'batch-2'),
  ('69690000-0000-0000-0000-00000000b003', '69690000-0000-0000-0000-00000000000a',
   '69690000-0000-0000-0000-00000000c001', '69690000-0000-0000-0000-0000000000c1',
   '69690000-0000-0000-0000-000000005700',
   '2026-07-15 13:00:00+00', '2026-07-15 14:00:00+00', 'completed', 'charged', 'batch-3'),
  ('69690000-0000-0000-0000-00000000b004', '69690000-0000-0000-0000-00000000000a',
   '69690000-0000-0000-0000-00000000c001', '69690000-0000-0000-0000-0000000000c1',
   '69690000-0000-0000-0000-000000005700',
   '2026-06-04 13:00:00+00', '2026-06-04 14:00:00+00', 'completed', 'charged', 'batch-4'),
  ('69690000-0000-0000-0000-00000000b005', '69690000-0000-0000-0000-00000000000a',
   '69690000-0000-0000-0000-00000000c001', '69690000-0000-0000-0000-0000000000c1',
   '69690000-0000-0000-0000-000000005700',
   '2026-06-03 13:00:00+00', '2026-06-03 15:00:00+00', 'completed', 'charged', 'batch-5'),
  ('69690000-0000-0000-0000-00000000b006', '69690000-0000-0000-0000-00000000000a',
   '69690000-0000-0000-0000-00000000c002', '69690000-0000-0000-0000-0000000000c1',
   '69690000-0000-0000-0000-000000005700',
   '2026-06-05 13:00:00+00', '2026-06-05 14:00:00+00', 'completed', 'charged', 'batch-6');

-- The service dates a batch window is measured against: the APPROVER's work_date.
-- verified = approved everywhere, so chk_approved_work_segment_override_reason is quiet.
insert into public.approved_work_segment
  (id, tenant_id, visit_id, caregiver_id, work_date, verified_minutes, approved_minutes,
   decision, approved_by) values
  ('69690000-0000-0000-0000-000000005001', '69690000-0000-0000-0000-00000000000a',
   '69690000-0000-0000-0000-00000000b001', '69690000-0000-0000-0000-0000000000c1',
   '2026-06-01', 120, 120, 'approved', '69690000-0000-0000-0000-0000000000ad'),
  ('69690000-0000-0000-0000-000000005002', '69690000-0000-0000-0000-00000000000a',
   '69690000-0000-0000-0000-00000000b002', '69690000-0000-0000-0000-0000000000c1',
   '2026-06-02', 60, 60, 'approved', '69690000-0000-0000-0000-0000000000ad'),
  ('69690000-0000-0000-0000-000000005003', '69690000-0000-0000-0000-00000000000a',
   '69690000-0000-0000-0000-00000000b003', '69690000-0000-0000-0000-0000000000c1',
   '2026-07-15', 60, 60, 'approved', '69690000-0000-0000-0000-0000000000ad'),
  ('69690000-0000-0000-0000-000000005004', '69690000-0000-0000-0000-00000000000a',
   '69690000-0000-0000-0000-00000000b004', '69690000-0000-0000-0000-0000000000c1',
   '2026-06-04', 60, 60, 'approved', '69690000-0000-0000-0000-0000000000ad'),
  ('69690000-0000-0000-0000-000000005005', '69690000-0000-0000-0000-00000000000a',
   '69690000-0000-0000-0000-00000000b005', '69690000-0000-0000-0000-0000000000c1',
   '2026-06-03', 120, 120, 'approved', '69690000-0000-0000-0000-0000000000ad'),
  ('69690000-0000-0000-0000-000000005006', '69690000-0000-0000-0000-00000000000a',
   '69690000-0000-0000-0000-00000000b006', '69690000-0000-0000-0000-0000000000c1',
   '2026-06-05', 60, 60, 'approved', '69690000-0000-0000-0000-0000000000ad');
-- The two corrected approvals, appended and never overwritten — approved_work_segment is
-- itself [AO], so `supersedes_id` is written in the INSERT and there is no update path.
insert into public.approved_work_segment
  (id, tenant_id, visit_id, caregiver_id, work_date, verified_minutes, approved_minutes,
   decision, approved_by, supersedes_id) values
  -- The approver's own correction on b005: 120 became 60.
  ('69690000-0000-0000-0000-000000005009', '69690000-0000-0000-0000-00000000000a',
   '69690000-0000-0000-0000-00000000b005', '69690000-0000-0000-0000-0000000000c1',
   '2026-06-03', 60, 60, 'approved', '69690000-0000-0000-0000-0000000000ad',
   '69690000-0000-0000-0000-000000005005'),
  -- The POST-CLOSE correction's segment: b001 re-approved at 180 minutes, service date
  -- 2026-06-01 — inside a window that is already closed. DN-0069a in fixture form.
  ('69690000-0000-0000-0000-000000005008', '69690000-0000-0000-0000-00000000000a',
   '69690000-0000-0000-0000-00000000b001', '69690000-0000-0000-0000-0000000000c1',
   '2026-06-01', 180, 180, 'approved', '69690000-0000-0000-0000-0000000000ad',
   '69690000-0000-0000-0000-000000005001');

-- ── The sibling-lane fixture: payer, authorisation, rate ───────────────────
-- Two payers, because "one payer per batch" is a claim about exclusion and needs a second
-- payer's charge sitting inside the same window to be worth asserting.
-- `payer` needs kind, intake_payer_type and created_by; `service_authorization` needs
-- created_by plus attested_by/attested_at unless source='adapter_feed'.
insert into public.payer (id, tenant_id, name, kind, intake_payer_type, created_by) values
  ('69690000-0000-0000-0000-0000000009a0', '69690000-0000-0000-0000-00000000000a',
   'Batch Payer A', 'medicaid', 'medicaid', '69690000-0000-0000-0000-0000000000b1'),
  ('69690000-0000-0000-0000-0000000009a1', '69690000-0000-0000-0000-00000000000a',
   'Batch Payer A2', 'private', 'private', '69690000-0000-0000-0000-0000000000b1'),
  ('69690000-0000-0000-0000-0000000009b0', '69690000-0000-0000-0000-00000000000b',
   'Batch Payer B', 'medicaid', 'medicaid', '69690000-0000-0000-0000-0000000000b2');

insert into public.service_authorization
  (id, tenant_id, payer_id, client_id, authorization_ref, effective_from, effective_to,
   kind, source, attested_by, attested_at, created_by) values
  ('69690000-0000-0000-0000-0000000000a0', '69690000-0000-0000-0000-00000000000a',
   '69690000-0000-0000-0000-0000000009a0', '69690000-0000-0000-0000-00000000c001',
   'SYNTHETIC-BATCH-1', '2026-01-01', '2026-12-31', 'grant', 'transcribed',
   '69690000-0000-0000-0000-0000000000ad', '2025-12-15 10:00:00+00',
   '69690000-0000-0000-0000-0000000000ad');
insert into public.service_authorization_line
  (id, tenant_id, authorization_id, service_type_id, unit_grain, minutes_per_unit,
   partial_unit_rule, authorized_units, authorized_minutes, created_by) values
  ('69690000-0000-0000-0000-00000000010e', '69690000-0000-0000-0000-00000000000a',
   '69690000-0000-0000-0000-0000000000a0', '69690000-0000-0000-0000-000000005700',
   '15_minutes', 15, 'floor', 80, 1200, '69690000-0000-0000-0000-0000000000ad'),
  -- A SECOND line on the same grant. It exists for one reason, and the reason is a defect
  -- this file reports rather than papers over: see the post-close correction section.
  -- DN-0067b says its index "still permits the split across two authorisation lines the
  -- ratified key deliberately allows", so this is the corpus's own escape hatch.
  ('69690000-0000-0000-0000-00000000010f', '69690000-0000-0000-0000-00000000000a',
   '69690000-0000-0000-0000-0000000000a0', '69690000-0000-0000-0000-000000005701',
   '15_minutes', 15, 'floor', 40, 600, '69690000-0000-0000-0000-0000000000ad');

-- $23.75 an hour, floored to whole hours. Every figure below is that arithmetic and
-- nothing else (invariant 13): 120 min → 2 × 23.75 = 47.50, 60 min → 23.75,
-- 180 min → 3 × 23.75 = 71.25. The batch total 95.00 is a sum, not a judgement.
insert into public.billing_policy
  (id, tenant_id, scope_kind, version_no, bill_rate, unit_grain, minutes_per_unit,
   unit_rounding, created_by) values
  ('69690000-0000-0000-0000-0000000000b0', '69690000-0000-0000-0000-00000000000a',
   'tenant', 1, 23.75, 'hour', 60, 'floor', '69690000-0000-0000-0000-0000000000b1');

-- ── The charges. Inserted directly, under 0067's full constraint layer ─────
-- created_by is the owner and never the caregiver (chk_billable_charge_no_self).
insert into public.billable_charge
  (id, tenant_id, segment_id, visit_id, caregiver_id, client_id, kind, payer_id,
   authorization_line_id, policy_id, policy_version_no, resolved_rate, approved_minutes,
   unit_grain, minutes_per_unit, unit_rounding, units, amount, basis, created_by) values
  -- IN: client Alpha, 2026-06-01, 2 units, 47.50
  ('69690000-0000-0000-0000-00000000f001', '69690000-0000-0000-0000-00000000000a',
   '69690000-0000-0000-0000-000000005001', '69690000-0000-0000-0000-00000000b001',
   '69690000-0000-0000-0000-0000000000c1', '69690000-0000-0000-0000-00000000c001',
   'charge', '69690000-0000-0000-0000-0000000009a0',
   '69690000-0000-0000-0000-00000000010e', '69690000-0000-0000-0000-0000000000b0',
   1, 23.75, 120, 'hour', 60, 'floor', 2, 47.50, '{"rung":"tenant"}'::jsonb,
   '69690000-0000-0000-0000-0000000000b1'),
  -- IN: client Bravo, 2026-06-02, 1 unit, 23.75
  ('69690000-0000-0000-0000-00000000f002', '69690000-0000-0000-0000-00000000000a',
   '69690000-0000-0000-0000-000000005002', '69690000-0000-0000-0000-00000000b002',
   '69690000-0000-0000-0000-0000000000c1', '69690000-0000-0000-0000-00000000c002',
   'charge', '69690000-0000-0000-0000-0000000009a0',
   '69690000-0000-0000-0000-00000000010e', '69690000-0000-0000-0000-0000000000b0',
   1, 23.75, 60, 'hour', 60, 'floor', 1, 23.75, '{"rung":"tenant"}'::jsonb,
   '69690000-0000-0000-0000-0000000000b1'),
  -- OUT (window): service date 2026-07-15
  ('69690000-0000-0000-0000-00000000f003', '69690000-0000-0000-0000-00000000000a',
   '69690000-0000-0000-0000-000000005003', '69690000-0000-0000-0000-00000000b003',
   '69690000-0000-0000-0000-0000000000c1', '69690000-0000-0000-0000-00000000c001',
   'charge', '69690000-0000-0000-0000-0000000009a0',
   '69690000-0000-0000-0000-00000000010e', '69690000-0000-0000-0000-0000000000b0',
   1, 23.75, 60, 'hour', 60, 'floor', 1, 23.75, '{"rung":"tenant"}'::jsonb,
   '69690000-0000-0000-0000-0000000000b1'),
  -- OUT (superseded by a reversal): the antecedent
  ('69690000-0000-0000-0000-00000000f004', '69690000-0000-0000-0000-00000000000a',
   '69690000-0000-0000-0000-000000005004', '69690000-0000-0000-0000-00000000b004',
   '69690000-0000-0000-0000-0000000000c1', '69690000-0000-0000-0000-00000000c001',
   'charge', '69690000-0000-0000-0000-0000000009a0',
   '69690000-0000-0000-0000-00000000010e', '69690000-0000-0000-0000-0000000000b0',
   1, 23.75, 60, 'hour', 60, 'floor', 1, 23.75, '{"rung":"tenant"}'::jsonb,
   '69690000-0000-0000-0000-0000000000b1'),
  -- OUT (superseded chain): the antecedent on b005, 120 minutes
  ('69690000-0000-0000-0000-00000000f006', '69690000-0000-0000-0000-00000000000a',
   '69690000-0000-0000-0000-000000005005', '69690000-0000-0000-0000-00000000b005',
   '69690000-0000-0000-0000-0000000000c1', '69690000-0000-0000-0000-00000000c001',
   'charge', '69690000-0000-0000-0000-0000000009a0',
   '69690000-0000-0000-0000-00000000010e', '69690000-0000-0000-0000-0000000000b0',
   1, 23.75, 120, 'hour', 60, 'floor', 2, 47.50, '{"rung":"tenant"}'::jsonb,
   '69690000-0000-0000-0000-0000000000b1'),
  -- OUT (different payer), same window
  ('69690000-0000-0000-0000-00000000f008', '69690000-0000-0000-0000-00000000000a',
   '69690000-0000-0000-0000-000000005006', '69690000-0000-0000-0000-00000000b006',
   '69690000-0000-0000-0000-0000000000c1', '69690000-0000-0000-0000-00000000c002',
   'charge', '69690000-0000-0000-0000-0000000009a1',
   '69690000-0000-0000-0000-00000000010e', '69690000-0000-0000-0000-0000000000b0',
   1, 23.75, 60, 'hour', 60, 'floor', 1, 23.75, '{"rung":"tenant"}'::jsonb,
   '69690000-0000-0000-0000-0000000000b1');
-- OUT (kind='reversal'): a reversal is head of its own chain and must NOT appear as a
-- $0.00 line a payer has to interpret. It also makes f004 not-head-of-chain.
insert into public.billable_charge
  (id, tenant_id, segment_id, visit_id, caregiver_id, client_id, kind, payer_id,
   authorization_line_id, policy_id, policy_version_no, resolved_rate, approved_minutes,
   unit_grain, minutes_per_unit, unit_rounding, units, amount, basis, supersedes_id,
   change_reason, created_by) values
  ('69690000-0000-0000-0000-00000000f005', '69690000-0000-0000-0000-00000000000a',
   '69690000-0000-0000-0000-000000005004', '69690000-0000-0000-0000-00000000b004',
   '69690000-0000-0000-0000-0000000000c1', '69690000-0000-0000-0000-00000000c001',
   'reversal', '69690000-0000-0000-0000-0000000009a0',
   '69690000-0000-0000-0000-00000000010e', '69690000-0000-0000-0000-0000000000b0',
   1, 23.75, 60, 'hour', 60, 'floor', 0, 0, '{"rung":"tenant"}'::jsonb,
   '69690000-0000-0000-0000-00000000f004',
   'CANARY-REASON this visit should never have been billed',
   '69690000-0000-0000-0000-0000000000b1'),
  -- IN (head of chain): the correction on b005, 60 minutes, 23.75. Its antecedent f006 is
  -- excluded and this row is included — one fixture, both halves of the head-of-chain read.
  ('69690000-0000-0000-0000-00000000f007', '69690000-0000-0000-0000-00000000000a',
   '69690000-0000-0000-0000-000000005009', '69690000-0000-0000-0000-00000000b005',
   '69690000-0000-0000-0000-0000000000c1', '69690000-0000-0000-0000-00000000c001',
   'charge', '69690000-0000-0000-0000-0000000009a0',
   '69690000-0000-0000-0000-00000000010e', '69690000-0000-0000-0000-0000000000b0',
   1, 23.75, 60, 'hour', 60, 'floor', 1, 23.75, '{"rung":"tenant"}'::jsonb,
   '69690000-0000-0000-0000-00000000f006',
   'CANARY-REASON the approver corrected the minutes',
   '69690000-0000-0000-0000-0000000000b1');

-- The adapter rows for these two tenants, through the migration's own seeder rather than
-- through a hand-written INSERT — so what is asserted below is the posture the product
-- actually provisions, not a posture this file arranged.
do $$ begin
  perform app.seed_billing_adapters('69690000-0000-0000-0000-00000000000a');
  perform app.seed_billing_adapters('69690000-0000-0000-0000-00000000000b');
end $$;

-- One indirection so no assertion below has to know a sibling table's column names, and a
-- scratch table for the batch ids the RPCs mint.
create view pg_temp.batch_fixture as
  select '69690000-0000-0000-0000-00000000000a'::uuid as tenant_a,
         '69690000-0000-0000-0000-00000000000b'::uuid as tenant_b,
         '69690000-0000-0000-0000-0000000009a0'::uuid as payer_a,
         '69690000-0000-0000-0000-0000000009a1'::uuid as payer_a2;
grant select on pg_temp.batch_fixture to public;

create table pg_temp.b (k text primary key, id uuid);
create table pg_temp.r (k text primary key, v jsonb);
grant all on pg_temp.b to public;
grant all on pg_temp.r to public;

-- Session simulator (identical to 002/003/0011/0049/0050/0067).
create function pg_temp.login(p_user uuid, p_aal text) returns void
language plpgsql as $$
begin
  execute 'set local role authenticated';
  perform set_config('request.jwt.claims',
    json_build_object('sub', p_user, 'role', 'authenticated', 'aal', p_aal)::text, true);
end $$;

-- §8's canonical serialisation, restated INDEPENDENTLY here. This is the load-bearing
-- half of the digest test: if app.close_billing_batch ever stopped covering the amount,
-- the charge or the service date, this recomputation would still cover them and the
-- equality assertion below would fail. It is not a copy for convenience — it is the
-- second witness.
create function pg_temp.canonical(p_batch uuid) returns text
language sql stable as $$
  select coalesce(string_agg(
             'charge=' || l.charge_id::text
          || '|client=' || l.client_id::text
          || '|service_date=' || to_char(l.service_date, 'YYYY-MM-DD')
          || '|units=' || l.units::numeric(12,4)::text
          || '|amount=' || l.amount::numeric(12,2)::text,
             E'\n' order by l.client_id, l.service_date, l.charge_id), '')
    from public.billing_batch_line l
   where l.batch_id = p_batch
$$;
create function pg_temp.sha(p_text text) returns text
language sql immutable as $$
  select encode(extensions.digest(convert_to(p_text, 'utf8'), 'sha256'), 'hex')
$$;
grant execute on function pg_temp.canonical(uuid) to public;
grant execute on function pg_temp.sha(text) to public;

-- ═══ Posture: RLS enabled AND forced on all three (docs/07 §1 convention 4) ═
select is(
  (select count(*)::int from pg_class c join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public' and c.relkind = 'r'
      and c.relname in ('billing_batch','billing_batch_line','billing_adapter')
      and (not c.relrowsecurity or not c.relforcerowsecurity)),
  0, 'posture: RLS is enabled + forced on all three tables 0069 creates');

-- ═══ Grants: read-only for humans, definer-only for every write ═════════════
select ok(has_table_privilege('authenticated', 'public.billing_batch', 'select'),
  'grant +: authenticated may read batch headers (RLS gates the rows)');
select ok(not has_table_privilege('authenticated', 'public.billing_batch', 'insert'),
  'grant -: no INSERT on billing_batch — the transitions are RPC-only');
select ok(not has_table_privilege('authenticated', 'public.billing_batch', 'update'),
  'grant -: no UPDATE on billing_batch — a direct UPDATE could mark a batch closed '
  'without ever computing its lines or its digest');
select ok(not has_table_privilege('authenticated', 'public.billing_batch', 'delete'),
  'grant -: no DELETE on billing_batch');
select ok(has_table_privilege('authenticated', 'public.billing_batch_line', 'select'),
  'grant +: authenticated may read batch lines (RLS and AAL2 gate the rows)');
select ok(not has_table_privilege('authenticated', 'public.billing_batch_line', 'insert'),
  'grant -: no INSERT on billing_batch_line — a client that could append a line could '
  'place a charge into a closed batch after the digest was taken');
select ok(not has_table_privilege('authenticated', 'public.billing_batch_line', 'update'),
  'grant -: no UPDATE on billing_batch_line (append-only)');
select ok(not has_table_privilege('authenticated', 'public.billing_batch_line', 'delete'),
  'grant -: no DELETE on billing_batch_line (append-only)');
select ok(has_table_privilege('authenticated', 'public.billing_adapter', 'select'),
  'grant +: authenticated may read the adapter posture');
select ok(not has_table_privilege('authenticated', 'public.billing_adapter', 'update'),
  'grant -: no UPDATE on billing_adapter — the posture is set by migration, and the '
  'surface that changes it arrives with the ruling that gives it something to change to');
select ok(not has_table_privilege('anon', 'public.billing_batch', 'select'),
  'grant -: anon may not read batch headers at all');
select ok(not has_table_privilege('anon', 'public.billing_batch_line', 'select'),
  'grant -: nor batch lines');
select ok(not has_table_privilege('anon', 'public.billing_adapter', 'select'),
  'grant -: nor the adapter posture');
-- Invariant 6: service_role appears nowhere in this layer.
--
-- SCOPED TO DML DELIBERATELY, AND THE REASON IS WORTH RECORDING. Supabase's platform
-- bootstrap grants REFERENCES, TRIGGER and TRUNCATE to service_role on every table in
-- `public` — all 84 of them, billable_charge and service_authorization included — through
-- default privileges no migration in this repo issues. A test on THREE tables cannot
-- honestly assert a repo-wide baseline away, and asserting "no grant of any kind" here
-- would fail 0069 for something 0069 did not do. What 0069's header actually claims is
-- that it hands service_role nothing, and the checkable form of that is: no SELECT, no
-- INSERT, no UPDATE, no DELETE. The TRUNCATE observation is escalated in the story
-- report, not buried in a passing assertion. (Repo-wide, that count is zero.)
select is(
  (select count(*)::int from information_schema.role_table_grants
    where table_schema = 'public' and grantee = 'service_role'
      and table_name in ('billing_batch','billing_batch_line','billing_adapter')
      and privilege_type in ('SELECT','INSERT','UPDATE','DELETE')),
  0, 'invariant 6 -: service_role holds no SELECT/INSERT/UPDATE/DELETE on any 0069 table '
     '— there is no transmission in this layer at all (D-034 clause 3)');
select diag('platform baseline (NOT 0069''s doing): service_role holds ' ||
  (select count(*)::text from information_schema.role_table_grants
    where table_schema = 'public' and grantee = 'service_role'
      and privilege_type = 'TRUNCATE') ||
  ' TRUNCATE grants across public, and a FOR EACH ROW forbid_mutation trigger does not '
  'fire on TRUNCATE. Out of scope for 0069; raised with the story.');
select is(
  (select count(*)::int from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'app'
      and p.proname in ('open_billing_batch','close_billing_batch','verify_billing_batch')
      and has_function_privilege('service_role', p.oid, 'execute')),
  0, 'invariant 6 -: and service_role may execute none of the three RPCs');
select is(
  (select count(*)::int from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'app'
      and p.proname in ('open_billing_batch','close_billing_batch','verify_billing_batch',
                        'seed_billing_adapters','guard_charge_not_frozen')
      and has_function_privilege('anon', p.oid, 'execute')),
  0, 'grant -: anon may execute nothing in this layer, ever');
select is(
  (select count(*)::int from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'app' and p.proname = 'seed_billing_adapters'
      and has_function_privilege('authenticated', p.oid, 'execute')),
  0, 'grant -: authenticated may not run the adapter seeder');

-- ═══ The permission keys shipped granted to somebody (the ST-238 lesson) ════
select isnt_empty($$
  select 1 from public.role_permission rp join public.role r on r.id = rp.role_id
   where rp.permission_key = 'billing.manage' and r.is_system
$$, 'perm +: billing.manage is granted to at least one system role, not orphaned');
select isnt_empty($$
  select 1 from public.role_permission rp join public.role r on r.id = rp.role_id
   where rp.permission_key = 'billing.amounts' and r.is_system
$$, 'perm +: billing.amounts is granted to at least one system role, not orphaned');
select is(
  (select count(*)::int from public.role_permission
    where permission_key = 'billing.submit'),
  0, 'perm -: billing.submit is granted to nobody (clause 1 does not transmit)');

-- ═══ D-034 clause 1 by CONCEPT: no money-movement value is representable ════
-- An enum value named cash on a batch satisfies a table-name refusal and defeats its
-- entire purpose. These make the refusal mechanical across all three tables.
select is(
  (select count(*)::int from information_schema.columns
    where table_schema = 'public'
      and table_name in ('billing_batch','billing_batch_line','billing_adapter')
      and column_name ~* ('(payment|remittance|receivable|aging|write_off|writeoff|refund'
                        || '|receipt|deposit|posting|ledger_account|trial_balance|balance'
                        || '|card|iban|routing|account_number)')),
  0, 'D-034 clause 1: no column on any 0069 table names a money-movement concept');
select is(
  (select count(*)::int
     from pg_constraint pc join pg_class c on c.oid = pc.conrelid
    where c.relname in ('billing_batch','billing_batch_line','billing_adapter')
      and pg_get_constraintdef(pc.oid) ~*
          ('(cash|payment|receipt|remittance|settle|posted|collection|write_off|writeoff'
           || '|refund|receivable|deposit)')),
  0, 'D-034 clause 1: and no CHECK admits a value that names one — `released` means a '
     'human took the artifact, not that anybody was paid');
select is(
  (select pg_get_constraintdef(pc.oid) from pg_constraint pc
     join pg_class c on c.oid = pc.conrelid
    where c.relname = 'billing_batch' and pc.conname = 'billing_batch_status_check'),
  'CHECK ((status = ANY (ARRAY[''open''::text, ''closed''::text, ''released''::text])))',
  'D-034 clause 1: `status` admits EXACTLY open, closed and released and nothing else — '
  'a value naming settlement, posting, remittance or collection may not be added to it, '
  'and pinning the whole constraint is how a fourth value fails this file');
reset role;
select throws_ok($$
  insert into public.billing_batch
    (tenant_id, payer_id, window_starts_on, window_ends_on, status, line_count,
     total_amount, content_sha256, closed_by, closed_at, created_by)
  select f.tenant_a, f.payer_a, '2026-09-01', '2026-09-30', 'settled', 1, 10.00,
         repeat('a', 64), '69690000-0000-0000-0000-0000000000b1', now(),
         '69690000-0000-0000-0000-0000000000b1'
    from pg_temp.batch_fixture f
$$, '23514', null,
  'D-034 clause 1 -: and a status that means money moved is UNREPRESENTABLE, not merely '
  'unused — ''released'' means a human took the artifact, not that anybody was paid');
select is(
  (select count(*)::int from public.billing_batch where status = 'released'),
  0, 'header (d): nothing in the corpus writes ''released'' — it is enumerated ahead of '
     'the migration that will earn it');
-- Condition 7: NO retention behaviour until V14 and V21 rule.
select is(
  (select count(*)::int from information_schema.columns
    where table_schema = 'public'
      and table_name in ('billing_batch','billing_batch_line','billing_adapter')
      and column_name ~* '(retain|retention|purge|expire|expires|delete_after|ttl|archiv)'),
  0, 'D-034 condition 7: no retention column ships on these tables — V14/V21 are unruled');
-- Clause 2: no Maryland specific may enter a schema, a migration, a seed or a fixture.
select is(
  (select count(*)::int from information_schema.columns
    where table_schema = 'public'
      and table_name in ('billing_batch','billing_batch_line','billing_adapter')
      and column_name ~* ('(isas|sandata|hhax|procedure_code|modifier|hcpcs|cpt|taxonomy'
                        || '|npi|837|835|segment_layout|filing)')),
  0, 'D-034 clause 2: no Maryland field name or transaction-set concept is in the schema');
select is(
  (select count(*)::int from public.billing_adapter
    where target <> 'none' or coalesce(state_code, '') <> ''),
  0, 'D-034 clause 2: no adapter row names a jurisdiction or a target — seeding ''isas'' '
     'would answer V10 from memory inside a migration');

-- ═══ Structural guards on the header — CHECKs, for every writer that exists ═
-- An OPEN batch is a window, a payer and a filter, and NOTHING ELSE.
select throws_ok($$
  insert into public.billing_batch
    (tenant_id, payer_id, window_starts_on, window_ends_on, status, line_count, created_by)
  select f.tenant_a, f.payer_a, '2026-06-01', '2026-06-30', 'open', 3,
         '69690000-0000-0000-0000-0000000000b1'
    from pg_temp.batch_fixture f
$$, '23514', null,
  'CHECK -: an OPEN batch carrying a line count is UNREPRESENTABLE — membership is '
  'computed at close (chk_billing_batch_open_has_no_artifact)');
-- A closed batch without a count, a total, a digest and an attributed closer is a batch
-- nobody assembled.
select throws_ok($$
  insert into public.billing_batch
    (tenant_id, payer_id, window_starts_on, window_ends_on, status, created_by)
  select f.tenant_a, f.payer_a, '2026-06-01', '2026-06-30', 'closed',
         '69690000-0000-0000-0000-0000000000b1'
    from pg_temp.batch_fixture f
$$, '23514', null,
  'CHECK -: a CLOSED batch with no artifact is UNREPRESENTABLE '
  '(chk_billing_batch_closed_has_artifact)');
select throws_ok($$
  insert into public.billing_batch
    (tenant_id, payer_id, window_starts_on, window_ends_on, status, line_count,
     total_amount, content_sha256, closed_by, closed_at, created_by)
  select f.tenant_a, f.payer_a, '2026-06-01', '2026-06-30', 'closed', 1, 10.00,
         'not-a-sha', '69690000-0000-0000-0000-0000000000b1', now(),
         '69690000-0000-0000-0000-0000000000b1'
    from pg_temp.batch_fixture f
$$, '23514', null,
  'CHECK -: a digest that is not 64 lowercase hex characters is UNREPRESENTABLE '
  '(chk_billing_batch_hash)');
select throws_ok($$
  insert into public.billing_batch
    (tenant_id, payer_id, window_starts_on, window_ends_on, created_by)
  select f.tenant_a, f.payer_a, '2026-06-30', '2026-06-01',
         '69690000-0000-0000-0000-0000000000b1'
    from pg_temp.batch_fixture f
$$, '23514', null,
  'CHECK -: an inverted window is UNREPRESENTABLE — it would silently assemble nothing');

-- ═══ billing_adapter: the switch wired to nothing ═══════════════════════════
select is(
  (select count(*)::int from public.billing_adapter
    where tenant_id = '69690000-0000-0000-0000-00000000000a'),
  1, 'seed +: exactly one adapter row per tenant, minted by app.seed_billing_adapters');
select results_eq($$
  select target, mode, enabled, state_code, config
    from public.billing_adapter
   where tenant_id = '69690000-0000-0000-0000-00000000000a'
$$, $$
  values ('none'::text, 'disabled'::text, false, null::text, '{}'::jsonb)
$$, 'seed +: the seeded posture is target=none, mode=disabled, enabled=false, no '
    'jurisdiction and empty config — nothing leaves the building');
select is(
  (select count(*)::int from public.billing_adapter where enabled or mode <> 'disabled'),
  0, 'posture -: no adapter row anywhere in this database is enabled or out of disabled '
     'mode, including the ones the migration seeded for the existing tenants');
-- DN-0069b's deliberate consequence: enabled=true is UNREPRESENTABLE outright, because
-- `mode` admits only 'disabled' and chk_billing_adapter_enabled_mode forbids the pair.
select throws_ok($$
  update public.billing_adapter set enabled = true
   where tenant_id = '69690000-0000-0000-0000-00000000000a'
$$, '23514', null,
  'CHECK -: enabling the adapter is UNREPRESENTABLE — "nothing leaves the building" is a '
  'fact the constraint layer enforces, not a seed value one UPDATE could change');
select throws_ok($$
  update public.billing_adapter set mode = 'live'
   where tenant_id = '69690000-0000-0000-0000-00000000000a'
$$, '23514', null,
  'CHECK -: and widening the mode is UNREPRESENTABLE too — the vocabulary IS the open '
  'question clause 2 holds (V10/V17/D-Q16)');
select throws_ok($$
  update public.billing_adapter set target = 'isas'
   where tenant_id = '69690000-0000-0000-0000-00000000000a'
$$, '23514', null,
  'CHECK -: and a Maryland system name cannot enter the target column at all');
select throws_ok($$
  update public.billing_adapter set config = '{"api_key":"sk-not-a-real-key"}'::jsonb
   where tenant_id = '69690000-0000-0000-0000-00000000000a'
$$, '23514', null,
  'CHECK -: a clearinghouse credential in a config column is UNREPRESENTABLE, not '
  'discouraged (chk_billing_adapter_config_non_secret)');
select throws_ok($$
  update public.billing_adapter set config = '{"client_secret":"x"}'::jsonb
   where tenant_id = '69690000-0000-0000-0000-00000000000a'
$$, '23514', null,
  'CHECK -: and the same for client_secret — the guard is a set, not one key name');
select lives_ok($$
  update public.billing_adapter set config = '{"endpoint_label":"none"}'::jsonb
   where tenant_id = '69690000-0000-0000-0000-00000000000a'
$$, 'CHECK +: a non-secret config key is accepted — the guard refuses credentials, not '
    'configuration');
select throws_ok($$
  delete from public.billing_adapter
   where tenant_id = '69690000-0000-0000-0000-00000000000a'
$$, 'P0001', null,
  'no_delete -: adapter configuration is never destroyed; posture changes in place');
-- Undo the fixture's config probe so the canary below scans the shipped shape.
update public.billing_adapter set config = '{}'::jsonb
 where tenant_id = '69690000-0000-0000-0000-00000000000a';

-- ═══ The header/line split, asserted in the CATALOG before it is asserted in
--     behaviour — so the claim survives a policy rewrite that happens to keep
--     this fixture passing ═════════════════════════════════════════════════
select is(
  (select count(*)::int from pg_policies
    where schemaname = 'public' and tablename = 'billing_batch'
      and coalesce(qual, '') ~ 'is_aal2'),
  0, 'split: NO policy on the header names app.is_aal2() — a payer, two dates, a count, a '
     'total and a digest name no client, and AAL2 is not a general hardening dial '
     '(the 0018:88 posture)');
select ok(
  (select bool_and(coalesce(qual, '') ~ 'is_aal2') from pg_policies
    where schemaname = 'public' and tablename = 'billing_batch_line'),
  'split: EVERY policy on the line names app.is_aal2() — the line names a client '
  '(invariant 3)');
select ok(
  (select bool_and(coalesce(qual, '') ~ 'current_tenant_id') from pg_policies
    where schemaname = 'public'
      and tablename in ('billing_batch','billing_batch_line','billing_adapter')),
  'split: and every policy on all three is tenant-scoped');
select is(
  (select count(*)::int from pg_policies
    where schemaname = 'public'
      and tablename in ('billing_batch','billing_batch_line','billing_adapter')
      and coalesce(qual, '') ~ 'billing\.read'),
  0, 'DN-0069c: no policy admits `billing.read` — this is the contradiction with D-034 '
     '§5.1 the migration declares out loud, and the test pins the CODE');
-- The header column that causes the contradiction really is on the header.
select ok(
  exists (select 1 from information_schema.columns
           where table_schema = 'public' and table_name = 'billing_batch'
             and column_name = 'total_amount'),
  'DN-0069c: and `total_amount` really is a column on the header — RLS gates rows, not '
  'columns, so a `billing.read` policy here would hand out billed revenue per payer');
-- The header names no client, no caregiver and no visit. That is the whole basis of the
-- no-AAL2 decision, so it is asserted rather than assumed.
select is(
  (select count(*)::int from information_schema.columns
    where table_schema = 'public' and table_name = 'billing_batch'
      and column_name ~* '(client|caregiver|visit|patient|charge)'),
  0, 'split: the header carries no client, caregiver, visit or charge column — the '
     'premise of its no-AAL2 gate, checked instead of trusted');
select ok(
  exists (select 1 from information_schema.columns
           where table_schema = 'public' and table_name = 'billing_batch_line'
             and column_name = 'client_id'),
  'split: while the line does name the client — which is why AAL2 lives there');

-- ═══ Append-only, in BOTH directions, and the difference between the two ════
-- billing_batch_line is [AO]: update AND delete both refused.
-- billing_batch and billing_adapter are no_delete: the status moves in place.
select is(
  (select count(*)::int from pg_trigger
    where tgrelid = 'public.billing_batch_line'::regclass and not tgisinternal
      and pg_get_triggerdef(oid) ~* 'before (update or delete|delete or update)'
      and pg_get_triggerdef(oid) ~ 'app\.forbid_mutation'),
  1, 'D-019: billing_batch_line carries a BEFORE UPDATE OR DELETE forbid_mutation guard '
     '— the literal scripts/check-matrix.sh greps to classify a table append_only');
select is(
  (select count(*)::int from pg_trigger
    where tgrelid in ('public.billing_batch'::regclass,
                      'public.billing_adapter'::regclass)
      and not tgisinternal
      and pg_get_triggerdef(oid) ~* 'before (update or delete|delete or update)'),
  0, 'D-019: and neither billing_batch nor billing_adapter does — the manifest must not '
     'be able to lie about immutability in EITHER direction');
select is(
  (select count(*)::int from pg_trigger
    where tgrelid in ('public.billing_batch'::regclass,
                      'public.billing_adapter'::regclass)
      and not tgisinternal
      and pg_get_triggerdef(oid) ~* 'before delete on'
      and pg_get_triggerdef(oid) ~ 'app\.forbid_mutation'),
  2, 'D-019: they carry a BEFORE DELETE guard instead — no_delete, not [AO]');

-- ═══ The RPC lifecycle ══════════════════════════════════════════════════════
-- Refusals first, so a later green does not depend on an ungated door.
select pg_temp.login('69690000-0000-0000-0000-0000000000b1', 'aal1');
select throws_ok($$
  select app.open_billing_batch('69690000-0000-0000-0000-0000000009a0',
                                '2026-06-01', '2026-06-30')
$$, '42501', null,
  'RPC -: an AAL1 session cannot open a batch — a money-desk write demands a verified '
  'session whatever the row contains (the 0050:973-977 posture)');
reset role;
select pg_temp.login('69690000-0000-0000-0000-0000000000ad', 'aal2');
select throws_ok($$
  select app.open_billing_batch('69690000-0000-0000-0000-0000000009a0',
                                '2026-06-01', '2026-06-30')
$$, '42501', null,
  'RPC -: an approver holding visit.approve and no billing key cannot open a batch');
reset role;
select pg_temp.login('69690000-0000-0000-0000-0000000000cd', 'aal2');
select throws_ok($$
  select app.open_billing_batch('69690000-0000-0000-0000-0000000009a0',
                                '2026-06-01', '2026-06-30')
$$, '42501', null,
  'RPC -: nor a principal holding only billing.read — opening a batch is billing.manage');

reset role;
select pg_temp.login('69690000-0000-0000-0000-0000000000b1', 'aal2');
select throws_ok($$
  select app.open_billing_batch('69690000-0000-0000-0000-0000000009a0',
                                '2026-06-30', '2026-06-01')
$$, 'P0001', null, 'RPC -: an inverted window is refused before the constraint layer '
                   'has to catch it (CAREOS_BAD_WINDOW)');
select throws_ok($$
  select app.open_billing_batch('69690000-0000-0000-0000-0000000009b0',
                                '2026-06-01', '2026-06-30')
$$, 'P0001', null, 'RPC -: a payer belonging to another tenant is CAREOS_NOT_FOUND');

insert into pg_temp.r (k, v) select 'open1',
  app.open_billing_batch('69690000-0000-0000-0000-0000000009a0',
                         '2026-06-01', '2026-06-30');
insert into pg_temp.b (k, id)
  select 'batch1', (v ->> 'batch_id')::uuid from pg_temp.r where k = 'open1';
select is((select (v ->> 'unchanged')::boolean from pg_temp.r where k = 'open1'),
  false, 'open +: the first open for this payer creates a batch');
select is((select (v ->> 'status') from pg_temp.r where k = 'open1'),
  'open', 'open +: and it is open');
select is(
  (select count(*)::int from public.billing_batch b join pg_temp.b t on t.id = b.id
    where t.k = 'batch1' and b.line_count is null and b.total_amount is null
      and b.content_sha256 is null and b.closed_by is null and b.closed_at is null),
  1, 'open +: an open batch has NO lines, no count, no total and no digest — there is no '
     'state in which a partially accumulated batch exists to be reasoned about');
select is(
  (select count(*)::int from public.billing_batch_line l join pg_temp.b t on t.id = l.batch_id
    where t.k = 'batch1'),
  0, 'open +: and no rows on the line table either');

-- Idempotency is a RETURN VALUE, never an error (DN-0069a as behaviour).
insert into pg_temp.r (k, v) select 'open1b',
  app.open_billing_batch('69690000-0000-0000-0000-0000000009a0',
                         '2026-06-05', '2026-06-25');
select is((select (v ->> 'unchanged')::boolean from pg_temp.r where k = 'open1b'),
  true, 'open +: asking for a second open batch for this payer returns the one already '
        'open, rather than colliding with uq_billing_batch_open');
select is(
  (select (v ->> 'batch_id')::uuid from pg_temp.r where k = 'open1b'),
  (select id from pg_temp.b where k = 'batch1'),
  'open +: and it is the same batch');
select is((select (v ->> 'window_starts_on') from pg_temp.r where k = 'open1b'),
  '2026-06-01', 'open +: the window it actually got is returned, not the window it asked '
                'for — a caller that wanted a different one can see the difference');
reset role;
select throws_ok($$
  insert into public.billing_batch
    (tenant_id, payer_id, window_starts_on, window_ends_on, created_by)
  select f.tenant_a, f.payer_a, '2026-08-01', '2026-08-31',
         '69690000-0000-0000-0000-0000000000b1'
    from pg_temp.batch_fixture f
$$, '23505', null,
  'DN-0069a -: two coordinators cannot open competing batches for the same payer — '
  'uq_billing_batch_open refuses the second, so nothing races for the same charges');

-- ── The close: select, freeze, canonicalise, hash, in ONE transaction ──────
select pg_temp.login('69690000-0000-0000-0000-0000000000b1', 'aal2');
select throws_ok($$
  select app.verify_billing_batch(t.id) from pg_temp.b t where t.k = 'batch1'
$$, 'P0001', null,
  'verify -: an open batch has no lines and no fingerprint to check (CAREOS_BAD_STATE)');

insert into pg_temp.r (k, v)
  select 'close1', app.close_billing_batch(t.id) from pg_temp.b t where t.k = 'batch1';
select is((select (v ->> 'unchanged')::boolean from pg_temp.r where k = 'close1'),
  false, 'close +: the first close does the work');
select is((select (v ->> 'status') from pg_temp.r where k = 'close1'),
  'closed', 'close +: and the batch is closed');
select is((select (v ->> 'line_count')::int from pg_temp.r where k = 'close1'),
  3, 'close +: exactly three charges qualified — in-window, this payer, head of chain, '
     'kind=charge and not already batched');
select is((select (v ->> 'total_amount') from pg_temp.r where k = 'close1'),
  '95.00', 'close +: the total is 47.50 + 23.75 + 23.75 = 95.00, a sum over numeric and '
           'never a model (invariant 13)');
select is(jsonb_typeof((select v -> 'total_amount' from pg_temp.r where k = 'close1')),
  'string', 'wire +: the total crosses as a decimal string, never a JavaScript number');

-- Each exclusion clause, named and checked. A regression that drops one shows up here.
select is(
  (select count(*)::int from public.billing_batch_line l
     join pg_temp.b t on t.id = l.batch_id
    where t.k = 'batch1'
      and l.charge_id = '69690000-0000-0000-0000-00000000f003'),
  0, 'close -: the 2026-07-15 charge is out of the window and did not travel — the window '
     'is measured on the APPROVER''s work_date, not on a clock reading');
select is(
  (select count(*)::int from public.billing_batch_line l
     join pg_temp.b t on t.id = l.batch_id
    where t.k = 'batch1'
      and l.charge_id in ('69690000-0000-0000-0000-00000000f004',
                          '69690000-0000-0000-0000-00000000f005')),
  0, 'close -: a reversed visit falls out ENTIRELY — the antecedent is superseded and the '
     'reversal is kind=reversal, so no payer receives a $0.00 line to interpret');
select is(
  (select count(*)::int from public.billing_batch_line l
     join pg_temp.b t on t.id = l.batch_id
    where t.k = 'batch1'
      and l.charge_id = '69690000-0000-0000-0000-00000000f006'),
  0, 'close -: a superseded charge is an assertion we replaced, and billing it would bill '
     'an amount we already corrected');
select is(
  (select count(*)::int from public.billing_batch_line l
     join pg_temp.b t on t.id = l.batch_id
    where t.k = 'batch1'
      and l.charge_id = '69690000-0000-0000-0000-00000000f007'),
  1, 'close +: while the correction that REPLACED it is the row that travels');
select is(
  (select count(*)::int from public.billing_batch_line l
     join pg_temp.b t on t.id = l.batch_id
    where t.k = 'batch1'
      and l.charge_id = '69690000-0000-0000-0000-00000000f008'),
  0, 'close -: a charge for a different payer is not in this payer''s batch — a mixed '
     'total would be a number with no recipient');

-- The projection: axis 5 advances, the scheduling token does not (D-024).
-- `reset role` first: the billing desk holds no schedule key, so under RLS it reads ZERO
-- visits and every count below would be 0 for a reason that has nothing to do with the
-- projection. The claim here is about what close_billing_batch WROTE, so it is read
-- without a policy in the way.
reset role;
select is(
  (select count(*)::int from public.visit
    where id in ('69690000-0000-0000-0000-00000000b001',
                 '69690000-0000-0000-0000-00000000b002',
                 '69690000-0000-0000-0000-00000000b005')
      and billing_status = 'batched'),
  3, 'projection +: the fifth axis moved to batched for every visit in the batch (D-024)');
select is(
  (select count(*)::int from public.visit
    where id in ('69690000-0000-0000-0000-00000000b003',
                 '69690000-0000-0000-0000-00000000b006')
      and billing_status = 'charged'),
  2, 'projection +: and stayed put for the visits that were never in it');
select is(
  (select max(row_version)::int from public.visit
    where tenant_id = '69690000-0000-0000-0000-00000000000a'),
  1, 'projection +: visit.row_version is UNCHANGED — a back-office projection must not '
     'manufacture keep-both conflicts for schedulers who changed nothing');
select pg_temp.login('69690000-0000-0000-0000-0000000000b1', 'aal2');

-- ── THE DIGEST: stable, and it actually covers the content ────────────────
insert into pg_temp.r (k, v)
  select 'verify1', app.verify_billing_batch(t.id) from pg_temp.b t where t.k = 'batch1';
select is((select (v ->> 'unchanged')::boolean from pg_temp.r where k = 'verify1'),
  true, 'digest +: verify recomputes the hash over the STORED lines and finds the frozen '
        'set byte-for-byte what it was at close');
select is(
  (select v ->> 'content_sha256' from pg_temp.r where k = 'verify1'),
  (select v ->> 'content_sha256' from pg_temp.r where k = 'close1'),
  'digest +: and §8''s serialisation and §9''s are the same serialisation — the two never '
  'drift, because this assertion pins them together');
select is(
  (select b.content_sha256 from public.billing_batch b join pg_temp.b t on t.id = b.id
    where t.k = 'batch1'),
  (select v ->> 'content_sha256' from pg_temp.r where k = 'close1'),
  'digest +: the digest on disk is the digest the close returned');
-- Stability across re-reads THROUGH THE PRODUCTION PATH: verify recomputes the whole
-- canonical form and the hash from scratch every call, so a second call agreeing with the
-- first is a statement about the serialisation being deterministic, not a tautology.
insert into pg_temp.r (k, v)
  select 'verify1b', app.verify_billing_batch(t.id) from pg_temp.b t where t.k = 'batch1';
select is(
  (select v ->> 'content_sha256' from pg_temp.r where k = 'verify1b'),
  (select v ->> 'content_sha256' from pg_temp.r where k = 'verify1'),
  'digest +: recomputing it a second time produces the same 64 hex characters — the '
  'canonical form pins the SCALE with explicit numeric casts, so it does not depend on '
  'the platform''s number printer or on the order the planner emitted the rows');
-- Closing a closed batch returns the artifact that already exists and does NOT recompute.
insert into pg_temp.r (k, v)
  select 'close1b', app.close_billing_batch(t.id) from pg_temp.b t where t.k = 'batch1';
select is((select (v ->> 'unchanged')::boolean from pg_temp.r where k = 'close1b'),
  true, 'close +: closing a closed batch is unchanged:true, never an error');
select is(
  (select v ->> 'content_sha256' from pg_temp.r where k = 'close1b'),
  (select v ->> 'content_sha256' from pg_temp.r where k = 'close1'),
  'close +: and the digest it returns is the one it already had — a closed batch is not '
  're-derived from a ledger that has since moved');
select is(
  (select count(*)::int from public.billing_batch_line l join pg_temp.b t on t.id = l.batch_id
    where t.k = 'batch1'),
  3, 'close +: and the second close appended nothing');

-- THE HALF THAT MAKES THIS A TEST RATHER THAN DECORATION. pg_temp.canonical is an
-- INDEPENDENT restatement of §8's serialisation. If app.close_billing_batch ever stopped
-- covering the amount, the charge, the client or the date, the equality below would fail.
select is(
  (select pg_temp.sha(pg_temp.canonical(t.id)) from pg_temp.b t where t.k = 'batch1'),
  (select v ->> 'content_sha256' from pg_temp.r where k = 'close1'),
  'digest +: the stored digest is exactly SHA-256 over charge|client|service_date|units|'
  'amount for every line, ordered by (client, service_date, charge)');
-- ... and the sensitivity, in four directions. One cent, one charge, one date, one client.
select isnt(
  (select pg_temp.sha(replace(pg_temp.canonical(t.id), 'amount=47.50', 'amount=47.51'))
     from pg_temp.b t where t.k = 'batch1'),
  (select v ->> 'content_sha256' from pg_temp.r where k = 'close1'),
  'digest +: ONE CENT on ONE line changes the digest — the fingerprint covers the money, '
  'not merely the row count');
select isnt(
  (select pg_temp.sha(replace(pg_temp.canonical(t.id), 'units=2.0000', 'units=3.0000'))
     from pg_temp.b t where t.k = 'batch1'),
  (select v ->> 'content_sha256' from pg_temp.r where k = 'close1'),
  'digest +: and one unit does too');
select isnt(
  (select pg_temp.sha(replace(pg_temp.canonical(t.id),
                              '69690000-0000-0000-0000-00000000f001',
                              '69690000-0000-0000-0000-00000000f003'))
     from pg_temp.b t where t.k = 'batch1'),
  (select v ->> 'content_sha256' from pg_temp.r where k = 'close1'),
  'DN-0069e +: and swapping the charge behind a line changes it — the digest covers '
  'charge_id, because a line is 1:1 with a charge and the charge IS what the line asserts');
select isnt(
  (select pg_temp.sha(replace(pg_temp.canonical(t.id),
                              'service_date=2026-06-01', 'service_date=2026-06-08'))
     from pg_temp.b t where t.k = 'batch1'),
  (select v ->> 'content_sha256' from pg_temp.r where k = 'close1'),
  'digest +: and moving a service date changes it');
-- The canonical form really does contain what those probes perturbed, so none of the four
-- can pass by rewriting nothing.
select ok(
  (select pg_temp.canonical(t.id) from pg_temp.b t where t.k = 'batch1')
    like '%amount=47.50%',
  'digest +: (and the canonical form really does carry amount=47.50, so the probes above '
  'perturbed something real)');
select ok(
  (select pg_temp.canonical(t.id) from pg_temp.b t where t.k = 'batch1')
    like '%charge=69690000-0000-0000-0000-00000000f001%',
  'digest +: (and the charge id too)');
-- Ordering is by CONTENT, not by insertion: Alpha/06-01, Alpha/06-03, Bravo/06-02.
select is(
  (select array_agg(x order by ord) from (
     select row_number() over () as ord,
            split_part(split_part(x, '|service_date=', 2), '|', 1) as x
       from unnest(string_to_array(
              (select pg_temp.canonical(t.id) from pg_temp.b t where t.k = 'batch1'),
              E'\n')) as x) s),
  array['2026-06-01','2026-06-03','2026-06-02'],
  'digest +: the rows are ordered by (client, service_date, charge) and NOT by insertion '
  'or by the order the planner happened to emit — Bravo''s 06-02 sorts last');

-- ═══ A post-close correction does not mutate the closed batch ═══════════════
-- Snapshot the header, attempt the correction, compare byte for byte.
reset role;
create table pg_temp.snap as
  select b.* from public.billing_batch b join pg_temp.b t on t.id = b.id
   where t.k = 'batch1';
grant select on pg_temp.snap to public;
select throws_ok($$
  insert into public.billable_charge
    (tenant_id, segment_id, visit_id, caregiver_id, client_id, kind, payer_id,
     authorization_line_id, policy_id, policy_version_no, resolved_rate, approved_minutes,
     unit_grain, minutes_per_unit, unit_rounding, units, amount, basis, supersedes_id,
     change_reason, created_by) values
    ('69690000-0000-0000-0000-00000000000a',
     '69690000-0000-0000-0000-000000005008', '69690000-0000-0000-0000-00000000b001',
     '69690000-0000-0000-0000-0000000000c1', '69690000-0000-0000-0000-00000000c001',
     'charge', '69690000-0000-0000-0000-0000000009a0',
     '69690000-0000-0000-0000-00000000010e', '69690000-0000-0000-0000-0000000000b0',
     1, 23.75, 180, 'hour', 60, 'floor', 3, 71.25, '{"rung":"tenant"}'::jsonb,
     '69690000-0000-0000-0000-00000000f001',
     'CANARY-REASON the approver re-decided the minutes',
     '69690000-0000-0000-0000-0000000000b1')
$$, 'P0001', null,
  'CAREOS_CHARGE_FROZEN -: a charge inside a CLOSED batch cannot be superseded — a closed '
  'batch is a record of what left the building and is never rewritten');
select is(
  (select count(*)::int from public.billing_batch b join pg_temp.b t on t.id = b.id
     join pg_temp.snap s on s.id = b.id
    where t.k = 'batch1' and b.* is not distinct from s.*),
  1, 'frozen +: and the closed batch header is byte-for-byte what it was — status, count, '
     'total, digest, closer, closed_at, row_version, all untouched');
select is(
  (select count(*)::int from public.billing_batch_line l join pg_temp.b t on t.id = l.batch_id
    where t.k = 'batch1'),
  3, 'frozen +: and its line set is still exactly the three rows it froze');

-- ── AND A REVERSAL IS FROZEN TOO, WHICH IS THE FULL SEVERITY ──────────────
-- The block above probes a correction. A reversal is the other way a charge is withdrawn,
-- and the guard keys on `supersedes_id` rather than on `kind`, so it refuses that as well:
-- a charge inside a closed batch cannot be corrected, reversed or restated by ANY path in
-- the product. That is the honest scope of the gap and it is asserted rather than left to
-- be discovered.
select throws_like($$
  insert into public.billable_charge
    (tenant_id, segment_id, visit_id, caregiver_id, client_id, kind, payer_id,
     authorization_line_id, policy_id, policy_version_no, resolved_rate, approved_minutes,
     unit_grain, minutes_per_unit, unit_rounding, units, amount, basis, supersedes_id,
     change_reason, created_by) values
    ('69690000-0000-0000-0000-00000000000a',
     '69690000-0000-0000-0000-000000005001', '69690000-0000-0000-0000-00000000b001',
     '69690000-0000-0000-0000-0000000000c1', '69690000-0000-0000-0000-00000000c001',
     'reversal', '69690000-0000-0000-0000-0000000009a0',
     '69690000-0000-0000-0000-00000000010e', '69690000-0000-0000-0000-0000000000b0',
     1, 23.75, 180, 'hour', 60, 'floor', 0, 0, '{"rung":"tenant"}'::jsonb,
     '69690000-0000-0000-0000-00000000f001',
     'CANARY-REASON withdrawn after the batch closed',
     '69690000-0000-0000-0000-0000000000b1')
$$, '%CAREOS_CHARGE_FROZEN%',
  'frozen -: a REVERSAL of a frozen charge is refused too — the guard keys on '
  'supersedes_id, not on kind, so a closed batch freezes the whole chain');

-- ── THE CONTRADICTION THIS FILE USED TO REPORT, NOW RESOLVED AND PINNED ───
-- What this block asserted before: 0069 §6 did not merely refuse the supersede, it
-- INSTRUCTED a replacement — "record the correction as a new charge so it lands in a later
-- batch" — and the header called the correction "REDIRECTED: supersede nothing". That row
-- is a second CHAIN ROOT for the same visit and authorisation line, and the assertion
-- failed, honestly, naming DN-0067b's uq_billable_charge_live_visit_line as the index that
-- refused it and asking the decision log which of two ratified notes gives way.
--
-- REPRODUCING IT ANSWERED IT, AND THE ANSWER WAS NOT THE ONE THE QUESTION ASSUMED. Retiring
-- DN-0067b does not make the redirect reachable: with that index dropped, a redirect that
-- reuses the frozen charge's OWN segment — the ordinary case, where a rate was wrong and
-- nobody re-approved anything — is refused by `uq_billable_charge_live`, which is D-034
-- §4.3 VERBATIM. The redirect collides with the ratified duplicate-charge control itself.
-- And it double-counts: D-034 §4.4 defines what is owed as sum(amount) over head-of-chain
-- non-reversal charges, and two live heads on one visit count that visit twice. So the
-- instruction is the loser, not the index, and 0069 §6 now says what is actually true.
--
-- The two probes below pin BOTH halves of that finding, so a future reader cannot conclude
-- from one index name that dropping it would have been the fix.
select throws_ok($$
  insert into public.billable_charge
    (tenant_id, segment_id, visit_id, caregiver_id, client_id, kind, payer_id,
     authorization_line_id, policy_id, policy_version_no, resolved_rate, approved_minutes,
     unit_grain, minutes_per_unit, unit_rounding, units, amount, basis, created_by) values
    ('69690000-0000-0000-0000-00000000000a',
     '69690000-0000-0000-0000-000000005001', '69690000-0000-0000-0000-00000000b001',
     '69690000-0000-0000-0000-0000000000c1', '69690000-0000-0000-0000-00000000c001',
     'charge', '69690000-0000-0000-0000-0000000009a0',
     '69690000-0000-0000-0000-00000000010e', '69690000-0000-0000-0000-0000000000b0',
     1, 23.75, 180, 'hour', 60, 'floor', 3, 71.25, '{"rung":"tenant"}'::jsonb,
     '69690000-0000-0000-0000-0000000000b1')
$$, '23505', null,
  'frozen -: the redirect on the frozen charge''s OWN segment is refused by '
  'uq_billable_charge_live — D-034 §4.3 verbatim, so this is the RATIFIED control saying '
  'no, not an index one lane added');
select throws_ok($$
  insert into public.billable_charge
    (tenant_id, segment_id, visit_id, caregiver_id, client_id, kind, payer_id,
     authorization_line_id, policy_id, policy_version_no, resolved_rate, approved_minutes,
     unit_grain, minutes_per_unit, unit_rounding, units, amount, basis, created_by) values
    ('69690000-0000-0000-0000-00000000000a',
     '69690000-0000-0000-0000-000000005008', '69690000-0000-0000-0000-00000000b001',
     '69690000-0000-0000-0000-0000000000c1', '69690000-0000-0000-0000-00000000c001',
     'charge', '69690000-0000-0000-0000-0000000009a0',
     '69690000-0000-0000-0000-00000000010e', '69690000-0000-0000-0000-0000000000b0',
     1, 23.75, 180, 'hour', 60, 'floor', 3, 71.25, '{"rung":"tenant"}'::jsonb,
     '69690000-0000-0000-0000-0000000000b1')
$$, '23505', null,
  'frozen -: and on a re-approved segment it is refused by '
  'uq_billable_charge_live_visit_line (DN-0067b) — both roads to a second live head are '
  'closed, which is what makes the correction path a DECISION and not a patch');
-- And the message no longer sends an operator down the road that is closed. This is the
-- assertion that would fail if anyone restored the old instruction.
select throws_like($$
  insert into public.billable_charge
    (tenant_id, segment_id, visit_id, caregiver_id, client_id, kind, payer_id,
     authorization_line_id, policy_id, policy_version_no, resolved_rate, approved_minutes,
     unit_grain, minutes_per_unit, unit_rounding, units, amount, basis, supersedes_id,
     change_reason, created_by) values
    ('69690000-0000-0000-0000-00000000000a',
     '69690000-0000-0000-0000-000000005008', '69690000-0000-0000-0000-00000000b001',
     '69690000-0000-0000-0000-0000000000c1', '69690000-0000-0000-0000-00000000c001',
     'charge', '69690000-0000-0000-0000-0000000009a0',
     '69690000-0000-0000-0000-00000000010e', '69690000-0000-0000-0000-0000000000b0',
     1, 23.75, 180, 'hour', 60, 'floor', 3, 71.25, '{"rung":"tenant"}'::jsonb,
     '69690000-0000-0000-0000-00000000f001',
     'CANARY-REASON the approver re-decided the minutes',
     '69690000-0000-0000-0000-0000000000b1')
$$, '%and that path is not built%',
  'frozen -: and CAREOS_CHARGE_FROZEN no longer instructs the redirect the schema '
  'refuses — it names what cannot be done and says nothing has been sent');
-- The expectation this block used to carry, kept as a comment so the history is legible:
--   lives_ok(<a second live chain root>), described as
--   "KNOWN DEFECT (0067 DN-0067b vs 0069 §6): the redirect 0069's CAREOS_CHARGE_FROZEN
--    message instructs — a new charge on the same visit and authorisation, superseding
--    nothing — collides with uq_billable_charge_live_visit_line. The correction path the
--    migration documents is unreachable for the ordinary case; the decision log must say
--    which of the two ratified notes gives way."
-- It was right that a decision was needed and wrong about what the decision was between.
-- The probes above replace it: both indexes refuse, the ratified one included, so the
-- decision is not "which index gives way" but "what does a post-close correction MEAN" —
-- which is a credit against an already-asserted figure, and that is a founder ruling on
-- where clause 1's boundary sits, not a schema choice.

-- The correction the shipped schema DOES admit, so the rest of 0069's claims can still be
-- established: the same work, redirected onto the second authorisation line — the split
-- DN-0067b says its index "deliberately allows". Its service date is 2026-06-01, inside a
-- window that is already closed, which is exactly why DN-0069a refuses payroll_period's
-- unique-window key.
insert into public.billable_charge
  (id, tenant_id, segment_id, visit_id, caregiver_id, client_id, kind, payer_id,
   authorization_line_id, policy_id, policy_version_no, resolved_rate, approved_minutes,
   unit_grain, minutes_per_unit, unit_rounding, units, amount, basis, created_by) values
  ('69690000-0000-0000-0000-00000000f009', '69690000-0000-0000-0000-00000000000a',
   '69690000-0000-0000-0000-000000005008', '69690000-0000-0000-0000-00000000b001',
   '69690000-0000-0000-0000-0000000000c1', '69690000-0000-0000-0000-00000000c001',
   'charge', '69690000-0000-0000-0000-0000000009a0',
   '69690000-0000-0000-0000-00000000010f', '69690000-0000-0000-0000-0000000000b0',
   1, 23.75, 180, 'hour', 60, 'floor', 3, 71.25, '{"rung":"tenant"}'::jsonb,
   '69690000-0000-0000-0000-0000000000b1');

select pg_temp.login('69690000-0000-0000-0000-0000000000b1', 'aal2');
insert into pg_temp.r (k, v) select 'open2',
  app.open_billing_batch('69690000-0000-0000-0000-0000000009a0',
                         '2026-06-01', '2026-06-30');
insert into pg_temp.b (k, id)
  select 'batch2', (v ->> 'batch_id')::uuid from pg_temp.r where k = 'open2';
select is((select (v ->> 'unchanged')::boolean from pg_temp.r where k = 'open2'),
  false, 'DN-0069a +: a SECOND batch over the SAME window opens once the first is closed '
         '— overlapping closed windows are not merely permitted, they are the mechanism');
insert into pg_temp.r (k, v)
  select 'close2', app.close_billing_batch(t.id) from pg_temp.b t where t.k = 'batch2';
select is((select (v ->> 'line_count')::int from pg_temp.r where k = 'close2'),
  1, 'DN-0069a +: and it holds exactly the correction — every charge already in a line is '
     'excluded, so nothing is billed twice');
select is((select (v ->> 'total_amount') from pg_temp.r where k = 'close2'),
  '71.25', 'DN-0069a +: 3 units x 23.75 = 71.25');
select is(
  (select l.charge_id from public.billing_batch_line l join pg_temp.b t on t.id = l.batch_id
    where t.k = 'batch2'),
  '69690000-0000-0000-0000-00000000f009'::uuid,
  'D-034 §7.2 +: the correction landed in a LATER batch, over a window whose dates the '
  'first batch already covered');
select isnt(
  (select v ->> 'content_sha256' from pg_temp.r where k = 'close2'),
  (select v ->> 'content_sha256' from pg_temp.r where k = 'close1'),
  'digest +: two batches with different content have different digests');
select is(
  (select b.content_sha256 from public.billing_batch b join pg_temp.b t on t.id = b.id
    where t.k = 'batch1'),
  (select s.content_sha256 from pg_temp.snap s),
  'frozen +: and batch 1''s digest is untouched by everything batch 2 did');
select is(
  (select count(*)::int from public.billing_batch_line l
    where l.tenant_id = '69690000-0000-0000-0000-00000000000a'
      and l.charge_id = '69690000-0000-0000-0000-00000000f001'),
  1, 'D-034 §7.4 +: a charge lands in at most one batch, EVER '
     '(uq_billing_batch_line_charge)');

-- An empty window is not an artifact.
insert into pg_temp.r (k, v) select 'open3',
  app.open_billing_batch('69690000-0000-0000-0000-0000000009a1',
                         '2027-01-01', '2027-01-31');
insert into pg_temp.b (k, id)
  select 'batch3', (v ->> 'batch_id')::uuid from pg_temp.r where k = 'open3';
select throws_ok($$
  select app.close_billing_batch(t.id) from pg_temp.b t where t.k = 'batch3'
$$, 'P0001', null,
  'close -: a batch asserting nothing is refused (CAREOS_BATCH_EMPTY) — closing one would '
  'tell a surveyor that a window was billed when it was not');

-- ═══ Append-only behaviour, in BOTH directions ══════════════════════════════
reset role;
select throws_ok($$
  update public.billing_batch_line set amount = 1.00
   where tenant_id = '69690000-0000-0000-0000-00000000000a'
$$, 'P0001', null, 'AO -: a batch line cannot be UPDATEd, by anyone, ever');
select throws_ok($$
  delete from public.billing_batch_line
   where tenant_id = '69690000-0000-0000-0000-00000000000a'
$$, 'P0001', null, 'AO -: nor DELETEd — there is no removal path and no void column');
select throws_ok($$
  delete from public.billing_batch where tenant_id = '69690000-0000-0000-0000-00000000000a'
$$, 'P0001', null, 'no_delete -: a batch is never destroyed');
select lives_ok($$
  update public.billing_batch set updated_at = now()
   where id = (select id from pg_temp.b where k = 'batch2')
$$, 'no_delete +: but the header DOES accept an UPDATE — open → closed → released are '
    'transitions of ONE row, and that is the difference between no_delete and [AO]');

-- ═══ Access matrix ══════════════════════════════════════════════════════════
-- THE AAL ASYMMETRY, IN BOTH DIRECTIONS. Same principal, same session, one AAL apart.
select pg_temp.login('69690000-0000-0000-0000-0000000000b1', 'aal2');
select is(
  (select count(*)::int from public.billing_batch), 3,
  'RLS +: the billing desk at AAL2 reads its three batch headers');
select is(
  (select count(*)::int from public.billing_batch_line), 4,
  'RLS +: and all four lines');
reset role;
select pg_temp.login('69690000-0000-0000-0000-0000000000b1', 'aal1');
select is(
  (select count(*)::int from public.billing_batch), 3,
  'split +: THE SAME desk at AAL1 still reads the headers — a payer, two dates, a count, '
  'a total and a digest name no client, so an operator can open the batches list at 6am '
  'without an MFA prompt');
select is(
  (select count(*)::int from public.billing_batch_line), 0,
  'split -: and sees ZERO lines — the row that names a client still demands a verified '
  'session (invariant 3)');
select throws_ok($$
  select app.verify_billing_batch(t.id) from pg_temp.b t where t.k = 'batch1'
$$, '42501', null,
  'split -: and cannot verify either — code that reads PHI rows runs in a verified '
  'session, whatever its return value happens to carry');

reset role;
select pg_temp.login('69690000-0000-0000-0000-0000000000e6', 'aal2');
select is(
  (select count(*)::int from public.billing_batch), 3,
  'RLS +: billing.manage alone opens the header — the shipped policy is `billing.amounts '
  'OR billing.manage`, which the §1 prose shortens to "billing.amounts"');
reset role;
select pg_temp.login('69690000-0000-0000-0000-0000000000cd', 'aal2');
select is(
  (select count(*)::int from public.billing_batch), 0,
  'DN-0069c -: a principal holding ONLY billing.read sees ZERO headers. D-034 §5.1 lists '
  'batches under billing.read; the shipped policy does not honour that, deliberately and '
  'out loud, because total_amount is on this row and RLS gates rows, not columns');
select is(
  (select count(*)::int from public.billing_batch_line), 0,
  'DN-0069c -: and zero lines');
reset role;
select pg_temp.login('69690000-0000-0000-0000-0000000000ad', 'aal2');
select is(
  (select count(*)::int from public.billing_batch), 0,
  'RLS -: an approver holding visit.approve sees ZERO — approving hours is not the same '
  'job as assembling a bill for them');
reset role;
select pg_temp.login('69690000-0000-0000-0000-0000000000c1', 'aal2');
select is(
  (select count(*)::int from public.billing_batch_line), 0,
  'RLS -: the caregiver who did the work sees ZERO lines');
reset role;
select pg_temp.login('69690000-0000-0000-0000-0000000000b2', 'aal2');
select is(
  (select count(*)::int from public.billing_batch
    where tenant_id = '69690000-0000-0000-0000-00000000000a'), 0,
  'RLS -: tenant B holds both billing keys at AAL2 and still sees ZERO of tenant A''s '
  'headers');
select is(
  (select count(*)::int from public.billing_batch_line
    where tenant_id = '69690000-0000-0000-0000-00000000000a'), 0,
  'RLS -: nor any of its lines');
select is(
  (select count(*)::int from public.billing_adapter
    where tenant_id = '69690000-0000-0000-0000-00000000000a'), 0,
  'RLS -: nor tenant A''s adapter posture');
select throws_ok($$
  select app.close_billing_batch(t.id) from pg_temp.b t where t.k = 'batch3'
$$, 'P0001', null,
  'RPC -: and tenant B cannot close tenant A''s batch — it is CAREOS_NOT_FOUND to them');

-- ═══ The ledgers DID record what happened (invariant 7) ═════════════════════
-- Every count below is scoped to THIS drill's entity ids, so none of them can pass by
-- accident on an empty database or fail by accident on a populated one.
reset role;
select is(
  (select count(*)::int from audit.audit_event
    where entity_type = 'billing_batch' and action = 'billing.batch_opened'
      and entity_id in (select id from pg_temp.b)),
  3, 'audit +: one opened event per batch this drill opened');
select is(
  (select count(*)::int from audit.audit_event
    where entity_type = 'billing_batch' and action = 'billing.batch_status_change'
      and entity_id in (select id from pg_temp.b)
      and payload ->> 'from' = 'open' and payload ->> 'to' = 'closed'),
  2, 'audit +: and one status-change event per batch that actually closed — the '
     'idempotent second close wrote nothing, because `is distinct from` skips a no-op');
select is(
  (select count(*)::int from audit.audit_event
    where entity_type = 'billing_batch_line' and action = 'billing.batch_line_frozen'
      and payload ->> 'batch_id' in (select id::text from pg_temp.b)),
  4, 'audit +: and one frozen-line event per line, three plus the correction');
select is(
  (select count(*)::int from public.domain_event
    where event_type = 'billing.batch.opened'
      and entity_id in (select id from pg_temp.b)),
  3, 'outbox +: the opens are on the outbox, in the same transaction as the audit');
select is(
  (select count(*)::int from public.domain_event
    where event_type = 'billing.batch.closed'
      and entity_id in (select id from pg_temp.b)),
  2, 'outbox +: and the closes');
select is(
  (select count(*)::int from public.domain_event
    where event_type = 'billing.batch.closed'
      and entity_id = (select id from pg_temp.b where k = 'batch1')
      and payload ->> 'content_sha256'
          = (select v ->> 'content_sha256' from pg_temp.r where k = 'close1')),
  1, 'outbox +: the digest travels — it is the single most useful thing a surveyor can '
     'be shown, and a digest is PHI-safe by construction');
select is(
  (select count(*)::int from audit.audit_event
    where entity_type = 'billing_adapter' and action = 'billing.adapter_changed'),
  0, 'audit +: the seeder wrote no adapter audit — a migration and a synthetic seed run '
     'with no session tenant and must never fork the per-tenant audit chain (0011)');

-- ═══ Canary: what must NOT have travelled (invariant 5, D-034 §5.3) ═════════
-- THE PLANTED VALUES FIRST. Without these, every absence below could pass vacuously.
select is(
  (select count(*)::int from public.billing_batch b join pg_temp.b t on t.id = b.id
    where t.k = 'batch1' and b.total_amount = 95.00),
  1, 'canary +: 95.00 really is the total on the closed batch header — the absences below '
     'are absences of something that exists');
select is(
  (select count(*)::int from public.billing_batch_line l
    where l.tenant_id = '69690000-0000-0000-0000-00000000000a' and l.amount = 47.50),
  1, 'canary +: and 47.50 really is on a line');
select is(
  (select count(*)::int from public.billing_batch_line l
    where l.tenant_id = '69690000-0000-0000-0000-00000000000a'
      and l.client_id = '69690000-0000-0000-0000-00000000c001'),
  3, 'canary +: and the lines really do name client Alpha');
select is(
  (select count(*)::int from public.client
    where id = '69690000-0000-0000-0000-00000000c001' and last_name = 'Alpha'),
  1, 'canary +: and Alpha really is that client''s name on the source row');

-- DN-0069d, proven in both directions: NEITHER total_amount NOR any per-line amount
-- reaches an audit or outbox payload. An aggregate is still an amount.
select is(
  (select count(*)::int from audit.audit_event
    where entity_type in ('billing_batch','billing_batch_line')
      and (payload ? 'total_amount' or payload ? 'amount' or payload ? 'units')),
  0, 'canary -: no amount and no unit count reaches an audit payload (D-034 §5.3)');
select is(
  (select count(*)::int from public.domain_event
    where event_type like 'billing.batch.%'
      and (payload ? 'total_amount' or payload ? 'amount' or payload ? 'units')),
  0, 'canary -: nor an outbox payload — a subscriber entitled to the money refetches it '
     'under its own RLS');
select is(
  (select count(*)::int from audit.audit_event
    where payload::text ~ '(95\.00|47\.50|23\.75|71\.25)'),
  0, 'canary -: nor the literal figures, by any other key name');
select is(
  (select count(*)::int from public.domain_event
    where payload::text ~ '(95\.00|47\.50|23\.75|71\.25)'),
  0, 'canary -: nor in the outbox, by any other key name');
-- The queue positive control, so the scan below is demonstrably over THIS drill's
-- messages: app.emit_event_internal enqueues one q_events message per outbox row.
select is(
  (select count(*)::int from pgmq.q_q_events q
    where q.message ->> 'event_id' in
          (select e.id::text from public.domain_event e
            where e.entity_id in (select id from pg_temp.b))),
  5, 'queue +: this drill enqueued five q_events messages — three opens and two closes');
select is(
  (select count(*)::int from pgmq.q_q_events q
    where q.message::text ~ '(95\.00|47\.50|23\.75|71\.25)'),
  0, 'canary -: and no figure reaches a queue message — a queue payload carries a type, '
     'an event id and a tenant, and the consumer refetches under RLS');
-- The client: the HEADER names none, and no payload anywhere carries a NAME.
select is(
  (select count(*)::int from audit.audit_event
    where entity_type = 'billing_batch'
      and payload::text like '%69690000-0000-0000-0000-00000000c001%'),
  0, 'canary -: no client identifier reaches a batch HEADER audit payload — the header '
     'names no client, and its payload cannot name one either');
select is(
  (select count(*)::int from public.domain_event
    where event_type like 'billing.batch.%'
      and payload::text like '%69690000-0000-0000-0000-00000000c001%'),
  0, 'canary -: nor any outbox payload this layer emits — the close event carries the '
     'payer, the window, the count and the digest, and stops there');
select is(
  (select count(*)::int from audit.audit_event
    where entity_type in ('billing_batch','billing_batch_line')
      and payload::text ~* '(Alpha|Bravo)'),
  0, 'canary -: and no client NAME reaches any payload — IDs travel, content is refetched '
     'under RLS (invariant 5)');
select is(
  (select count(*)::int from public.domain_event
    where event_type like 'billing.batch.%' and payload::text ~* '(Alpha|Bravo)'),
  0, 'canary -: nor an outbox payload');
select is(
  (select count(*)::int from audit.audit_event
    where payload::text like '%CANARY-REASON%'),
  0, 'canary -: nor does a correction reason travel — its lawful home is the AAL2-gated '
     'column on the charge');
-- The line audit DOES carry ids, deliberately: charge_id is the provenance anchor and is
-- the whole point of auditing a line at all. Asserted positively so the absences above
-- cannot be an empty scan.
select is(
  (select count(*)::int from audit.audit_event
    where entity_type = 'billing_batch_line'
      and payload ->> 'client_id' = '69690000-0000-0000-0000-00000000c001'
      and payload ? 'charge_id'),
  3, 'canary +: the line audit DOES carry client_id and charge_id — invariant 5 says IDs '
     'travel and content does not, and this is the scan the absences above ran over');

-- ═══ Tamper detection, LAST, because it deliberately corrupts batch 1 ═══════
-- The one reconciliation question that has a right answer: "are these still the lines we
-- froze?". A line is inserted into the closed batch with the privileges no product role
-- holds — no INSERT grant reaches `authenticated` — and verify must notice.
select is(
  (select count(*)::int from public.billing_batch_line l join pg_temp.b t on t.id = l.batch_id
    where t.k = 'batch1'),
  3, 'tamper: batch 1 still holds its three frozen lines going in');
insert into public.billing_batch_line
  (tenant_id, batch_id, charge_id, client_id, service_date, units, amount)
  select '69690000-0000-0000-0000-00000000000a', t.id,
         '69690000-0000-0000-0000-00000000f003',
         '69690000-0000-0000-0000-00000000c001', '2026-07-15', 1, 23.75
    from pg_temp.b t where t.k = 'batch1';
select pg_temp.login('69690000-0000-0000-0000-0000000000b1', 'aal2');
select is(
  (select (app.verify_billing_batch(t.id) ->> 'unchanged')::boolean
     from pg_temp.b t where t.k = 'batch1'),
  false, 'tamper -: a line placed into a closed batch AFTER the digest was taken is '
         'DETECTED — verify recomputes over the stored lines and the fingerprint no '
         'longer matches. This is what makes the digest a tamper-detector rather than a '
         'decoration.');
select is(
  (select (app.verify_billing_batch(t.id) ->> 'stored_sha256')
     from pg_temp.b t where t.k = 'batch1'),
  (select v ->> 'content_sha256' from pg_temp.r where k = 'close1'),
  'tamper -: and the STORED digest is unchanged — verify is read-only by construction, so '
  'asking whether the record is intact is not itself an event that changes the record');

reset role;
select * from finish();
rollback;
