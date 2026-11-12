-- pgTAP · 0066 billing policy: the tenant floor is mandatory (no floor ⇒
-- CAREOS_RATE_MISSING), the floor ships at 0.00 because a rate has no defensible default,
-- the ladder resolves client → service_type → payer_kind → tenant and folds field by
-- field, a scheduled version does not govern until it starts, A RESOLUTION FOR A PAST
-- DATE IS REPRODUCIBLE AFTER A LATER VERSION LANDS (the assertion the whole append-only
-- argument rests on), the table is append-only at BOTH layers, and a rate is readable
-- ONLY by a principal holding billing.amounts — a coordinator who can clear a hold does
-- not thereby learn what the agency negotiated.
-- Style mirrors 0044_visit_policy.sql, whose ladder this copies.
-- @trace: ST-267, D-014, D-017, D-024, D-034
begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

-- ── Fixtures (synthetic only — Meadowbrook conventions, two tenants) ───────
-- Every figure below is an arbitrary synthetic number chosen to make the arithmetic
-- visible. No rate, grain or minimum here is any payer's actual term, and none may be
-- read as one (D-034 clause 2, D-017).
insert into auth.users (id, email) values
  ('aaaaaaaa-0000-0000-0000-0000000000bd', 'bil.admin.a@meadowbrook.test'),
  ('aaaaaaaa-0000-0000-0000-0000000000c0', 'bil.coord.a@meadowbrook.test'),
  ('aaaaaaaa-0000-0000-0000-0000000000c1', 'bil.cg1.a@meadowbrook.test'),
  ('bbbbbbbb-0000-0000-0000-0000000000bd', 'bil.admin.b@brookmead.test');

insert into public.tenant (id, name) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'Billing Tenant A'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'Billing Tenant B');

insert into public.app_user (id, tenant_id, full_name, work_email, kind) values
  ('aaaaaaaa-0000-0000-0000-0000000000bd', 'aaaaaaaa-0000-0000-0000-000000000001',
   'Billing Admin A', 'bil.admin.a@meadowbrook.test', 'staff'),
  ('aaaaaaaa-0000-0000-0000-0000000000c0', 'aaaaaaaa-0000-0000-0000-000000000001',
   'Billing Coordinator A', 'bil.coord.a@meadowbrook.test', 'staff'),
  ('aaaaaaaa-0000-0000-0000-0000000000c1', 'aaaaaaaa-0000-0000-0000-000000000001',
   'Billing Caregiver A1', 'bil.cg1.a@meadowbrook.test', 'staff'),
  ('bbbbbbbb-0000-0000-0000-0000000000bd', 'bbbbbbbb-0000-0000-0000-000000000001',
   'Billing Admin B', 'bil.admin.b@brookmead.test', 'staff');

-- billing.amounts is inserted by the migration. billing.read is the ratified sibling key
-- that lands with the readiness story; it is created here only so the coordinator holds
-- SOMETHING and the split is tested against a principal who is not merely unprivileged.
insert into public.permission (key, description) values
  ('billing.amounts', 'test'), ('billing.read', 'test')
on conflict (key) do nothing;

insert into public.role (id, tenant_id, key, name) values
  ('aaaaaaaa-0000-0000-0000-00000000e0bd', 'aaaaaaaa-0000-0000-0000-000000000001',
   'bil_admin', 'Billing Admin'),
  ('aaaaaaaa-0000-0000-0000-00000000e0c0', 'aaaaaaaa-0000-0000-0000-000000000001',
   'bil_coord', 'Billing Coordinator'),
  ('bbbbbbbb-0000-0000-0000-00000000e0bd', 'bbbbbbbb-0000-0000-0000-000000000001',
   'bil_admin', 'Billing Admin');
insert into public.role_permission (role_id, permission_key) values
  ('aaaaaaaa-0000-0000-0000-00000000e0bd', 'billing.amounts'),
  ('aaaaaaaa-0000-0000-0000-00000000e0bd', 'billing.read'),
  ('aaaaaaaa-0000-0000-0000-00000000e0c0', 'billing.read'),
  ('bbbbbbbb-0000-0000-0000-00000000e0bd', 'billing.amounts');
insert into public.user_role (user_id, role_id) values
  ('aaaaaaaa-0000-0000-0000-0000000000bd', 'aaaaaaaa-0000-0000-0000-00000000e0bd'),
  ('aaaaaaaa-0000-0000-0000-0000000000c0', 'aaaaaaaa-0000-0000-0000-00000000e0c0'),
  ('bbbbbbbb-0000-0000-0000-0000000000bd', 'bbbbbbbb-0000-0000-0000-00000000e0bd');

-- Two tenant-A clients: c001 gets a client-scope rate, c002 never does, so the ladder can
-- be observed with and without its top rung.
insert into public.client (id, tenant_id, first_name, last_name) values
  ('aaaaaaaa-0000-0000-0000-00000000c001', 'aaaaaaaa-0000-0000-0000-000000000001',
   'Billing', 'ClientA1'),
  ('aaaaaaaa-0000-0000-0000-00000000c002', 'aaaaaaaa-0000-0000-0000-000000000001',
   'Billing', 'ClientA2'),
  ('bbbbbbbb-0000-0000-0000-00000000c001', 'bbbbbbbb-0000-0000-0000-000000000001',
   'Billing', 'ClientB');

-- PCA is medicaid and will carry its OWN service_type rate; COMPANION is private and
-- carries none, so it is the rung that exposes payer_kind inheritance.
insert into public.service_type (id, tenant_id, code, name, evv_required, payer_kind) values
  ('aaaaaaaa-0000-0000-0000-000000006601', 'aaaaaaaa-0000-0000-0000-000000000001',
   'PCA', 'Personal Care Aide', true, 'medicaid'),
  ('aaaaaaaa-0000-0000-0000-000000006602', 'aaaaaaaa-0000-0000-0000-000000000001',
   'COMPANION', 'Companion', false, 'private');

