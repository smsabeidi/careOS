-- pgTAP · authorisation burn-down (0068): a balance is a signed sum over an append-only
-- ledger and never a cached number, a correction nets to the corrected duration, the
-- shortfall rule fires at the boundary and not one minute before it, the sweep attributes a
-- machine finding to a system actor, and nothing about a named person's care reaches the
-- payload. Style mirrors 0047_exception_engine.sql / 0050_payroll_boundary.sql.
-- @trace: ST-262, D-034 (clause 1), D-016, D-024, D-030
--
-- Fixture columns were read from 0064_service_authorization.sql rather than assumed:
-- every NOT NULL column, the attester trigger, chk_sal_minutes_are_the_product
-- (authorized_minutes = authorized_units × minutes_per_unit) and chk_authorization_draw_sign
-- (a draw is negative, a release is positive and must say why) are all satisfied below.
--
-- Nothing here deletes from an append-only table: authorization_draw, service_authorization,
-- service_authorization_line, approved_work_segment and visit_exception all carry
-- app.forbid_mutation(), so every probe is additive and scoped rather than cleaned up.
begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

-- ═══ 0 · Fixtures — synthetic only (invariant 4), Meadowbrook conventions ════════════
insert into auth.users (id, email) values
  ('a0680000-0000-0000-0000-0000000000ad', 'auth.admin.a@meadowbrook.test'),
  ('a0680000-0000-0000-0000-0000000000de', 'auth.nobody.a@meadowbrook.test'),
  ('a0680000-0000-0000-0000-0000000000c1', 'auth.cg1.a@meadowbrook.test'),
  ('b0680000-0000-0000-0000-0000000000ad', 'auth.admin.b@brookmead.test');

insert into public.tenant (id, name) values
  ('a0680000-0000-0000-0000-000000000001', 'Authorisation Tenant A'),
  ('b0680000-0000-0000-0000-000000000001', 'Authorisation Tenant B');

insert into public.app_user (id, tenant_id, full_name, work_email, kind) values
  ('a0680000-0000-0000-0000-0000000000ad', 'a0680000-0000-0000-0000-000000000001',
   'Auth Admin A', 'auth.admin.a@meadowbrook.test', 'staff'),
  ('a0680000-0000-0000-0000-0000000000de', 'a0680000-0000-0000-0000-000000000001',
   'Auth Nobody A', 'auth.nobody.a@meadowbrook.test', 'staff'),
  ('a0680000-0000-0000-0000-0000000000c1', 'a0680000-0000-0000-0000-000000000001',
   'Auth Caregiver A1', 'auth.cg1.a@meadowbrook.test', 'staff'),
  ('b0680000-0000-0000-0000-0000000000ad', 'b0680000-0000-0000-0000-000000000001',
   'Auth Admin B', 'auth.admin.b@brookmead.test', 'staff');

insert into public.permission (key, description) values
  ('authorization.read', 'test-stub'), ('visit.verify.read', 'test-stub')
on conflict (key) do nothing;

insert into public.role (id, tenant_id, key, name) values
  ('a0680000-0000-0000-0000-00000000e0ad', 'a0680000-0000-0000-0000-000000000001',
   'auth_admin', 'Auth Admin'),
  ('a0680000-0000-0000-0000-00000000e0de', 'a0680000-0000-0000-0000-000000000001',
   'auth_nobody', 'Auth No Permissions'),
  ('b0680000-0000-0000-0000-00000000e0ad', 'b0680000-0000-0000-0000-000000000001',
   'auth_admin_b', 'Auth Admin B');
insert into public.role_permission (role_id, permission_key) values
  ('a0680000-0000-0000-0000-00000000e0ad', 'authorization.read'),
  ('a0680000-0000-0000-0000-00000000e0ad', 'visit.verify.read'),
  ('b0680000-0000-0000-0000-00000000e0ad', 'authorization.read');
insert into public.user_role (user_id, role_id) values
  ('a0680000-0000-0000-0000-0000000000ad', 'a0680000-0000-0000-0000-00000000e0ad'),
  ('a0680000-0000-0000-0000-0000000000de', 'a0680000-0000-0000-0000-00000000e0de'),
  ('b0680000-0000-0000-0000-0000000000ad', 'b0680000-0000-0000-0000-00000000e0ad');

-- The surname is deliberately unmistakable: the canary in section 8 first proves it really
-- is on the client row, so a "no PHI leaked" pass cannot be an accident of a name that
-- never existed anywhere (ST-266's rule, applied to this file's own scope).
insert into public.client (id, tenant_id, first_name, last_name) values
  ('a0680000-0000-0000-0000-00000000c001', 'a0680000-0000-0000-0000-000000000001',
   'Auth', 'Qubillstock'),                      -- boundary client: exactly covered
  ('a0680000-0000-0000-0000-00000000c002', 'a0680000-0000-0000-0000-000000000001',
   'Auth', 'Vandermerricke'),                   -- shortfall client: over by one minute
  ('a0680000-0000-0000-0000-00000000c003', 'a0680000-0000-0000-0000-000000000001',
   'Auth', 'Thistlewaite'),                     -- ledger client: no future calendar
  ('b0680000-0000-0000-0000-00000000c001', 'b0680000-0000-0000-0000-000000000001',
   'Auth', 'ClientB');

insert into public.service_type
  (id, tenant_id, code, name, evv_required, payer_kind, active) values
  ('a0680000-0000-0000-0000-000000005701', 'a0680000-0000-0000-0000-000000000001',
   'PCA', 'Personal Care Aide', true, 'medicaid', true);

insert into public.payer (id, tenant_id, name, kind, intake_payer_type, created_by) values
  ('a0680000-0000-0000-0000-00000000d001', 'a0680000-0000-0000-0000-000000000001',
   'Payer One', 'medicaid', 'medicaid',
   (select u.id from public.app_user u where u.tenant_id='a0680000-0000-0000-0000-000000000001' order by u.id limit 1));

-- Two future visits per calendar client, 120 minutes each, three days apart. c003 has only
-- a past completed visit: it feeds the draw ledger and the projection regression, and it
-- never reaches the scan.
insert into public.visit
  (id, tenant_id, client_id, caregiver_id, service_type_id,
   scheduled_start, scheduled_end, status) values
  ('a0680000-0000-0000-0000-00000000e001', 'a0680000-0000-0000-0000-000000000001',
   'a0680000-0000-0000-0000-00000000c001', 'a0680000-0000-0000-0000-0000000000c1',
   'a0680000-0000-0000-0000-000000005701',
   now() + interval '2 days', now() + interval '2 days 2 hours', 'scheduled'),
  ('a0680000-0000-0000-0000-00000000e002', 'a0680000-0000-0000-0000-000000000001',
   'a0680000-0000-0000-0000-00000000c001', 'a0680000-0000-0000-0000-0000000000c1',
   'a0680000-0000-0000-0000-000000005701',
   now() + interval '5 days', now() + interval '5 days 2 hours', 'scheduled'),
  ('a0680000-0000-0000-0000-00000000e003', 'a0680000-0000-0000-0000-000000000001',
   'a0680000-0000-0000-0000-00000000c002', 'a0680000-0000-0000-0000-0000000000c1',
   'a0680000-0000-0000-0000-000000005701',
   now() + interval '2 days', now() + interval '2 days 2 hours', 'scheduled'),
  ('a0680000-0000-0000-0000-00000000e004', 'a0680000-0000-0000-0000-000000000001',
   'a0680000-0000-0000-0000-00000000c002', 'a0680000-0000-0000-0000-0000000000c1',
   'a0680000-0000-0000-0000-000000005701',
   now() + interval '5 days', now() + interval '5 days 2 hours', 'scheduled'),
  ('a0680000-0000-0000-0000-00000000e005', 'a0680000-0000-0000-0000-000000000001',
   'a0680000-0000-0000-0000-00000000c003', 'a0680000-0000-0000-0000-0000000000c1',
   'a0680000-0000-0000-0000-000000005701',
   now() - interval '2 days', now() - interval '2 days' + interval '2 hours', 'completed');

