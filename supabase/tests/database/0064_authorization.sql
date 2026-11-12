-- pgTAP · Service authorisation (0064): that the grant, its lines and its minute ledger
-- are tenant-scoped, AAL2-gated and append-only in BOTH directions; that a payer grant
-- cannot enter this system on a machine's word — not merely by convention but because
-- the trigger refuses a `kind='system'` attester the FK happily accepts; that a line
-- carrying a triple with no `partial_unit_rule` is unrepresentable and so is one whose
-- minutes disagree with its own triple; that an amendment preserves its antecedent and
-- the head-of-chain read returns the amendment; that "remaining" is a sum over a signed
-- ledger and no column anywhere claims to hold it; that no money, no receivable and no
-- retention behaviour exists on any of the three tables (D-034 clause 1 and condition 7,
-- made checkable rather than promised); and that a cross-tenant reader and an AAL1
-- session both see exactly zero.
-- @trace: ST-261, D-034, D-020
--
-- FIXTURE DEPENDENCY, STATED SO IT IS NOT DISCOVERED: `public.payer` is created by
-- migration 0063 (ST-260), which is not in the tree at the time this file was written.
-- The single insert below assumes ST-260 provides (id, tenant_id, name). If 0063 names
-- those columns differently, THAT INSERT is the one line in this file to change.
begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

-- ── Fixtures (synthetic only — Meadowbrook conventions, two tenants) ────────
-- Four principal classes on purpose. The agent and the family member exist for one
-- assertion each, and that assertion is the entire point of the attestation control:
-- the only way to prove the bar is real is to hand somebody a row on public.app_user
-- and watch the attester guard still refuse them.
insert into auth.users (id, email) values
  ('aaaaaaaa-0000-0000-0000-0000000000ad', 'auth.coord.a@meadowbrook.test'),
  ('aaaaaaaa-0000-0000-0000-0000000000c1', 'auth.cg1.a@meadowbrook.test'),
  ('aaaaaaaa-0000-0000-0000-0000000000a9', 'auth.agent.a@agents.careos.internal'),
  ('aaaaaaaa-0000-0000-0000-0000000000fa', 'auth.family.a@meadowbrook.test'),
  ('aaaaaaaa-0000-0000-0000-0000000000e5', 'auth.nobody.a@meadowbrook.test'),
  ('bbbbbbbb-0000-0000-0000-0000000000ad', 'auth.coord.b@brookmead.test');

insert into public.tenant (id, name) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'Authorisation Tenant A'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'Authorisation Tenant B');

insert into public.app_user (id, tenant_id, full_name, work_email, kind) values
  ('aaaaaaaa-0000-0000-0000-0000000000ad', 'aaaaaaaa-0000-0000-0000-000000000001',
   'Coordinator A', 'auth.coord.a@meadowbrook.test', 'staff'),
  ('aaaaaaaa-0000-0000-0000-0000000000c1', 'aaaaaaaa-0000-0000-0000-000000000001',
   'Caregiver A1', 'auth.cg1.a@meadowbrook.test', 'staff'),
  -- The shape app.provision_agent (0035:79-80) writes: a real app_user row, kind='system'.
  ('aaaaaaaa-0000-0000-0000-0000000000a9', 'aaaaaaaa-0000-0000-0000-000000000001',
   'Compliance Watch', 'auth.agent.a@agents.careos.internal', 'system'),
  ('aaaaaaaa-0000-0000-0000-0000000000fa', 'aaaaaaaa-0000-0000-0000-000000000001',
   'Daughter A', 'auth.family.a@meadowbrook.test', 'family'),
  ('aaaaaaaa-0000-0000-0000-0000000000e5', 'aaaaaaaa-0000-0000-0000-000000000001',
   'Scheduler A', 'auth.nobody.a@meadowbrook.test', 'staff'),
  ('bbbbbbbb-0000-0000-0000-0000000000ad', 'bbbbbbbb-0000-0000-0000-000000000001',
   'Coordinator B', 'auth.coord.b@brookmead.test', 'staff');

-- The two keys 0064 inserts into the catalog, re-stated so this file reads alone.
insert into public.permission (key, description) values
  ('authorization.read', 'test'), ('authorization.manage', 'test')
on conflict (key) do nothing;

insert into public.role (id, tenant_id, key, name) values
  ('aaaaaaaa-0000-0000-0000-00000000e0ad', 'aaaaaaaa-0000-0000-0000-000000000001',
   'auth_desk', 'Authorisation Desk'),
  ('bbbbbbbb-0000-0000-0000-00000000e0ad', 'bbbbbbbb-0000-0000-0000-000000000001',
   'auth_desk', 'Authorisation Desk');
insert into public.role_permission (role_id, permission_key) values
  ('aaaaaaaa-0000-0000-0000-00000000e0ad', 'authorization.read'),
  ('aaaaaaaa-0000-0000-0000-00000000e0ad', 'authorization.manage'),
  ('bbbbbbbb-0000-0000-0000-00000000e0ad', 'authorization.read');
insert into public.user_role (user_id, role_id) values
  ('aaaaaaaa-0000-0000-0000-0000000000ad', 'aaaaaaaa-0000-0000-0000-00000000e0ad'),
  ('bbbbbbbb-0000-0000-0000-0000000000ad', 'bbbbbbbb-0000-0000-0000-00000000e0ad');
-- The caregiver and the scheduler hold NO authorisation permission at all. Care-team
-- membership is deliberately not a route in either, which §5's policy comment argues and
-- the RLS section below proves.

insert into public.client (id, tenant_id, first_name, last_name, status) values
  ('aaaaaaaa-0000-0000-0000-00000000c001', 'aaaaaaaa-0000-0000-0000-000000000001',
   'Evelyn', 'Meadows', 'active'),
  ('bbbbbbbb-0000-0000-0000-00000000c001', 'bbbbbbbb-0000-0000-0000-000000000001',
   'Harold', 'Brooks', 'active');

insert into public.service_type (id, tenant_id, code, name) values
  ('aaaaaaaa-0000-0000-0000-00000000f001', 'aaaaaaaa-0000-0000-0000-000000000001',
   'PCA', 'Personal Care'),
  ('aaaaaaaa-0000-0000-0000-00000000f002', 'aaaaaaaa-0000-0000-0000-000000000001',
   'COMPANION', 'Companion Care'),
  ('aaaaaaaa-0000-0000-0000-00000000f003', 'aaaaaaaa-0000-0000-0000-000000000001',
   'RESPITE', 'Respite Care'),
  ('bbbbbbbb-0000-0000-0000-00000000f001', 'bbbbbbbb-0000-0000-0000-000000000001',
   'PCA', 'Personal Care');