-- Session simulator (identical to 002/003/0011/0043/0044).
create function pg_temp.login(p_user uuid, p_aal text) returns void
language plpgsql as $$
begin
  execute 'set local role authenticated';
  perform set_config('request.jwt.claims',
    json_build_object('sub', p_user, 'role', 'authenticated', 'aal', p_aal)::text, true);
end $$;

-- ═══ Invariant: RLS enabled AND forced (docs/07 §1 convention 4) ═══════════
select is(
  (select count(*)::int from pg_class c join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public' and c.relkind = 'r' and c.relname = 'billing_policy'
      and (not c.relrowsecurity or not c.relforcerowsecurity)),
  0, 'RLS is enabled + forced on billing_policy');

-- One policy, for SELECT only: there is no INSERT/UPDATE/DELETE policy because there are
-- no such grants — the RPC is the only writer.
select is(
  (select array_agg(cmd::text order by cmd::text) from pg_policies
    where schemaname = 'public' and tablename = 'billing_policy'),
  array['SELECT'],
  'billing_policy +: exactly one policy exists, and it is for SELECT');

-- ═══ The resolver fails CLOSED · three ways in, all shut (DN-0066f) ════════
-- A money resolver that answers rather than refuses is a security defect, and the shape
-- that made it one here is worth stating precisely: app.current_tenant_id() is null for a
-- SEPARATED principal, for a member of a suspended tenant and for a disabled agent
-- identity (0022). A resolver that treats "no session tenant" as "skip the gates"
-- therefore answers exactly the principals the perimeter exists to shut out — while
-- refusing a serving admin of another agency. All three closures are asserted, because
-- the first one is the one an ordinary reading of the code misses.
select throws_like(
  $$select app.resolve_billing_policy('aaaaaaaa-0000-0000-0000-00000000c001')$$,
  '%CAREOS_NO_TENANT_CONTEXT%',
  'resolve -: with no session principal at all, a rate is refused, never returned');

select pg_temp.login('deadbeef-0000-0000-0000-00000000dead', 'aal2');
select is(app.current_tenant_id(), null,
  'resolve -: a principal with no app_user row has no session tenant (the setup)');
select throws_like(
  $$select app.resolve_billing_policy('aaaaaaaa-0000-0000-0000-00000000c001')$$,
  '%CAREOS_NO_TENANT_CONTEXT%',
  'resolve -: a JWT naming no principal of any agency is refused');

-- The separated-employee case, which is the one that matters commercially: the person who
-- left on Friday must not read what the agency negotiated on Monday.
reset role;
update public.app_user set status = 'separated'
 where id = 'aaaaaaaa-0000-0000-0000-0000000000c1';
select pg_temp.login('aaaaaaaa-0000-0000-0000-0000000000c1', 'aal2');
select is(app.current_tenant_id(), null,
  'resolve -: a separated principal has no session tenant (0022 — the setup)');
select throws_like(
  $$select app.resolve_billing_policy('aaaaaaaa-0000-0000-0000-00000000c001')$$,
  '%CAREOS_NO_TENANT_CONTEXT%',
  'resolve -: a separated principal cannot read the rate their old agency negotiated');
reset role;
update public.app_user set status = 'active'
 where id = 'aaaaaaaa-0000-0000-0000-0000000000c1';

-- ═══ An unconfigured agency fails loudly, not quietly ══════════════════════
-- Nothing is seeded for these tenants: the migration seeded the tenants that existed when
-- it ran, and these were created inside this transaction. Asked by a principal who is
-- entitled to the answer, the answer is still a refusal — there is no rate to give.
select pg_temp.login('aaaaaaaa-0000-0000-0000-0000000000bd', 'aal2');
select throws_like(
  $$select app.resolve_billing_policy('aaaaaaaa-0000-0000-0000-00000000c001')$$,
  '%CAREOS_RATE_MISSING%',
  'resolve -: an agency with no tenant-scope row raises CAREOS_RATE_MISSING');
reset role;

-- ═══ The tenant floor: seeded once, and it ships at 0.00 ═══════════════════
select is(app.seed_billing_policy('aaaaaaaa-0000-0000-0000-000000000001'), 1,
  'seed +: the first call lays the tenant floor');
select is(app.seed_billing_policy('aaaaaaaa-0000-0000-0000-000000000001'), 0,
  'seed +: a second call is a no-op (idempotent, the 0038 pattern)');
select is(
  (select count(*)::int from public.billing_policy
    where tenant_id = 'aaaaaaaa-0000-0000-0000-000000000001'),
  1, 'seed +: exactly one policy row exists after seeding twice');

-- 0.00 is not a price. It is the absence of one, and it is the whole of DN-0066c: any
-- other number here would be an invented rate that works quietly and wrongly.
select is(
  (select jsonb_build_object(
            'scope_kind', bp.scope_kind, 'version_no', bp.version_no,
            'rate', bp.bill_rate::text, 'grain', bp.unit_grain,
            'mpu', bp.minutes_per_unit, 'rounding', bp.unit_rounding,
            'minimum', bp.minimum_billable_minutes)
     from public.billing_policy bp
    where bp.tenant_id = 'aaaaaaaa-0000-0000-0000-000000000001'),
  jsonb_build_object(
    'scope_kind', 'tenant', 'version_no', 1, 'rate', '0.00', 'grain', 'hour',
    'mpu', 60, 'rounding', 'exact', 'minimum', 0),
  'seed +: the floor carries a zero rate and the documented unit shape');

-- created_by FKs a real principal: the seeder attributes the floor to a member of the
-- tenant rather than inventing an author (it returns 0 when there is nobody).
select ok(
  exists (select 1 from public.app_user u
           join public.billing_policy bp on bp.created_by = u.id
          where bp.tenant_id = 'aaaaaaaa-0000-0000-0000-000000000001'
            and u.tenant_id = 'aaaaaaaa-0000-0000-0000-000000000001'
            and u.status = 'active'),
  'seed +: the floor is attributed to an active member of the tenant');

