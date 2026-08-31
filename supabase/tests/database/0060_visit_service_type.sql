-- pgTAP · visit service type (0060): that `app.schedule_visit` can finally name the
-- service a visit delivers and stores it; that the re-signature is a REPLACEMENT and not
-- an overload (D-029); that a cross-tenant service type is indistinguishable from an
-- absent one and a retired one is refused legibly; that `app.set_visit_service_type`
-- corrects a booked visit through the Lane-B order — ledger row, projection, audit and
-- outbox in one transaction — and is idempotent as a return value rather than an error;
-- and that the two things a NULL service type was breaking downstream now work: the 0044
-- payer_kind rung fires, and `app.build_evv_record` scores the service_type element
-- present.
--
-- ON THE EVV ASSERTION NOT BEING VACUOUS. `app.build_evv_record` (0049) does NOT
-- short-circuit on adapter configuration — the "no enabled adapter is a no-op" branch
-- (D-026) lives in `app.submit_evv`, one function later. The builder runs to completion
-- for every completed visit, so no fixture adapter is needed to reach the completeness
-- object. What DOES guard against a vacuous assertion is the negative control below: two
-- visits identical in every element except the service type, built in the same
-- transaction, one scoring the element true and complete and the other scoring it false
-- and incomplete. If the assertion were vacuous both would read the same.
-- @trace: ST-258, D-024, D-026, D-029, docs/17 §1.1, §3.4, §4.2
begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

-- ── Fixtures (synthetic only — Meadowbrook conventions, two tenants) ────────
insert into auth.users (id, email) values
  ('aaaaaaaa-0000-0000-0000-0000000006ad', 'st.admin.a@meadowbrook.test'),
  ('aaaaaaaa-0000-0000-0000-0000000006c1', 'st.cg1.a@meadowbrook.test'),
  ('bbbbbbbb-0000-0000-0000-0000000006ad', 'st.admin.b@brookmead.test');

insert into public.tenant (id, name) values
  ('aaaaaaaa-0000-0000-0000-000000000601', 'Service Type Tenant A'),
  ('bbbbbbbb-0000-0000-0000-000000000601', 'Service Type Tenant B');

insert into public.app_user (id, tenant_id, full_name, work_email, kind) values
  ('aaaaaaaa-0000-0000-0000-0000000006ad', 'aaaaaaaa-0000-0000-0000-000000000601',
   'ST Admin A', 'st.admin.a@meadowbrook.test', 'staff'),
  ('aaaaaaaa-0000-0000-0000-0000000006c1', 'aaaaaaaa-0000-0000-0000-000000000601',
   'ST Caregiver A1', 'st.cg1.a@meadowbrook.test', 'staff'),
  ('bbbbbbbb-0000-0000-0000-0000000006ad', 'bbbbbbbb-0000-0000-0000-000000000601',
   'ST Admin B', 'st.admin.b@brookmead.test', 'staff');

-- Keys the migrations insert into the catalog; re-stated so the file reads alone.
insert into public.permission (key, description) values
  ('schedule.read', 'test'), ('schedule.write', 'test'),
  ('policy.manage', 'test'), ('evv.read', 'test'), ('evv.manage', 'test')
on conflict (key) do nothing;

insert into public.role (id, tenant_id, key, name) values
  ('aaaaaaaa-0000-0000-0000-00000000060a', 'aaaaaaaa-0000-0000-0000-000000000601',
   'st_admin', 'ST Admin');
insert into public.role_permission (role_id, permission_key) values
  ('aaaaaaaa-0000-0000-0000-00000000060a', 'schedule.read'),
  ('aaaaaaaa-0000-0000-0000-00000000060a', 'schedule.write'),
  ('aaaaaaaa-0000-0000-0000-00000000060a', 'policy.manage'),
  ('aaaaaaaa-0000-0000-0000-00000000060a', 'evv.read'),
  ('aaaaaaaa-0000-0000-0000-00000000060a', 'evv.manage');
insert into public.user_role (user_id, role_id) values
  ('aaaaaaaa-0000-0000-0000-0000000006ad', 'aaaaaaaa-0000-0000-0000-00000000060a');
-- The caregiver holds no role at all: the probe for "the gate is a permission, not a login".

insert into public.client (id, tenant_id, first_name, last_name) values
  ('aaaaaaaa-0000-0000-0000-00000000c601', 'aaaaaaaa-0000-0000-0000-000000000601',
   'ST', 'ClientA');