-- ST-260 / 0063. See the dependency note in the header.
insert into public.payer (id, tenant_id, name, kind, intake_payer_type, created_by) values
  ('aaaaaaaa-0000-0000-0000-00000000d001', 'aaaaaaaa-0000-0000-0000-000000000001',
   'Payer One', 'medicaid', 'medicaid',
   (select u.id from public.app_user u where u.tenant_id='aaaaaaaa-0000-0000-0000-000000000001' order by u.id limit 1)),
  ('bbbbbbbb-0000-0000-0000-00000000d001', 'bbbbbbbb-0000-0000-0000-000000000001',
   'Payer One', 'medicaid', 'medicaid',
   (select u.id from public.app_user u where u.tenant_id='bbbbbbbb-0000-0000-0000-000000000001' order by u.id limit 1));

-- A visit and an approved segment, so the draw ledger has the antecedent its NOT NULL
-- foreign key demands. Inserted as postgres with no JWT ⇒ the seed guard no-ops the
-- audit triggers, so the audit assertions at the end read only what THIS file emitted.
insert into public.visit
  (id, tenant_id, client_id, caregiver_id, scheduled_start, scheduled_end, status) values
  ('aaaaaaaa-0000-0000-0000-00000000e001', 'aaaaaaaa-0000-0000-0000-000000000001',
   'aaaaaaaa-0000-0000-0000-00000000c001', 'aaaaaaaa-0000-0000-0000-0000000000c1',
   '2026-06-01 13:00:00+00', '2026-06-01 15:00:00+00', 'completed');
insert into public.approved_work_segment
  (id, tenant_id, visit_id, caregiver_id, work_date, verified_minutes, approved_minutes,
   approved_by) values
  ('aaaaaaaa-0000-0000-0000-000000009001', 'aaaaaaaa-0000-0000-0000-000000000001',
   'aaaaaaaa-0000-0000-0000-00000000e001', 'aaaaaaaa-0000-0000-0000-0000000000c1',
   '2026-06-01', 120, 120, 'aaaaaaaa-0000-0000-0000-0000000000ad');

-- The authorisation under test. 40 units × 15 minutes = 600 authorised minutes.
-- CANARY: 'AUTH-REF-7719-CANARY' must never leave this row. It is the value ST-266 will
-- plant across the whole synthetic universe; the audit assertions at the foot of this
-- file are its first, narrowest instance.
insert into public.service_authorization
  (id, tenant_id, payer_id, client_id, authorization_ref, effective_from, effective_to,
   kind, source, attested_by, attested_at, created_by) values
  ('aaaaaaaa-0000-0000-0000-00000000a001', 'aaaaaaaa-0000-0000-0000-000000000001',
   'aaaaaaaa-0000-0000-0000-00000000d001', 'aaaaaaaa-0000-0000-0000-00000000c001',
   'AUTH-REF-7719-CANARY', '2026-06-01', '2026-08-31', 'grant', 'transcribed',
   'aaaaaaaa-0000-0000-0000-0000000000ad', '2026-05-28 10:00:00+00',
   'aaaaaaaa-0000-0000-0000-0000000000ad'),
  -- Tenant B's own grant, so every cross-tenant assertion is proving invisibility rather
  -- than emptiness.
  ('bbbbbbbb-0000-0000-0000-00000000a001', 'bbbbbbbb-0000-0000-0000-000000000001',
   'bbbbbbbb-0000-0000-0000-00000000d001', 'bbbbbbbb-0000-0000-0000-00000000c001',
   'B-AUTH-0001', '2026-06-01', '2026-08-31', 'grant', 'transcribed',
   'bbbbbbbb-0000-0000-0000-0000000000ad', '2026-05-28 10:00:00+00',
   'bbbbbbbb-0000-0000-0000-0000000000ad');
insert into public.service_authorization_line
  (id, tenant_id, authorization_id, service_type_id, unit_grain, minutes_per_unit,
   partial_unit_rule, authorized_units, authorized_minutes, created_by) values
  ('aaaaaaaa-0000-0000-0000-00000000b001', 'aaaaaaaa-0000-0000-0000-000000000001',
   'aaaaaaaa-0000-0000-0000-00000000a001', 'aaaaaaaa-0000-0000-0000-00000000f001',
   -- Free text on purpose: a closed vocabulary of unit grains is a unit definition, and
   -- D-034 clause 2 forbids one entering this schema. Whatever the payer's document says.
   'quarter hour, as the grant letter words it', 15, 'floor', 40, 600,
   'aaaaaaaa-0000-0000-0000-0000000000ad');

-- Session simulator (identical to 002/003/0011/0049/0050).
create function pg_temp.login(p_user uuid, p_aal text) returns void
language plpgsql as $$
begin
  execute 'set local role authenticated';
  perform set_config('request.jwt.claims',
    json_build_object('sub', p_user, 'role', 'authenticated', 'aal', p_aal)::text, true);
end $$;

-- ═══ 1 · Posture: RLS enabled AND forced (docs/07 §1 convention 4) ══════════
select is(
  (select count(*)::int from pg_class c join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public' and c.relkind = 'r'
      and c.relname in ('service_authorization','service_authorization_line',
                        'authorization_draw')
      and (not c.relrowsecurity or not c.relforcerowsecurity)),
  0, 'posture: RLS is enabled + forced on all three authorisation tables');

-- Every policy is a SELECT policy, and every one carries app.is_aal2(). A PHI table with
-- a policy that forgot the MFA gate is invariant 3 broken in the quietest possible way.
select is(
  (select count(*)::int from pg_policies
    where schemaname = 'public'
      and tablename in ('service_authorization','service_authorization_line',
                        'authorization_draw')
      and qual not like '%is_aal2%'),
  0, 'posture: no policy on a PHI authorisation table omits app.is_aal2() (invariant 3)');

-- ═══ 2 · Grants: read-only for humans, definer-only for every write ═════════
select ok(has_table_privilege('authenticated', 'public.service_authorization', 'select'),
  'grant +: authenticated may read authorisations (RLS gates the rows)');
select ok(not has_table_privilege('authenticated', 'public.service_authorization', 'insert'),
  'grant -: no INSERT on service_authorization — a forgeable grant is forgeable eligibility');
select ok(not has_table_privilege('authenticated', 'public.service_authorization', 'update'),
  'grant -: no UPDATE on service_authorization (append-only)');
select ok(not has_table_privilege('authenticated', 'public.service_authorization', 'delete'),
  'grant -: no DELETE on service_authorization (append-only)');
select ok(has_table_privilege('authenticated', 'public.service_authorization_line', 'select'),
  'grant +: authenticated may read authorisation lines');
select ok(not has_table_privilege('authenticated', 'public.service_authorization_line', 'insert'),
  'grant -: no INSERT on service_authorization_line');
