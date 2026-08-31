-- pgTAP · Payer dimension and client coverage (0063): that the ruling this migration
-- makes about two un-mappable payer vocabularies is enforced rather than asserted —
-- `payer.kind` still holds exactly `service_type.payer_kind`'s value set,
-- `payer.intake_payer_type` still holds exactly `client.payer_type`'s, and those two
-- source sets are still NOT equal to each other, so nothing merged them; that `payer` is
-- tenant-scoped, permission-free to read (the argued 0018:88 exception), deliberately NOT
-- append-only, and writable only through its RPCs; that `client_coverage` is AAL2-gated,
-- append-only in BOTH directions, readable by the authorisation desk and by a nurse on
-- the client's own care team and by nobody else; that a correction appends beside its
-- antecedent and the head of chain is the superseding row; that idempotency is a return
-- value and staleness is a legible refusal; that audit AND outbox both land in the same
-- transaction as the row and NEITHER survives a raised exception; and that no client name,
-- no correction reason and no coverage date reaches an audit payload, an outbox payload or
-- a queue message (invariant 5).
-- @trace: ST-260, D-034, D-015, D-018, D-020
begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

-- ── Fixtures (synthetic only — Meadowbrook conventions, two tenants) ────────
insert into auth.users (id, email) values
  ('aaaaaaaa-0000-0000-0000-0000000000ad', 'cov.coord.a@meadowbrook.test'),
  ('aaaaaaaa-0000-0000-0000-0000000000d1', 'cov.nurse.a@meadowbrook.test'),
  ('aaaaaaaa-0000-0000-0000-0000000000c2', 'cov.cg.a@meadowbrook.test'),
  ('aaaaaaaa-0000-0000-0000-00000000005e', 'cov.gone.a@meadowbrook.test'),
  ('bbbbbbbb-0000-0000-0000-0000000000ad', 'cov.coord.b@brookmead.test');

insert into public.tenant (id, name) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'Coverage Tenant A'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'Coverage Tenant B');

-- The separated principal holds the SAME role as the coordinator and differs only in
-- status. That is the point: it proves the perimeter is identity state, not role state.
insert into public.app_user (id, tenant_id, full_name, work_email, kind, status) values
  ('aaaaaaaa-0000-0000-0000-0000000000ad', 'aaaaaaaa-0000-0000-0000-000000000001',
   'Coverage Coordinator A', 'cov.coord.a@meadowbrook.test', 'staff', 'active'),
  ('aaaaaaaa-0000-0000-0000-0000000000d1', 'aaaaaaaa-0000-0000-0000-000000000001',
   'Nurse A', 'cov.nurse.a@meadowbrook.test', 'staff', 'active'),
  ('aaaaaaaa-0000-0000-0000-0000000000c2', 'aaaaaaaa-0000-0000-0000-000000000001',
   'Caregiver A', 'cov.cg.a@meadowbrook.test', 'staff', 'active'),
  ('aaaaaaaa-0000-0000-0000-00000000005e', 'aaaaaaaa-0000-0000-0000-000000000001',
   'Separated Coordinator A', 'cov.gone.a@meadowbrook.test', 'staff', 'separated'),
  ('bbbbbbbb-0000-0000-0000-0000000000ad', 'bbbbbbbb-0000-0000-0000-000000000001',
   'Coverage Coordinator B', 'cov.coord.b@brookmead.test', 'staff', 'active');

insert into public.role (id, tenant_id, key, name) values
  ('aaaaaaaa-0000-0000-0000-00000000e0ad', 'aaaaaaaa-0000-0000-0000-000000000001',
   'coverage_desk', 'Coverage Desk'),
  ('bbbbbbbb-0000-0000-0000-00000000e0ad', 'bbbbbbbb-0000-0000-0000-000000000001',
   'coverage_desk', 'Coverage Desk');
insert into public.role_permission (role_id, permission_key) values
  ('aaaaaaaa-0000-0000-0000-00000000e0ad', 'authorization.read'),
  ('aaaaaaaa-0000-0000-0000-00000000e0ad', 'authorization.manage'),
  ('bbbbbbbb-0000-0000-0000-00000000e0ad', 'authorization.read'),
  ('bbbbbbbb-0000-0000-0000-00000000e0ad', 'authorization.manage');
insert into public.user_role (user_id, role_id) values
  ('aaaaaaaa-0000-0000-0000-0000000000ad', 'aaaaaaaa-0000-0000-0000-00000000e0ad'),
  ('aaaaaaaa-0000-0000-0000-00000000005e', 'aaaaaaaa-0000-0000-0000-00000000e0ad'),
  ('bbbbbbbb-0000-0000-0000-0000000000ad', 'bbbbbbbb-0000-0000-0000-00000000e0ad');

-- 'Meriwether' is the canary value: a client name that must appear on the row and in no
-- payload anywhere.
-- c002 is the chain-identity and atomicity subject, and it is deliberately NOT on the
-- nurse's care team: every chain written against it is invisible to her, so the caseload
-- counts asserted further down keep meaning exactly what they meant before.
insert into public.client (id, tenant_id, first_name, last_name) values
  ('aaaaaaaa-0000-0000-0000-00000000c001', 'aaaaaaaa-0000-0000-0000-000000000001',
   'Coverage', 'Meriwether'),
  ('aaaaaaaa-0000-0000-0000-00000000c002', 'aaaaaaaa-0000-0000-0000-000000000001',
   'Coverage', 'Ashford'),
  ('bbbbbbbb-0000-0000-0000-00000000c001', 'bbbbbbbb-0000-0000-0000-000000000001',
   'Coverage', 'ClientB');

-- The nurse is care-team-only: no authorization permission of any kind. She is the probe
-- for "a clinician on the case reads her own client's coverage and nobody else's".
insert into public.care_team_assignment (tenant_id, client_id, user_id, role_on_case) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'aaaaaaaa-0000-0000-0000-00000000c001',
   'aaaaaaaa-0000-0000-0000-0000000000d1', 'rn_case_manager');