-- Four service types. The retired one and the tenant-B one are the two refusal probes;
-- the Medicaid and private lines are the pair that makes the payer rung observable.
insert into public.service_type
  (id, tenant_id, code, name, evv_required, payer_kind, active) values
  ('aaaaaaaa-0000-0000-0000-000000005601', 'aaaaaaaa-0000-0000-0000-000000000601',
   'PCA', 'Personal Care Aide', true, 'medicaid', true),
  ('aaaaaaaa-0000-0000-0000-000000005602', 'aaaaaaaa-0000-0000-0000-000000000601',
   'COMPANION', 'Companion Care', false, 'private', true),
  ('aaaaaaaa-0000-0000-0000-000000005603', 'aaaaaaaa-0000-0000-0000-000000000601',
   'RETIRED', 'Retired Line', false, 'private', false),
  ('bbbbbbbb-0000-0000-0000-000000005601', 'bbbbbbbb-0000-0000-0000-000000000601',
   'PCA', 'Personal Care Aide', true, 'medicaid', true);

insert into public.service_location
  (id, tenant_id, client_id, kind, label, is_primary, created_by) values
  ('aaaaaaaa-0000-0000-0000-000000006601', 'aaaaaaaa-0000-0000-0000-000000000601',
   'aaaaaaaa-0000-0000-0000-00000000c601', 'primary_residence', 'Home', true,
   'aaaaaaaa-0000-0000-0000-0000000006ad');
insert into public.service_location_version
  (id, tenant_id, service_location_id, version_no, original_address, normalized_address,
   created_by) values
  ('aaaaaaaa-0000-0000-0000-000000006611', 'aaaaaaaa-0000-0000-0000-000000000601',
   'aaaaaaaa-0000-0000-0000-000000006601', 1,
   '901 Meadowbrook Ln, Baltimore, MD 21201', '901 MEADOWBROOK LN BALTIMORE MD 21201',
   'aaaaaaaa-0000-0000-0000-0000000006ad');

-- The 0044 migration's tenant loop ran before this tenant existed, so the floor is laid
-- here. Without it there is no resolution floor and every resolve raises.
select is(app.seed_visit_policy('aaaaaaaa-0000-0000-0000-000000000601'), 1,
  'fixture: the tenant policy floor is laid for tenant A');

-- Session simulator (identical to 002/003/0011/0049/0054).
create function pg_temp.login(p_user uuid, p_aal text) returns void
language plpgsql as $$
begin
  execute 'set local role authenticated';
  perform set_config('request.jwt.claims',
    json_build_object('sub', p_user, 'role', 'authenticated', 'aal', p_aal)::text, true);
end $$;
create function pg_temp.logout() returns void
language plpgsql as $$
begin
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
end $$;

-- ═══ 1 · Posture: the re-signature replaced, it did not overload (D-029) ═══
select is(
  (select count(*)::int from pg_proc p
     join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'app' and p.proname = 'schedule_visit'),
  1, 'D-029: exactly ONE app.schedule_visit exists — the re-signature dropped and '
     'recreated rather than overloading (an overload breaks PostgREST named args)');
select has_function('app', 'schedule_visit',
  array['uuid','timestamptz','timestamptz','uuid','uuid','text','uuid'],
  'D-029: the surviving signature is the seven-argument one carrying p_service_type');
select is(
  (select pg_get_function_arguments(p.oid) from pg_proc p
     join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'app' and p.proname = 'schedule_visit'),
  'p_client uuid, p_start timestamp with time zone, p_end timestamp with time zone, '
  'p_caregiver uuid DEFAULT NULL::uuid, p_shift uuid DEFAULT NULL::uuid, '
  'p_note text DEFAULT NULL::text, p_service_type uuid DEFAULT NULL::uuid',
  'D-029: p_service_type is defaulted and LAST, so every pre-0060 positional and named '
  'caller resolves to the new function unchanged');

select ok(has_function_privilege('authenticated',
  'app.schedule_visit(uuid,timestamptz,timestamptz,uuid,uuid,text,uuid)', 'execute'),
  'posture: authenticated can call the re-signed app.schedule_visit (the grant survived '
  'the drop)');
select ok(not has_function_privilege('anon',
  'app.schedule_visit(uuid,timestamptz,timestamptz,uuid,uuid,text,uuid)', 'execute'),
  'posture: anon cannot call app.schedule_visit');