-- Approved segments, so the draw ledger has the antecedent its NOT NULL segment_id demands.
-- approved_by <> caregiver_id, because chk_approved_work_segment_no_self says so.
insert into public.approved_work_segment
  (id, tenant_id, visit_id, caregiver_id, work_date, verified_minutes, approved_minutes,
   approved_by) values
  ('a0680000-0000-0000-0000-000000009001', 'a0680000-0000-0000-0000-000000000001',
   'a0680000-0000-0000-0000-00000000e005', 'a0680000-0000-0000-0000-0000000000c1',
   current_date - 2, 60, 60, 'a0680000-0000-0000-0000-0000000000ad'),
  -- The corrected one: the clock said 95, a supervisor approved 90 after a correction.
  ('a0680000-0000-0000-0000-000000009002', 'a0680000-0000-0000-0000-000000000001',
   'a0680000-0000-0000-0000-00000000e005', 'a0680000-0000-0000-0000-0000000000c1',
   current_date - 2, 95, 90, 'a0680000-0000-0000-0000-0000000000ad');

-- Grants. The window is relative so the fixture never expires: every scheduled visit above
-- falls inside it, which is what makes the boundary assertions about MINUTES and not dates.
insert into public.service_authorization
  (id, tenant_id, payer_id, client_id, authorization_ref, effective_from, effective_to,
   kind, source, attested_by, attested_at, created_by) values
  ('a0680000-0000-0000-0000-00000000a001', 'a0680000-0000-0000-0000-000000000001',
   'a0680000-0000-0000-0000-00000000d001', 'a0680000-0000-0000-0000-00000000c001',
   'AUTH-BOUNDARY', current_date - 30, current_date + 30, 'grant', 'transcribed',
   'a0680000-0000-0000-0000-0000000000ad', now(), 'a0680000-0000-0000-0000-0000000000ad'),
  ('a0680000-0000-0000-0000-00000000a002', 'a0680000-0000-0000-0000-000000000001',
   'a0680000-0000-0000-0000-00000000d001', 'a0680000-0000-0000-0000-00000000c002',
   'AUTH-SHORTFALL', current_date - 30, current_date + 30, 'grant', 'transcribed',
   'a0680000-0000-0000-0000-0000000000ad', now(), 'a0680000-0000-0000-0000-0000000000ad'),
  ('a0680000-0000-0000-0000-00000000a003', 'a0680000-0000-0000-0000-000000000001',
   'a0680000-0000-0000-0000-00000000d001', 'a0680000-0000-0000-0000-00000000c003',
   'AUTH-LEDGER', current_date - 30, current_date + 30, 'grant', 'transcribed',
   'a0680000-0000-0000-0000-0000000000ad', now(), 'a0680000-0000-0000-0000-0000000000ad'),
  ('a0680000-0000-0000-0000-00000000a004', 'a0680000-0000-0000-0000-000000000001',
   'a0680000-0000-0000-0000-00000000d001', 'a0680000-0000-0000-0000-00000000c003',
   'AUTH-CLEAN', current_date - 30, current_date + 30, 'grant', 'transcribed',
   'a0680000-0000-0000-0000-0000000000ad', now(), 'a0680000-0000-0000-0000-0000000000ad');

-- The lines. authorized_minutes is the product of the attested triple, and the CHECK makes
-- any other value unrepresentable — so the two grains below are chosen to give the exact
-- minute totals the boundary needs: 16 × 15 = 240, and 239 × 1 = 239.
insert into public.service_authorization_line
  (id, tenant_id, authorization_id, service_type_id, unit_grain, minutes_per_unit,
   partial_unit_rule, authorized_units, authorized_minutes, created_by) values
  ('a0680000-0000-0000-0000-00000000f001', 'a0680000-0000-0000-0000-000000000001',
   'a0680000-0000-0000-0000-00000000a001', 'a0680000-0000-0000-0000-000000005701',
   'quarter hour', 15, 'floor', 16, 240, 'a0680000-0000-0000-0000-0000000000ad'),
  ('a0680000-0000-0000-0000-00000000f002', 'a0680000-0000-0000-0000-000000000001',
   'a0680000-0000-0000-0000-00000000a002', 'a0680000-0000-0000-0000-000000005701',
   'minute', 1, 'exact', 239, 239, 'a0680000-0000-0000-0000-0000000000ad'),
  ('a0680000-0000-0000-0000-00000000f003', 'a0680000-0000-0000-0000-000000000001',
   'a0680000-0000-0000-0000-00000000a003', 'a0680000-0000-0000-0000-000000005701',
   'minute', 1, 'exact', 1000, 1000, 'a0680000-0000-0000-0000-0000000000ad'),
  ('a0680000-0000-0000-0000-00000000f004', 'a0680000-0000-0000-0000-000000000001',
   'a0680000-0000-0000-0000-00000000a004', 'a0680000-0000-0000-0000-000000005701',
   'minute', 1, 'exact', 100, 100, 'a0680000-0000-0000-0000-0000000000ad');

-- THE CORRECTION CHAIN on f003, and the whole reason "remaining" is a sum and not a counter.
-- Segment 9001 drew 60. Segment 9002 drew 95, was corrected to 90, and the correction wrote
-- a RELEASE of the old figure followed by a DRAW of the new one (D-034 design §4.3). The
-- truth is 1000 - 60 - 95 + 95 - 90 = 850, and every wrong way to read this ledger produces
-- a different, distinguishable number:
--   ignore releases (negatives only) → 755
--   read only the latest draw        → 910
--   read only the first draw         → 940
-- Section 3 asserts against all three, which is what makes this fixture fail an
-- implementation that does not fold the correction in.
insert into public.authorization_draw
  (id, tenant_id, authorization_line_id, segment_id, kind, minutes_delta, change_reason,
   created_by) values
  ('a0680000-0000-0000-0000-00000000d101', 'a0680000-0000-0000-0000-000000000001',
   'a0680000-0000-0000-0000-00000000f003', 'a0680000-0000-0000-0000-000000009001',
   'draw', -60, null, 'a0680000-0000-0000-0000-0000000000ad'),
  ('a0680000-0000-0000-0000-00000000d102', 'a0680000-0000-0000-0000-000000000001',
   'a0680000-0000-0000-0000-00000000f003', 'a0680000-0000-0000-0000-000000009002',
   'draw', -95, null, 'a0680000-0000-0000-0000-0000000000ad'),
  ('a0680000-0000-0000-0000-00000000d103', 'a0680000-0000-0000-0000-000000000001',
   'a0680000-0000-0000-0000-00000000f003', 'a0680000-0000-0000-0000-000000009002',
   'release', 95, 'clock corrected: 95 minutes released',
   'a0680000-0000-0000-0000-0000000000ad'),
  ('a0680000-0000-0000-0000-00000000d104', 'a0680000-0000-0000-0000-000000000001',
   'a0680000-0000-0000-0000-00000000f003', 'a0680000-0000-0000-0000-000000009002',
   'draw', -90, null, 'a0680000-0000-0000-0000-0000000000ad');