-- Payers inserted as postgres so the coverage assertions have stable ids and so the audit
-- ledger read at the end holds only what the RPCs emitted (the 0050 seed-guard note).
-- f002 is the case the whole vocabulary ruling exists for: an LTC insurer has no
-- counterpart in service_type.payer_kind, so its resolution kind is 'other' while its
-- intake label stays 'ltc_insurance' — the loss is recorded, not silent.
insert into public.payer (id, tenant_id, name, kind, intake_payer_type, active, created_by)
values
  ('aaaaaaaa-0000-0000-0000-00000000f001', 'aaaaaaaa-0000-0000-0000-000000000001',
   'State Medical Assistance Plan', 'medicaid', 'medicaid', true,
   'aaaaaaaa-0000-0000-0000-0000000000ad'),
  ('aaaaaaaa-0000-0000-0000-00000000f002', 'aaaaaaaa-0000-0000-0000-000000000001',
   'Harbor Long-Term Care Insurance', 'other', 'ltc_insurance', true,
   'aaaaaaaa-0000-0000-0000-0000000000ad'),
  ('aaaaaaaa-0000-0000-0000-00000000f003', 'aaaaaaaa-0000-0000-0000-000000000001',
   'Retired Payer', 'private', 'private', false,
   'aaaaaaaa-0000-0000-0000-0000000000ad'),
  -- f004/f005 are the chain-identity pair: a chain that starts at f004 and is corrected
  -- onto f005 is the case where the chain ROOT and the chain HEAD name different payers.
  -- f005 is also the one that gets retired mid-test, with a chain already pointing at it.
  ('aaaaaaaa-0000-0000-0000-00000000f004', 'aaaaaaaa-0000-0000-0000-000000000001',
   'Chain Root Payer', 'private', 'private', true,
   'aaaaaaaa-0000-0000-0000-0000000000ad'),
  ('aaaaaaaa-0000-0000-0000-00000000f005', 'aaaaaaaa-0000-0000-0000-000000000001',
   'Chain Head Payer', 'private', 'private', true,
   'aaaaaaaa-0000-0000-0000-0000000000ad'),
  -- f006 exists so the atomicity block can name its own rows precisely in a payload and
  -- assert their absence non-vacuously. Nothing else ever writes against it.
  ('aaaaaaaa-0000-0000-0000-00000000f006', 'aaaaaaaa-0000-0000-0000-000000000001',
   'Atomicity Probe Payer', 'private', 'private', true,
   'aaaaaaaa-0000-0000-0000-0000000000ad'),
  ('bbbbbbbb-0000-0000-0000-00000000f001', 'bbbbbbbb-0000-0000-0000-000000000001',
   'Brookmead Private Pay', 'private', 'private', true,
   'bbbbbbbb-0000-0000-0000-0000000000ad');

-- Session simulator (identical to 002/003/0011/0049/0050).
create function pg_temp.login(p_user uuid, p_aal text) returns void
language plpgsql as $$
begin
  execute 'set local role authenticated';
  perform set_config('request.jwt.claims',
    json_build_object('sub', p_user, 'role', 'authenticated', 'aal', p_aal)::text, true);
end $$;

-- Extracts the value set out of a `x in (...)` CHECK, which Postgres renders as
-- `CHECK ((x = ANY (ARRAY['a'::text, 'b'::text])))`. Sorted, so the comparison is of sets
-- and not of the order somebody happened to type.
create function pg_temp.check_values(p_rel text, p_col text) returns text[]
language sql stable as $$
  select array_agg(v order by v) from (
    select (regexp_matches(pg_get_constraintdef(c.oid), '''([a-z_]+)''', 'g'))[1] as v
      from pg_constraint c
     where c.conrelid = p_rel::regclass
       and pg_get_constraintdef(c.oid) like '%(' || p_col || ' = ANY%'
  ) s;
$$;

-- ═══ Posture: RLS enabled AND forced (docs/07 §1 convention 4) ══════════════
select is(
  (select count(*)::int from pg_class c join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public' and c.relkind = 'r'
      and c.relname in ('payer','client_coverage')
      and (not c.relrowsecurity or not c.relforcerowsecurity)),
  0, 'posture: RLS is enabled + forced on both new tables');

-- ═══ The ruling, made checkable ═════════════════════════════════════════════
-- These three assertions are the story. Widening one vocabulary without the other, or
-- quietly merging the two, turns them red.
select is(pg_temp.check_values('public.payer', 'kind'),
          pg_temp.check_values('public.service_type', 'payer_kind'),
  'vocabulary: payer.kind is service_type.payer_kind''s value set, exactly');
select is(pg_temp.check_values('public.payer', 'intake_payer_type'),
          pg_temp.check_values('public.client', 'payer_type'),
  'vocabulary: payer.intake_payer_type is client.payer_type''s value set, exactly');
select isnt(pg_temp.check_values('public.client', 'payer_type'),
            pg_temp.check_values('public.service_type', 'payer_kind'),
  'vocabulary: the two source sets are still NOT equal — 0063 merged nothing');
select ok(
  not pg_temp.check_values('public.service_type', 'payer_kind') @> array['va','ltc_insurance'],
  'vocabulary: no third superset appeared — the resolution set still has no va/ltc rung');

-- ═══ payer.kind is INERT, and inert BY DESIGN (Q-C, the header note) ════════
-- `payer.kind` decides nothing today. That is the ruling, not an omission: which of the
-- two payer vocabularies is authoritative for a charge is Q-C, an unanswered founder
-- question, and 0066's rate ladder says in its own words that the payer rung reads
-- `service_type.payer_kind` and NOT a `payer` row until it is answered. A column that
-- looks authoritative and decides nothing is a trap for the next engineer, so the
-- inertness is asserted here rather than left to be discovered — the day something starts
-- resolving against it, these go red and the header note has to be rewritten by whoever
-- did it. Held wave-wide, the same way the billing.* orphan check below is.
select ok(
  (select count(*)::int from pg_depend d
    where d.refobjid = 'public.payer'::regclass
      and d.refobjsubid = (select a.attnum from pg_attribute a
                            where a.attrelid = 'public.payer'::regclass
                              and a.attname = 'kind')) > 0,
  'inert (control): the dependency lookup for payer.kind finds its own CHECK, so the '
  'zero below is a real zero and not a broken query');