-- ═══ Read posture: billing.amounts, and no AAL2 (DN-0066d) ═════════════════
select pg_temp.login('aaaaaaaa-0000-0000-0000-0000000000bd', 'aal2');
select is((select count(*)::int from public.billing_policy), 1,
  'billing_policy +: a principal holding billing.amounts reads the rate');

reset role;
select pg_temp.login('aaaaaaaa-0000-0000-0000-0000000000bd', 'aal1');
select is((select count(*)::int from public.billing_policy), 1,
  'billing_policy +: the same principal reads it at AAL1 — a rate row carries no PHI');

-- The split that DN-0066d exists for: a coordinator clearing a hold must not thereby
-- learn the agency''s negotiated terms.
reset role;
select pg_temp.login('aaaaaaaa-0000-0000-0000-0000000000c0', 'aal2');
select is((select count(*)::int from public.billing_policy), 0,
  'billing_policy -: billing.read alone reads no rates (the ratified permission split)');
select throws_like(
  $$select app.resolve_billing_policy('aaaaaaaa-0000-0000-0000-00000000c001')$$,
  '%CAREOS_FORBIDDEN%',
  'resolve -: the resolver carries the same gate the SELECT policy does');

reset role;
select pg_temp.login('aaaaaaaa-0000-0000-0000-0000000000c1', 'aal2');
select is((select count(*)::int from public.billing_policy), 0,
  'billing_policy -: a caregiver with no billing permissions reads no rates');

reset role;
select pg_temp.login('bbbbbbbb-0000-0000-0000-0000000000bd', 'aal2');
select is((select count(*)::int from public.billing_policy), 0,
  'billing_policy -: tenant-B admin sees no tenant-A rate (tenant isolation)');

-- ═══ Append-only, at both layers ═══════════════════════════════════════════
reset role;
select throws_like(
  $$update public.billing_policy set bill_rate = 999.00$$,
  '%CAREOS_APPEND_ONLY%',
  'billing_policy -: UPDATE raises CAREOS_APPEND_ONLY (even as superuser)');
select throws_like(
  $$delete from public.billing_policy$$,
  '%CAREOS_APPEND_ONLY%',
  'billing_policy -: DELETE raises CAREOS_APPEND_ONLY');

select ok(has_table_privilege('authenticated', 'public.billing_policy', 'select'),
  'billing_policy +: authenticated holds the SELECT grant');
select ok(not has_table_privilege('authenticated', 'public.billing_policy', 'update'),
  'billing_policy -: authenticated has no UPDATE grant (append-only)');
select ok(not has_table_privilege('authenticated', 'public.billing_policy', 'delete'),
  'billing_policy -: authenticated has no DELETE grant (append-only)');
select ok(not has_table_privilege('authenticated', 'public.billing_policy', 'insert'),
  'billing_policy -: authenticated has no INSERT grant (lane-B: the RPC is the only way in)');

-- ═══ Function surface (0001/0007 posture) ══════════════════════════════════
select ok(has_function_privilege('authenticated',
  'app.resolve_billing_policy(uuid,uuid,timestamptz)', 'execute'),
  'lane-b +: authenticated can call app.resolve_billing_policy');
select ok(has_function_privilege('authenticated',
  'app.upsert_billing_policy(text,uuid,text,jsonb,text)', 'execute'),
  'lane-b +: authenticated can call app.upsert_billing_policy');
select ok(not has_function_privilege('anon',
  'app.resolve_billing_policy(uuid,uuid,timestamptz)', 'execute'),
  'lane-b -: anon cannot call app.resolve_billing_policy');
select ok(not has_function_privilege('anon',
  'app.upsert_billing_policy(text,uuid,text,jsonb,text)', 'execute'),
  'lane-b -: anon cannot call app.upsert_billing_policy');
select ok(not has_function_privilege('authenticated',
  'app.billing_policy_chain(uuid,uuid,uuid,timestamptz)', 'execute'),
  'lane-b -: the candidate ladder is internal plumbing, not a client call');
select ok(not has_function_privilege('authenticated',
  'app.seed_billing_policy(uuid,uuid)', 'execute'),
  'lane-b -: authenticated cannot lay a tenant floor directly');
select ok(not has_function_privilege('authenticated',
  'app.audit_billing_policy()', 'execute'),
  'lane-b -: the audit trigger function is not callable by clients');

-- ═══ Refusals ══════════════════════════════════════════════════════════════
select pg_temp.login('aaaaaaaa-0000-0000-0000-0000000000c0', 'aal2');
select throws_like(
  $$select app.upsert_billing_policy('tenant', null, null,
      '{"bill_rate": 99.00}'::jsonb, 'coordinator tries')$$,
  '%CAREOS_FORBIDDEN%',
  'upsert -: billing.read without billing.amounts cannot author a rate');

reset role;
select pg_temp.login('aaaaaaaa-0000-0000-0000-0000000000bd', 'aal1');
select throws_like(
  $$select app.upsert_billing_policy('tenant', null, null,
      '{"bill_rate": 99.00}'::jsonb, 'unverified session')$$,
  '%CAREOS_AAL2_REQUIRED%',
  'upsert -: billing.amounts at AAL1 is refused (invariant 3 posture)');

reset role;
select pg_temp.login('aaaaaaaa-0000-0000-0000-0000000000bd', 'aal2');
select throws_like(
  $$select app.upsert_billing_policy('agency', null, null, '{}'::jsonb, 'typo')$$,
  '%CAREOS_BAD_SCOPE%',
  'upsert -: an unknown scope kind is refused');
select throws_like(
  $$select app.upsert_billing_policy('tenant',
      'aaaaaaaa-0000-0000-0000-00000000c001', null, '{}'::jsonb, 'confused scope')$$,
  '%CAREOS_BAD_SCOPE%',
  'upsert -: a tenant rate that names a scope id is refused');