select ok(not has_function_privilege('service_role',
  'app.schedule_visit(uuid,timestamptz,timestamptz,uuid,uuid,text,uuid)', 'execute'),
  'posture: service_role cannot call app.schedule_visit (invariant 6 — no request path)');

select ok(has_function_privilege('authenticated',
  'app.set_visit_service_type(uuid,uuid,text)', 'execute'),
  'posture: authenticated can call app.set_visit_service_type');
select ok(not has_function_privilege('anon',
  'app.set_visit_service_type(uuid,uuid,text)', 'execute'),
  'posture: anon cannot call app.set_visit_service_type');
select ok(not has_function_privilege('service_role',
  'app.set_visit_service_type(uuid,uuid,text)', 'execute'),
  'posture: service_role cannot call app.set_visit_service_type (invariant 6)');
select ok(not has_function_privilege('authenticated',
  'app.assert_service_type(uuid,uuid)', 'execute'),
  'posture: the shared validator is internal plumbing — no client reaches it directly');
select ok(not has_function_privilege('anon', 'app.assert_service_type(uuid,uuid)', 'execute'),
  'posture: anon cannot call app.assert_service_type');

-- The perimeter 0023 drew is still the perimeter: the RPC is the only writer.
select ok(not has_table_privilege('authenticated', 'public.visit', 'insert'),
  'posture: authenticated still has no INSERT on visit — app.schedule_visit is the way in');
select ok(not has_table_privilege('authenticated', 'public.visit', 'update'),
  'posture: authenticated still has no UPDATE on visit — the correction is RPC-only');
select ok(not has_table_privilege('authenticated', 'public.schedule_exception', 'update'),
  'posture: schedule_exception keeps no UPDATE grant (append-only ledger, invariant 1)');
select ok(not has_table_privilege('authenticated', 'public.schedule_exception', 'delete'),
  'posture: schedule_exception keeps no DELETE grant (append-only ledger, invariant 1)');

-- ═══ 2 · The defect itself: booking with a service type stores it ═════════
select pg_temp.login('aaaaaaaa-0000-0000-0000-0000000006ad', 'aal2');

select lives_ok(
  $$select app.schedule_visit('aaaaaaaa-0000-0000-0000-00000000c601',
      now() + interval '1 day', now() + interval '1 day 2 hours',
      p_note => 'st-with-type',
      p_service_type => 'aaaaaaaa-0000-0000-0000-000000005601')$$,
  'schedule_visit +: a visit can be booked naming its service type');
select is(
  (select service_type_id from public.visit where note = 'st-with-type'),
  'aaaaaaaa-0000-0000-0000-000000005601'::uuid,
  'ST-258: the p_service_type argument lands in visit.service_type_id — the defect this '
  'story exists for');

-- Backward compatibility is the whole point of a defaulted trailing parameter.
select lives_ok(
  $$select app.schedule_visit('aaaaaaaa-0000-0000-0000-00000000c601',
      now() + interval '2 days', now() + interval '2 days 2 hours',
      p_note => 'st-no-type')$$,
  'schedule_visit +: a pre-0060 call with no service type still books (the parameter is '
  'additive, not required)');
select is(
  (select service_type_id from public.visit where note = 'st-no-type'), null,
  'schedule_visit: omitting the service type leaves the column NULL, unchanged behaviour');

-- Positional callers must resolve too — the 0011 pgTAP file calls this way.
select lives_ok(
  $$select app.schedule_visit('aaaaaaaa-0000-0000-0000-00000000c601',
      now() + interval '3 days', now() + interval '3 days 2 hours', null, null,
      'st-positional')$$,
  'schedule_visit +: the six-argument positional call from before 0060 still resolves');

-- ═══ 3 · Refusals at booking ══════════════════════════════════════════════
select throws_like(
  $$select app.schedule_visit('aaaaaaaa-0000-0000-0000-00000000c601',
      now() + interval '4 days', now() + interval '4 days 2 hours',
      p_service_type => 'bbbbbbbb-0000-0000-0000-000000005601')$$,
  '%CAREOS_NOT_FOUND%',
  'schedule_visit -: another tenant''s service type is refused, and is indistinguishable '
  'from one that does not exist (no cross-tenant catalog oracle)');