select is(
  (select count(distinct d.objid)::int from pg_depend d
    where d.refobjid = 'public.payer'::regclass
      and d.refobjsubid = (select a.attnum from pg_attribute a
                            where a.attrelid = 'public.payer'::regclass
                              and a.attname = 'kind')
      and d.objid not in (select c.oid from pg_constraint c
                           where c.conrelid = 'public.payer'::regclass)),
  0, 'inert: nothing outside payer''s own constraints depends on payer.kind — no view, '
     'no index, no generated column, no foreign key resolves against it');
select ok(
  (select pg_get_functiondef(f.oid) ~* '(from|join)\s+(public\.)?service_type\M'
     from pg_proc f join pg_namespace n on n.oid = f.pronamespace
    where n.nspname = 'app' and f.proname = 'billing_policy_chain'),
  'inert (control): the corpus''s one rate ladder does read service_type — so the '
  'assertion below is about a body this query can actually see');
select ok(
  (select pg_get_functiondef(f.oid) !~* '(from|join)\s+(public\.)?payer\M'
     from pg_proc f join pg_namespace n on n.oid = f.pronamespace
    where n.nspname = 'app' and f.proname = 'billing_policy_chain'),
  'inert: and it reads no payer row at all — the payer rung is still the SERVICE''s '
  'payer_kind, because one client can carry a Medicaid hour and a private-pay hour on '
  'the same day, and Q-C has not been answered');

-- ═══ Grants: read-only for humans, definer-only for every write ═════════════
select ok(has_table_privilege('authenticated', 'public.payer', 'select'),
  'grant +: authenticated may read the payer catalog (RLS gates the tenant)');
select ok(not has_table_privilege('authenticated', 'public.payer', 'insert'),
  'grant -: no INSERT on payer — the classification gate would be bypassable');
select ok(not has_table_privilege('authenticated', 'public.payer', 'update'),
  'grant -: no UPDATE on payer (app.update_payer only, so the audit event is not optional)');
select ok(not has_table_privilege('authenticated', 'public.payer', 'delete'),
  'grant -: no DELETE on payer');
select ok(has_table_privilege('authenticated', 'public.client_coverage', 'select'),
  'grant +: authenticated may read coverage (RLS and AAL2 gate the rows)');
select ok(not has_table_privilege('authenticated', 'public.client_coverage', 'insert'),
  'grant -: no INSERT on client_coverage — a forgeable enrolment is a forgeable claim');
select ok(not has_table_privilege('authenticated', 'public.client_coverage', 'update'),
  'grant -: no UPDATE on client_coverage (append-only)');
select ok(not has_table_privilege('authenticated', 'public.client_coverage', 'delete'),
  'grant -: no DELETE on client_coverage (append-only)');
select ok(not has_function_privilege('authenticated',
  'app.assert_payer_classification(text,text)', 'execute'),
  'grant -: the internal validator is not a client endpoint');

-- ═══ payer is deliberately NOT append-only (D-034: a rename is an UPDATE) ═══
select is(
  (select count(*)::int from pg_trigger t
    where t.tgrelid = 'public.payer'::regclass and not t.tgisinternal
      and t.tgname like '%\_ao'),
  0, 'posture: payer carries no forbid_mutation trigger — renaming is an UPDATE, not a '
     'data migration across an append-only ledger');
select is(
  (select count(*)::int from pg_trigger t
    where t.tgrelid = 'public.client_coverage'::regclass and not t.tgisinternal
      and t.tgname = 'trg_client_coverage_ao'),
  1, 'posture: client_coverage carries the forbid_mutation trigger');

-- ═══ The permission keys shipped granted to somebody (the ST-238 lesson) ════
select ok(
  (select count(*)::int from public.role_permission rp
     join public.role r on r.id = rp.role_id
    where r.is_system and rp.permission_key = 'authorization.read') > 0,
  'rbac +: authorization.read is granted to at least one system role in the migration');
select ok(
  (select count(*)::int from public.role_permission rp
     join public.role r on r.id = rp.role_id
    where r.is_system and rp.permission_key = 'authorization.manage') > 0,
  'rbac +: authorization.manage is granted to at least one system role');
-- WHY THIS IS NOT A COUNT OVER public.permission. The claim is "0063 seeds only the
-- keys 0063 enforces". `public.permission` is a global catalog and a permission row
-- carries no provenance, so once wave 3 landed — 0066 seeding `billing.amounts`,
-- 0067 and 0069 seeding `billing.amounts` and `billing.manage`, each in the migration
-- that enforces it, which is precisely the discipline this test defends — a count over
-- the catalog could no longer tell "0063 seeded this" from "a later migration seeded it
-- properly". It read 2, and it would read differently again on the next billing key.
-- Two halves ARE decidable, and together they carry the original claim:
--   (a) what 0063 GATES ON — read out of its own policies and its own definer entry
--       points, the technique 0059 uses on its milestone allowlist. An extraction that
--       silently stopped working yields the empty set and fails loudly rather than
--       passing vacuously, which a `= 0` count cannot do.
--   (b) that no `billing.*` key sits in the catalog with nothing enforcing it — the
--       "or it ships orphaned" half, held wave-wide rather than per-file, so a
--       properly-enforced new key keeps it green and an orphan does not.
select set_eq(
  $$ select distinct m[1] from (
       select coalesce(pg_get_expr(p.polqual, p.polrelid), '') || ' ' ||
              coalesce(pg_get_expr(p.polwithcheck, p.polrelid), '') as src
         from pg_policy p
        where p.polrelid in ('public.payer'::regclass, 'public.client_coverage'::regclass)
       union all
       select pg_get_functiondef(f.oid)
         from pg_proc f join pg_namespace n on n.oid = f.pronamespace
        where n.nspname = 'app' and f.proname in (
          'audit_payer', 'audit_client_coverage', 'client_coverage_domain_events',
          'assert_authorization_manager', 'assert_payer_classification', 'record_payer',
          'update_payer', 'record_client_coverage', 'supersede_client_coverage',
          'current_client_coverage')
     ) s, regexp_matches(s.src, 'has_perm\(''([a-z.]+)''', 'g') m $$,
  array['authorization.read', 'authorization.manage'],
  'rbac =: 0063 gates on exactly the two authorisation keys it seeds — no billing.* key '
  'is enforced anywhere on this desk, so none belongs in its catalog insert either');