select throws_like(
  $$select app.upsert_billing_policy('client', null, null, '{}'::jsonb, 'which client?')$$,
  '%CAREOS_BAD_SCOPE%',
  'upsert -: a client rate with no scope id is refused');
select throws_like(
  $$select app.upsert_billing_policy('payer_kind', null, 'cash', '{}'::jsonb, 'bad payer')$$,
  '%CAREOS_BAD_SCOPE%',
  'upsert -: a payer kind outside the service_type enum is refused');
select throws_like(
  $$select app.upsert_billing_policy('client', 'aaaaaaaa-0000-0000-0000-00000000c001',
      'medicaid', '{}'::jsonb, 'value on the wrong scope')$$,
  '%CAREOS_BAD_SCOPE%',
  'upsert -: only a payer_kind rate may carry a scope value');
select throws_like(
  $$select app.upsert_billing_policy('tenant', null, null,
      '{"bill_rate": 30.00}'::jsonb, '   ')$$,
  '%CAREOS_REASON_REQUIRED%',
  'upsert -: a rate change without a reason is refused');
select throws_like(
  $$select app.upsert_billing_policy('tenant', null, null,
      '{"rate": 30.00}'::jsonb, 'typo in the key')$$,
  '%CAREOS_BAD_SETTING%',
  'upsert -: an unknown setting key is refused, never silently dropped');
select throws_like(
  $$select app.upsert_billing_policy('client', 'bbbbbbbb-0000-0000-0000-00000000c001',
      null, '{}'::jsonb, 'cross-tenant client')$$,
  '%CAREOS_NOT_FOUND%',
  'upsert -: a scope naming another tenant''s client is not found (tenant isolation)');
select throws_like(
  $$select app.upsert_billing_policy('tenant', null, null,
      '{"effective_until": "2020-01-01T00:00:00Z"}'::jsonb, 'ends before it starts')$$,
  '%CAREOS_BAD_WINDOW%',
  'upsert -: a rate version that ends before it starts is refused');

-- Constraint-layer backstop: a negative rate is not a discount, and under D-034 there is
-- no credit, adjustment or write-off for it to mean instead.
-- Both deltas below are stated in full, so they clear the unit-shape rules above and
-- reach the constraint layer, which is what these two assertions are about: the CHECK is
-- the backstop under the RPC, not a duplicate of it.
select throws_like(
  $$select app.upsert_billing_policy('tenant', null, null,
      '{"bill_rate": -5.00, "unit_grain": "hour", "minutes_per_unit": 60}'::jsonb,
      'negative is not a discount')$$,
  '%chk_billing_policy_bill_rate%',
  'upsert -: a negative bill rate is refused by the CHECK');
select throws_like(
  $$select app.upsert_billing_policy('tenant', null, null,
      '{"unit_grain": "hour", "minutes_per_unit": 0}'::jsonb, 'undefined division')$$,
  '%chk_billing_policy_unit_shape%',
  'upsert -: a zero-minute unit is refused by the CHECK');

-- ═══ Authoring, and the specificity ladder ═════════════════════════════════
-- A price and the unit it is quoted in are one statement (DN-0066i). The seeded floor
-- carries hour/60 as a documented default, but the first time a human puts a NUMBER on
-- it they must say what the number is per — the same 24.00 is one price per hour and
-- twice that per half hour, and a defaulted divisor is where that silently goes wrong.
select throws_like(
  $$select app.upsert_billing_policy('tenant', null, null,
      '{"bill_rate": 24.00}'::jsonb, 'a rate with no unit')$$,
  '%CAREOS_UNIT_SHAPE_REQUIRED%',
  'upsert -: the first rate on a scope cannot leave its unit to a default');
select throws_like(
  $$select app.upsert_billing_policy('tenant', null, null,
      '{"bill_rate": 24.00, "unit_grain": "hour"}'::jsonb, 'label without divisor')$$,
  '%CAREOS_UNIT_SHAPE_REQUIRED%',
  'upsert -: a unit label with no minutes behind it is refused (the pair moves together)');
select throws_like(
  $$select app.upsert_billing_policy('tenant', null, null,
      '{"minutes_per_unit": 30}'::jsonb, 'divisor without label')$$,
  '%CAREOS_UNIT_SHAPE_REQUIRED%',
  'upsert -: and a divisor with no label is refused too — a row would assert a lie');

select is(
  (app.upsert_billing_policy('tenant', null, null,
     '{"bill_rate": 24.00, "unit_grain": "hour", "minutes_per_unit": 60}'::jsonb,
     'Agency floor rate set at the June board meeting.') ->> 'version_no')::int,
  2, 'upsert +: pricing the floor appends version 2');
select is(
  (select bp.supersedes_id from public.billing_policy bp
    where bp.tenant_id = 'aaaaaaaa-0000-0000-0000-000000000001'
      and bp.scope_kind = 'tenant' and bp.version_no = 2),
  (select bp.id from public.billing_policy bp
    where bp.tenant_id = 'aaaaaaaa-0000-0000-0000-000000000001'
      and bp.scope_kind = 'tenant' and bp.version_no = 1),
  'upsert +: version 2 supersedes version 1 (the chain is explicit, not implied)');
select is(
  (app.resolve_billing_policy('aaaaaaaa-0000-0000-0000-00000000c002')).bill_rate,
  24.00::numeric, 'resolve +: the newest in-force tenant version governs');
select is(
  (app.resolve_billing_policy('aaaaaaaa-0000-0000-0000-00000000c002')).minutes_per_unit,
  60, 'resolve +: a rate-only edit left the unit shape exactly where it was');

-- Idempotence is a return value, never an error, and never a second identical version.
select is(
  app.upsert_billing_policy('tenant', null, null,
    '{"bill_rate": 24.00, "unit_grain": "hour", "minutes_per_unit": 60}'::jsonb,
    'same save, pressed twice') ->> 'unchanged',
  'true', 'upsert +: re-saving an identical rate reports unchanged');
