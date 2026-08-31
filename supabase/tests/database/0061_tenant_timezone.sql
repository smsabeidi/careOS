-- pgTAP · ST-259 · The agency's calendar day, and the hash it must never move (0061).
--
-- 0050 derived `work_date` as `(instant at time zone 'UTC')::date` and said in its own
-- header that an agency-timezone column would make that a one-line change. 0061 is that
-- line. The risk it carries is not arithmetic — it is HISTORY: `app.export_payroll_period`
-- content-hashes a canonical serialisation that includes `work_date`, so a derivation that
-- re-dates any segment inside an already-locked or already-exported period changes a digest
-- a bookkeeper is already holding. That is a silent rewrite of settled history, which is
-- what invariant 1 exists to make impossible.
--
-- So the load-bearing assertion in this file is not "agency time works". It is
-- **"the same instant derives the same date after the timezone is declared as it did
-- before"** for every instant on the old side of the cutover — asserted directly, at the
-- derivation, because that is the single input through which a hash could move. Prove that
-- and the hash cannot move; the export function's own canonicalisation is 0050's to defend
-- and is already covered there.
--
-- The boundary is asserted in BOTH hemispheres, deliberately. The two candidate dates
-- disagree for a few hours either side of the cutover, and WHICH of them is later depends
-- on the sign of the zone's offset — so a single comparison protects one direction and
-- leaves the other wide open. A negative-offset zone (America/New_York) can pull an evening
-- BACKWARD into the day before the cutover; a positive-offset zone (Asia/Tokyo) can push a
-- morning FORWARD across it. Both are refused here, and a regression that drops either half
-- of `v_utc < v_from or v_local < v_from` fails exactly one of these two cases — which is
-- the point of writing them as a pair rather than as one.
--
-- Maryland is the deployment, so America/New_York carries the real cases; Asia/Tokyo exists
-- in this file only to pin the mirror-image defect, and asserts nothing about the product.
-- @trace: ST-259, D-024, D-027, docs/17 §3.11
begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