-- ═══ 0b · Fixtures for the chain, the revocation and the two-grant cases ════════════
-- These three clients exist because the burn-down engine used to get all three wrong, and
-- each one is built so that exactly one wrong implementation produces each wrong number.
insert into public.client (id, tenant_id, first_name, last_name) values
  ('a0680000-0000-0000-0000-00000000c004', 'a0680000-0000-0000-0000-000000000001',
   'Auth', 'Ambrellick'),                       -- amended three times
  ('a0680000-0000-0000-0000-00000000c005', 'a0680000-0000-0000-0000-000000000001',
   'Auth', 'Revenhollow'),                      -- revoked, with zero-unit lines
  ('a0680000-0000-0000-0000-00000000c006', 'a0680000-0000-0000-0000-000000000001',
   'Auth', 'Withercombe'),                      -- revoked, carrying no lines at all
  ('a0680000-0000-0000-0000-00000000c007', 'a0680000-0000-0000-0000-000000000001',
   'Auth', 'Dolliphant');                       -- two live grants, funded across both

-- A second service, so the chain sum can be shown NOT to bleed between services.
insert into public.service_type
  (id, tenant_id, code, name, evv_required, payer_kind, active) values
  ('a0680000-0000-0000-0000-000000005702', 'a0680000-0000-0000-0000-000000000001',
   'CMP', 'Companion Care', true, 'medicaid', true);

-- c004's past work, so its draws have the approved segment their NOT NULL column demands.
-- c005, c006 and c007 carry future calendars only: they are detector fixtures.
insert into public.visit
  (id, tenant_id, client_id, caregiver_id, service_type_id,
   scheduled_start, scheduled_end, status) values
  ('a0680000-0000-0000-0000-00000000e006', 'a0680000-0000-0000-0000-000000000001',
   'a0680000-0000-0000-0000-00000000c004', 'a0680000-0000-0000-0000-0000000000c1',
   'a0680000-0000-0000-0000-000000005701',
   now() - interval '4 days', now() - interval '4 days' + interval '3 hours', 'completed'),
  ('a0680000-0000-0000-0000-00000000e011', 'a0680000-0000-0000-0000-000000000001',
   'a0680000-0000-0000-0000-00000000c005', 'a0680000-0000-0000-0000-0000000000c1',
   'a0680000-0000-0000-0000-000000005701',
   now() + interval '2 days', now() + interval '2 days 2 hours', 'scheduled'),
  ('a0680000-0000-0000-0000-00000000e012', 'a0680000-0000-0000-0000-000000000001',
   'a0680000-0000-0000-0000-00000000c006', 'a0680000-0000-0000-0000-0000000000c1',
   'a0680000-0000-0000-0000-000000005701',
   now() + interval '2 days', now() + interval '2 days 2 hours', 'scheduled'),
  ('a0680000-0000-0000-0000-00000000e013', 'a0680000-0000-0000-0000-000000000001',
   'a0680000-0000-0000-0000-00000000c007', 'a0680000-0000-0000-0000-0000000000c1',
   'a0680000-0000-0000-0000-000000005701',
   now() + interval '2 days', now() + interval '2 days 2 hours', 'scheduled'),
  ('a0680000-0000-0000-0000-00000000e014', 'a0680000-0000-0000-0000-000000000001',
   'a0680000-0000-0000-0000-00000000c007', 'a0680000-0000-0000-0000-0000000000c1',
   'a0680000-0000-0000-0000-000000005701',
   now() + interval '4 days', now() + interval '4 days 2 hours', 'scheduled'),
  ('a0680000-0000-0000-0000-00000000e015', 'a0680000-0000-0000-0000-000000000001',
   'a0680000-0000-0000-0000-00000000c007', 'a0680000-0000-0000-0000-0000000000c1',
   'a0680000-0000-0000-0000-000000005701',
   now() + interval '6 days', now() + interval '6 days 2 hours', 'scheduled');

insert into public.approved_work_segment
  (id, tenant_id, visit_id, caregiver_id, work_date, verified_minutes, approved_minutes,
   approved_by) values
  ('a0680000-0000-0000-0000-000000009003', 'a0680000-0000-0000-0000-000000000001',
   'a0680000-0000-0000-0000-00000000e006', 'a0680000-0000-0000-0000-0000000000c1',
   current_date - 4, 120, 120, 'a0680000-0000-0000-0000-0000000000ad'),
  ('a0680000-0000-0000-0000-000000009004', 'a0680000-0000-0000-0000-000000000001',
   'a0680000-0000-0000-0000-00000000e006', 'a0680000-0000-0000-0000-0000000000c1',
   current_date - 4, 60, 60, 'a0680000-0000-0000-0000-0000000000ad');

-- THE THREE-VERSION CHAIN (c004). The payer granted 40 quarter-hours, the agency drew 120
-- minutes, the payer amended UP to 60 and added a second service, 60 more minutes were
-- drawn against the amended line, and the payer amended UP again to 80. Every version is a
-- complete fresh set of lines (0064 §5), so the head line has no draws of its own and the
-- consumption is spread across two earlier versions — which is what makes a one-hop walk
-- and a whole-chain walk produce different, distinguishable numbers.
insert into public.service_authorization
  (id, tenant_id, payer_id, client_id, authorization_ref, effective_from, effective_to,
   kind, supersedes_id, change_reason, source, attested_by, attested_at, created_by) values
  ('a0680000-0000-0000-0000-00000000a010', 'a0680000-0000-0000-0000-000000000001',
   'a0680000-0000-0000-0000-00000000d001', 'a0680000-0000-0000-0000-00000000c004',
   'AUTH-CHAIN', current_date - 30, current_date + 30, 'grant', null, null, 'transcribed',
   'a0680000-0000-0000-0000-0000000000ad', now(), 'a0680000-0000-0000-0000-0000000000ad'),
  ('a0680000-0000-0000-0000-00000000a011', 'a0680000-0000-0000-0000-000000000001',
   'a0680000-0000-0000-0000-00000000d001', 'a0680000-0000-0000-0000-00000000c004',
   'AUTH-CHAIN', current_date - 30, current_date + 30, 'amendment',
   'a0680000-0000-0000-0000-00000000a010', 'payer raised the grant to 60 and added companion',
   'transcribed', 'a0680000-0000-0000-0000-0000000000ad', now(),
   'a0680000-0000-0000-0000-0000000000ad'),
  ('a0680000-0000-0000-0000-00000000a012', 'a0680000-0000-0000-0000-000000000001',
   'a0680000-0000-0000-0000-00000000d001', 'a0680000-0000-0000-0000-00000000c004',
   'AUTH-CHAIN', current_date - 30, current_date + 30, 'amendment',
   'a0680000-0000-0000-0000-00000000a011', 'payer raised the grant to 80',
   'transcribed', 'a0680000-0000-0000-0000-0000000000ad', now(),
   'a0680000-0000-0000-0000-0000000000ad');