select throws_like(
  $$select app.schedule_visit('aaaaaaaa-0000-0000-0000-00000000c601',
      now() + interval '4 days', now() + interval '4 days 2 hours',
      p_service_type => 'aaaaaaaa-0000-0000-0000-000000005603')$$,
  '%CAREOS_BAD_SERVICE_TYPE%',
  'schedule_visit -: a retired service type is refused legibly — a different fact from '
  '"not found", so the coordinator can act on it');
-- Nothing partial survived either refusal.
select is((select count(*)::int from public.visit
            where client_id = 'aaaaaaaa-0000-0000-0000-00000000c601'), 3,
  'schedule_visit -: a refused booking wrote no visit row');

-- The pre-existing guards are untouched by the re-signature.
select throws_like(
  $$select app.schedule_visit('aaaaaaaa-0000-0000-0000-00000000c601',
      now() + interval '5 days', now() + interval '4 days',
      p_service_type => 'aaaaaaaa-0000-0000-0000-000000005601')$$,
  '%CAREOS_BAD_WINDOW%',
  'schedule_visit -: CAREOS_BAD_WINDOW survived the re-signature');
select throws_like(
  $$select app.schedule_visit('bbbbbbbb-0000-0000-0000-00000000c601',
      now() + interval '5 days', now() + interval '5 days 2 hours')$$,
  '%CAREOS_NOT_FOUND%',
  'schedule_visit -: the client-tenancy gate survived the re-signature');
select throws_like(
  $$select app.schedule_visit('aaaaaaaa-0000-0000-0000-00000000c601',
      now() + interval '5 days', now() + interval '5 days 2 hours',
      p_caregiver => 'bbbbbbbb-0000-0000-0000-0000000006ad')$$,
  '%CAREOS_NOT_FOUND%',
  'schedule_visit -: the cross-tenant caregiver principal gate survived the re-signature');

select pg_temp.logout();
select pg_temp.login('aaaaaaaa-0000-0000-0000-0000000006c1', 'aal2');
select throws_ok(
  $$select app.schedule_visit('aaaaaaaa-0000-0000-0000-00000000c601',
      now() + interval '6 days', now() + interval '6 days 2 hours',
      p_service_type => 'aaaaaaaa-0000-0000-0000-000000005601')$$,
  '42501', null,
  'schedule_visit -: schedule.write is still required (the gate survived the re-signature)');

-- ═══ 4 · app.set_visit_service_type — gate, sanity, refusals ══════════════
select throws_ok(
  $$select app.set_visit_service_type(
      (select id from public.visit where note = 'st-no-type'),
      'aaaaaaaa-0000-0000-0000-000000005601', 'no permission')$$,
  '42501', null,
  'set_visit_service_type -: a caregiver without schedule.write is refused');

select pg_temp.logout();
select pg_temp.login('aaaaaaaa-0000-0000-0000-0000000006ad', 'aal1');
select throws_ok(
  $$select app.set_visit_service_type(
      (select id from public.visit where note = 'st-no-type'),
      'aaaaaaaa-0000-0000-0000-000000005601', 'single factor')$$,
  '42501', null,
  'set_visit_service_type -: an AAL1 session is refused (invariant 3 — the visit is PHI)');

select pg_temp.logout();
select pg_temp.login('aaaaaaaa-0000-0000-0000-0000000006ad', 'aal2');
select throws_like(
  $$select app.set_visit_service_type(
      (select id from public.visit where note = 'st-no-type'),
      'aaaaaaaa-0000-0000-0000-000000005601', '   ')$$,
  '%CAREOS_REASON_REQUIRED%',
  'set_visit_service_type -: a correction states a reason (blank is not a reason)');
select throws_like(
  $$select app.set_visit_service_type(
      (select id from public.visit where note = 'st-no-type'),
      null, 'clearing it')$$,
  '%CAREOS_BAD_SERVICE_TYPE%',
  'set_visit_service_type -: there is no path that CLEARS a service type — clearing '
  'removes an EVV element and un-fires the payer rung, which is a regression');
select throws_like(
  $$select app.set_visit_service_type(
      (select id from public.visit where note = 'st-no-type'),
      'bbbbbbbb-0000-0000-0000-000000005601', 'wrong tenant')$$,
  '%CAREOS_NOT_FOUND%',
  'set_visit_service_type -: a cross-tenant service type is refused');