select ok(not has_table_privilege('authenticated', 'public.service_authorization_line', 'update'),
  'grant -: no UPDATE on service_authorization_line (append-only)');
select ok(not has_table_privilege('authenticated', 'public.service_authorization_line', 'delete'),
  'grant -: no DELETE on service_authorization_line (append-only)');
select ok(has_table_privilege('authenticated', 'public.authorization_draw', 'select'),
  'grant +: authenticated may read the draw ledger');
select ok(not has_table_privilege('authenticated', 'public.authorization_draw', 'insert'),
  'grant -: no INSERT on authorization_draw — a self-written release manufactures minutes');
select ok(not has_table_privilege('authenticated', 'public.authorization_draw', 'update'),
  'grant -: no UPDATE on authorization_draw (append-only)');
select ok(not has_table_privilege('authenticated', 'public.authorization_draw', 'delete'),
  'grant -: no DELETE on authorization_draw (append-only)');
select ok(not has_table_privilege('anon', 'public.service_authorization', 'select'),
  'grant -: anon has no read on authorisations at all');

-- ═══ 3 · D-034 clause 1 and condition 7, made checkable ═════════════════════
-- The boundary is stated BY CONCEPT, so the assertion is by concept too: not "there is no
-- table called payment" but "no column on any of these three tables expresses money,
-- a receivable, or a cash movement". An enum value named `cash` on a ledger table
-- satisfies a table-name refusal and defeats its entire purpose; so would a column named
-- `rate`. An authorisation is a grant of TIME.
--
-- TWO ASSERTIONS, BECAUSE A NAME-ONLY CHECK IS BOTH TOO LOOSE AND TOO TIGHT — and this
-- comment's own opening sentence is why. The first version of this section matched column
-- NAMES against a substring list and nothing else, which failed in both directions at once:
--
--   TOO TIGHT. It flagged `authorization_draw.charge_id`, which 0067 §3 adds as a nullable
--   FOREIGN KEY to `public.billable_charge`. D-034 clause 1 admits `billable_charge` by
--   name, and a foreign key to an in-scope table is PROVENANCE — "which charge consumed
--   these minutes" — not money. It carries no amount and it cannot: it is a uuid. Rejecting
--   it would have meant deleting a legitimate provenance trail to satisfy a substring, and
--   an assertion that forces a real column out of a schema is not a boundary, it is noise.
--   So the predicate now excludes a single-column FK whose referent is one of the nine
--   tables D-034 clause 1 puts IN scope. A column called `payment_id` still fails, because
--   `payment` is not one of them and never will be.
--
--   TOO LOOSE. A rate does not have to be called a rate. `factor`, `value`, `multiplier`
--   or `weight` would all have walked straight through a name list, and the header's whole
--   argument is that the boundary is a CONCEPT rather than a vocabulary. So the second
--   assertion checks TYPES: money is fractional, an authorisation is whole minutes, and no
--   column on these three tables may be numeric, decimal, real, double precision or money
--   whatever it is called. That is the check a determined future writer cannot rename
--   around, and it is the one that would have caught the mistake this epic actually makes
--   elsewhere — `billable_charge.amount numeric` is correct THERE and unrepresentable here.
with in_scope_fk as (
  -- Single-column foreign keys from the three authorisation tables to a table D-034
  -- clause 1 explicitly permits. `conkey` is unnested so a composite FK contributes each
  -- of its columns; there are none today and this does not change if one arrives.
  select cl.relname::text as table_name, a.attname::text as column_name
    from pg_constraint k
    join pg_class cl      on cl.oid = k.conrelid
    join pg_namespace n   on n.oid = cl.relnamespace
    join pg_class fcl     on fcl.oid = k.confrelid
    join unnest(k.conkey) as ck(attnum) on true
    join pg_attribute a   on a.attrelid = k.conrelid and a.attnum = ck.attnum
   where k.contype = 'f'
     and n.nspname = 'public'
     and cl.relname in ('service_authorization','service_authorization_line',
                        'authorization_draw')
     and fcl.relname in ('payer','client_coverage','service_authorization',
                         'service_authorization_line','authorization_draw',
                         'billing_policy','billable_charge','billing_batch',
                         'billing_batch_line','billing_adapter')
),
money_named as (
  select c.table_name::text as table_name, c.column_name::text as column_name
    from information_schema.columns c
   where c.table_schema = 'public'
     and c.table_name in ('service_authorization','service_authorization_line',
                          'authorization_draw')
      -- The concatenation is parenthesised because `||` and `~` share a precedence class
      -- in Postgres and associate left, so an unbracketed chain parses as
      -- `(col ~ 'a') || 'b'` — a text value, not a predicate.
     and c.column_name ~ ('(rate|amount|price|cost|charge|cash|payment|paid|remit'
                       || '|receivable|balance_due|write_off|ledger_account|invoice'
                       || '|claim|dollar|currency|cents)')
)
select is(
  (select coalesce(string_agg(m.table_name || '.' || m.column_name, ', '
                              order by m.column_name), '')
     from money_named m
    where not exists (select 1 from in_scope_fk f
                       where f.table_name = m.table_name
                         and f.column_name = m.column_name)),
  '', 'D-034 clause 1: no column on any authorisation table expresses money or a receivable '
      '(a foreign key to an in-scope table is provenance, not money)');
-- ── WHY THE EXEMPTION IS A FOREIGN KEY AND NOT A NAME, RECORDED BECAUSE IT MATTERED ──
-- `authorization_draw.charge_id` is the column that forced this distinction. 0067 §3 adds
-- it with the comment "provenance ... which charge consumed these minutes", and for a while
-- the DDL was `add column charge_id uuid` with no `references` — so the provenance claim
-- was a comment rather than a constraint, and the column was a free uuid that could hold
-- any value including one that named no charge at all. This assertion flagged it, correctly:
-- an unverifiable claim about the D-034 boundary does not earn an exemption from the
-- boundary check. 0067 §3 now carries `references public.billable_charge(id)` and the claim
-- is structural, which is why this passes. The lesson is in the shape of the predicate: it
-- reads the REFERENT out of pg_constraint rather than the substring out of the column name,
-- so the only way past it is to make the provenance real.

-- The type half. An authorisation is minutes, and minutes are whole: every column on these
-- three tables is a uuid, an integer, text, a date, a timestamp or a bigint. A fractional
-- number on any of them is a rate, an amount or a proportion of one under some other name.
select is(
  (select coalesce(string_agg(table_name || '.' || column_name || ' ' || data_type, ', '
                              order by column_name), '')
     from information_schema.columns
    where table_schema = 'public'
      and table_name in ('service_authorization','service_authorization_line',
                         'authorization_draw')
      and data_type in ('numeric','decimal','money','real','double precision')),
  '', 'D-034 clause 1: no fractional or money-typed column exists on an authorisation '
      'table — a rate under an innocent name is still a rate');