-- A later edit inherits the unit shape freely: by now it is a statement an author made
-- and the ledger holds, not a column default nobody chose.
select is(
  app.upsert_billing_policy('tenant', null, null,
    '{"bill_rate": 24.00}'::jsonb, 'a rate-only edit, once the unit is on record')
    ->> 'unchanged',
  'true', 'upsert +: once the unit is authored, a rate-only save is allowed again');
select is(
  (select count(*)::int from public.billing_policy bp
    where bp.tenant_id = 'aaaaaaaa-0000-0000-0000-000000000001'
      and bp.scope_kind = 'tenant'),
  2, 'upsert +: the unchanged save appended no version');

-- Rung 2: a service_type rate, quoted in a different grain. It inherits the FLOOR at
-- write time (DN-0066a). The 30-minute grain is an arithmetic illustration and is not any
-- payer's unit definition.
select is(
  (app.upsert_billing_policy('service_type', 'aaaaaaaa-0000-0000-0000-000000006601',
     null, '{"bill_rate": 31.50, "unit_grain": "half_hour",
              "minutes_per_unit": 30, "unit_rounding": "floor"}'::jsonb,
     'Personal care is quoted in half-hour units.') ->> 'version_no')::int,
  1, 'upsert +: a new scope starts its own chain at version 1');
select is(
  (select bp.supersedes_id from public.billing_policy bp
    where bp.scope_kind = 'service_type'
      and bp.scope_id = 'aaaaaaaa-0000-0000-0000-000000006601'),
  null, 'upsert +: a new scope supersedes nothing — it inherits values, not a chain');
select is(
  (app.resolve_billing_policy('aaaaaaaa-0000-0000-0000-00000000c002',
     'aaaaaaaa-0000-0000-0000-000000006601')).bill_rate,
  31.50::numeric, 'resolve +: the service_type rung outranks the tenant floor');
select is(
  (app.resolve_billing_policy('aaaaaaaa-0000-0000-0000-00000000c002',
     'aaaaaaaa-0000-0000-0000-000000006601')).minutes_per_unit,
  30, 'resolve +: the whole unit shape moves with the rung that won');
select is(
  (app.resolve_billing_policy('aaaaaaaa-0000-0000-0000-00000000c002',
     'aaaaaaaa-0000-0000-0000-000000006601')).minimum_billable_minutes,
  0, 'resolve +: the service_type row inherited the floor''s untouched settings');
select is(
  (app.resolve_billing_policy('aaaaaaaa-0000-0000-0000-00000000c002')).bill_rate,
  24.00::numeric,
  'resolve -: with no service type named, the service_type rung is not a candidate');

-- Rung 3: payer_kind. COMPANION is private-pay and has no service_type rate, so the payer
-- rung is what governs it — and the payer literal comes from the service type, not from a
-- payer row (which does not exist yet, deliberately).
select is(
  (app.upsert_billing_policy('payer_kind', null, 'private',
     '{"bill_rate": 38.00, "unit_grain": "hour", "minutes_per_unit": 60}'::jsonb,
     'Private-pay work carries the agency''s standard private rate.') ->> 'version_no')::int,
  1, 'upsert +: a payer_kind rate is authored against the literal, not a row');
select is(
  (app.resolve_billing_policy('aaaaaaaa-0000-0000-0000-00000000c002',
     'aaaaaaaa-0000-0000-0000-000000006602')).bill_rate,
  38.00::numeric,
  'resolve +: a service type with no rate of its own inherits its payer''s');
select is(
  (app.resolve_billing_policy('aaaaaaaa-0000-0000-0000-00000000c002',
     'aaaaaaaa-0000-0000-0000-000000006601')).bill_rate,
  31.50::numeric, 'resolve +: the medicaid PCA rate outranks the private payer rung');

-- Rung 1: the client, and the defect this rung used to hide (DN-0066i). The ladder is
-- ratified and the client rung SHOULD win — that is what a per-client contract is. What
-- must never happen is that it wins carrying a rate nobody authored. Before this file
-- refused it, a save whose only stated field was a forty-five minute minimum created a
-- client rung holding the FLOOR's 24.00/hour, which outranked that client's own
-- 31.50/half-hour personal-care rate: ninety approved minutes went from 94.50 to 36.00,
-- with `ok: true` and no rate named anywhere in the request, the response or the ledger.
-- The control below is the price of that same work one line before the client row exists.
select is(
  (select round(floor(90::numeric / p.minutes_per_unit) * p.bill_rate, 2)
     from app.resolve_billing_policy('aaaaaaaa-0000-0000-0000-00000000c001',
            'aaaaaaaa-0000-0000-0000-000000006601') p),
  94.50::numeric,
  'D1 control: ninety minutes of this client''s personal care prices at 94.50 today');
select throws_like(
  $$select app.upsert_billing_policy('client', 'aaaaaaaa-0000-0000-0000-00000000c001',
      null, '{"unit_rounding": "ceil"}'::jsonb,
      'round this client''s partial units up')$$,
  '%CAREOS_RATE_REQUIRED%',
  'upsert -: a client rung that states no rate is refused — it would reprice silently');
select is(
  (select round(floor(90::numeric / p.minutes_per_unit) * p.bill_rate, 2)
     from app.resolve_billing_policy('aaaaaaaa-0000-0000-0000-00000000c001',
            'aaaaaaaa-0000-0000-0000-000000006601') p),
  94.50::numeric,
  'D1: the refused save changed no price — the client''s work still prices at 94.50');
select throws_like(
  $$select app.upsert_billing_policy('client', 'aaaaaaaa-0000-0000-0000-00000000c001',
      null, '{"bill_rate": 26.00}'::jsonb, 'a rate with no unit')$$,
  '%CAREOS_UNIT_SHAPE_REQUIRED%',
  'upsert -: and a client rate must say what unit it is quoted in, not borrow one');