insert into public.service_authorization_line
  (id, tenant_id, authorization_id, service_type_id, unit_grain, minutes_per_unit,
   partial_unit_rule, authorized_units, authorized_minutes, created_by) values
  ('a0680000-0000-0000-0000-00000000f010', 'a0680000-0000-0000-0000-000000000001',
   'a0680000-0000-0000-0000-00000000a010', 'a0680000-0000-0000-0000-000000005701',
   'quarter hour', 15, 'floor', 40, 600, 'a0680000-0000-0000-0000-0000000000ad'),
  ('a0680000-0000-0000-0000-00000000f011', 'a0680000-0000-0000-0000-000000000001',
   'a0680000-0000-0000-0000-00000000a011', 'a0680000-0000-0000-0000-000000005701',
   'quarter hour', 15, 'floor', 60, 900, 'a0680000-0000-0000-0000-0000000000ad'),
  ('a0680000-0000-0000-0000-00000000f012', 'a0680000-0000-0000-0000-000000000001',
   'a0680000-0000-0000-0000-00000000a011', 'a0680000-0000-0000-0000-000000005702',
   'quarter hour', 15, 'floor', 20, 300, 'a0680000-0000-0000-0000-0000000000ad'),
  ('a0680000-0000-0000-0000-00000000f013', 'a0680000-0000-0000-0000-000000000001',
   'a0680000-0000-0000-0000-00000000a012', 'a0680000-0000-0000-0000-000000005701',
   'quarter hour', 15, 'floor', 80, 1200, 'a0680000-0000-0000-0000-0000000000ad'),
  ('a0680000-0000-0000-0000-00000000f014', 'a0680000-0000-0000-0000-000000000001',
   'a0680000-0000-0000-0000-00000000a012', 'a0680000-0000-0000-0000-000000005702',
   'quarter hour', 15, 'floor', 20, 300, 'a0680000-0000-0000-0000-0000000000ad');
-- 120 drawn against version 1's line, 60 against version 2's. Nothing against the head.
insert into public.authorization_draw
  (tenant_id, authorization_line_id, segment_id, kind, minutes_delta, created_by) values
  ('a0680000-0000-0000-0000-000000000001', 'a0680000-0000-0000-0000-00000000f010',
   'a0680000-0000-0000-0000-000000009003', 'draw', -120,
   'a0680000-0000-0000-0000-0000000000ad'),
  ('a0680000-0000-0000-0000-000000000001', 'a0680000-0000-0000-0000-00000000f011',
   'a0680000-0000-0000-0000-000000009004', 'draw', -60,
   'a0680000-0000-0000-0000-0000000000ad');

-- REVOKED, WITH ZERO-UNIT LINES (c005) — the shape 0064's header describes.
insert into public.service_authorization
  (id, tenant_id, payer_id, client_id, authorization_ref, effective_from, effective_to,
   kind, supersedes_id, change_reason, source, attested_by, attested_at, created_by) values
  ('a0680000-0000-0000-0000-00000000a013', 'a0680000-0000-0000-0000-000000000001',
   'a0680000-0000-0000-0000-00000000d001', 'a0680000-0000-0000-0000-00000000c005',
   'AUTH-REVZERO', current_date - 30, current_date + 30, 'grant', null, null, 'transcribed',
   'a0680000-0000-0000-0000-0000000000ad', now(), 'a0680000-0000-0000-0000-0000000000ad'),
  ('a0680000-0000-0000-0000-00000000a014', 'a0680000-0000-0000-0000-000000000001',
   'a0680000-0000-0000-0000-00000000d001', 'a0680000-0000-0000-0000-00000000c005',
   'AUTH-REVZERO', current_date - 30, current_date + 30, 'revocation',
   'a0680000-0000-0000-0000-00000000a013', 'payer withdrew the grant', 'transcribed',
   'a0680000-0000-0000-0000-0000000000ad', now(), 'a0680000-0000-0000-0000-0000000000ad');
insert into public.service_authorization_line
  (id, tenant_id, authorization_id, service_type_id, unit_grain, minutes_per_unit,
   partial_unit_rule, authorized_units, authorized_minutes, created_by) values
  ('a0680000-0000-0000-0000-00000000f015', 'a0680000-0000-0000-0000-000000000001',
   'a0680000-0000-0000-0000-00000000a013', 'a0680000-0000-0000-0000-000000005701',
   'quarter hour', 15, 'floor', 16, 240, 'a0680000-0000-0000-0000-0000000000ad'),
  ('a0680000-0000-0000-0000-00000000f016', 'a0680000-0000-0000-0000-000000000001',
   'a0680000-0000-0000-0000-00000000a014', 'a0680000-0000-0000-0000-000000005701',
   'quarter hour', 15, 'floor', 0, 0, 'a0680000-0000-0000-0000-0000000000ad');

-- REVOKED, CARRYING NO LINES (c006) — the shape nothing in 0064 forbids. There is no
-- constraint that makes a revocation restate its antecedent's services as zero-unit lines,
-- so an engine that reads authorised minutes off a LINE ROW has nothing to read here and
-- goes quiet on a client whose funding has been withdrawn and whose calendar is still full.
insert into public.service_authorization
  (id, tenant_id, payer_id, client_id, authorization_ref, effective_from, effective_to,
   kind, supersedes_id, change_reason, source, attested_by, attested_at, created_by) values
  ('a0680000-0000-0000-0000-00000000a015', 'a0680000-0000-0000-0000-000000000001',
   'a0680000-0000-0000-0000-00000000d001', 'a0680000-0000-0000-0000-00000000c006',
   'AUTH-REVBARE', current_date - 30, current_date + 30, 'grant', null, null, 'transcribed',
   'a0680000-0000-0000-0000-0000000000ad', now(), 'a0680000-0000-0000-0000-0000000000ad'),
  ('a0680000-0000-0000-0000-00000000a016', 'a0680000-0000-0000-0000-000000000001',
   'a0680000-0000-0000-0000-00000000d001', 'a0680000-0000-0000-0000-00000000c006',
   'AUTH-REVBARE', current_date - 30, current_date + 30, 'revocation',
   'a0680000-0000-0000-0000-00000000a015', 'payer withdrew the grant', 'transcribed',
   'a0680000-0000-0000-0000-0000000000ad', now(), 'a0680000-0000-0000-0000-0000000000ad');
insert into public.service_authorization_line
  (id, tenant_id, authorization_id, service_type_id, unit_grain, minutes_per_unit,
   partial_unit_rule, authorized_units, authorized_minutes, created_by) values
  ('a0680000-0000-0000-0000-00000000f017', 'a0680000-0000-0000-0000-000000000001',
   'a0680000-0000-0000-0000-00000000a015', 'a0680000-0000-0000-0000-000000005701',
   'quarter hour', 15, 'floor', 16, 240, 'a0680000-0000-0000-0000-0000000000ad');