-- "Remaining" is a sum() over the ledger, never a counter that can disagree with its own
-- history. If this assertion ever has to be weakened, the ledger has stopped being the
-- source of truth and something else has quietly become it.
select is(
  (select coalesce(string_agg(table_name || '.' || column_name, ', '), '')
     from information_schema.columns
    where table_schema = 'public'
      and table_name in ('service_authorization','service_authorization_line',
                         'authorization_draw')
      and column_name ~ '(remaining|balance|consumed|used_minutes|drawn_minutes)'),
  '', 'no stored balance: remaining minutes are a sum() over authorization_draw');

-- Condition 7: the retention seam ships EMPTY. `docs/00 §4`'s V14 row records the
-- retention conflict as unruled and V21 is not recorded in that section at all, so there
-- is nothing here to implement — and this asserts that nothing was implemented anyway.
select is(
  (select coalesce(string_agg(table_name || '.' || column_name, ', '), '')
     from information_schema.columns
    where table_schema = 'public'
      and table_name in ('service_authorization','service_authorization_line',
                         'authorization_draw')
      and column_name ~ '(retain|retention|purge|expires_at|delete_after|ttl)'),
  '', 'D-034 condition 7: no retention behaviour on any table in this migration (V14/V21)');

-- ═══ 4 · The attested triple: no default, and an open grain ═════════════════
-- The whole reason partial_unit_rule exists as a column rather than a constant. A default
-- would make an engineer's guess the product's silent eligibility decision on every
-- authorisation nobody thought about.
select is(
  (select column_default from information_schema.columns
    where table_schema = 'public' and table_name = 'service_authorization_line'
      and column_name = 'partial_unit_rule'),
  null, 'triple: partial_unit_rule has NO default — the transcribing human must choose');
select ok(
  (select is_nullable = 'NO' from information_schema.columns
    where table_schema = 'public' and table_name = 'service_authorization_line'
      and column_name = 'partial_unit_rule'),
  'triple: partial_unit_rule is NOT NULL, so "not choosing" is not an option either');

reset role;
select throws_ok(
  $$insert into public.service_authorization_line
      (tenant_id, authorization_id, service_type_id, unit_grain, minutes_per_unit,
       authorized_units, authorized_minutes, created_by)
    values ('aaaaaaaa-0000-0000-0000-000000000001',
            'aaaaaaaa-0000-0000-0000-00000000a001',
            'aaaaaaaa-0000-0000-0000-00000000f002', 'hour', 60, 8, 480,
            'aaaaaaaa-0000-0000-0000-0000000000ad')$$,
  '23502', null,
  'triple -: a line omitting partial_unit_rule is refused by NOT NULL, not defaulted');

-- D-034 clause 2: unit_grain is open text because a closed set of grains IS a unit
-- definition. The fixture line already carries a sentence-shaped grain; this proves a
-- second, quite different one is equally acceptable — i.e. that no vocabulary is being
-- silently enforced anywhere.
select lives_ok(
  $$insert into public.service_authorization_line
      (tenant_id, authorization_id, service_type_id, unit_grain, minutes_per_unit,
       partial_unit_rule, authorized_units, authorized_minutes, created_by)
    values ('aaaaaaaa-0000-0000-0000-000000000001',
            'aaaaaaaa-0000-0000-0000-00000000a001',
            'aaaaaaaa-0000-0000-0000-00000000f002',
            'per diem (payer''s word, not ours)', 480, 'exact', 3, 1440,
            'aaaaaaaa-0000-0000-0000-0000000000ad')$$,
  'clause 2 +: unit_grain is open text — no unit definition is encoded in the schema');

-- ═══ 5 · The derivation, made unrepresentable-if-wrong ══════════════════════
select throws_ok(
  $$insert into public.service_authorization_line
      (tenant_id, authorization_id, service_type_id, unit_grain, minutes_per_unit,
       partial_unit_rule, authorized_units, authorized_minutes, created_by)
    values ('aaaaaaaa-0000-0000-0000-000000000001',
            'aaaaaaaa-0000-0000-0000-00000000a001',
            'aaaaaaaa-0000-0000-0000-00000000f003', 'unit', 15, 'floor', 40, 599,
            'aaaaaaaa-0000-0000-0000-0000000000ad')$$,
  '23514', null,
  'chk_sal_minutes_are_the_product -: 40 units x 15 min is not 599 minutes, and cannot be');
select lives_ok(
  $$insert into public.service_authorization_line
      (tenant_id, authorization_id, service_type_id, unit_grain, minutes_per_unit,
       partial_unit_rule, authorized_units, authorized_minutes, created_by)
    values ('aaaaaaaa-0000-0000-0000-000000000001',
            'aaaaaaaa-0000-0000-0000-00000000a001',
            'aaaaaaaa-0000-0000-0000-00000000f003', 'unit', 15, 'floor', 40, 600,
            'aaaaaaaa-0000-0000-0000-0000000000ad')$$,
  'chk_sal_minutes_are_the_product +: 40 x 15 = 600 is accepted');
-- A revocation's lines say "nothing remains authorised", and 0 x 15 = 0 satisfies the
-- same constraint — so the zero case is reachable and the constraint is not accidentally
-- forbidding the one shape a revocation needs.
select lives_ok(
  $$insert into public.service_authorization_line
      (tenant_id, authorization_id, service_type_id, unit_grain, minutes_per_unit,
       partial_unit_rule, authorized_units, authorized_minutes, created_by)
    values ('bbbbbbbb-0000-0000-0000-000000000001',
            'bbbbbbbb-0000-0000-0000-00000000a001',
            'bbbbbbbb-0000-0000-0000-00000000f001', 'unit', 15, 'floor', 0, 0,
            'bbbbbbbb-0000-0000-0000-0000000000ad')$$,
  'chk_sal_minutes_are_the_product +: a zero-unit revocation line is representable');

-- ═══ 6 · No authorisation on a machine's word (invariant 8, structural) ═════
select throws_ok(
  $$insert into public.service_authorization
      (tenant_id, payer_id, client_id, authorization_ref, effective_from, effective_to,
       source, created_by)
    values ('aaaaaaaa-0000-0000-0000-000000000001',
            'aaaaaaaa-0000-0000-0000-00000000d001',
            'aaaaaaaa-0000-0000-0000-00000000c001', 'NO-ATTESTER', '2026-06-01',
            '2026-08-31', 'transcribed', 'aaaaaaaa-0000-0000-0000-0000000000ad')$$,
  '23514', null,
  'chk_service_authorization_attested -: a transcribed grant with no attester is refused');