-- Authored properly, repricing is exactly what a client contract is for — and now it is a
-- number a human typed, with a reason, on a row that says which rung it sits on.
select is(
  (app.upsert_billing_policy('client', 'aaaaaaaa-0000-0000-0000-00000000c001', null,
     '{"bill_rate": 26.00, "unit_grain": "hour", "minutes_per_unit": 60}'::jsonb,
     'This client''s contract prices all care at the agency hourly rate plus two.')
   ->> 'scope_kind'),
  'client', 'upsert +: a client-scope rate that states its price and unit is authored');
select is(
  (app.resolve_billing_policy('aaaaaaaa-0000-0000-0000-00000000c001',
     'aaaaaaaa-0000-0000-0000-000000006601')).scope_kind,
  'client', 'resolve +: the client rung is the head of the ladder');
select is(
  (app.resolve_billing_policy('aaaaaaaa-0000-0000-0000-00000000c001',
     'aaaaaaaa-0000-0000-0000-000000006601')).bill_rate,
  26.00::numeric,
  'resolve +: the client rung governs with the rate its author typed, not an inherited one');
select is(
  (app.resolve_billing_policy('aaaaaaaa-0000-0000-0000-00000000c001',
     'aaaaaaaa-0000-0000-0000-000000006601')).minutes_per_unit,
  60, 'resolve +: and with the unit its author stated');
select is(
  (app.resolve_billing_policy('aaaaaaaa-0000-0000-0000-00000000c001',
     'aaaaaaaa-0000-0000-0000-000000006601')).minimum_billable_minutes,
  0, 'resolve +: the inert minimum still comes from the floor');
-- What a new scope DOES still inherit is the remainder rule — arithmetic rather than a
-- figure, and the half of the unit shape that cannot misquote a price (DN-0066a).
select is(
  (app.resolve_billing_policy('aaaaaaaa-0000-0000-0000-00000000c001',
     'aaaaaaaa-0000-0000-0000-000000006601')).unit_rounding,
  'exact',
  'resolve +: and the remainder rule is inherited from the floor, not from the PCA row');

-- ═══ Dimensional soundness: the rate's unit IS the divisor (DN-0066g) ══════
-- The rate is quoted per UNIT; the units are counted by dividing approved MINUTES by
-- minutes_per_unit. So the label and the divisor are two halves of one statement, and a
-- row where they disagree prices work in one grain and describes it in another — the
-- error the plan names for the authorisation line, arriving on the rate side of the same
-- arithmetic (docs/designs/revenue-cycle.md:245-247).
--
-- The assertion below is written to FAIL IF THE TWO GRAINS WERE SWAPPED: personal care is
-- quoted at 31.50 the half hour, so ninety approved minutes is three units and 94.50. Had
-- the row carried the floor's hour/60 against the same figure it would be one unit and
-- 31.50 — a third of the invoice. The arithmetic itself belongs to the charge story; what
-- is asserted here is that the divisor that comes back is the one the rate was quoted in.
select is(
  (select round(floor(90::numeric / p.minutes_per_unit) * p.bill_rate, 2)
     from app.resolve_billing_policy('aaaaaaaa-0000-0000-0000-00000000c002',
            'aaaaaaaa-0000-0000-0000-000000006601') p),
  94.50::numeric,
  'dimension: ninety minutes at a half-hourly 31.50 is 94.50 — swap the grain and it is not');
select is(
  (select jsonb_build_object('grain', p.unit_grain, 'mpu', p.minutes_per_unit,
                             'rate', p.bill_rate::text)
     from app.resolve_billing_policy('aaaaaaaa-0000-0000-0000-00000000c002',
            'aaaaaaaa-0000-0000-0000-000000006601') p),
  jsonb_build_object('grain', 'half_hour', 'mpu', 30, 'rate', '31.50'),
  'dimension: the label, the divisor and the figure resolve as one statement');

-- The drift that used to be reachable: a same-scope edit naming only the label produced a
-- row asserting that a visit is thirty minutes, so a ninety-minute visit invoiced as
-- "3 visits" while the money was computed in half hours.
select throws_like(
  $$select app.upsert_billing_policy('service_type',
      'aaaaaaaa-0000-0000-0000-000000006601', null,
      '{"unit_grain": "visit"}'::jsonb, 'we quote per visit now')$$,
  '%CAREOS_UNIT_SHAPE_REQUIRED%',
  'dimension -: relabelling the unit without restating the minutes is refused');
select is(
  (select count(*)::int from public.billing_policy bp
    where bp.tenant_id = 'aaaaaaaa-0000-0000-0000-000000000001'
      and bp.unit_grain = 'hour' and bp.minutes_per_unit <> 60),
  0, 'dimension -: no stored row claims an hour is anything other than sixty minutes');

-- ═══ Levers that are stored, saved, and applied by nothing ═════════════════
-- A money lever a coordinator can set and believe is worse than an absent one. Two of
-- them are refused at the door rather than saved green: a minimum billable time (nothing
-- applies it — the charge derivation refuses any policy carrying one, `0067:834-848`),
-- and a program-scope rate (nothing can join a client to a program, so the rung can never
-- fire — DN-0066b). Both refusals are deletions-in-waiting, not permanent doctrine.
select throws_like(
  $$select app.upsert_billing_policy('service_type',
      'aaaaaaaa-0000-0000-0000-000000006602', null,
      '{"minimum_billable_minutes": 45}'::jsonb, 'contracted minimum')$$,
  '%CAREOS_POLICY_UNSUPPORTED%',
  'inert -: a minimum billable time cannot be saved while nothing applies it');
select is(
  (select count(*)::int from public.billing_policy bp
    where bp.minimum_billable_minutes <> 0),
  0, 'inert -: so no stored row carries a minimum that would price nothing differently');
select throws_like(
  $$select app.upsert_billing_policy('program',
      'aaaaaaaa-0000-0000-0000-00000000c001', null,
      '{"bill_rate": 40.00, "unit_grain": "hour", "minutes_per_unit": 60}'::jsonb,
      'a rate for a program that cannot be resolved')$$,
  '%CAREOS_BAD_SCOPE%',
  'inert -: a program rate is refused — it would be stored and never applied to any work');