-- TWO LIVE GRANTS, ONE FUNDED CALENDAR (c007). 240 + 240 authorised, three 120-minute
-- visits = 360 committed. 360 of 480 is funded, and no charge would ever draw from both.
insert into public.service_authorization
  (id, tenant_id, payer_id, client_id, authorization_ref, effective_from, effective_to,
   kind, source, attested_by, attested_at, created_by) values
  ('a0680000-0000-0000-0000-00000000a017', 'a0680000-0000-0000-0000-000000000001',
   'a0680000-0000-0000-0000-00000000d001', 'a0680000-0000-0000-0000-00000000c007',
   'AUTH-PAIR-ONE', current_date - 30, current_date + 30, 'grant', 'transcribed',
   'a0680000-0000-0000-0000-0000000000ad', now(), 'a0680000-0000-0000-0000-0000000000ad'),
  ('a0680000-0000-0000-0000-00000000a018', 'a0680000-0000-0000-0000-000000000001',
   'a0680000-0000-0000-0000-00000000d001', 'a0680000-0000-0000-0000-00000000c007',
   'AUTH-PAIR-TWO', current_date - 30, current_date + 30, 'grant', 'transcribed',
   'a0680000-0000-0000-0000-0000000000ad', now(), 'a0680000-0000-0000-0000-0000000000ad');
insert into public.service_authorization_line
  (id, tenant_id, authorization_id, service_type_id, unit_grain, minutes_per_unit,
   partial_unit_rule, authorized_units, authorized_minutes, created_by) values
  ('a0680000-0000-0000-0000-00000000f018', 'a0680000-0000-0000-0000-000000000001',
   'a0680000-0000-0000-0000-00000000a017', 'a0680000-0000-0000-0000-000000005701',
   'quarter hour', 15, 'floor', 16, 240, 'a0680000-0000-0000-0000-0000000000ad'),
  ('a0680000-0000-0000-0000-00000000f019', 'a0680000-0000-0000-0000-000000000001',
   'a0680000-0000-0000-0000-00000000a018', 'a0680000-0000-0000-0000-000000005701',
   'quarter hour', 15, 'floor', 16, 240, 'a0680000-0000-0000-0000-0000000000ad');

-- Session simulator (identical to 002/003/0011/0047).
create function pg_temp.login(p_user uuid, p_aal text) returns void
language plpgsql as $$
begin
  execute 'set local role authenticated';
  perform set_config('request.jwt.claims',
    json_build_object('sub', p_user, 'role', 'authenticated', 'aal', p_aal)::text, true);
end $$;

-- ═══ 1 · Structure, grants and volatility ════════════════════════════════════════════
-- ST-261 must seed the key this file's gate enforces. The fixture above inserts 'test-stub'
-- only if nothing seeded it first, so a description still reading 'test-stub' means the
-- permission shipped orphaned — the defect ST-238 found seven times in this codebase.
select isnt(
  (select description from public.permission where key = 'authorization.read'),
  'test-stub',
  'contract: ST-261 seeded authorization.read for real — the key is not an orphan');

select ok(has_function_privilege('authenticated',
  'app.authorization_balance(uuid)', 'execute'),
  'grants +: authenticated may ask for a balance (the body gates the answer)');
select ok(not has_function_privilege('authenticated',
  'app.authorization_balance_internal(uuid)', 'execute'),
  'grants -: the ungated arithmetic is definer plumbing, never a client call');
select ok(not has_function_privilege('authenticated',
  'app.authorization_shortfall_scan(uuid,timestamptz)', 'execute'),
  'grants -: the scan is definer plumbing');
select ok(not has_function_privilege('authenticated',
  'app.detect_authorization_shortfall(uuid,timestamptz)', 'execute'),
  'grants -: detectors are not client calls (the 0047 contract)');
select ok(not has_function_privilege('service_role',
  'app.authorization_balance(uuid)', 'execute'),
  'grants -: service_role never appears in a request path (invariant 6)');
select ok(not has_function_privilege('authenticated',
  'app.sweep_visit_exceptions(timestamptz)', 'execute'),
  'grants -: re-declaring the sweep did not hand it to a client');

select is(
  (select p.provolatile::text from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'app' and p.proname = 'authorization_balance'),
  's', 'volatility: the balance is STABLE — it reads a ledger that moves between statements');
select is(
  (select p.provolatile::text from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'app' and p.proname = 'authorization_balance_internal'),
  's', 'volatility: the internal balance is STABLE, never IMMUTABLE (it is not a constant)');

-- One sweep, not two: the registration claim of migration section 8.
select is(
  (select count(*)::int from cron.job where jobname = 'careos_visit_sweep'),
  1, 'cron: the shortfall rule joined the existing sweep and registered no second job');
select is(
  (select count(*)::int from public.job_heartbeat where job_key = 'visit_sweep'),
  1, 'cron: one heartbeat, unchanged — no second job to go stale unnoticed');

-- ═══ 2 · visit_exception.kind — expand-only widening ═════════════════════════════════
select lives_ok($$
  insert into public.visit_exception (tenant_id, visit_id, kind, severity, dedupe_key)
  values ('a0680000-0000-0000-0000-000000000001',
          'a0680000-0000-0000-0000-00000000e005', 'authorization_shortfall', 'warning',
          'widen:shortfall')$$,
  'kind +: authorization_shortfall is representable');
select lives_ok($$
  insert into public.visit_exception (tenant_id, visit_id, kind, severity, dedupe_key)
  values ('a0680000-0000-0000-0000-000000000001',
          'a0680000-0000-0000-0000-00000000e005', 'billing_hold', 'warning',
          'widen:hold')$$,
  'kind +: billing_hold is representable (ST-263 will write it; 0068 makes it possible)');
select lives_ok($$
  insert into public.visit_exception (tenant_id, visit_id, kind, severity, dedupe_key)
  values ('a0680000-0000-0000-0000-000000000001',
          'a0680000-0000-0000-0000-00000000e005', 'documentation_missing', 'warning',
          'widen:old')$$,
  'kind +: every shipped kind survived the drop-and-add (expand-only)');
select throws_ok($$
  insert into public.visit_exception (tenant_id, visit_id, kind, severity, dedupe_key)
  values ('a0680000-0000-0000-0000-000000000001',
          'a0680000-0000-0000-0000-00000000e005', 'billing_takeback', 'warning',
          'widen:reserved')$$,
  -- FOUR arguments, and the null is load-bearing. throws_ok(sql, errcode, errmsg, description)
  -- reads its THIRD argument as the expected error MESSAGE, so the three-argument form was
  -- comparing the constraint's text against this line's description and failing on arity
  -- rather than on behaviour — the CHECK was refusing `billing_takeback` correctly all along.
  '23514', null,
  'kind -: a reserved value nobody writes was NOT added — the CHECK still refuses it');