select throws_ok(
  $$insert into public.service_authorization
      (tenant_id, payer_id, client_id, authorization_ref, effective_from, effective_to,
       source, attested_by, created_by)
    values ('aaaaaaaa-0000-0000-0000-000000000001',
            'aaaaaaaa-0000-0000-0000-00000000d001',
            'aaaaaaaa-0000-0000-0000-00000000c001', 'NO-ATTEST-TIME', '2026-06-01',
            '2026-08-31', 'transcribed', 'aaaaaaaa-0000-0000-0000-0000000000ad',
            'aaaaaaaa-0000-0000-0000-0000000000ad')$$,
  '23514', null,
  'chk_service_authorization_attested -: an attester with no attested_at is refused too');

-- THE ASSERTION THIS WHOLE CONTROL EXISTS FOR, and the one a FK cannot make. 0035's
-- app.provision_agent gives every agent a real public.app_user row (kind='system'), so
-- `attested_by uuid references public.app_user(id)` accepts an agent without complaint.
-- The trigger is what refuses it. If this assertion is ever removed, "no AI-confirmed
-- authorisation" goes back to being a sentence in a prompt.
select throws_ok(
  $$insert into public.service_authorization
      (tenant_id, payer_id, client_id, authorization_ref, effective_from, effective_to,
       source, attested_by, attested_at, created_by)
    values ('aaaaaaaa-0000-0000-0000-000000000001',
            'aaaaaaaa-0000-0000-0000-00000000d001',
            'aaaaaaaa-0000-0000-0000-00000000c001', 'AGENT-ATTESTED', '2026-06-01',
            '2026-08-31', 'transcribed', 'aaaaaaaa-0000-0000-0000-0000000000a9',
            '2026-05-28 10:00:00+00', 'aaaaaaaa-0000-0000-0000-0000000000ad')$$,
  'P0001', null,
  'attester guard -: an agent principal holds an app_user row and still cannot attest');
select throws_ok(
  $$insert into public.service_authorization
      (tenant_id, payer_id, client_id, authorization_ref, effective_from, effective_to,
       source, attested_by, attested_at, created_by)
    values ('aaaaaaaa-0000-0000-0000-000000000001',
            'aaaaaaaa-0000-0000-0000-00000000d001',
            'aaaaaaaa-0000-0000-0000-00000000c001', 'FAMILY-ATTESTED', '2026-06-01',
            '2026-08-31', 'transcribed', 'aaaaaaaa-0000-0000-0000-0000000000fa',
            '2026-05-28 10:00:00+00', 'aaaaaaaa-0000-0000-0000-0000000000ad')$$,
  'P0001', null,
  'attester guard -: a family principal is a human and still not the agency''s attester');
-- The FK on its own accepts what the trigger refuses — proved directly, so the two layers
-- are not mistaken for one.
select is(
  (select kind from public.app_user
    where id = 'aaaaaaaa-0000-0000-0000-0000000000a9'),
  'system',
  'attester guard: the agent under test really does hold an app_user row (D-020/0035)');

-- ═══ 7 · The chain, the sign, and the reasons ═══════════════════════════════
select throws_ok(
  $$insert into public.service_authorization
      (tenant_id, payer_id, client_id, authorization_ref, effective_from, effective_to,
       kind, change_reason, source, attested_by, attested_at, created_by)
    values ('aaaaaaaa-0000-0000-0000-000000000001',
            'aaaaaaaa-0000-0000-0000-00000000d001',
            'aaaaaaaa-0000-0000-0000-00000000c001', 'ORPHAN-AMENDMENT', '2026-06-01',
            '2026-08-31', 'amendment', 'payer raised the grant', 'transcribed',
            'aaaaaaaa-0000-0000-0000-0000000000ad', '2026-05-28 10:00:00+00',
            'aaaaaaaa-0000-0000-0000-0000000000ad')$$,
  '23514', null,
  'chk_..._kind_chain -: an amendment that supersedes nothing is unrepresentable');
select throws_ok(
  $$insert into public.service_authorization
      (tenant_id, payer_id, client_id, authorization_ref, effective_from, effective_to,
       kind, supersedes_id, source, attested_by, attested_at, created_by)
    values ('aaaaaaaa-0000-0000-0000-000000000001',
            'aaaaaaaa-0000-0000-0000-00000000d001',
            'aaaaaaaa-0000-0000-0000-00000000c001', 'GRANT-WITH-PARENT', '2026-06-01',
            '2026-08-31', 'grant', 'aaaaaaaa-0000-0000-0000-00000000a001', 'transcribed',
            'aaaaaaaa-0000-0000-0000-0000000000ad', '2026-05-28 10:00:00+00',
            'aaaaaaaa-0000-0000-0000-0000000000ad')$$,
  '23514', null,
  'chk_..._kind_chain -: a "grant" that supersedes something is mislabelled, and refused');
select throws_ok(
  $$insert into public.service_authorization
      (tenant_id, payer_id, client_id, authorization_ref, effective_from, effective_to,
       kind, supersedes_id, source, attested_by, attested_at, created_by)
    values ('aaaaaaaa-0000-0000-0000-000000000001',
            'aaaaaaaa-0000-0000-0000-00000000d001',
            'aaaaaaaa-0000-0000-0000-00000000c001', 'NO-REASON', '2026-06-01',
            '2026-08-31', 'amendment', 'aaaaaaaa-0000-0000-0000-00000000a001',
            'transcribed', 'aaaaaaaa-0000-0000-0000-0000000000ad',
            '2026-05-28 10:00:00+00', 'aaaaaaaa-0000-0000-0000-0000000000ad')$$,
  '23514', null,
  'chk_..._change_reason -: changing what a payer granted must say why');
select throws_ok(
  $$insert into public.service_authorization
      (tenant_id, payer_id, client_id, authorization_ref, effective_from, effective_to,
       source, attested_by, attested_at, created_by)
    values ('aaaaaaaa-0000-0000-0000-000000000001',
            'aaaaaaaa-0000-0000-0000-00000000d001',
            'aaaaaaaa-0000-0000-0000-00000000c001', 'AUTH-REF-7719-CANARY', '2026-06-01',
            '2026-08-31', 'transcribed', 'aaaaaaaa-0000-0000-0000-0000000000ad',
            '2026-05-28 10:00:00+00', 'aaaaaaaa-0000-0000-0000-0000000000ad')$$,
  '23505', null,
  'uq_service_authorization_root -: a second ROOT for one payer reference is a duplicate');