select ok(
  exists (select 1 from pg_constraint
           where conrelid = 'public.billing_policy'::regclass and contype = 'c'
             and pg_get_constraintdef(oid) ~ 'program'),
  'inert +: the program rung stays pinned in the scope CHECK, ready for the entity');

-- ═══ Tenant isolation on the resolution path ═══════════════════════════════
reset role;
select pg_temp.login('bbbbbbbb-0000-0000-0000-0000000000bd', 'aal2');
select throws_like(
  $$select app.resolve_billing_policy('aaaaaaaa-0000-0000-0000-00000000c001')$$,
  '%CAREOS_NOT_FOUND%',
  'resolve -: a tenant-B principal cannot resolve a tenant-A client''s rate');

-- ═══ Tenant B: bootstrap and the floor requirement ═════════════════════════
select throws_like(
  $$select app.upsert_billing_policy('client', 'bbbbbbbb-0000-0000-0000-00000000c001',
      null, '{"bill_rate": 30.00}'::jsonb, 'no floor yet')$$,
  '%CAREOS_RATE_MISSING%',
  'upsert -: a narrower scope cannot be priced before the agency has defaults');
select is(
  (app.upsert_billing_policy('tenant', null, null,
     '{"bill_rate": 27.25, "unit_grain": "hour", "minutes_per_unit": 60}'::jsonb,
     'Opening agency rate.') ->> 'version_no')::int,
  2, 'upsert +: authoring the tenant scope first lays the floor, then prices it');
select is(
  (select bp.bill_rate from public.billing_policy bp
    where bp.tenant_id = 'bbbbbbbb-0000-0000-0000-000000000001'
      and bp.scope_kind = 'tenant' and bp.version_no = 1),
  0.00::numeric,
  'upsert +: the bootstrapped version 1 is the zero floor, honestly recorded');
select is(
  (app.resolve_billing_policy('bbbbbbbb-0000-0000-0000-00000000c001')).bill_rate,
  27.25::numeric, 'resolve +: tenant B now resolves to its own floor');

-- ═══ Clock: a scheduled version does not govern until it starts ════════════
reset role;
select pg_temp.login('aaaaaaaa-0000-0000-0000-0000000000bd', 'aal2');
select is(
  (app.upsert_billing_policy('service_type', 'aaaaaaaa-0000-0000-0000-000000006601',
     null, ('{"bill_rate": 33.75, "effective_from": "'
            || (now() + interval '30 days')::text || '"}')::jsonb,
     'Rate increase agreed for next month.') ->> 'version_no')::int,
  2, 'upsert +: a rate increase can be scheduled ahead as version 2');
select is(
  (app.resolve_billing_policy('aaaaaaaa-0000-0000-0000-00000000c002',
     'aaaaaaaa-0000-0000-0000-000000006601')).bill_rate,
  31.50::numeric,
  'resolve +: next month''s rate does not govern today (version 1 is still in force)');
select is(
  (app.resolve_billing_policy('aaaaaaaa-0000-0000-0000-00000000c002',
     'aaaaaaaa-0000-0000-0000-000000006601', now() + interval '31 days')).bill_rate,
  33.75::numeric,
  'resolve +: asked about next month, the scheduled version governs (D-016 clock)');

-- ═══ THE LOAD-BEARING ONE ══════════════════════════════════════════════════
-- The whole append-only argument for this table reduces to a single claim: a charge
-- computed in March re-derives identically in June, after a rate change has landed and
-- taken effect. Here version 2 is already in force at now()+31d — and a resolution asked
-- about a date before it started still returns version 1, by id, by version number and by
-- rate. If this assertion ever fails, every historical invoice this agency has issued
-- becomes unreproducible.
select is(
  (app.resolve_billing_policy('aaaaaaaa-0000-0000-0000-00000000c002',
     'aaaaaaaa-0000-0000-0000-000000006601', now() + interval '31 days')).version_no,
  2, 'reproducibility: version 2 really is in force at the later date (control)');
select is(
  (app.resolve_billing_policy('aaaaaaaa-0000-0000-0000-00000000c002',
     'aaaaaaaa-0000-0000-0000-000000006601', now())).version_no,
  1, 'reproducibility: a resolution for the earlier date still names version 1');
select is(
  (app.resolve_billing_policy('aaaaaaaa-0000-0000-0000-00000000c002',
     'aaaaaaaa-0000-0000-0000-000000006601', now())).bill_rate,
  31.50::numeric,
  'reproducibility: and returns the rate that was in force then, not the newer one');
select is(
  (app.resolve_billing_policy('aaaaaaaa-0000-0000-0000-00000000c002',
     'aaaaaaaa-0000-0000-0000-000000006601', now())).id,
  (select bp.id from public.billing_policy bp
    where bp.scope_kind = 'service_type'
      and bp.scope_id = 'aaaaaaaa-0000-0000-0000-000000006601'
      and bp.version_no = 1),
  'reproducibility: it is the same row, by id — the charge''s policy_id still resolves');
select is(
  (select count(*)::int from public.billing_policy bp
    where bp.scope_kind = 'service_type'
      and bp.scope_id = 'aaaaaaaa-0000-0000-0000-000000006601'),
  2, 'reproducibility: both versions survive — the rate change appended, it did not edit');

-- ═══ Invariant 7 · audit + outbox, and no rate in either payload ═══════════
reset role;
select is(
  (select count(*)::int from audit.audit_event
    where action = 'billing_policy.version_created'
      and entity_type = 'billing_policy'
      and entity_id = (select bp.id from public.billing_policy bp
                        where bp.scope_kind = 'client'
                          and bp.scope_id = 'aaaaaaaa-0000-0000-0000-00000000c001')),
  1, 'audit: authoring a rate version emits exactly one audit event (invariant 7)');