select throws_like(
  $$select app.set_visit_service_type(
      (select id from public.visit where note = 'st-no-type'),
      'aaaaaaaa-0000-0000-0000-000000005603', 'retired line')$$,
  '%CAREOS_BAD_SERVICE_TYPE%',
  'set_visit_service_type -: a retired service type is refused');
select throws_like(
  $$select app.set_visit_service_type(
      '00000000-0000-0000-0000-0000000000ff',
      'aaaaaaaa-0000-0000-0000-000000005601', 'no such visit')$$,
  '%CAREOS_NOT_FOUND%',
  'set_visit_service_type -: an unknown visit is refused');
select is(
  (select service_type_id from public.visit where note = 'st-no-type'), null,
  'set_visit_service_type -: not one of the six refusals wrote anything');

-- ═══ 5 · The correction itself: ledger, projection, audit, outbox ═════════
select is(
  (select app.set_visit_service_type(
     (select id from public.visit where note = 'st-no-type'),
     'aaaaaaaa-0000-0000-0000-000000005602',
     'Booked as personal care; the authorisation is companion care.') ->> 'unchanged'),
  'false', 'set_visit_service_type +: the first correction reports a real change');
select is(
  (select service_type_id from public.visit where note = 'st-no-type'),
  'aaaaaaaa-0000-0000-0000-000000005602'::uuid,
  'set_visit_service_type +: the projection column carries the corrected service type');
select is(
  (select row_version from public.visit where note = 'st-no-type'), 2,
  'set_visit_service_type +: row_version moves — a scheduling-surface edit must be able '
  'to raise a keep-both conflict (invariant 11), unlike a back-office projection');

-- The ledger is the fact. One append-only row, kind and reason intact.
select is(
  (select count(*)::int from public.schedule_exception se
     join public.visit v on v.id = se.visit_id
    where v.note = 'st-no-type' and se.kind = 'service_change'),
  1, 'set_visit_service_type +: exactly one append-only schedule_exception row of kind '
     'service_change records the correction (the assign_visit/reassignment precedent)');
select is(
  (select se.note from public.schedule_exception se
     join public.visit v on v.id = se.visit_id
    where v.note = 'st-no-type' and se.kind = 'service_change'),
  'Booked as personal care; the authorisation is companion care.',
  'set_visit_service_type +: the coordinator''s reason is kept on the ledger row, which '
  'is the only lawful home for staff free text');
select is(
  (select se.created_by from public.schedule_exception se
     join public.visit v on v.id = se.visit_id
    where v.note = 'st-no-type' and se.kind = 'service_change'),
  'aaaaaaaa-0000-0000-0000-0000000006ad'::uuid,
  'set_visit_service_type +: the ledger row is attributed to the actor, not to the system');

-- Audit (invariant 7). Emitted from the RPC body because no trigger covers this field:
-- app.audit_visit branches only on status and caregiver. Read as postgres — the audit
-- chain and the outbox are not client-readable surfaces (the 0011 convention).
select pg_temp.logout();
select is(
  (select count(*)::int from audit.audit_event
    where action = 'visit.service_type_change' and entity_type = 'visit'
      and entity_id = (select id from public.visit where note = 'st-no-type')),
  1, 'set_visit_service_type +: exactly one visit.service_type_change audit event '
     '(invariant 7)');
select is(
  (select payload ->> 'to_service_type' from audit.audit_event
    where action = 'visit.service_type_change'
      and entity_id = (select id from public.visit where note = 'st-no-type')),
  'aaaaaaaa-0000-0000-0000-000000005602',
  'set_visit_service_type +: the audit payload names what the service type became');
select is(
  (select payload ->> 'from_service_type' from audit.audit_event
    where action = 'visit.service_type_change'
      and entity_id = (select id from public.visit where note = 'st-no-type')),
  null, 'set_visit_service_type +: the audit payload names what it was — NULL here, which '
        'is exactly the defect being corrected');
-- The ledger row carries its own audit event too, from the 0011 trigger.
select is(
  (select count(*)::int from audit.audit_event
    where action = 'schedule_exception.service_change'),
  1, 'set_visit_service_type +: the ledger insert emits schedule_exception.service_change '
     'through the 0011 trigger — the new kind is audited like every other kind');

-- Invariant 5: the reason is staff free text and never leaves the ledger column.
select is(
  (select count(*)::int from audit.audit_event
    where payload::text like '%authorisation is companion care%'),
  0, 'invariant 5: the correction reason never reaches an audit payload');