select throws_ok(
  $$insert into public.service_authorization
      (tenant_id, payer_id, client_id, authorization_ref, effective_from, effective_to,
       source, attested_by, attested_at, created_by)
    values ('aaaaaaaa-0000-0000-0000-000000000001',
            'aaaaaaaa-0000-0000-0000-00000000d001',
            'aaaaaaaa-0000-0000-0000-00000000c001', 'BACKWARDS', '2026-08-31',
            '2026-06-01', 'transcribed', 'aaaaaaaa-0000-0000-0000-0000000000ad',
            '2026-05-28 10:00:00+00', 'aaaaaaaa-0000-0000-0000-0000000000ad')$$,
  '23514', null,
  'chk_..._span -: an inverted span authorises nothing and is refused at the constraint');

select throws_ok(
  $$insert into public.authorization_draw
      (tenant_id, authorization_line_id, segment_id, kind, minutes_delta, created_by)
    values ('aaaaaaaa-0000-0000-0000-000000000001',
            'aaaaaaaa-0000-0000-0000-00000000b001',
            'aaaaaaaa-0000-0000-0000-000000009001', 'draw', 120,
            'aaaaaaaa-0000-0000-0000-0000000000ad')$$,
  '23514', null,
  'chk_authorization_draw_sign -: a "draw" that ADDS minutes is unrepresentable');
select throws_ok(
  $$insert into public.authorization_draw
      (tenant_id, authorization_line_id, segment_id, kind, minutes_delta, created_by)
    values ('aaaaaaaa-0000-0000-0000-000000000001',
            'aaaaaaaa-0000-0000-0000-00000000b001',
            'aaaaaaaa-0000-0000-0000-000000009001', 'release', 60,
            'aaaaaaaa-0000-0000-0000-0000000000ad')$$,
  '23514', null,
  'chk_..._release_reason -: minutes reappearing without a reason is refused');
select throws_ok(
  $$insert into public.authorization_draw
      (tenant_id, authorization_line_id, segment_id, kind, minutes_delta, created_by)
    values ('aaaaaaaa-0000-0000-0000-000000000001',
            'aaaaaaaa-0000-0000-0000-00000000b001',
            'aaaaaaaa-0000-0000-0000-000000009001', 'draw', 0,
            'aaaaaaaa-0000-0000-0000-0000000000ad')$$,
  '23514', null,
  'minutes_delta -: a zero delta is a row that says nothing, and a paddable ledger');

-- ═══ 8 · Append-only, in BOTH directions, on all three tables ═══════════════
select throws_ok(
  $$update public.service_authorization set effective_to = '2027-01-01'
     where id = 'aaaaaaaa-0000-0000-0000-00000000a001'$$,
  'P0001', null,
  'append-only -: UPDATE on service_authorization raises CAREOS_APPEND_ONLY');
select throws_ok(
  $$delete from public.service_authorization
     where id = 'aaaaaaaa-0000-0000-0000-00000000a001'$$,
  'P0001', null,
  'append-only -: DELETE on service_authorization raises CAREOS_APPEND_ONLY');
select throws_ok(
  $$update public.service_authorization_line set authorized_minutes = 900
     where id = 'aaaaaaaa-0000-0000-0000-00000000b001'$$,
  'P0001', null,
  'append-only -: UPDATE on service_authorization_line raises CAREOS_APPEND_ONLY');
select throws_ok(
  $$delete from public.service_authorization_line
     where id = 'aaaaaaaa-0000-0000-0000-00000000b001'$$,
  'P0001', null,
  'append-only -: DELETE on service_authorization_line raises CAREOS_APPEND_ONLY');

insert into public.authorization_draw
  (id, tenant_id, authorization_line_id, segment_id, kind, minutes_delta, created_by)
values ('aaaaaaaa-0000-0000-0000-0000000000d1', 'aaaaaaaa-0000-0000-0000-000000000001',
        'aaaaaaaa-0000-0000-0000-00000000b001', 'aaaaaaaa-0000-0000-0000-000000009001',
        'draw', -120, 'aaaaaaaa-0000-0000-0000-0000000000ad');
select throws_ok(
  $$update public.authorization_draw set minutes_delta = -1
     where id = 'aaaaaaaa-0000-0000-0000-0000000000d1'$$,
  'P0001', null,
  'append-only -: UPDATE on authorization_draw raises CAREOS_APPEND_ONLY');
select throws_ok(
  $$delete from public.authorization_draw
     where id = 'aaaaaaaa-0000-0000-0000-0000000000d1'$$,
  'P0001', null,
  'append-only -: DELETE on authorization_draw raises CAREOS_APPEND_ONLY');

-- ═══ 9 · An amendment preserves its antecedent ═════════════════════════════
-- The payer raised the grant from 40 units to 60. Both rows survive: a claim filed
-- against the old grant was filed against something that still exists and still reads
-- the way it read on the day.
insert into public.service_authorization
  (id, tenant_id, payer_id, client_id, authorization_ref, effective_from, effective_to,
   kind, supersedes_id, change_reason, source, attested_by, attested_at, created_by)
values ('aaaaaaaa-0000-0000-0000-00000000a002', 'aaaaaaaa-0000-0000-0000-000000000001',
        'aaaaaaaa-0000-0000-0000-00000000d001', 'aaaaaaaa-0000-0000-0000-00000000c001',
        'AUTH-REF-7719-CANARY', '2026-06-01', '2026-08-31', 'amendment',
        'aaaaaaaa-0000-0000-0000-00000000a001',
        'payer raised the grant to 60 units on 2026-07-02', 'transcribed',
        'aaaaaaaa-0000-0000-0000-0000000000ad', '2026-07-02 09:00:00+00',
        'aaaaaaaa-0000-0000-0000-0000000000ad');
insert into public.service_authorization_line
  (id, tenant_id, authorization_id, service_type_id, unit_grain, minutes_per_unit,
   partial_unit_rule, authorized_units, authorized_minutes, created_by)
values ('aaaaaaaa-0000-0000-0000-00000000b002', 'aaaaaaaa-0000-0000-0000-000000000001',
        'aaaaaaaa-0000-0000-0000-00000000a002', 'aaaaaaaa-0000-0000-0000-00000000f001',
        'quarter hour, as the grant letter words it', 15, 'floor', 60, 900,
        'aaaaaaaa-0000-0000-0000-0000000000ad');

select is(
  (select authorized_minutes from public.service_authorization_line
    where id = 'aaaaaaaa-0000-0000-0000-00000000b001'),
  600, 'amendment +: the antecedent still says 600 minutes and was not rewritten');
select is(
  (select count(*)::int from public.service_authorization
    where client_id = 'aaaaaaaa-0000-0000-0000-00000000c001'),
  2, 'amendment +: both the grant and the amendment survive (invariant 1)');