select ok(
  not exists (select 1 from audit.audit_event
               where action = 'billing_policy.version_created'
                 and payload ? 'change_reason'),
  'audit -: the reason a rate changed is staff free text and stays off the payload');
select ok(
  not exists (select 1 from audit.audit_event
               where action = 'billing_policy.version_created'
                 and payload ? 'bill_rate'),
  'audit -: the negotiated rate stays off the payload (DN-0066d, and the charge carries it)');
select ok(
  not exists (select 1 from audit.audit_event
               where action = 'billing_policy.version_created'
                 and payload ? 'unit_grain'),
  'audit -: the grain LABEL is open text and stays off the payload (the 0064:221 posture)');
select ok(
  exists (select 1 from audit.audit_event
           where action = 'billing_policy.version_created'
             and payload ? 'minutes_per_unit' and payload ? 'unit_rounding'),
  'audit +: the CLOSED half of the unit shape is on the payload, so units stay explicable');
select is(
  (select count(*)::int from public.domain_event
    where event_type = 'billing.policy.updated'
      and entity_id = (select bp.id from public.billing_policy bp
                        where bp.scope_kind = 'client'
                          and bp.scope_id = 'aaaaaaaa-0000-0000-0000-00000000c001')),
  1, 'outbox: the same change emits one billing.policy.updated event (invariant 7)');
select ok(
  not exists (select 1 from public.domain_event
               where event_type = 'billing.policy.updated'
                 and (payload ? 'bill_rate' or payload ? 'change_reason')),
  'outbox -: the outbox payload is IDs, enums and a version number only (invariant 5)');

-- ═══ Constraint layer: the shapes the resolver could never match ═══════════
select throws_ok(
  $$insert into public.billing_policy (tenant_id, scope_kind, scope_id, version_no,
                                       created_by)
    values ('aaaaaaaa-0000-0000-0000-000000000001', 'tenant',
            'aaaaaaaa-0000-0000-0000-00000000c001', 99,
            'aaaaaaaa-0000-0000-0000-0000000000bd')$$,
  '23514', null,
  'constraint -: a tenant-scope row carrying a scope id is refused');
select throws_ok(
  $$insert into public.billing_policy (tenant_id, scope_kind, scope_id, scope_value,
                                       version_no, created_by)
    values ('aaaaaaaa-0000-0000-0000-000000000001', 'client',
            'aaaaaaaa-0000-0000-0000-00000000c002', 'medicaid', 99,
            'aaaaaaaa-0000-0000-0000-0000000000bd')$$,
  '23514', null,
  'constraint -: only a payer_kind row may carry a scope value');
select throws_ok(
  $$insert into public.billing_policy (tenant_id, scope_kind, version_no, bill_rate,
                                       created_by)
    values ('aaaaaaaa-0000-0000-0000-000000000001', 'tenant', 99, -1.00,
            'aaaaaaaa-0000-0000-0000-0000000000bd')$$,
  '23514', null,
  'constraint -: a negative rate cannot be written by any future importer either');
select throws_ok(
  $$insert into public.billing_policy (tenant_id, scope_kind, version_no, unit_grain,
                                       created_by)
    values ('aaaaaaaa-0000-0000-0000-000000000001', 'tenant', 99, '   ',
            'aaaaaaaa-0000-0000-0000-0000000000bd')$$,
  '23514', null,
  'constraint -: a blank grain label is a transcription that lost what it recorded');
-- The NULLS NOT DISTINCT clause is what makes the tenant scope uniquely versioned at all:
-- under default NULL semantics this duplicate would be accepted.
select throws_ok(
  $$insert into public.billing_policy (tenant_id, scope_kind, version_no, created_by)
    values ('aaaaaaaa-0000-0000-0000-000000000001', 'tenant', 1,
            'aaaaaaaa-0000-0000-0000-0000000000bd')$$,
  '23505', null,
  'constraint -: a second tenant-scope version 1 collides (nulls not distinct)');

-- ═══ D-034 boundary, asserted rather than promised ═════════════════════════
-- The refusal that keeps doc 01's non-goal intact is structural, so it is worth a test
-- that fails the day somebody adds the column that ends it. No money-movement concept may
-- appear as a column name on this table — and the check is by concept, because an enum
-- value named `cash` satisfies a table-name refusal and defeats its purpose.
select is(
  (select count(*)::int from information_schema.columns
    where table_schema = 'public' and table_name = 'billing_policy'
      and (column_name::text ~ ('(payment|remit|receivable|write_off|writeoff'
                       || '|adjustment|ledger_account|gl_account|trial_balance'
                       || '|card|bank|aging)'))),
  0, 'D-034 -: no money-movement column exists on billing_policy');
select is(
  (select count(*)::int from pg_constraint
    where conrelid = 'public.billing_policy'::regclass and contype = 'c'
      and pg_get_constraintdef(oid) ~ '''(cash|payment|write_off|bad_debt|ar)'''),
  0, 'D-034 -: no money-movement value is admissible by any CHECK on billing_policy');
-- Clause 2: this table holds a place for a payer's unit grain and asserts nothing about
-- what any payer's grain IS. Nothing in the shipped DDL names a code set or a filing rule.
select is(
  (select count(*)::int from information_schema.columns
    where table_schema = 'public' and table_name = 'billing_policy'
      and (column_name::text ~ '(procedure|hcpcs|cpt|modifier|fee_schedule|filing|claim)')),
  0, 'D-034 clause 2 -: no procedure code, modifier, fee schedule or filing window');
-- Condition 7: retention is unruled (V14), so this table implements none of it.
select is(
  (select count(*)::int from information_schema.columns
    where table_schema = 'public' and table_name = 'billing_policy'
      and column_name::text in ('retention_until','legal_hold','purge_after','destroy_at')),
  0, 'D-034 condition 7 -: no retention behaviour ships on billing_policy (V14 unruled)');

reset role;
select * from finish();
rollback;