-- ═══ 3 · The balance is a signed sum, and never a cached number ═════════════════════
select is(app.authorization_balance_internal('a0680000-0000-0000-0000-00000000f003'),
  850, 'balance: a corrected visit consumes the CORRECTED duration (1000-60-95+95-90)');
select isnt(app.authorization_balance_internal('a0680000-0000-0000-0000-00000000f003'),
  755, 'balance -: releases are not filtered out (755 is the ignore-releases answer)');
select isnt(app.authorization_balance_internal('a0680000-0000-0000-0000-00000000f003'),
  910, 'balance -: it is not the latest draw (910 is the last-row-wins answer)');
select isnt(app.authorization_balance_internal('a0680000-0000-0000-0000-00000000f003'),
  940, 'balance -: it is not the first draw (940 is the first-row-wins answer)');

-- Stated as the arithmetic itself, so the assertion cannot drift from the definition.
select is(
  app.authorization_balance_internal('a0680000-0000-0000-0000-00000000f003'),
  (select l.authorized_minutes from public.service_authorization_line l
    where l.id = 'a0680000-0000-0000-0000-00000000f003')
  + (select sum(d.minutes_delta)::int from public.authorization_draw d
      where d.authorization_line_id = 'a0680000-0000-0000-0000-00000000f003'),
  'balance: equals authorized_minutes + the signed sum of the draw ledger, by definition');

-- f004 starts clean, then two appends. Never a cached value: the answer moves the instant
-- the ledger does, because there is no counter anywhere to fall behind it.
select is(app.authorization_balance_internal('a0680000-0000-0000-0000-00000000f004'),
  100, 'balance: a line with no draws is its authorised minutes, exactly');
insert into public.authorization_draw
  (id, tenant_id, authorization_line_id, segment_id, kind, minutes_delta, created_by) values
  ('a0680000-0000-0000-0000-00000000d105', 'a0680000-0000-0000-0000-000000000001',
   'a0680000-0000-0000-0000-00000000f004', 'a0680000-0000-0000-0000-000000009001',
   'draw', -40, 'a0680000-0000-0000-0000-0000000000ad');
select is(app.authorization_balance_internal('a0680000-0000-0000-0000-00000000f004'),
  60, 'balance: a new draw moves it immediately — there is no counter to fall behind');
insert into public.authorization_draw
  (id, tenant_id, authorization_line_id, segment_id, kind, minutes_delta, created_by) values
  ('a0680000-0000-0000-0000-00000000d106', 'a0680000-0000-0000-0000-000000000001',
   'a0680000-0000-0000-0000-00000000f004', 'a0680000-0000-0000-0000-000000009002',
   'draw', -90, 'a0680000-0000-0000-0000-0000000000ad');
select is(app.authorization_balance_internal('a0680000-0000-0000-0000-00000000f004'),
  -30, 'balance: a negative position is reported, not laundered into a comfortable zero');

select ok(
  app.authorization_balance_internal('a0680000-0000-0000-0000-00000000dead') is null,
  'balance: an unknown line has no answer — null, not a confident zero');

-- ═══ 4 · A balance is a property of a CHAIN, not of a line row ══════════════════════
-- 0064 §5: an amendment appends a complete FRESH set of lines. So the head line of an
-- amended grant has no draws of its own, and an engine that sums `where
-- authorization_line_id = <this line>` hands every consumed minute back the moment a payer
-- amends. That is not a rounding error: it is the whole burn-down failing open, silently,
-- in the direction of scheduling care nobody will reimburse.
--
-- c004's chain is built so that each wrong implementation produces its OWN wrong number:
--   1200 → the head line read alone, every consumed minute restored (the original defect)
--   1140 → the head plus its immediate antecedent only, a one-hop walk that looks right
--           until a grant is amended twice
--   1020 → the truth: 1200 authorised at the head, 180 drawn across two earlier versions
select is(
  app.authorization_balance_internal('a0680000-0000-0000-0000-00000000f013'),
  1020, 'chain: the head of a three-version chain carries every earlier draw (1200-120-60)');
select isnt(
  app.authorization_balance_internal('a0680000-0000-0000-0000-00000000f013'),
  1200, 'chain -: it is NOT the head line alone (1200 is the restore-every-minute answer)');
select isnt(
  app.authorization_balance_internal('a0680000-0000-0000-0000-00000000f013'),
  1140, 'chain -: it is NOT a one-hop walk (1140 is the immediate-antecedent-only answer)');

-- One live position per chain per service. A caller holding v1's line id and a caller
-- holding v3's must not come away with two different balances — that disagreement IS the
-- class of defect this section exists to prevent.
select is(
  app.authorization_balance_internal('a0680000-0000-0000-0000-00000000f010'),
  1020, 'chain: the original line answers with the live position, not its own stale total');
select is(
  app.authorization_balance_internal('a0680000-0000-0000-0000-00000000f011'),
  1020, 'chain: the middle version answers with the same live position');

-- The sum is keyed to the SERVICE as well as the chain. 180 minutes of personal care were
-- consumed; companion care is untouched, and an implementation that summed the chain's
-- draws without keying them to service_type_id would report 120 here.
select is(
  app.authorization_balance_internal('a0680000-0000-0000-0000-00000000f014'),
  300, 'chain: a second service on the same grant is not charged the first one''s draws');

-- And the chain does not reach sideways into an unrelated grant. c003 holds two entirely
-- separate live grants; if the walk pooled by (client, service) instead of by chain, f003
-- and f004 would share a ledger and neither of these would hold.
select is(
  app.authorization_balance_internal('a0680000-0000-0000-0000-00000000f003'),
  850, 'chain -: two separate grants for one client keep two separate positions (f003)');
select is(
  app.authorization_balance_internal('a0680000-0000-0000-0000-00000000f004'),
  -30, 'chain -: and the other one keeps its own negative position (f004)');

-- A REVOKED GRANT AUTHORISES NOTHING — including when the revocation carries no lines.
-- 0064's header says a revocation is written with zero-unit lines; nothing structural
-- enforces it, so the arithmetic must not depend on the convention holding.
select is(
  app.authorization_balance_internal('a0680000-0000-0000-0000-00000000f016'),
  0, 'revoked: a revocation''s own zero-unit line reports zero minutes left');
select is(
  app.authorization_balance_internal('a0680000-0000-0000-0000-00000000f017'),
  0, 'revoked: a revocation carrying NO lines still reports zero — not the withdrawn 240');

-- ═══ 5 · The shortfall fires at the boundary and not one minute early ═══════════════
-- Boundary client: 240 authorised minutes, two 120-minute visits. The running total reaches
-- exactly 240 and stops. Exactly covered is covered.
select is(
  app.detect_authorization_shortfall('a0680000-0000-0000-0000-00000000c001', now()),
  0, 'boundary: committed == remaining raises nothing — a rule that fires early is noise');

-- Shortfall client: 239 authorised minutes, the same two visits. The first is inside the
-- grant (120 <= 239); the second crosses it by exactly one minute.
select is(
  app.detect_authorization_shortfall('a0680000-0000-0000-0000-00000000c002', now()),
  1, 'shortfall: exactly one finding for the client whose calendar outruns the grant');