-- The canonical head-of-chain read: "the row nothing supersedes", ordered by created_at
-- then seq. NOT `supersedes_id is null`, which returns the chain's ROOT — the exact
-- inversion that would hand a biller last month''s grant as if it were current.
select is(
  (select c.id from public.service_authorization c
    where c.client_id = 'aaaaaaaa-0000-0000-0000-00000000c001'
      and c.tenant_id = 'aaaaaaaa-0000-0000-0000-000000000001'
      and not exists (select 1 from public.service_authorization t
                       where t.supersedes_id = c.id)
    order by c.created_at desc, c.seq desc
    limit 1),
  'aaaaaaaa-0000-0000-0000-00000000a002'::uuid,
  'head-of-chain +: the row nothing supersedes is the amendment, not the original');
select isnt(
  (select c.id from public.service_authorization c
    where c.client_id = 'aaaaaaaa-0000-0000-0000-00000000c001'
      and c.supersedes_id is null
    limit 1),
  'aaaaaaaa-0000-0000-0000-00000000a002'::uuid,
  'head-of-chain: `supersedes_id is null` finds the ROOT — which is why it is never used');

-- A CHAIN MAY NOT FORK, and "head of chain" is why this matters rather than tidiness.
-- The head is read as an anti-join — "the row nothing supersedes" — so two rows superseding
-- one antecedent give a client TWO current authorisations and the read has no answer at
-- all: the balance in 0068 resolves against the head, so a fork makes a client's remaining
-- minutes ambiguous rather than merely untidy. Both siblings in this epic carry the guard
-- (uq_client_coverage_supersedes in 0063, uq_billable_charge_supersedes in 0067); this
-- table was the one that did not, and every field below is otherwise valid, so the ONLY
-- thing that can refuse this row is the guard.
select throws_ok(
  $$insert into public.service_authorization
      (tenant_id, payer_id, client_id, authorization_ref, effective_from, effective_to,
       kind, supersedes_id, change_reason, source, attested_by, attested_at, created_by)
    values ('aaaaaaaa-0000-0000-0000-000000000001',
            'aaaaaaaa-0000-0000-0000-00000000d001',
            'aaaaaaaa-0000-0000-0000-00000000c001',
            'AUTH-REF-7719-CANARY', '2026-06-01', '2026-08-31', 'amendment',
            'aaaaaaaa-0000-0000-0000-00000000a001',
            'a second amendment of the same grant — this is a fork', 'transcribed',
            'aaaaaaaa-0000-0000-0000-0000000000ad', '2026-07-03 09:00:00+00',
            'aaaaaaaa-0000-0000-0000-0000000000ad')$$,
  '23505', null,
  'fork -: a second row superseding the same antecedent is refused — one head, one answer');

-- A chain may not cross a tenant either. `supersedes_id` is a self-FK and nothing on it
-- said the antecedent belonged to the same agency, which was cosmetic while a balance was
-- one row's arithmetic and is not cosmetic now that 0068 sums over the CHAIN: a foreign
-- tenant's revocation would withdraw this agency's funding, and a foreign tenant's draws
-- would land inside this agency's remaining minutes. Tenant B's row below is otherwise
-- entirely valid — its own tenant, its own payer, its own client — and the composite
-- foreign key is the only thing that can refuse it.
select throws_ok(
  $$insert into public.service_authorization
      (tenant_id, payer_id, client_id, authorization_ref, effective_from, effective_to,
       kind, supersedes_id, change_reason, source, attested_by, attested_at, created_by)
    values ('bbbbbbbb-0000-0000-0000-000000000001',
            'bbbbbbbb-0000-0000-0000-00000000d001',
            'bbbbbbbb-0000-0000-0000-00000000c001',
            'AUTH-CROSS-TENANT', '2026-06-01', '2026-08-31', 'revocation',
            -- The head of tenant A's chain, so the fork guard above cannot fire first and
            -- the composite foreign key is the only thing left to refuse this row.
            'aaaaaaaa-0000-0000-0000-00000000a002',
            'tenant B withdrawing tenant A''s grant', 'transcribed',
            'bbbbbbbb-0000-0000-0000-0000000000ad', '2026-07-03 09:00:00+00',
            'bbbbbbbb-0000-0000-0000-0000000000ad')$$,
  '23503', null,
  'tenancy -: a chain may not cross a tenant — the antecedent must be the same agency''s');

-- ═══ 10 · Remaining minutes are a sum, and only a sum ══════════════════════
-- 900 authorised on the amended line, one 120-minute consumption against the original,
-- then a release and a corrected re-draw of 90. The ledger cannot disagree with itself
-- because there is nothing else for it to disagree with.
insert into public.authorization_draw
  (tenant_id, authorization_line_id, segment_id, kind, minutes_delta, change_reason,
   created_by) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'aaaaaaaa-0000-0000-0000-00000000b001',
   'aaaaaaaa-0000-0000-0000-000000009001', 'release', 120,
   'clock-out corrected after approval; re-drawn below',
   'aaaaaaaa-0000-0000-0000-0000000000ad'),
  ('aaaaaaaa-0000-0000-0000-000000000001', 'aaaaaaaa-0000-0000-0000-00000000b001',
   'aaaaaaaa-0000-0000-0000-000000009001', 'draw', -90, null,
   'aaaaaaaa-0000-0000-0000-0000000000ad');
select is(
  (select l.authorized_minutes + coalesce(sum(d.minutes_delta), 0)::int
     from public.service_authorization_line l
     left join public.authorization_draw d on d.authorization_line_id = l.id
    where l.id = 'aaaaaaaa-0000-0000-0000-00000000b001'
    group by l.authorized_minutes),
  510, 'ledger: the antecedent line''s own rows read 600 - 120 + 120 - 90 = 510, by sum()');
-- And the correction is legible rather than erased: three rows, not one moved number.
select is(
  (select count(*)::int from public.authorization_draw
    where authorization_line_id = 'aaaaaaaa-0000-0000-0000-00000000b001'),
  3, 'balance: the correction left three ledger rows, and nothing was overwritten');

-- ═══ 10b · WHAT REMAINS AFTER AN AMENDMENT — the sum is over the CHAIN ═════
-- The assertion above is the raw ledger arithmetic for ONE line row, and it is exactly the
-- reading that is not enough once a grant has been amended. 0064 §5 is explicit that an
-- amendment appends a complete FRESH set of lines, so the head line b002 has no draws of
-- its own — and a per-row sum therefore reports 900 minutes remaining on a grant against
-- which 90 minutes have already been consumed. Every spent minute comes back, the
-- shortfall detector never fires, and the agency schedules care nobody will reimburse:
-- the exact failure this migration's opening paragraph says the table exists to prevent.
--
-- So "remaining" is authorised minutes at the HEAD plus every delta drawn against that
-- service anywhere in the chain: 900 + (-120 + 120 - 90) = 810. The arithmetic lives in
-- app.authorization_balance_internal (0068 §2) — this file asserts against it rather than
-- restating it, the same way 0065's pgTAP does, because a second copy of the sum in a test
-- is a second answer that can drift from the one the product uses.
select is(
  app.authorization_balance_internal('aaaaaaaa-0000-0000-0000-00000000b002'),
  810, 'chain balance +: the amended grant carries the antecedent''s consumption forward');