select is(
  (select count(*)::int from public.permission k
    where k.key like 'billing.%'
      and not exists (
        select 1 from (
          select coalesce(pg_get_expr(p.polqual, p.polrelid), '') || ' ' ||
                 coalesce(pg_get_expr(p.polwithcheck, p.polrelid), '') as src
            from pg_policy p
          union all
          select pg_get_functiondef(f.oid)
            from pg_proc f join pg_namespace n on n.oid = f.pronamespace
           where n.nspname in ('app', 'public') and f.prokind = 'f'
        ) e where e.src like '%has_perm(''' || k.key || '''%')),
  0, 'rbac -: no billing.* key sits in the catalog unenforced — a key ships in the '
     'migration that enforces it, or it ships orphaned');

-- ═══ Principal: the coverage desk (AAL2) ════════════════════════════════════
select pg_temp.login('aaaaaaaa-0000-0000-0000-0000000000ad', 'aal2');

-- ── payer RPCs: the two vocabularies refuse each other's values ─────────────
select throws_like(
  $$select app.record_payer('Veterans Program', 'va', 'va')$$,
  '%CAREOS_BAD_KIND%',
  'payer -: ''va'' is an intake label and is NOT a resolution kind — refused, not mapped');
select throws_like(
  $$select app.record_payer('Waiver Program', 'waiver', 'waiver')$$,
  '%CAREOS_BAD_KIND%',
  'payer -: ''waiver'' is a resolution kind and is NOT an intake label — refused too');
select throws_like(
  $$select app.record_payer('   ', 'private', 'private')$$,
  '%CAREOS_NAME_REQUIRED%', 'payer -: a payer needs a name');
select is(
  (app.record_payer('Community Options Plan', 'waiver', 'other') ->> 'unchanged'),
  'false', 'payer +: a payer whose two labels legitimately differ is recordable');
select is(
  (app.record_payer('community options plan  ', 'waiver', 'other') ->> 'unchanged'),
  'true', 'payer +: the same payer again is idempotent — a return value, never an error');
select throws_like(
  $$select app.record_payer('Community Options Plan', 'private', 'private')$$,
  '%CAREOS_DUPLICATE%',
  'payer -: the same name with a different classification is a correction, not a replay');
select is(
  (app.update_payer('aaaaaaaa-0000-0000-0000-00000000f002', 1,
                    'Harbor LTC Insurance', 'other', 'ltc_insurance', true)
   ->> 'unchanged'),
  'false', 'payer +: a rename is one UPDATE of one row');
select is(
  (select row_version from public.payer
    where id = 'aaaaaaaa-0000-0000-0000-00000000f002'),
  2, 'payer +: and it bumped row_version');
select is(
  (app.update_payer('aaaaaaaa-0000-0000-0000-00000000f002', 2,
                    'Harbor LTC Insurance', 'other', 'ltc_insurance', true)
   ->> 'unchanged'),
  'true', 'payer +: re-submitting the same form is not an event');
select is(
  (app.update_payer('aaaaaaaa-0000-0000-0000-00000000f002', 2,
                    'Harbor LTC Insurance', 'other', 'ltc_insurance', true)
   ->> 'row_version'),
  '2', 'payer +: and the RPC hands back the token to send next, so "reload and retry" is '
       'something a caller can actually do');
select throws_like(
  $$select app.update_payer('bbbbbbbb-0000-0000-0000-00000000f001', 1,
                            'Poached', 'private', 'private', true)$$,
  '%CAREOS_NOT_FOUND%', 'payer -: a tenant-B payer id is not found from tenant A — and '
  'NOT_FOUND is decided before the version token, so a wrong id never leaks the fact that '
  'a row with that id exists somewhere');

-- ── coverage: record, correct, and the refusals ────────────────────────────
select is(
  (app.record_client_coverage('aaaaaaaa-0000-0000-0000-00000000c001',
                              'aaaaaaaa-0000-0000-0000-00000000f001',
                              1, '2026-01-01') ->> 'unchanged'),
  'false', 'coverage +: the desk records who pays first, from when');
select is(
  (app.record_client_coverage('aaaaaaaa-0000-0000-0000-00000000c001',
                              'aaaaaaaa-0000-0000-0000-00000000f002',
                              2, '2026-02-01') ->> 'unchanged'),
  'false', 'coverage +: and a second payer at order 2 — an ORDER, never an adjudication');
select is(
  (app.record_client_coverage('aaaaaaaa-0000-0000-0000-00000000c001',
                              'aaaaaaaa-0000-0000-0000-00000000f002',
                              2, '2026-02-01') ->> 'unchanged'),
  'true', 'coverage +: the identical call again appends nothing and says so');
select throws_like(
  $$select app.record_client_coverage('aaaaaaaa-0000-0000-0000-00000000c001',
      'aaaaaaaa-0000-0000-0000-00000000f002', 3, '2026-02-01')$$,
  '%CAREOS_DUPLICATE%',
  'coverage -: the same chain with different values is a correction, not a second chain');
select throws_like(
  $$select app.record_client_coverage('aaaaaaaa-0000-0000-0000-00000000c001',
      'aaaaaaaa-0000-0000-0000-00000000f003', 1, '2026-03-01')$$,
  '%CAREOS_BAD_STATE%', 'coverage -: an inactive payer takes no new coverage');
select throws_like(
  $$select app.record_client_coverage('aaaaaaaa-0000-0000-0000-00000000c001',
      'aaaaaaaa-0000-0000-0000-00000000f001', 0, '2026-03-01')$$,
  '%CAREOS_BAD_ORDER%',
  'coverage -: order 0 is refused by the RPC, so a human never meets the CHECK');
select throws_like(
  $$select app.record_client_coverage('aaaaaaaa-0000-0000-0000-00000000c001',
      'aaaaaaaa-0000-0000-0000-00000000f001', 1, '2026-03-01', '2026-02-01')$$,
  '%CAREOS_BAD_WINDOW%', 'coverage -: coverage cannot end before it starts');
select throws_like(
  $$select app.record_client_coverage('bbbbbbbb-0000-0000-0000-00000000c001',
      'aaaaaaaa-0000-0000-0000-00000000f001', 1, '2026-03-01')$$,
  '%CAREOS_NOT_FOUND%', 'coverage -: a tenant-B client id is not authority in tenant A');
select throws_like(
  $$select app.supersede_client_coverage(
      (select id from public.client_coverage
        where payer_id = 'aaaaaaaa-0000-0000-0000-00000000f001'),
      'aaaaaaaa-0000-0000-0000-00000000f001', 1, '2026-01-01', '   ', '2026-06-30')$$,
  '%CAREOS_REASON_REQUIRED%',
  'coverage -: correcting what a payer covers for a named person needs a reason');

-- The correction itself. The reason carries the canary marker.
select is(
  (app.supersede_client_coverage(
     (select id from public.client_coverage
       where payer_id = 'aaaaaaaa-0000-0000-0000-00000000f001'),
     'aaaaaaaa-0000-0000-0000-00000000f001', 1, '2026-01-01',
     'CANARY-REASON the plan letter ended it', '2026-06-30') ->> 'unchanged'),
  'false', 'coverage +: the correction appends');
select is(
  (select count(*)::int from public.client_coverage
    where payer_id = 'aaaaaaaa-0000-0000-0000-00000000f001'),
  2, 'coverage +: the antecedent survives beside its correction (invariant 1)');
select throws_like(
  $$select app.supersede_client_coverage(
      (select id from public.client_coverage
        where payer_id = 'aaaaaaaa-0000-0000-0000-00000000f001'
          and supersedes_id is null),
      'aaaaaaaa-0000-0000-0000-00000000f001', 1, '2026-01-01', 'again', '2026-05-31')$$,
  '%CAREOS_STALE_VERSION%',
  'coverage -: correcting a row that has already been corrected is refused, not silently '
  'forked — history is never rewritten');

-- ── head of chain, and "current coverage" as of a date ─────────────────────
select is(
  (select c.effective_to from public.client_coverage c
    where c.payer_id = 'aaaaaaaa-0000-0000-0000-00000000f001'
      and not exists (select 1 from public.client_coverage t
                       where t.supersedes_id = c.id)),
  '2026-06-30'::date,
  'head-of-chain: the row nothing supersedes is the SUPERSEDING row, and it carries the '
  'corrected end date');
select is(
  (select count(*)::int from app.current_client_coverage(
     'aaaaaaaa-0000-0000-0000-00000000c001', '2026-03-01')),
  2, 'current +: on 2026-03-01 both coverages are live');
select is(
  (select array_agg(coverage_order order by coverage_order)
     from app.current_client_coverage(
       'aaaaaaaa-0000-0000-0000-00000000c001', '2026-03-01')),
  array[1, 2], 'current +: and they come back in the order the agency was told to bill');
select is(
  (select count(*)::int from app.current_client_coverage(
     'aaaaaaaa-0000-0000-0000-00000000c001', '2026-08-01')),
  1, 'current +: after the corrected end date only the second payer is live');
select is(
  (select payer_id from app.current_client_coverage(
     'aaaaaaaa-0000-0000-0000-00000000c001', '2026-08-01')),
  'aaaaaaaa-0000-0000-0000-00000000f002'::uuid,
  'current +: and it is the one still in force — the correction decided it, not the root');
select is(
  (select count(*)::int from app.current_client_coverage(
     'aaaaaaaa-0000-0000-0000-00000000c001', '2025-12-01')),
  0, 'current +: before anything started, nothing is current (D-016 clock injection)');

-- ═══ Chain identity: the ROOT is the key, the HEAD is the state ═════════════
-- A chain is identified by its root — uq_client_coverage_chain_root pins
-- (tenant, client, payer, effective_from) for rows nothing supersedes, so a chain that
-- once started there can never be started again. But a correction restates ALL of those
-- fields, so the head may legitimately name a different payer or a different start date
-- than the root does. A replay check that finds the chain by the ROOT's key and then
-- compares only a SUBSET of the fields the caller sent is comparing two different
-- records, and it answers the caller with the wrong one.
--
-- These are the two faces of that mismatch, and both of them are a lost write reported as
-- a successful one: the coordinator is told 'already on file, nothing to do' about a
-- record that says something else.
select is(
  (app.record_client_coverage('aaaaaaaa-0000-0000-0000-00000000c002',
                              'aaaaaaaa-0000-0000-0000-00000000f004',
                              1, '2026-04-01') ->> 'unchanged'),
  'false', 'chain: a chain starts at the root payer');
select is(
  (app.supersede_client_coverage(
     (select id from public.client_coverage
       where client_id = 'aaaaaaaa-0000-0000-0000-00000000c002'
         and effective_from = '2026-04-01'),
     'aaaaaaaa-0000-0000-0000-00000000f005', 1, '2026-04-01',
     'the payer was transcribed from the wrong card', null) ->> 'unchanged'),
  'false', 'chain: and a correction moves it onto a different payer — the honest fix for '
           'a transcription error, and the reason p_payer is a parameter');
select throws_like(
  $$select app.record_client_coverage('aaaaaaaa-0000-0000-0000-00000000c002',
      'aaaaaaaa-0000-0000-0000-00000000f004', 1, '2026-04-01')$$,
  '%CAREOS_DUPLICATE%',
  'chain -: re-recording the ROOT''s payer is NOT a replay — the live head names a '
  'different payer, so returning ''unchanged'' would tell a coordinator their record '
  'landed when nothing was written');

select is(
  (app.record_client_coverage('aaaaaaaa-0000-0000-0000-00000000c002',
                              'aaaaaaaa-0000-0000-0000-00000000f004',
                              2, '2026-05-01') ->> 'unchanged'),
  'false', 'chain: a second chain for the same client and payer, different start date');
select is(
  (app.supersede_client_coverage(
     (select id from public.client_coverage
       where client_id = 'aaaaaaaa-0000-0000-0000-00000000c002'
         and effective_from = '2026-05-01'),
     'aaaaaaaa-0000-0000-0000-00000000f004', 2, '2026-05-15',
     'the letter says the fifteenth, not the first', null) ->> 'unchanged'),
  'false', 'chain: and a correction moves its START DATE — the head no longer begins '
           'where the root does');
select throws_like(
  $$select app.record_client_coverage('aaaaaaaa-0000-0000-0000-00000000c002',
      'aaaaaaaa-0000-0000-0000-00000000f004', 2, '2026-05-01')$$,
  '%CAREOS_DUPLICATE%',
  'chain -: re-recording the ROOT''s start date is not a replay either — the live head '
  'starts on the fifteenth, and the caller asked about the first');
select is(
  (app.record_client_coverage('aaaaaaaa-0000-0000-0000-00000000c002',
                              'aaaaaaaa-0000-0000-0000-00000000f004',
                              2, '2026-05-15') ->> 'unchanged'),
  'true', 'chain +: the call that matches the HEAD on every field the caller sent is the '
          'replay, and it is still a return value rather than an error');
-- The consequence, stated structurally rather than by outcome. Before the fix that last
-- call inserted a SECOND chain root at the corrected start date — uq_client_coverage_chain_root
-- did not stop it, because the surviving root is still keyed on the date the chain
-- started, not the date it now says. The client then had two live heads for one payer and
-- one period, and app.current_client_coverage returned both.
select is(
  (select count(*)::int from public.client_coverage c
    where c.client_id = 'aaaaaaaa-0000-0000-0000-00000000c002'
      and not exists (select 1 from public.client_coverage t
                       where t.supersedes_id = c.id)),
  (select count(*)::int from public.client_coverage c
    where c.client_id = 'aaaaaaaa-0000-0000-0000-00000000c002'
      and c.supersedes_id is null),
  'chain =: exactly one live head per chain root — no correction anywhere above forked a '
  'chain, and no replay started a rival one');

-- ═══ A retired payer freezes NEW business, not the record already on file ═══
-- `active = false` means "do not start anything new with this payer". If it also blocked
-- corrections, an agency that retires a payer — or retires one by mistake — would have a
-- coverage chain that can never be ended, never be re-dated and never be moved, on a table
-- with no UPDATE path by construction. Supersession is the ONLY way to correct an
-- append-only record, so blocking it removes the sole escape hatch and leaves a wrong row
-- wrong forever. The gate belongs on the direction of travel: onto a retired payer, no;
-- off one, or within one, yes.
select is(
  (app.update_payer('aaaaaaaa-0000-0000-0000-00000000f005', 1,
                    'Chain Head Payer', 'private', 'private', false)
   ->> 'unchanged'),
  'false', 'retire: the desk retires a payer that a live coverage chain already names');
select is(
  (app.supersede_client_coverage(
     (select c.id from public.client_coverage c
       where c.client_id = 'aaaaaaaa-0000-0000-0000-00000000c002'
         and c.payer_id = 'aaaaaaaa-0000-0000-0000-00000000f005'
         and not exists (select 1 from public.client_coverage t
                          where t.supersedes_id = c.id)),
     'aaaaaaaa-0000-0000-0000-00000000f005', 1, '2026-04-01',
     'the plan letter ended it', '2026-07-31') ->> 'unchanged'),
  'false', 'retire +: a chain that already names the retired payer can still be ENDED — '
           'the coordinator gets out of it without a DBA');
select throws_like(
  $$select app.supersede_client_coverage(
      (select c.id from public.client_coverage c
        where c.client_id = 'aaaaaaaa-0000-0000-0000-00000000c002'
          and c.effective_from = '2026-05-15'
          and not exists (select 1 from public.client_coverage t
                           where t.supersedes_id = c.id)),
      'aaaaaaaa-0000-0000-0000-00000000f005', 2, '2026-05-15',
      'move it to the retired one', null)$$,
  '%CAREOS_BAD_STATE%',
  'retire -: but coverage may not be MOVED onto a retired payer — that is new business '
  'through the back door, and it is what active = false exists to refuse');
select throws_like(
  $$select app.record_client_coverage('aaaaaaaa-0000-0000-0000-00000000c002',
      'aaaaaaaa-0000-0000-0000-00000000f005', 1, '2026-12-01')$$,
  '%CAREOS_BAD_STATE%',
  'retire -: nor may a NEW chain start on one (the 0063 rule that was always right)');
select is(
  (app.update_payer('aaaaaaaa-0000-0000-0000-00000000f005', 2,
                    'Chain Head Payer', 'private', 'private', true)
   ->> 'unchanged'),
  'false', 'retire +: and a payer that comes back is reactivated through the same audited '
           'RPC — deactivation is reversible by the desk, not by a DBA');
-- The audit half of that claim is asserted with the rest of the ledger, further down,
-- where the session has been reset to a role that may read the audit schema at all.

-- ═══ row_version is a token the write path actually checks (invariant 11) ═══
-- A version column nothing compares is a false assurance: two coordinators with the same
-- form open both save, and the second silently overwrites the first — including
-- overwriting `active`, which is the gate the block above depends on. The 0031
-- app.update_employee idiom: the caller sends the version it read, and a mismatch is a
-- legible refusal rather than a lost update.
select throws_like(
  $$select app.update_payer('aaaaaaaa-0000-0000-0000-00000000f005', 1,
                            'Stale Form Wins', 'private', 'private', false)$$,
  '%CAREOS_STALE%',
  'concurrency -: a stale row_version is refused — the second saver does not silently '
  'overwrite the first, and cannot silently un-retire a payer');
select is(
  (select active from public.payer
    where id = 'aaaaaaaa-0000-0000-0000-00000000f005'),
  true, 'concurrency +: and the refused write changed nothing');

-- ═══ Atomicity: audit and outbox live or die WITH the row (invariant 7) ═════
-- A rollback assertion that only counts rows tests Postgres, not this migration: an empty
-- table after a raised exception is true of every table in the database and would stay
-- true if the emitters had never been written. What has to be caught is an emitter that
-- writes OUTSIDE the transaction — a dblink hop, an autonomous-transaction extension, a
-- background worker — because that is the only way an audit or outbox row can outlive the
-- row it describes. So each zero below is asserted through the SAME predicate that the
-- control immediately above proves finds a real emitted row (the 0050 discipline: a canary
-- is asserted only after it has been shown to be findable). Probe payer f006 is written
-- against by nothing else in this file, so both counts are about these rows and no others.
select is(
  (app.record_client_coverage('aaaaaaaa-0000-0000-0000-00000000c002',
                              'aaaaaaaa-0000-0000-0000-00000000f006',
                              5, '2026-10-01') ->> 'unchanged'),
  'false', 'atomicity control: one committed coverage row against the probe payer');
select throws_like(
  $atom$do $do$
    begin
      perform app.record_client_coverage('aaaaaaaa-0000-0000-0000-00000000c002',
                                         'aaaaaaaa-0000-0000-0000-00000000f006',
                                         6, '2026-11-01');
      raise exception 'CAREOS_TEST_ROLLBACK: deliberate';
    end
  $do$$atom$,
  '%CAREOS_TEST_ROLLBACK%', 'atomicity: the deliberate failure raised');
select is(
  (select count(*)::int from public.client_coverage
    where payer_id = 'aaaaaaaa-0000-0000-0000-00000000f006' and coverage_order = 6),
  0, 'atomicity: the coverage row did not survive the raised exception');
-- The ledgers are read out of the audit schema and the outbox, neither of which the desk
-- role may touch, so the four assertions that carry the actual claim run reset (the same
-- posture the ledger section further down uses).
reset role;
select is(
  (select count(*)::int from audit.audit_event
    where action = 'coverage.recorded' and entity_type = 'client_coverage'
      and payload ->> 'payer_id' = 'aaaaaaaa-0000-0000-0000-00000000f006'
      and payload ->> 'coverage_order' = '5'),
  1, 'atomicity control: the audit emitter IS findable by this exact predicate…');
select is(
  (select count(*)::int from public.domain_event
    where event_type = 'coverage.recorded' and entity_type = 'client_coverage'
      and payload ->> 'payer_id' = 'aaaaaaaa-0000-0000-0000-00000000f006'
      and payload ->> 'coverage_order' = '5'),
  1, 'atomicity control: …and so is the outbox emitter, so the two zeroes below are '
     'zeroes about rows that would otherwise be sitting there');
select is(
  (select count(*)::int from audit.audit_event
    where entity_type = 'client_coverage'
      and payload ->> 'payer_id' = 'aaaaaaaa-0000-0000-0000-00000000f006'
      and payload ->> 'coverage_order' = '6'),
  0, 'atomicity: NEITHER did its audit event — the control just proved this predicate '
     'finds a real emitted row, so an emitter writing outside the transaction fails here');
select is(
  (select count(*)::int from public.domain_event
    where entity_type = 'client_coverage'
      and payload ->> 'payer_id' = 'aaaaaaaa-0000-0000-0000-00000000f006'
      and payload ->> 'coverage_order' = '6'),
  0, 'atomicity: nor its outbox event — row, audit and outbox live or die together');

-- ═══ AAL1 downgrade on the same principal ═══════════════════════════════════
reset role;
select pg_temp.login('aaaaaaaa-0000-0000-0000-0000000000ad', 'aal1');
select is(
  (select count(*)::int from public.client_coverage), 0,
  'coverage -: AAL1 sees no coverage at all (invariant 3)');
select ok(
  (select count(*)::int from public.payer) > 0,
  'payer +: AAL1 still sees the payer catalog — the argued 0018:88 exception, asserted '
  'here so it stays deliberate rather than becoming an accident');
select throws_like(
  $$select app.record_client_coverage('aaaaaaaa-0000-0000-0000-00000000c001',
      'aaaaaaaa-0000-0000-0000-00000000f001', 1, '2027-01-01')$$,
  '%CAREOS_AAL2_REQUIRED%', 'coverage -: AAL1 cannot record coverage');
select throws_like(
  $$select app.record_payer('Anything', 'private', 'private')$$,
  '%CAREOS_AAL2_REQUIRED%',
  'payer -: nor add a payer — every administrative write takes a verified session (0026)');

-- ═══ Principal: the nurse on the care team ══════════════════════════════════
reset role;
select pg_temp.login('aaaaaaaa-0000-0000-0000-0000000000d1', 'aal2');
select is(
  (select count(*)::int from public.client_coverage), 3,
  'coverage +: a nurse on the case reads her client''s coverage without any '
  'authorization.* permission — app.on_care_team is the narrower path, and it is the '
  'only one she has');
select is(
  (select count(*)::int from app.current_client_coverage(
     'aaaaaaaa-0000-0000-0000-00000000c001', '2026-03-01')),
  2, 'coverage +: and the read surface runs as HER, under her own RLS (invariant 9)');
select throws_like(
  $$select app.record_client_coverage('aaaaaaaa-0000-0000-0000-00000000c001',
      'aaaaaaaa-0000-0000-0000-00000000f001', 1, '2027-01-01')$$,
  '%CAREOS_FORBIDDEN%',
  'coverage -: reading her client''s coverage is not authority to change it');

-- ═══ Principal: a caregiver with no permission and no care-team row ═════════
reset role;
select pg_temp.login('aaaaaaaa-0000-0000-0000-0000000000c2', 'aal2');
select is(
  (select count(*)::int from public.client_coverage), 0,
  'coverage -: being an active member of the tenant discloses nobody''s enrolment');
select is(
  (select count(*)::int from app.current_client_coverage(
     'aaaaaaaa-0000-0000-0000-00000000c001', '2026-03-01')),
  0, 'coverage -: and the read surface cannot be used to walk around the policy');
select ok(
  (select count(*)::int from public.payer) > 0,
  'payer +: the catalog itself is tenant-wide — it names no client and no amount');

-- ═══ Principal: a separated coordinator, same role, status separated ════════
reset role;
select pg_temp.login('aaaaaaaa-0000-0000-0000-00000000005e', 'aal2');
select is(
  (select count(*)::int from public.client_coverage), 0,
  'separated -: a separated principal sees no coverage, role or no role');
select is(
  (select count(*)::int from public.payer), 0,
  'separated -: nor the payer catalog — app.current_tenant_id() is null for them');
select throws_like(
  $$select app.record_client_coverage('aaaaaaaa-0000-0000-0000-00000000c001',
      'aaaaaaaa-0000-0000-0000-00000000f001', 1, '2027-01-01')$$,
  '%CAREOS_FORBIDDEN%', 'separated -: and they may not write');

-- ═══ Principal: tenant B's coverage desk — the tenancy perimeter ════════════
reset role;
select pg_temp.login('bbbbbbbb-0000-0000-0000-0000000000ad', 'aal2');
select is(
  (select count(*)::int from public.client_coverage), 0,
  'cross-tenant -: tenant-B desk sees zero tenant-A coverage rows');
select is(
  (select count(*)::int from public.payer), 1,
  'cross-tenant -: and exactly its own one payer, never tenant A''s');
select is(
  (select count(*)::int from app.current_client_coverage(
     'aaaaaaaa-0000-0000-0000-00000000c001', '2026-03-01')),
  0, 'cross-tenant -: a tenant-A client id returns nothing through the read surface');
select throws_like(
  $$select app.supersede_client_coverage(
      'aaaaaaaa-0000-0000-0000-00000000f001', 'bbbbbbbb-0000-0000-0000-00000000f001',
      1, '2026-01-01', 'mine now')$$,
  '%CAREOS_NOT_FOUND%', 'cross-tenant -: ids are not authority');

-- ═══ The ledgers recorded what happened, in the same transaction ════════════
-- Row for row, not count for count. A count assertion stays green against an emitter that
-- writes the right action name onto the wrong entity type, or with somebody else's entity
-- id — which is exactly the failure an audit chain exists to make impossible, because the
-- entity id IS the refetch key that invariant 5 makes the payload rely on. These two
-- compare each ledger against the table it describes on (action, entity_type, entity_id)
-- and go red for a wrong action name, a wrong entity type, a wrong id, a missing event or
-- a duplicated one.
reset role;
select set_eq(
  $$select a.action || ' ' || a.entity_type || ' ' || a.entity_id::text
      from audit.audit_event a where a.entity_type = 'client_coverage'$$,
  $$select case when c.supersedes_id is null then 'coverage.recorded'
                else 'coverage.superseded' end || ' client_coverage ' || c.id::text
      from public.client_coverage c$$,
  'audit =: exactly one audit event per coverage row, naming that row''s own id — a first '
  'record says recorded, a correction says superseded, and the refusals and the '
  'rolled-back call added nothing');
select set_eq(
  $$select e.event_type || ' ' || e.entity_type || ' ' || e.entity_id::text
      from public.domain_event e where e.entity_type = 'client_coverage'$$,
  $$select case when c.supersedes_id is null then 'coverage.recorded'
                else 'coverage.superseded' end || ' client_coverage ' || c.id::text
      from public.client_coverage c$$,
  'outbox =: and the outbox agrees with the table row for row, in the same transaction '
  '(invariant 7) — not merely in total');
select is(
  (select count(*)::int from audit.audit_event where action = 'payer.recorded'),
  1, 'audit +: the one payer the RPC created is on the chain (the seven fixtures were '
     'inserted with no session tenant and correctly emitted nothing)');
select is(
  (select count(*)::int from audit.audit_event where action = 'payer.changed'),
  3, 'audit +: and three payer edits — the rename, the retirement and the return. The two '
     'idempotent repeats and the stale-version refusal emitted nothing');
select is(
  (select count(*)::int from audit.audit_event a
    where a.action like 'payer.%'
      and (a.entity_type <> 'payer'
           or not exists (select 1 from public.payer p where p.id = a.entity_id))),
  0, 'audit =: and every payer event names entity_type ''payer'' and a payer row that '
     'really exists — an audit entry whose id does not resolve is not an audit entry');
select is(
  (select count(*)::int from audit.audit_event
    where action = 'payer.changed' and entity_type = 'payer'
      and entity_id = 'aaaaaaaa-0000-0000-0000-00000000f005'
      and payload ->> 'active_from' is not null
      and payload ->> 'active_to' is not null),
  2, 'retire +: the retirement AND the return are both on the audit chain carrying the '
     'flag that moved — getting out of a mistaken deactivation is an audited act, not a '
     'silent one and not a DBA''s');
select is(
  (select count(*)::int from public.domain_event where event_type like 'payer.%'),
  0, 'outbox -: a payer rename has no consumer and emits no outbox event; invariant 7''s '
     'outbox half is conditional on side effects, its audit half is not');

-- ═══ Canary: the probe is meaningful before it is asserted (0050 discipline) ═
select is(
  (select count(*)::int from public.client_coverage c
    where c.change_reason like '%CANARY-REASON%'),
  1, 'canary +: the reason really is on the row — an absent value cannot pass by luck');
select is(
  (select count(*)::int from public.client c where c.last_name = 'Meriwether'), 1,
  'canary +: the client name really is on the row');
select is(
  (select count(*)::int from audit.audit_event where payload::text like '%CANARY-REASON%'),
  0, 'canary -: a correction reason is free text about a person — never in an audit '
     'payload; its lawful home is the AAL2-gated column');
select is(
  (select count(*)::int from public.domain_event where payload::text like '%CANARY-REASON%'),
  0, 'canary -: nor in an outbox payload (consumers refetch under RLS)');
select is(
  (select count(*)::int from pgmq.q_q_events q where q.message::text like '%CANARY-REASON%'),
  0, 'canary -: nor in a queue message');
select is(
  (select count(*)::int from audit.audit_event where payload::text like '%Meriwether%'),
  0, 'canary -: no client name reaches any audit payload');
select is(
  (select count(*)::int from public.domain_event where payload::text like '%Meriwether%'),
  0, 'canary -: nor any outbox payload');
select is(
  (select count(*)::int from audit.audit_event
    where entity_type = 'client_coverage' and payload::text like '%2026-06-30%'),
  0, 'canary -: a coverage date is a date about an identified individual''s health-plan '
     'enrolment and stays out of the payload — stricter than 0050''s work_date, on '
     'purpose');
select is(
  (select count(*)::int from public.domain_event
    where entity_type = 'client_coverage' and payload::text like '%2026-06-30%'),
  0, 'canary -: and out of the outbox payload too');

-- ═══ Append-only, both directions, even for the superuser ═══════════════════
select throws_like(
  $$update public.client_coverage set coverage_order = 4$$,
  '%CAREOS_APPEND_ONLY%',
  'append-only: client_coverage UPDATE raises CAREOS_APPEND_ONLY (even as superuser)');
select throws_like(
  $$delete from public.client_coverage$$,
  '%CAREOS_APPEND_ONLY%',
  'append-only: client_coverage DELETE raises CAREOS_APPEND_ONLY');

select * from finish();
rollback;