select is(
  (select count(*)::int from public.visit_exception
    where kind = 'authorization_shortfall'
      and visit_id = 'a0680000-0000-0000-0000-00000000e003'),
  0, 'shortfall: the FIRST visit is inside the grant and is not flagged');
select is(
  (select count(*)::int from public.visit_exception
    where kind = 'authorization_shortfall'
      and visit_id = 'a0680000-0000-0000-0000-00000000e004'),
  1, 'shortfall: the finding lands on the visit that tips the position, once');
select is(
  (select (e.evidence ->> 'overage_minutes')::int from public.visit_exception e
    where e.kind = 'authorization_shortfall'
      and e.visit_id = 'a0680000-0000-0000-0000-00000000e004'),
  1, 'shortfall: over by exactly one minute, and the payload says so');
select is(
  (select (e.evidence ->> 'remaining_minutes')::int from public.visit_exception e
    where e.kind = 'authorization_shortfall'
      and e.visit_id = 'a0680000-0000-0000-0000-00000000e004'),
  239, 'shortfall: remaining is the balance, carried as an integer');
select is(
  (select (e.evidence ->> 'committed_minutes')::int from public.visit_exception e
    where e.kind = 'authorization_shortfall'
      and e.visit_id = 'a0680000-0000-0000-0000-00000000e004'),
  240, 'shortfall: committed is the running total taken in scheduled order');
select is(
  (select e.evidence ->> 'authorization_line_id' from public.visit_exception e
    where e.kind = 'authorization_shortfall'
      and e.visit_id = 'a0680000-0000-0000-0000-00000000e004'),
  'a0680000-0000-0000-0000-00000000f002',
  'shortfall: the payload names WHICH grant is short, by id (IDs travel; content does not)');
select ok(
  (select e.caregiver_id from public.visit_exception e
    where e.kind = 'authorization_shortfall'
      and e.visit_id = 'a0680000-0000-0000-0000-00000000e004') is null,
  'shortfall: nobody is accused — a payer''s grant is not a caregiver''s conduct');

select is(
  app.detect_authorization_shortfall('a0680000-0000-0000-0000-00000000c002', now()),
  0, 'shortfall: re-running finds nothing new — idempotency is a return value, not an error');

-- D-016: the injectable clock is load-bearing, not decoration. Past the last scheduled visit
-- nothing is committed, so there is nothing to warn about.
select is(
  app.detect_authorization_shortfall('a0680000-0000-0000-0000-00000000c001',
                                     now() + interval '30 days'),
  0, 'clock: only work scheduled at or after p_now counts as committed');

select is(
  app.detect_authorization_shortfall('b0680000-0000-0000-0000-00000000c001', now()),
  0, 'isolation: a tenant with no authorisation and no calendar produces no findings');

-- ═══ 5b · A withdrawn grant is the LOUDEST case, never the quietest ════════════════
-- Both clients below have had their funding withdrawn and both still have a full calendar.
-- The detector's job is to say so. The second one is the case that used to go silent: the
-- revocation carries no lines, so a scan that joined authorisations to line rows produced
-- no row at all for that client and reported a clean bill of health on unfunded care.
select is(
  app.detect_authorization_shortfall('a0680000-0000-0000-0000-00000000c005', now()),
  1, 'revoked: a revocation with zero-unit lines raises — the work is unfunded');
select is(
  app.detect_authorization_shortfall('a0680000-0000-0000-0000-00000000c006', now()),
  1, 'revoked: a revocation carrying NO lines raises too — silence here was the defect');
select is(
  (select (e.evidence ->> 'remaining_minutes')::int from public.visit_exception e
    where e.kind = 'authorization_shortfall'
      and e.visit_id = 'a0680000-0000-0000-0000-00000000e012'),
  0, 'revoked: the finding says zero minutes remain, not the minutes the payer withdrew');

-- ═══ 5c · One visit draws from ONE grant, and it is the grant 0065 would name ═══════
-- c007 holds two live grants of 240 minutes and a calendar of 360. The client is funded
-- (360 of 480) and no charge would ever draw from both. The scan used to run a separate
-- running total against EVERY matching line, so it raised twice — once against a grant the
-- readiness gate would never have attributed a charge to. False accusations are how an
-- exception queue dies, and a finding against a grant that will not be used is one.
select is(
  app.detect_authorization_shortfall('a0680000-0000-0000-0000-00000000c007', now()),
  1, 'attribution: one finding, not one per matching grant');
select is(
  (select count(*)::int from public.visit_exception e
    where e.kind = 'authorization_shortfall'
      and e.evidence ->> 'authorization_line_id' = 'a0680000-0000-0000-0000-00000000f019'),
  0, 'attribution: nothing is raised against the grant no charge would draw from');

-- THE SCAN'S OWN OUTPUT, TIED TO THE CANONICAL RULE. app.authorization_shortfall_scan
-- applies §2c's ordering set-wise over the whole calendar rather than calling §2c once per
-- visit — a chain walk per visit measured thirty times slower — so the two are separate
-- expressions of one rule and could drift. This is what stops them: the line the DETECTOR
-- actually named for the tipping visit must be the line app.authorization_line_for returns
-- for that same visit. Not a spot check of the picker in isolation; the engine's real answer.
select is(
  (select e.evidence ->> 'authorization_line_id' from public.visit_exception e
    where e.kind = 'authorization_shortfall'
      and e.visit_id = 'a0680000-0000-0000-0000-00000000e015'),
  app.authorization_line_for('a0680000-0000-0000-0000-00000000c007',
                             'a0680000-0000-0000-0000-000000005701',
                             app.tenant_work_date('a0680000-0000-0000-0000-000000000001',
                                                  now() + interval '6 days'))::text,
  'attribution: the line the detector named is the line the shared picker returns');

-- The reconciliation itself, asserted rather than described. The right-hand expression is
-- 0065 §3.7's attribution rule written out independently — head of chain, service matching,
-- work date inside the window, most minutes left, `seq` as the tiebreak — and the shared
-- picker the detector now uses must return the same line. Two engines, one answer.
select is(
  app.authorization_line_for('a0680000-0000-0000-0000-00000000c007',
                             'a0680000-0000-0000-0000-000000005701',
                             app.tenant_work_date('a0680000-0000-0000-0000-000000000001',
                                                  now() + interval '2 days')),
  (select l.id
     from public.service_authorization a
     join public.service_authorization_line l on l.authorization_id = a.id
    where a.tenant_id = 'a0680000-0000-0000-0000-000000000001'
      and a.client_id = 'a0680000-0000-0000-0000-00000000c007'
      and a.kind <> 'revocation'
      and l.service_type_id = 'a0680000-0000-0000-0000-000000005701'
      and app.tenant_work_date('a0680000-0000-0000-0000-000000000001',
                               now() + interval '2 days')
          between a.effective_from and a.effective_to
      and not exists (select 1 from public.service_authorization sup
                       where sup.supersedes_id = a.id)
    order by app.authorization_balance_internal(l.id) desc nulls last, l.seq
    limit 1),
  'attribution: the detector and the readiness gate name the SAME line for the same visit');