select isnt(
  app.authorization_balance_internal('aaaaaaaa-0000-0000-0000-00000000b002'),
  900, 'chain balance -: it is NOT the head line''s authorised minutes with a clean slate');
-- One live position per grant chain per service, so the version whose line id a caller
-- happens to be holding cannot change the answer. Two callers, two ids, one number.
select is(
  app.authorization_balance_internal('aaaaaaaa-0000-0000-0000-00000000b001'),
  810, 'chain balance: the superseded line answers with the same live position, not 510');

-- ═══ 11 · RLS: who sees what ═══════════════════════════════════════════════
select pg_temp.login('aaaaaaaa-0000-0000-0000-0000000000ad', 'aal2');
select is((select count(*)::int from public.service_authorization), 2,
  'rls +: the authorisation desk at AAL2 sees its own tenant''s grant and amendment');
select is((select count(*)::int from public.service_authorization_line), 4,
  'rls +: and the lines under them');
select is((select count(*)::int from public.authorization_draw), 3,
  'rls +: and the whole draw ledger');

-- Invariant 3. The same principal, one factor short, sees nothing at all — including the
-- draw ledger, which is minutes about a named person''s care and is PHI by linkage.
select pg_temp.login('aaaaaaaa-0000-0000-0000-0000000000ad', 'aal1');
select is((select count(*)::int from public.service_authorization), 0,
  'rls -: AAL1 sees zero authorisations — MFA is the gate, not a preference');
select is((select count(*)::int from public.service_authorization_line), 0,
  'rls -: AAL1 sees zero authorisation lines');
select is((select count(*)::int from public.authorization_draw), 0,
  'rls -: AAL1 sees zero draws');

-- A staff principal at AAL2 with no authorisation permission. Neither a caregiver nor a
-- scheduler inherits a payer relationship from anywhere, and care-team membership is
-- deliberately not a route (the §4 policy comment argues this; here it is proved).
select pg_temp.login('aaaaaaaa-0000-0000-0000-0000000000e5', 'aal2');
select is((select count(*)::int from public.service_authorization), 0,
  'rls -: AAL2 without authorization.read sees zero — the permission is the gate');
select pg_temp.login('aaaaaaaa-0000-0000-0000-0000000000c1', 'aal2');
select is((select count(*)::int from public.service_authorization), 0,
  'rls -: the caregiver who worked the visit sees no authorisation');
select is((select count(*)::int from public.authorization_draw), 0,
  'rls -: nor the ledger entry her own approved segment produced');

-- Cross-tenant. Tenant B holds its own grant, so this proves invisibility of A''s rows
-- rather than an empty table.
select pg_temp.login('bbbbbbbb-0000-0000-0000-0000000000ad', 'aal2');
select is((select count(*)::int from public.service_authorization), 1,
  'rls +: tenant B sees exactly its own one grant');
select is(
  (select count(*)::int from public.service_authorization
    where tenant_id = 'aaaaaaaa-0000-0000-0000-000000000001'),
  0, 'rls -: tenant B sees zero of tenant A''s authorisations');
select is((select count(*)::int from public.authorization_draw), 0,
  'rls -: tenant B sees zero of tenant A''s draws');

-- ═══ 12 · The audit chain carries ids and enums, and not the reference ═════
-- Written as postgres with a JWT set, so app.current_tenant_id() resolves and the seed
-- guard lets the emitters through, without needing an INSERT grant that does not exist.
reset role;
select set_config('request.jwt.claims',
  json_build_object('sub', 'aaaaaaaa-0000-0000-0000-0000000000ad',
                    'role', 'authenticated', 'aal', 'aal2')::text, true);
insert into public.service_authorization
  (id, tenant_id, payer_id, client_id, authorization_ref, effective_from, effective_to,
   source, attested_by, attested_at, created_by)
values ('aaaaaaaa-0000-0000-0000-00000000a003', 'aaaaaaaa-0000-0000-0000-000000000001',
        'aaaaaaaa-0000-0000-0000-00000000d001', 'aaaaaaaa-0000-0000-0000-00000000c001',
        'AUDIT-REF-9931-CANARY', '2026-09-01', '2026-11-30', 'transcribed',
        'aaaaaaaa-0000-0000-0000-0000000000ad', '2026-08-20 09:00:00+00',
        'aaaaaaaa-0000-0000-0000-0000000000ad');

select is(
  (select count(*)::int from audit.audit_event
    where action = 'authorization.recorded'
      and entity_id = 'aaaaaaaa-0000-0000-0000-00000000a003'),
  1, 'audit +: recording a grant puts exactly one event on the chain (invariant 7)');
select is(
  (select payload->>'client_id' from audit.audit_event
    where entity_id = 'aaaaaaaa-0000-0000-0000-00000000a003'),
  'aaaaaaaa-0000-0000-0000-00000000c001',
  'audit +: the payload carries the client ID — ids travel, content is refetched');

-- The canary. Both the fixture reference and the one just written must be absent from
-- every audit payload in the transaction. The first assertion proves the value really is
-- on the source row, so this cannot pass by accident on a typo (the ST-266 discipline).
select is(
  (select authorization_ref from public.service_authorization
    where id = 'aaaaaaaa-0000-0000-0000-00000000a003'),
  'AUDIT-REF-9931-CANARY',
  'canary: the reference really is on the row, so the absence below means something');
select is(
  (select count(*)::int from audit.audit_event
    where payload::text like '%AUDIT-REF-9931-CANARY%'
       or payload::text like '%AUTH-REF-7719-CANARY%'),
  0, 'canary -: no payer authorisation reference reaches an audit payload (invariant 5)');
-- Dates about an identified individual are Safe Harbor identifiers, and D-034''s egress
-- table marks them absent from audit payloads.
select is(
  (select count(*)::int from audit.audit_event
    where entity_type = 'service_authorization'
      and (payload ? 'effective_from' or payload ? 'effective_to')),
  0, 'canary -: no authorisation window date reaches an audit payload');
-- Free text a human typed about a payer grant stays in its column on an AAL2 PHI table.
select is(
  (select count(*)::int from audit.audit_event
    where payload::text like '%payer raised the grant%'
       or payload::text like '%grant letter words it%'),
  0, 'canary -: neither a change reason nor a transcribed unit grain reaches a payload');

reset role;
select * from finish();
rollback;