-- ── Fixtures (synthetic only — ST-259's own uuid space) ───────────────────────────────
insert into public.tenant (id, name) values
  ('dddddddd-0000-0000-0000-000000000001', 'Timezone Tenant'),        -- declares a zone
  ('dddddddd-0000-0000-0000-000000000002', 'Undeclared Tenant'),      -- stays NULL/NULL
  ('dddddddd-0000-0000-0000-000000000003', 'Mirror Tenant');          -- positive offset

-- ══ 1 · app.is_known_timezone — the validator behind the CHECK ════════════════════════
select ok(app.is_known_timezone('America/New_York'),
  'zone +: a canonical IANA name is known');
select ok(not app.is_known_timezone('America/Baltimore'),
  'zone -: a plausible-looking name that is not in pg_timezone_names is refused');
select ok(not app.is_known_timezone('EST5EDT_TYPO'),
  'zone -: a typo is refused rather than silently accepted');

-- ══ 2 · The two constraints ═══════════════════════════════════════════════════════════
select throws_ok(
  $$update public.tenant set timezone = 'Mars/Olympus', timezone_effective_from = '2026-03-10'
     where id = 'dddddddd-0000-0000-0000-000000000001'$$,
  '23514', null,
  'constraint -: an unknown zone cannot be written');

-- The pair arrives together or not at all: a zone with no effective date has two possible
-- readings ("always agency time" / "never yet") and both of them silently re-date history.
select throws_ok(
  $$update public.tenant set timezone = 'America/New_York'
     where id = 'dddddddd-0000-0000-0000-000000000001'$$,
  '23514', null,
  'constraint -: a zone without an effective date is refused');
select throws_ok(
  $$update public.tenant set timezone_effective_from = '2026-03-10'
     where id = 'dddddddd-0000-0000-0000-000000000001'$$,
  '23514', null,
  'constraint -: an effective date without a zone is refused');

-- ══ 3 · The old rule, preserved exactly ═══════════════════════════════════════════════
select is(app.tenant_work_date(null, '2026-03-11T15:00:00Z'), null,
  'guard: a null tenant derives null and lets the caller decide');
select is(app.tenant_work_date('dddddddd-0000-0000-0000-000000000002', null), null,
  'guard: a null instant derives null');
select is(
  app.tenant_work_date('dddddddd-0000-0000-0000-000000000002', '2026-03-12T03:00:00Z'),
  '2026-03-12'::date,
  'undeclared: a tenant with no zone derives in UTC, exactly as 0050 shipped');
select is(
  app.tenant_work_date('99999999-9999-9999-9999-999999999999', '2026-03-12T03:00:00Z'),
  '2026-03-12'::date,
  'undeclared: an unknown tenant derives in UTC rather than raising');

-- ══ 4 · THE LOAD-BEARING ONE — declaring a zone cannot move settled history ═══════════
-- Captured BEFORE the zone is declared, compared AFTER. 2026-01-15T02:00Z is 9:00pm on the
-- 14th in Maryland, so a naive switch to agency time would re-date it by a full day — and
-- if January's period is locked and exported, that moves its content hash.
create temporary table t259_before on commit drop as
select app.tenant_work_date('dddddddd-0000-0000-0000-000000000001',
                            '2026-01-15T02:00:00Z') as d;

update public.tenant
   set timezone = 'America/New_York', timezone_effective_from = '2026-03-10'
 where id = 'dddddddd-0000-0000-0000-000000000001';

select is(
  app.tenant_work_date('dddddddd-0000-0000-0000-000000000001', '2026-01-15T02:00:00Z'),
  (select d from t259_before),
  'HASH STABILITY: an instant before the cutover derives the same date after the zone is '
  'declared as it did before — so no locked or exported period can change its digest');
select is(
  app.tenant_work_date('dddddddd-0000-0000-0000-000000000001', '2026-01-15T02:00:00Z'),
  '2026-01-15'::date,
  'pre-cutover: and that date is the UTC one, not the agency one');

-- ══ 5 · After the cutover, agency time — and it genuinely differs from UTC ════════════
select is(
  app.tenant_work_date('dddddddd-0000-0000-0000-000000000001', '2026-03-11T15:00:00Z'),
  '2026-03-11'::date,
  'post-cutover: an unambiguous mid-day instant derives in agency time');

-- 03:00Z on the 12th is 11:00pm on the 11th in Maryland. UTC would call this the 12th, so
-- an implementation that quietly kept deriving in UTC fails here and nowhere else.
select is(
  app.tenant_work_date('dddddddd-0000-0000-0000-000000000001', '2026-03-12T03:00:00Z'),
  '2026-03-11'::date,
  'post-cutover: a late-evening shift belongs to the local day it started, not the UTC day');

-- ══ 6 · The boundary, in both hemispheres ═════════════════════════════════════════════
-- NEGATIVE OFFSET. 00:00Z on the effective date is 8:00pm on the 9th in Maryland. Agency
-- time would date this INTO the day before the cutover — reaching backwards into whatever
-- period already closed there. The old rule must win.
select is(
  app.tenant_work_date('dddddddd-0000-0000-0000-000000000001', '2026-03-10T00:00:00Z'),
  '2026-03-10'::date,
  'boundary -: a negative-offset zone cannot pull an evening back across the cutover');

-- POSITIVE OFFSET, the mirror. 16:00Z on the 9th is already 01:00 on the 10th in Tokyo, so
-- agency time would push it FORWARD over the cutover. Testing only the UTC side would miss
-- this entirely; testing only the local side would miss the case above.
update public.tenant
   set timezone = 'Asia/Tokyo', timezone_effective_from = '2026-03-10'
 where id = 'dddddddd-0000-0000-0000-000000000003';
select is(
  app.tenant_work_date('dddddddd-0000-0000-0000-000000000003', '2026-03-09T16:00:00Z'),
  '2026-03-09'::date,
  'boundary -: a positive-offset zone cannot push a morning forward across the cutover');
select is(
  app.tenant_work_date('dddddddd-0000-0000-0000-000000000003', '2026-03-10T16:00:00Z'),
  '2026-03-11'::date,
  'boundary +: once unambiguously past the cutover the positive offset does apply');

-- ══ 7 · Reachability — the derivation is definer-only, never a client endpoint ════════
select ok(
  not has_function_privilege('authenticated', 'app.tenant_work_date(uuid, timestamptz)',
                             'execute'),
  'grants -: authenticated cannot call the derivation directly');
select ok(
  not has_function_privilege('anon', 'app.is_known_timezone(text)', 'execute'),
  'grants -: anon cannot call the zone validator');

select * from finish();
rollback;