-- The picker is definer plumbing on both counts: it answers a question about an identified
-- person's funding, and it is reached only from inside the engine.
select ok(not has_function_privilege('authenticated',
  'app.authorization_line_for(uuid,uuid,date)', 'execute'),
  'grants -: the attribution rule is not a client call');
select ok(not has_function_privilege('authenticated',
  'app.authorization_positions(uuid)', 'execute'),
  'grants -: nor is the live-position scan');

-- ═══ 6 · The D-024 projection guard is narrow ═══════════════════════════════════════
select is(
  (select verification_status from public.visit
    where id = 'a0680000-0000-0000-0000-00000000e004'),
  'pending',
  'projection: a shortfall on unworked care does not claim the evidence failed (0045 §1)');
select is(
  (select row_version from public.visit
    where id = 'a0680000-0000-0000-0000-00000000e004'),
  1,
  'projection: row_version is untouched — the sweep hands schedulers no merge conflicts');

-- The guard is narrow, and this is what proves it: a non-billing kind still moves the axis.
select ok(app.raise_visit_exception_internal(
  'a0680000-0000-0000-0000-000000000001', 'a0680000-0000-0000-0000-00000000e005',
  'a0680000-0000-0000-0000-0000000000c1', 'documentation_missing', 'warning', 'rule',
  'test.regression', '{}'::jsonb, 'visit:e005-regression', null, null) is not null,
  'projection: the raiser still raises for the seventeen shipped kinds');
select is(
  (select verification_status from public.visit
    where id = 'a0680000-0000-0000-0000-00000000e005'),
  'exception',
  'projection: the shipped kinds still project exactly as 0047 wrote them');

-- ═══ 7 · Invariant 7 on the machine path, and the sweep registration ════════════════
-- The detector ran above with no session tenant, which is the cron path: the audit row is
-- emitted by app.emit_audit_system as a system actor, and it is tied to THIS finding rather
-- than to whatever else the database happens to hold.
select ok(
  (select count(*) from audit.audit_event
    where tenant_id = 'a0680000-0000-0000-0000-000000000001'
      and action = 'visit_exception.authorization_shortfall'
      and actor_kind = 'system'
      and entity_type = 'visit_exception'
      and entity_id = (select e.id from public.visit_exception e
                        where e.kind = 'authorization_shortfall'
                          and e.visit_id = 'a0680000-0000-0000-0000-00000000e004')) = 1,
  'audit: the sweep''s finding lands on the ledger attributed to a system actor');
select ok(
  (select count(*) from public.domain_event
    where tenant_id = 'a0680000-0000-0000-0000-000000000001'
      and event_type = 'visit.exception.raised'
      and entity_id = (select e.id from public.visit_exception e
                        where e.kind = 'authorization_shortfall'
                          and e.visit_id = 'a0680000-0000-0000-0000-00000000e004')) = 1,
  'outbox: the same transaction wrote the domain_event (invariant 7)');
select is(
  (select count(*)::int from public.notification n
    where n.tenant_id = 'a0680000-0000-0000-0000-000000000001'),
  0,
  'notify: no template key was invented here — the closed map stays ST-265''s to extend');

-- Registration: the rule is inside the sweep that already runs.
select ok(
  app.sweep_visit_exceptions(now()) ? 'authorization_shortfall',
  'sweep: the shortfall rule is registered and reports its own count');
select is(app.sweep_visit_exceptions(now()) ->> 'ok', 'true',
  'sweep: the return shape still starts ok:true (docs/08 §2 convention)');

-- ═══ 8 · The PHI canary — and it cannot pass by accident ════════════════════════════
select is(
  (select count(*)::int from public.client
    where id = 'a0680000-0000-0000-0000-00000000c002' and last_name = 'Vandermerricke'),
  1, 'canary: the planted surname really is on the client row (the test is not vacuous)');
select is(
  (select count(*)::int from public.service_authorization
    where id = 'a0680000-0000-0000-0000-00000000a002'
      and authorization_ref = 'AUTH-SHORTFALL'),
  1, 'canary: the planted authorisation reference really is on the grant row');

select is(
  (select count(*)::int from public.visit_exception
    where evidence::text like '%Vandermerricke%'
       or evidence::text like '%AUTH-SHORTFALL%'),
  0, 'canary: neither the client name nor the payer reference reached exception evidence');
select is(
  (select count(*)::int from audit.audit_event
    where payload::text like '%Vandermerricke%' or payload::text like '%AUTH-SHORTFALL%'),
  0, 'canary: neither reached an audit payload');
select is(
  (select count(*)::int from public.domain_event
    where payload::text like '%Vandermerricke%' or payload::text like '%AUTH-SHORTFALL%'),
  0, 'canary: neither reached an outbox payload');

-- IDs and integers ONLY. The key set is asserted exactly, so a future writer cannot slip a
-- dollar figure, a payer reference, a unit grain or a free-text reason into the payload
-- without this failing.
select is(
  (select array_agg(q.k order by q.k) from (
     select jsonb_object_keys(e.evidence) as k from public.visit_exception e
      where e.kind = 'authorization_shortfall'
        and e.visit_id = 'a0680000-0000-0000-0000-00000000e004') q),
  array['authorization_line_id','committed_minutes','overage_minutes','remaining_minutes',
        'service_type_id','visit_minutes']::text[],
  'payload: exactly six keys — two ids and four minute figures');
select is(
  (select count(*)::int from public.visit_exception e
    where e.kind = 'authorization_shortfall' and e.evidence::text like '%$%'),
  0, 'payload: no dollar figure — there are no dollars in wave 2 to leak (D-034 clause 1)');

-- ═══ 9 · The granted read is gated to the caller's own reach (invariant 9) ═══════════
-- LAST ON PURPOSE, exactly as 0047 puts its first pg_temp.login far below the sweep: a
-- `set local` JWT claim survives `reset role` for the rest of the transaction, and a
-- lingering session tenant would flip app.raise_visit_exception_internal off its system
-- path and silently invalidate every assertion in section 7.
select pg_temp.login('a0680000-0000-0000-0000-0000000000ad', 'aal1');
select throws_like(
  $$select app.authorization_balance('a0680000-0000-0000-0000-00000000f003')$$,
  'CAREOS_AAL2_REQUIRED%',
  'gate: AAL1 cannot read a number about an identified person''s care (invariant 3)');

select pg_temp.login('a0680000-0000-0000-0000-0000000000de', 'aal2');
select throws_like(
  $$select app.authorization_balance('a0680000-0000-0000-0000-00000000f003')$$,
  'CAREOS_FORBIDDEN%',
  'gate: AAL2 without authorization.read is refused — the permission is the reach');

select pg_temp.login('b0680000-0000-0000-0000-0000000000ad', 'aal2');
select throws_like(
  $$select app.authorization_balance('a0680000-0000-0000-0000-00000000f003')$$,
  'CAREOS_NOT_FOUND%',
  'gate: another tenant gets NOT_FOUND, never FORBIDDEN — existence is not confirmed');

select pg_temp.login('a0680000-0000-0000-0000-0000000000ad', 'aal2');
select is(app.authorization_balance('a0680000-0000-0000-0000-00000000f003'),
  850, 'gate +: the permitted reader gets exactly the number the ledger holds');
reset role;

select * from finish();
rollback;