select is(
  (select count(*)::int from public.domain_event
    where payload::text like '%authorisation is companion care%'),
  0, 'invariant 5: the correction reason never reaches an outbox payload');

-- Outbox (invariant 7), same transaction, IDs only.
select is(
  (select count(*)::int from public.domain_event
    where event_type = 'visit.service_type_changed' and entity_type = 'visit'
      and entity_id = (select id from public.visit where note = 'st-no-type')),
  1, 'set_visit_service_type +: exactly one visit.service_type_changed outbox event in '
     'the same transaction (invariant 7)');
select is(
  (select payload ->> 'to_service_type' from public.domain_event
    where event_type = 'visit.service_type_changed'
      and entity_id = (select id from public.visit where note = 'st-no-type')),
  'aaaaaaaa-0000-0000-0000-000000005602',
  'set_visit_service_type +: the outbox payload carries catalog IDs a consumer refetches '
  'from under its own RLS');

-- ═══ 6 · Idempotency is a return value, never an error (0023) ═════════════
select pg_temp.login('aaaaaaaa-0000-0000-0000-0000000006ad', 'aal2');
select is(
  (select app.set_visit_service_type(
     (select id from public.visit where note = 'st-no-type'),
     'aaaaaaaa-0000-0000-0000-000000005602', 'same again') ->> 'unchanged'),
  'true', 'set_visit_service_type +: re-applying the same service type returns unchanged '
          'rather than raising');
select is(
  (select count(*)::int from public.schedule_exception se
     join public.visit v on v.id = se.visit_id
    where v.note = 'st-no-type' and se.kind = 'service_change'),
  1, 'set_visit_service_type +: the no-op appended no second ledger row');
select is(
  (select row_version from public.visit where note = 'st-no-type'), 2,
  'set_visit_service_type +: the no-op did not bump row_version');

-- ═══ 7 · Downstream 1 — the 0044 payer_kind rung fires ════════════════════
-- One payer-scoped policy with a distinctive threshold. The tenant floor's default is 7.
select lives_ok(
  $$select app.upsert_visit_policy('payer_kind', null, 'medicaid',
      '{"late_threshold_minutes": 3}'::jsonb,
      'ST-258 probe: Medicaid work has a tighter late threshold.')$$,
  'fixture: a payer_kind=medicaid policy version exists');

select is(
  (select (app.resolve_visit_policy(v.client_id, v.service_type_id)).scope_kind
     from public.visit v where v.note = 'st-with-type'),
  'payer_kind',
  'ST-258 downstream 1: a visit booked WITH a service type resolves on the payer_kind '
  'rung — the rung that could never fire while app.schedule_visit had no parameter');
select is(
  (select (app.resolve_visit_policy(v.client_id, v.service_type_id)).late_threshold_minutes
     from public.visit v where v.note = 'st-with-type'),
  3, 'ST-258 downstream 1: and the Medicaid threshold is the one actually applied');

-- Negative control: the same client, the same policies, no service type on the visit.
select is(
  (select (app.resolve_visit_policy(v.client_id, v.service_type_id)).scope_kind
     from public.visit v where v.note = 'st-positional'),
  'tenant',
  'ST-258 downstream 1 (control): with no service type the ladder falls through to the '
  'tenant floor — which is what every RPC-booked visit did before 0060');
select is(
  (select (app.resolve_visit_policy(v.client_id, v.service_type_id)).late_threshold_minutes
     from public.visit v where v.note = 'st-positional'),
  7, 'ST-258 downstream 1 (control): and the agency default is applied instead');

-- ═══ 8 · Downstream 2 — the EVV service_type element is present ═══════════
-- Scaffolding only: a delivered visit needs a completed status, a bound location version
-- and a clock pair before app.build_evv_record has anything to canonicalise. Written as
-- postgres with no session, so the seed guard keeps the audit and outbox ledgers holding
-- only what the RPCs above actually emitted.
select pg_temp.logout();
update public.visit
   set status = 'completed',
       service_location_id = 'aaaaaaaa-0000-0000-0000-000000006601',
       service_location_version_id = 'aaaaaaaa-0000-0000-0000-000000006611',
       caregiver_id = 'aaaaaaaa-0000-0000-0000-0000000006c1'
 where note in ('st-with-type', 'st-positional');

insert into public.visit_event
  (tenant_id, visit_id, caregiver_id, event_type, occurred_at, method)
select 'aaaaaaaa-0000-0000-0000-000000000601', v.id,
       'aaaaaaaa-0000-0000-0000-0000000006c1', e.event_type, e.at, 'web'
  from public.visit v
 cross join (values ('clock_in',  timestamptz '2026-06-01 13:00:00+00'),
                    ('clock_out', timestamptz '2026-06-01 15:00:00+00')) as e(event_type, at)
 where v.note in ('st-with-type', 'st-positional');

-- Build both records once, in one transaction. A second call on the same visit takes the
-- `unchanged` branch, which does not return element_completeness at all — so the results
-- are captured rather than recomputed.
select pg_temp.login('aaaaaaaa-0000-0000-0000-0000000006ad', 'aal2');
create temp table st_evv as
select 'with_type' as which,
       app.build_evv_record((select id from public.visit where note = 'st-with-type')) as r;
insert into st_evv
select 'without_type',
       app.build_evv_record((select id from public.visit where note = 'st-positional'));

select is(
  (select (r -> 'element_completeness') ->> 'service_type' from st_evv where which = 'with_type'),
  'true',
  'ST-258 downstream 2: app.build_evv_record scores element_completeness.service_type '
  'true for a visit booked through app.schedule_visit with a service type');
select is(
  (select r ->> 'is_complete' from st_evv where which = 'with_type'),
  'true',
  'ST-258 downstream 2: and all six §1.1 elements are present, so the record is '
  'transmittable rather than refused by app.submit_evv');
select is(
  (select r ->> 'evv_status' from st_evv where which = 'with_type'),
  'pending',
  'ST-258 downstream 2: evv_required is now readable off the Medicaid service type, so '
  'the visit projects to pending instead of silently to not_required');

-- The control that makes the three assertions above non-vacuous: same client, same
-- caregiver, same location version, same clock pair, no service type.
select is(
  (select (r -> 'element_completeness') ->> 'service_type' from st_evv where which = 'without_type'),
  'false',
  'ST-258 downstream 2 (control): the identical visit with no service type scores the '
  'element false — the assertion above is measuring the service type and nothing else');
select is(
  (select r ->> 'is_complete' from st_evv where which = 'without_type'),
  'false',
  'ST-258 downstream 2 (control): and its record is incomplete, which is what every '
  'RPC-booked visit was before 0060');

-- The builder reached the completeness object with no EVV adapter configured at all,
-- which is the shipped Maryland posture (D-026) — the adapter gate lives in
-- app.submit_evv, so nothing above is vacuously true for want of an adapter.
select is((select count(*)::int from public.evv_adapter
            where tenant_id = 'aaaaaaaa-0000-0000-0000-000000000601'), 0,
  'ST-258 downstream 2: the two records above were built with NO adapter row in this '
  'tenant, so the completeness assertions are not masked by an early return');

-- ═══ 9 · A correction on a completed visit is still allowed ═══════════════
-- The point of the RPC: the wrong payer is usually discovered during EVV review, after
-- the visit is delivered. Refusing on `completed` would close the door it exists to open.
select is(
  (select app.set_visit_service_type(
     (select id from public.visit where note = 'st-with-type'),
     'aaaaaaaa-0000-0000-0000-000000005602',
     'EVV review: this hour was private pay, not Medicaid.') ->> 'unchanged'),
  'false',
  'set_visit_service_type +: a completed visit can still be corrected — that is when the '
  'wrong service type is normally found');
select is(
  (select service_type_id from public.visit where note = 'st-with-type'),
  'aaaaaaaa-0000-0000-0000-000000005602'::uuid,
  'set_visit_service_type +: and the correction landed');
-- Invariant 1: the EVV assertion made under the OLD service type is untouched. A rebuild
-- appends a superseding record; it does not rewrite this one.
select is(
  (select r.service_type_id from public.evv_record r
     join public.visit v on v.id = r.source_visit_id
    where v.note = 'st-with-type' and r.supersedes_id is null),
  'aaaaaaaa-0000-0000-0000-000000005601'::uuid,
  'invariant 1: correcting the visit did NOT rewrite the append-only EVV record built '
  'under the old service type — the plan is mutable, the assertion is not');

select pg_temp.logout();
select * from finish();
rollback;
