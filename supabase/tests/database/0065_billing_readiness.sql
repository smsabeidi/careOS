-- pgTAP · The billing readiness gate (0065): that every gap code fires on exactly its own
-- fixture and on no other; that `params` carries ids and numbers and nothing else, proven
-- mechanically AND against a planted client name and a planted credential name that are
-- first asserted to really be on their rows; that a credential is judged on the day the
-- work was WORKED — both the historical lapse a renewal hides and the lapse that happens
-- between the two calendar days of an overnight shift; that a rejection is not an
-- approval; that the batch variant can never disagree with the scalar; and that every
-- assertion the 0016 file made about `app.denial_risk` still holds about its successor.
--
-- ── THE CARRIED-FORWARD 0016 ASSERTIONS, ONE FOR ONE ─────────────────────────────────
-- `app.denial_risk` is dropped by 0065, so its ten pgTAP assertions move here rather than
-- disappear. Eight are reproduced verbatim in substance against the new function. TWO
-- CANNOT BE, and the reason is the point of the story rather than a compromise:
--
--   0016: gaps @> '["No clock-in was recorded for the visit"]'
--   0065: gaps @> '[{"code":"clock_in_missing"}]'
--   0016: gaps @> '["The visit was not found"]'
--   0065: gaps @> '[{"code":"visit_not_found"}]'
--
-- Both asserted that the gate returns a composed English sentence. The ratified design
-- (§7.3) removes composed English from the gate precisely because it is unmappable by a
-- UI, untranslatable, and the channel by which a client name reached a prompt, a
-- notification and a log. Asserting the sentence survives would be asserting the defect
-- survives. The property each one was protecting — "the missing clock-in is named as its
-- own distinct gap", "a cross-tenant visit is indistinguishable from a missing one" — is
-- preserved exactly, and both are strengthened below by exact-set assertions rather than
-- containment. No assertion is weakened and none is dropped.
-- @trace: ST-263, D-029, D-030, D-034 clause 1, invariants 1/3/5/13
begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

-- ── Fixtures (synthetic only — two tenants, Meadowbrook conventions) ──────────────────
insert into auth.users (id, email) values
  ('eeeeeeee-0000-0000-0000-0000000000ad', 'bill.admin.a@meadowbrook.test'),
  ('eeeeeeee-0000-0000-0000-0000000000a1', 'bill.approver.a@meadowbrook.test'),
  ('eeeeeeee-0000-0000-0000-0000000000c1', 'bill.cg1.a@meadowbrook.test'),
  ('eeeeeeee-0000-0000-0000-0000000000c2', 'bill.cg2.a@meadowbrook.test'),
  ('eeeeeeee-0000-0000-0000-0000000000c3', 'bill.cg3.a@meadowbrook.test'),
  ('eeeeeeee-0000-0000-0000-0000000000c4', 'bill.cg4.a@meadowbrook.test'),
  ('eeeeeeee-0000-0000-0000-0000000000c5', 'bill.cg5.a@meadowbrook.test'),
  ('eeeeeeee-0000-0000-0000-0000000000c6', 'bill.cg6.a@meadowbrook.test'),
  ('eeeeeeee-0000-0000-0000-0000000000c7', 'bill.cg7.a@meadowbrook.test'),
  ('eeeeeeee-0000-0000-0000-0000000000c8', 'bill.cg8.a@meadowbrook.test'),
  ('eeeeeeee-0000-0000-0000-0000000000c9', 'bill.cg9.a@meadowbrook.test'),
  ('ffffffff-0000-0000-0000-0000000000ad', 'bill.admin.b@brookmead.test');

insert into public.tenant (id, name) values
  ('eeeeeeee-0000-0000-0000-000000000001', 'Billing Tenant A'),
  ('ffffffff-0000-0000-0000-000000000001', 'Billing Tenant B');

insert into public.app_user (id, tenant_id, full_name, work_email, kind) values
  ('eeeeeeee-0000-0000-0000-0000000000ad', 'eeeeeeee-0000-0000-0000-000000000001',
   'Billing Admin A',  'bill.admin.a@meadowbrook.test', 'staff'),
  ('eeeeeeee-0000-0000-0000-0000000000a1', 'eeeeeeee-0000-0000-0000-000000000001',
   'Approver A',       'bill.approver.a@meadowbrook.test', 'staff'),
  ('eeeeeeee-0000-0000-0000-0000000000c1', 'eeeeeeee-0000-0000-0000-000000000001',
   'Caregiver Always', 'bill.cg1.a@meadowbrook.test', 'staff'),
  ('eeeeeeee-0000-0000-0000-0000000000c2', 'eeeeeeee-0000-0000-0000-000000000001',
   'Caregiver Renewed','bill.cg2.a@meadowbrook.test', 'staff'),
  ('eeeeeeee-0000-0000-0000-0000000000c3', 'eeeeeeee-0000-0000-0000-000000000001',
   'Caregiver Overnight','bill.cg3.a@meadowbrook.test', 'staff'),
  -- The three status faces of the point-in-time credential question (D2).
  ('eeeeeeee-0000-0000-0000-0000000000c4', 'eeeeeeee-0000-0000-0000-000000000001',
   'Caregiver Since Lapsed','bill.cg4.a@meadowbrook.test', 'staff'),
  ('eeeeeeee-0000-0000-0000-0000000000c5', 'eeeeeeee-0000-0000-0000-000000000001',
   'Caregiver Rejected','bill.cg5.a@meadowbrook.test', 'staff'),
  ('eeeeeeee-0000-0000-0000-0000000000c6', 'eeeeeeee-0000-0000-0000-000000000001',
   'Caregiver Never Verified','bill.cg6.a@meadowbrook.test', 'staff'),
  -- The ORDER faces of the same question: a history is not a set (D2b).
  ('eeeeeeee-0000-0000-0000-0000000000c7', 'eeeeeeee-0000-0000-0000-000000000001',
   'Caregiver Withdrawn Then Closed','bill.cg7.a@meadowbrook.test', 'staff'),
  ('eeeeeeee-0000-0000-0000-0000000000c8', 'eeeeeeee-0000-0000-0000-000000000001',
   'Caregiver Withdrawn Later','bill.cg8.a@meadowbrook.test', 'staff'),
  ('eeeeeeee-0000-0000-0000-0000000000c9', 'eeeeeeee-0000-0000-0000-000000000001',
   'Caregiver Reverified','bill.cg9.a@meadowbrook.test', 'staff'),
  ('ffffffff-0000-0000-0000-0000000000ad', 'ffffffff-0000-0000-0000-000000000001',
   'Billing Admin B',  'bill.admin.b@brookmead.test', 'staff');

-- The client's name is deliberately two words that occur nowhere else in this file or in
-- the schema. Every "no PHI in params" assertion below searches for these exact strings,
-- and first proves they really are on the row — a canary that cannot pass by accident.
insert into public.client (id, tenant_id, first_name, last_name) values
  ('eeeeeeee-0000-0000-0000-00000000c001', 'eeeeeeee-0000-0000-0000-000000000001',
   'Zephyrine', 'Quillfeather'),
  ('ffffffff-0000-0000-0000-00000000c001', 'ffffffff-0000-0000-0000-000000000001',
   'Tenant', 'BeeClient');

-- One scheduling-blocking credential type, required of everyone (so no role fixture is
-- needed). Its NAME is the second canary: the function this replaces interpolated exactly
-- this field into the gap sentence.
insert into public.credential_type
  (id, tenant_id, key, name, category, required_for_roles, blocks_scheduling) values
  ('eeeeeeee-0000-0000-0000-0000000c7001', 'eeeeeeee-0000-0000-0000-000000000001',
   'billing_gate_aide', 'Bletchley Aide Certification', 'certification', '{}', true);

-- c1 is covered across the whole of recorded time.
-- c2 is the "valid today, invalid then" trap: a credential that lapsed 30 days ago and a
--    renewal issued 5 days ago. The work below happened 10 days ago, so NEITHER row
--    covers it — but the renewal is valid today, and app.assert_schedulable picks the
--    renewal because it orders by expires_on desc. Asserted explicitly further down.
-- c3 is the lapsed-mid-window case: cover that ends on the FIRST calendar day of an
--    overnight shift. A gate testing only the first worked day would clear this.
insert into public.credential
  (id, tenant_id, app_user_id, credential_type_id, issued_on, expires_on, status,
   verified_by, verified_at) values
  ('eeeeeeee-0000-0000-0000-000000cd0001', 'eeeeeeee-0000-0000-0000-000000000001',
   'eeeeeeee-0000-0000-0000-0000000000c1', 'eeeeeeee-0000-0000-0000-0000000c7001',
   current_date - 400, current_date + 400, 'verified',
   'eeeeeeee-0000-0000-0000-0000000000ad', now()),
  ('eeeeeeee-0000-0000-0000-000000cd0002', 'eeeeeeee-0000-0000-0000-000000000001',
   'eeeeeeee-0000-0000-0000-0000000000c2', 'eeeeeeee-0000-0000-0000-0000000c7001',
   current_date - 400, current_date - 30, 'verified',
   'eeeeeeee-0000-0000-0000-0000000000ad', now()),
  ('eeeeeeee-0000-0000-0000-000000cd0003', 'eeeeeeee-0000-0000-0000-000000000001',
   'eeeeeeee-0000-0000-0000-0000000000c2', 'eeeeeeee-0000-0000-0000-0000000c7001',
   current_date - 5, current_date + 400, 'verified',
   'eeeeeeee-0000-0000-0000-0000000000ad', now()),
  ('eeeeeeee-0000-0000-0000-000000cd0004', 'eeeeeeee-0000-0000-0000-000000000001',
   'eeeeeeee-0000-0000-0000-0000000000c3', 'eeeeeeee-0000-0000-0000-0000000c7001',
   current_date - 400, current_date - 3, 'verified',
   'eeeeeeee-0000-0000-0000-0000000000ad', now()),
  -- ── The three status faces of the same point-in-time question (D2) ────────────────
  -- c4: cover ran -400 → yesterday, so it COVERED the work ten days ago, and the row has
  --     since been marked expired. `public.credential` is a mutable current-state row
  --     (0008), so "status" is a fact about today; the dates are the fact about the day
  --     worked. Inserted verified and flipped below, which is how the status a human sets
  --     actually arrives, and which leaves the to_status='verified' event on the
  --     append-only credential_event history.
  -- c5: cover is wide open and current, and verification was WITHDRAWN. That is a
  --     statement about the evidence itself, not about the calendar, and it must still
  --     block: the agency does not accept this credential at all.
  -- c6: cover ran -400 → yesterday and the row was NEVER verified — pending, then marked
  --     expired. The fail-closed half of the rule: "expired" alone is not evidence.
  ('eeeeeeee-0000-0000-0000-000000cd0005', 'eeeeeeee-0000-0000-0000-000000000001',
   'eeeeeeee-0000-0000-0000-0000000000c4', 'eeeeeeee-0000-0000-0000-0000000c7001',
   current_date - 400, current_date - 1, 'verified',
   'eeeeeeee-0000-0000-0000-0000000000ad', now()),
  ('eeeeeeee-0000-0000-0000-000000cd0006', 'eeeeeeee-0000-0000-0000-000000000001',
   'eeeeeeee-0000-0000-0000-0000000000c5', 'eeeeeeee-0000-0000-0000-0000000c7001',
   current_date - 400, current_date + 400, 'verified',
   'eeeeeeee-0000-0000-0000-0000000000ad', now()),
  ('eeeeeeee-0000-0000-0000-000000cd0007', 'eeeeeeee-0000-0000-0000-000000000001',
   'eeeeeeee-0000-0000-0000-0000000000c6', 'eeeeeeee-0000-0000-0000-0000000c7001',
   current_date - 400, current_date - 1, 'pending', null, null),
  -- ── The ORDER faces (D2b) ─────────────────────────────────────────────────────────
  -- cd0008/cd0009/cd0010 all end in the same current status ('expired') and all have a
  -- to_status='verified' somewhere in their history, so an existence test cannot tell
  -- them apart. Only the ORDER of the verdicts separates them, and the answers differ.
  -- Cover is wide open on all three, so the two date comparisons cannot be what decides.
  --
  -- cd0008: verified → rejected → expired, written the way a human actually writes it
  --         (three UPDATEs), which in one transaction gives all three events the SAME
  --         occurred_at. Unordered verdicts are refused: the gate does not guess in the
  --         direction of money.
  -- cd0009: verified, then withdrawn twenty days later, then administratively closed.
  --         The withdrawal is the standing verdict. Refused.
  -- cd0010: withdrawn, then RE-verified twenty days later, then administratively closed.
  --         The re-verification supersedes the withdrawal. Admitted — and a rule that
  --         merely asked "was anything ever rejected" would refuse this one, which is
  --         why the assertion pair below is what pins the ordering, not either half.
  ('eeeeeeee-0000-0000-0000-000000cd0008', 'eeeeeeee-0000-0000-0000-000000000001',
   'eeeeeeee-0000-0000-0000-0000000000c7', 'eeeeeeee-0000-0000-0000-0000000c7001',
   current_date - 400, current_date + 400, 'verified',
   'eeeeeeee-0000-0000-0000-0000000000ad', now()),
  ('eeeeeeee-0000-0000-0000-000000cd0009', 'eeeeeeee-0000-0000-0000-000000000001',
   'eeeeeeee-0000-0000-0000-0000000000c8', 'eeeeeeee-0000-0000-0000-0000000c7001',
   current_date - 400, current_date + 400, 'pending', null, null),
  ('eeeeeeee-0000-0000-0000-000000cd0010', 'eeeeeeee-0000-0000-0000-000000000001',
   'eeeeeeee-0000-0000-0000-0000000000c9', 'eeeeeeee-0000-0000-0000-0000000c7001',
   current_date - 400, current_date + 400, 'pending', null, null);

update public.credential set status = 'expired',  updated_at = now(), row_version = row_version + 1
 where id = 'eeeeeeee-0000-0000-0000-000000cd0005';
update public.credential set status = 'rejected', updated_at = now(), row_version = row_version + 1
 where id = 'eeeeeeee-0000-0000-0000-000000cd0006';
update public.credential set status = 'expired',  updated_at = now(), row_version = row_version + 1
 where id = 'eeeeeeee-0000-0000-0000-000000cd0007';

-- cd0008 the way a coordinator would do it: withdraw, then close out the stale record.
-- trg_credential_history writes both events, and inside one transaction now() does not
-- advance, so the two verdicts are simultaneous. That is the reviewer's exact path.
update public.credential set status = 'rejected', updated_at = now(), row_version = row_version + 1
 where id = 'eeeeeeee-0000-0000-0000-000000cd0008';
update public.credential set status = 'expired',  updated_at = now(), row_version = row_version + 1
 where id = 'eeeeeeee-0000-0000-0000-000000cd0008';

-- cd0009 and cd0010 need verdicts that are genuinely ORDERED in time, and a trigger
-- firing inside this transaction cannot produce that (now() is the transaction clock).
-- So their history is written directly, with the timestamps a real record would carry.
-- Both rows were inserted 'pending', so the only to_status verdicts either credential
-- has are the two planted below — asserted as canaries before they are relied on.
insert into public.credential_event
  (tenant_id, credential_id, app_user_id, event_type, from_status, to_status,
   changed_by, occurred_at) values
  -- cd0009: accepted, then withdrawn. The withdrawal is the newer verdict.
  ('eeeeeeee-0000-0000-0000-000000000001', 'eeeeeeee-0000-0000-0000-000000cd0009',
   'eeeeeeee-0000-0000-0000-0000000000c8', 'verified', 'pending', 'verified',
   'eeeeeeee-0000-0000-0000-0000000000ad', now() - interval '30 days'),
  ('eeeeeeee-0000-0000-0000-000000000001', 'eeeeeeee-0000-0000-0000-000000cd0009',
   'eeeeeeee-0000-0000-0000-0000000000c8', 'rejected', 'verified', 'rejected',
   'eeeeeeee-0000-0000-0000-0000000000ad', now() - interval '20 days'),
  -- cd0010: withdrawn, then accepted. The acceptance is the newer verdict.
  ('eeeeeeee-0000-0000-0000-000000000001', 'eeeeeeee-0000-0000-0000-000000cd0010',
   'eeeeeeee-0000-0000-0000-0000000000c9', 'rejected', 'pending', 'rejected',
   'eeeeeeee-0000-0000-0000-0000000000ad', now() - interval '30 days'),
  ('eeeeeeee-0000-0000-0000-000000000001', 'eeeeeeee-0000-0000-0000-000000cd0010',
   'eeeeeeee-0000-0000-0000-0000000000c9', 'verified', 'rejected', 'verified',
   'eeeeeeee-0000-0000-0000-0000000000ad', now() - interval '20 days');

update public.credential set status = 'expired',  updated_at = now(), row_version = row_version + 1
 where id in ('eeeeeeee-0000-0000-0000-000000cd0009',
              'eeeeeeee-0000-0000-0000-000000cd0010');

-- Two services: one the agency records as needing an EVV record, one it does not.
-- payer_kind is 'other' throughout: no payer, code, modifier or programme name belongs in
-- a billing fixture while D-034 clause 2 is open.
insert into public.service_type
  (id, tenant_id, code, name, evv_required, payer_kind, billable, active) values
  ('eeeeeeee-0000-0000-0000-000000005001', 'eeeeeeee-0000-0000-0000-000000000001',
   'GATE_NOEVV', 'Companion hour (no EVV record required)', false, 'other', true, true),
  ('eeeeeeee-0000-0000-0000-000000005002', 'eeeeeeee-0000-0000-0000-000000000001',
   'GATE_EVV',   'Personal care hour (EVV record required)', true,  'other', true, true),
  -- Deliberately absent from every authorisation line below: the no_authorization probe.
  ('eeeeeeee-0000-0000-0000-000000005003', 'eeeeeeee-0000-0000-0000-000000000001',
   'GATE_NOAUTH','Service nothing on file authorises', false, 'other', true, true),
  -- Authorised, and drawn down to nothing: the authorization_exhausted probe.
  ('eeeeeeee-0000-0000-0000-000000005004', 'eeeeeeee-0000-0000-0000-000000000001',
   'GATE_EXH',   'Service whose grant has been used up', false, 'other', true, true),
  -- The four services that separate "as of the date of service" from "as of now", and
  -- "any minutes left" from "enough minutes for this visit".
  ('eeeeeeee-0000-0000-0000-000000005005', 'eeeeeeee-0000-0000-0000-000000000001',
   'GATE_PAST',  'Service whose grant ran out of calendar after the work', false, 'other', true, true),
  ('eeeeeeee-0000-0000-0000-000000005006', 'eeeeeeee-0000-0000-0000-000000000001',
   'GATE_LATER', 'Service whose grant began after the work', false, 'other', true, true),
  ('eeeeeeee-0000-0000-0000-000000005007', 'eeeeeeee-0000-0000-0000-000000000001',
   'GATE_SHORT', 'Service whose grant has fewer minutes than this visit', false, 'other', true, true),
  ('eeeeeeee-0000-0000-0000-000000005008', 'eeeeeeee-0000-0000-0000-000000000001',
   'GATE_EXACT', 'Service whose grant has exactly this visit''s minutes', false, 'other', true, true);

-- ── The authorisation (ST-261, migration 0064) ────────────────────────────────────────
-- THE ONE FIXTURE LINE IN THIS FILE THAT ASSUMES A SCHEMA NO MIGRATION HAS WRITTEN.
-- `public.payer` is ST-260 / migration 0063, which does not exist and is gated on Q-C.
-- The three columns below are exactly what supabase/tests/database/0064_authorization.sql
-- assumes, so the two files share one assumption rather than holding two guesses. If
-- 0063 lands with a different shape, this INSERT is what changes — in both files, and in
-- neither migration.
insert into public.payer (id, tenant_id, name, kind, intake_payer_type, created_by) values
  ('eeeeeeee-0000-0000-0000-00000000d001', 'eeeeeeee-0000-0000-0000-000000000001',
   'Billing Gate Payer', 'medicaid', 'medicaid',
   (select u.id from public.app_user u where u.tenant_id='eeeeeeee-0000-0000-0000-000000000001' order by u.id limit 1));

insert into public.service_authorization
  (id, tenant_id, payer_id, client_id, authorization_ref, effective_from, effective_to,
   kind, source, attested_by, attested_at, created_by) values
  ('eeeeeeee-0000-0000-0000-0000000a1001', 'eeeeeeee-0000-0000-0000-000000000001',
   'eeeeeeee-0000-0000-0000-00000000d001', 'eeeeeeee-0000-0000-0000-00000000c001',
   'GATE-REF-0001', current_date - 400, current_date + 400,
   'grant', 'transcribed',
   'eeeeeeee-0000-0000-0000-0000000000ad', now(),
   'eeeeeeee-0000-0000-0000-0000000000ad'),
  -- THE TWO WINDOWS THAT SEPARATE "AS OF THE DATE OF SERVICE" FROM "AS OF NOW" (D2).
  -- Every visit below is worked ten days ago. GATE-REF-0002 covered that day and its
  -- calendar has since run out; GATE-REF-0003 is live today and had not begun. A gate
  -- that asked either question with now() would get exactly one of these two backwards.
  ('eeeeeeee-0000-0000-0000-0000000a1002', 'eeeeeeee-0000-0000-0000-000000000001',
   'eeeeeeee-0000-0000-0000-00000000d001', 'eeeeeeee-0000-0000-0000-00000000c001',
   'GATE-REF-0002', current_date - 60, current_date - 5,
   'grant', 'transcribed',
   'eeeeeeee-0000-0000-0000-0000000000ad', now(),
   'eeeeeeee-0000-0000-0000-0000000000ad'),
  ('eeeeeeee-0000-0000-0000-0000000a1003', 'eeeeeeee-0000-0000-0000-000000000001',
   'eeeeeeee-0000-0000-0000-00000000d001', 'eeeeeeee-0000-0000-0000-00000000c001',
   'GATE-REF-0003', current_date - 2, current_date + 400,
   'grant', 'transcribed',
   'eeeeeeee-0000-0000-0000-0000000000ad', now(),
   'eeeeeeee-0000-0000-0000-0000000000ad');

-- Minutes are the product of the attested triple (chk_sal_minutes_are_the_product).
-- No line exists for GATE_NOAUTH — that absence is the probe.
insert into public.service_authorization_line
  (id, tenant_id, authorization_id, service_type_id, unit_grain, minutes_per_unit,
   partial_unit_rule, authorized_units, authorized_minutes, created_by) values
  ('eeeeeeee-0000-0000-0000-00000000b001', 'eeeeeeee-0000-0000-0000-000000000001',
   'eeeeeeee-0000-0000-0000-0000000a1001', 'eeeeeeee-0000-0000-0000-000000005001',
   'quarter hour', 15, 'floor', 100, 1500, 'eeeeeeee-0000-0000-0000-0000000000ad'),
  ('eeeeeeee-0000-0000-0000-00000000b002', 'eeeeeeee-0000-0000-0000-000000000001',
   'eeeeeeee-0000-0000-0000-0000000a1001', 'eeeeeeee-0000-0000-0000-000000005002',
   'quarter hour', 15, 'floor', 100, 1500, 'eeeeeeee-0000-0000-0000-0000000000ad'),
  ('eeeeeeee-0000-0000-0000-00000000b004', 'eeeeeeee-0000-0000-0000-000000000001',
   'eeeeeeee-0000-0000-0000-0000000a1001', 'eeeeeeee-0000-0000-0000-000000005004',
   'quarter hour', 15, 'floor', 2, 30, 'eeeeeeee-0000-0000-0000-0000000000ad'),
  -- b005 hangs off the window that has since ended, b006 off the window that had not yet
  -- begun. b007 and b008 are the sufficiency pair: each visit below is 120 approved
  -- minutes, so b007 (60) cannot cover one and b008 (120) covers exactly one.
  ('eeeeeeee-0000-0000-0000-00000000b005', 'eeeeeeee-0000-0000-0000-000000000001',
   'eeeeeeee-0000-0000-0000-0000000a1002', 'eeeeeeee-0000-0000-0000-000000005005',
   'quarter hour', 15, 'floor', 100, 1500, 'eeeeeeee-0000-0000-0000-0000000000ad'),
  ('eeeeeeee-0000-0000-0000-00000000b006', 'eeeeeeee-0000-0000-0000-000000000001',
   'eeeeeeee-0000-0000-0000-0000000a1003', 'eeeeeeee-0000-0000-0000-000000005006',
   'quarter hour', 15, 'floor', 100, 1500, 'eeeeeeee-0000-0000-0000-0000000000ad'),
  ('eeeeeeee-0000-0000-0000-00000000b007', 'eeeeeeee-0000-0000-0000-000000000001',
   'eeeeeeee-0000-0000-0000-0000000a1001', 'eeeeeeee-0000-0000-0000-000000005007',
   'quarter hour', 15, 'floor', 4, 60, 'eeeeeeee-0000-0000-0000-0000000000ad'),
  ('eeeeeeee-0000-0000-0000-00000000b008', 'eeeeeeee-0000-0000-0000-000000000001',
   'eeeeeeee-0000-0000-0000-0000000a1001', 'eeeeeeee-0000-0000-0000-000000005008',
   'quarter hour', 15, 'floor', 8, 120, 'eeeeeeee-0000-0000-0000-0000000000ad');

insert into public.form_template
  (id, tenant_id, key, title, schema, requires_signature_roles) values
  ('eeeeeeee-0000-0000-0000-00000000f001', 'eeeeeeee-0000-0000-0000-000000000001',
   'gate_visit_note', 'Visit Note', '{}', '{rn}');

-- ── One builder, so each fixture below differs by exactly the thing it is probing ─────
create function pg_temp.mkvisit(
  p_id        uuid,
  p_caregiver uuid,
  p_service   uuid,
  p_start     timestamptz,
  p_end       timestamptz,
  p_status    text default 'completed',
  p_clock_in  boolean default true,
  p_clock_out boolean default true,
  p_note      text default 'final',      -- 'final' | 'draft' | 'none'
  p_sign      boolean default true,
  p_segment   text default 'approved',   -- 'approved' | 'rejected' | 'none'
  p_evv       text default 'none',       -- 'complete' | 'incomplete' | 'none'
  p_worker    uuid default null           -- who clocked / whose hours, when the visit
) returns void                            -- itself carries no caregiver
language plpgsql as $$
declare
  v_tenant   uuid := 'eeeeeeee-0000-0000-0000-000000000001';
  v_client   uuid := 'eeeeeeee-0000-0000-0000-00000000c001';
  v_worker   uuid := coalesce(p_worker, p_caregiver);
  v_inst     uuid := gen_random_uuid();
  v_ver      uuid := gen_random_uuid();
  v_hash     bytea := extensions.digest(convert_to('{"a": 1}', 'utf8'), 'sha256');
begin
  insert into public.visit
    (id, tenant_id, client_id, caregiver_id, service_type_id,
     scheduled_start, scheduled_end, status)
  values (p_id, v_tenant, v_client, p_caregiver, p_service, p_start, p_end, p_status);

  if p_clock_in then
    insert into public.visit_event
      (tenant_id, visit_id, caregiver_id, event_type, occurred_at)
    values (v_tenant, p_id, v_worker, 'clock_in', p_start);
  end if;
  if p_clock_out then
    insert into public.visit_event
      (tenant_id, visit_id, caregiver_id, event_type, occurred_at)
    values (v_tenant, p_id, v_worker, 'clock_out', p_end);
  end if;

  if p_note <> 'none' then
    insert into public.form_instance
      (id, tenant_id, template_id, client_id, visit_id, status, created_by)
    values (v_inst, v_tenant, 'eeeeeeee-0000-0000-0000-00000000f001',
            v_client, p_id, p_note, v_worker);
    insert into public.form_version
      (id, tenant_id, instance_id, version_no, content, content_hash, author_id, kind)
    values (v_ver, v_tenant, v_inst, 1, '{"a":1}', v_hash, v_worker, 'create');
    update public.form_instance set current_version_id = v_ver where id = v_inst;
    if p_sign then
      insert into public.signature
        (tenant_id, form_version_id, signer_id, signer_role, content_hash, session_aal)
      values (v_tenant, v_ver, 'eeeeeeee-0000-0000-0000-0000000000ad', 'rn', v_hash, 'aal2');
    end if;
  end if;

  if p_segment <> 'none' then
    insert into public.approved_work_segment
      (tenant_id, visit_id, caregiver_id, work_date, verified_minutes, approved_minutes,
       decision, approval_note, approved_by)
    values (v_tenant, p_id, v_worker, p_start::date, 120,
            case when p_segment = 'approved' then 120 else 0 end,
            p_segment,
            case when p_segment = 'rejected' then 'Rejected for the fixture' else null end,
            'eeeeeeee-0000-0000-0000-0000000000a1');
  end if;

  if p_evv <> 'none' then
    insert into public.evv_record
      (tenant_id, source_visit_id, service_type_id, client_id, service_date,
       caregiver_id, start_at, end_at, capture_method, payer_kind,
       element_completeness, is_complete, record_sha256)
    values (v_tenant, p_id, p_service, v_client, p_start::date,
            v_worker, p_start, p_end, 'manual', 'other',
            jsonb_build_object(
              'service_type', true, 'individual_receiving', true, 'service_date', true,
              'service_location', p_evv = 'complete', 'individual_providing', true,
              'service_times', true),
            p_evv = 'complete',
            repeat('a', 64));
  end if;
end $$;

-- Readable assertions: the exact set of codes a verdict produced, sorted.
create function pg_temp.codes(p_visit uuid) returns text[]
language sql stable as $$
  select coalesce(array_agg(g ->> 'code' order by g ->> 'code'), '{}'::text[])
    from jsonb_array_elements(app.billing_readiness(p_visit) -> 'gaps') g
$$;

-- How many param values are neither a uuid nor a number. Must always be zero.
create function pg_temp.bad_params(p_visit uuid) returns int
language sql stable as $$
  select count(*)::int
    from jsonb_array_elements(app.billing_readiness(p_visit) -> 'gaps') g,
         lateral jsonb_each(g -> 'params') kv
   where not (
     jsonb_typeof(kv.value) = 'number'
     or (jsonb_typeof(kv.value) = 'string'
         and (kv.value #>> '{}') ~
           '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'))
$$;

-- The whole verdict as text, for the two planted-string canaries.
create function pg_temp.gaps_text(p_visit uuid) returns text
language sql stable as $$
  select (app.billing_readiness(p_visit) -> 'gaps')::text
$$;

-- ── The visits. Each one differs from e0001 by exactly one thing. ─────────────────────
-- A worked window ten days ago (one calendar day), and an overnight window that crosses
-- midnight three days ago — the only fixture whose work spans two dates.
select pg_temp.mkvisit('eeeeeeee-0000-0000-0000-00000000e001',   -- the clean baseline
  'eeeeeeee-0000-0000-0000-0000000000c1', 'eeeeeeee-0000-0000-0000-000000005001',
  date_trunc('day', now()) - interval '10 days' + interval '9 hours',
  date_trunc('day', now()) - interval '10 days' + interval '11 hours');

select pg_temp.mkvisit('eeeeeeee-0000-0000-0000-00000000e002',   -- visit_not_completed
  'eeeeeeee-0000-0000-0000-0000000000c1', 'eeeeeeee-0000-0000-0000-000000005001',
  date_trunc('day', now()) - interval '10 days' + interval '9 hours',
  date_trunc('day', now()) - interval '10 days' + interval '11 hours',
  p_status => 'missed');

select pg_temp.mkvisit('eeeeeeee-0000-0000-0000-00000000e003',   -- no_caregiver
  null, 'eeeeeeee-0000-0000-0000-000000005001',
  date_trunc('day', now()) - interval '10 days' + interval '9 hours',
  date_trunc('day', now()) - interval '10 days' + interval '11 hours',
  p_worker => 'eeeeeeee-0000-0000-0000-0000000000c1');

select pg_temp.mkvisit('eeeeeeee-0000-0000-0000-00000000e004',   -- clock_out_missing
  'eeeeeeee-0000-0000-0000-0000000000c1', 'eeeeeeee-0000-0000-0000-000000005001',
  date_trunc('day', now()) - interval '10 days' + interval '9 hours',
  date_trunc('day', now()) - interval '10 days' + interval '11 hours',
  p_clock_out => false);

select pg_temp.mkvisit('eeeeeeee-0000-0000-0000-00000000e005',   -- clock_in_missing
  'eeeeeeee-0000-0000-0000-0000000000c1', 'eeeeeeee-0000-0000-0000-000000005001',
  date_trunc('day', now()) - interval '10 days' + interval '9 hours',
  date_trunc('day', now()) - interval '10 days' + interval '11 hours',
  p_clock_in => false);

select pg_temp.mkvisit('eeeeeeee-0000-0000-0000-00000000e006',   -- note_not_final
  'eeeeeeee-0000-0000-0000-0000000000c1', 'eeeeeeee-0000-0000-0000-000000005001',
  date_trunc('day', now()) - interval '10 days' + interval '9 hours',
  date_trunc('day', now()) - interval '10 days' + interval '11 hours',
  p_note => 'draft', p_sign => false);

select pg_temp.mkvisit('eeeeeeee-0000-0000-0000-00000000e007',   -- signature_missing
  'eeeeeeee-0000-0000-0000-0000000000c1', 'eeeeeeee-0000-0000-0000-000000005001',
  date_trunc('day', now()) - interval '10 days' + interval '9 hours',
  date_trunc('day', now()) - interval '10 days' + interval '11 hours',
  p_sign => false);

-- service_type_missing, and ONLY that — carrying NO EVV record (D4). A visit that does
-- not say what service it was cannot be short of an EVV record its service requires: the
-- service is the authority on whether one is required at all. The gate's own §3.7 states
-- the rule ("emitting X on top of it would be the gate reporting one defect twice and
-- sending the coordinator to the wrong screen"); this fixture holds §3.5 to it. The
-- earlier version of this fixture carried a complete EVV record to keep the two codes
-- apart, which made the duplicate unobservable rather than absent.
select pg_temp.mkvisit('eeeeeeee-0000-0000-0000-00000000e008',
  'eeeeeeee-0000-0000-0000-0000000000c1', null,
  date_trunc('day', now()) - interval '10 days' + interval '9 hours',
  date_trunc('day', now()) - interval '10 days' + interval '11 hours',
  p_evv => 'none');

select pg_temp.mkvisit('eeeeeeee-0000-0000-0000-00000000e009',   -- hours_not_approved
  'eeeeeeee-0000-0000-0000-0000000000c1', 'eeeeeeee-0000-0000-0000-000000005001',
  date_trunc('day', now()) - interval '10 days' + interval '9 hours',
  date_trunc('day', now()) - interval '10 days' + interval '11 hours',
  p_segment => 'none');

select pg_temp.mkvisit('eeeeeeee-0000-0000-0000-00000000e010',   -- a rejection is not
  'eeeeeeee-0000-0000-0000-0000000000c1', 'eeeeeeee-0000-0000-0000-000000005001',
  date_trunc('day', now()) - interval '10 days' + interval '9 hours',
  date_trunc('day', now()) - interval '10 days' + interval '11 hours',
  p_segment => 'rejected');                                      -- an approval

select pg_temp.mkvisit('eeeeeeee-0000-0000-0000-00000000e011',   -- EVV required and good
  'eeeeeeee-0000-0000-0000-0000000000c1', 'eeeeeeee-0000-0000-0000-000000005002',
  date_trunc('day', now()) - interval '10 days' + interval '9 hours',
  date_trunc('day', now()) - interval '10 days' + interval '11 hours',
  p_evv => 'complete');

select pg_temp.mkvisit('eeeeeeee-0000-0000-0000-00000000e012',   -- evv_incomplete: none
  'eeeeeeee-0000-0000-0000-0000000000c1', 'eeeeeeee-0000-0000-0000-000000005002',
  date_trunc('day', now()) - interval '10 days' + interval '9 hours',
  date_trunc('day', now()) - interval '10 days' + interval '11 hours',
  p_evv => 'none');

select pg_temp.mkvisit('eeeeeeee-0000-0000-0000-00000000e013',   -- evv_incomplete: partial
  'eeeeeeee-0000-0000-0000-0000000000c1', 'eeeeeeee-0000-0000-0000-000000005002',
  date_trunc('day', now()) - interval '10 days' + interval '9 hours',
  date_trunc('day', now()) - interval '10 days' + interval '11 hours',
  p_evv => 'incomplete');

-- credential_invalid_at_service, the historical-lapse face: worked ten days ago by a
-- caregiver whose cover lapsed thirty days ago and was renewed five days ago.
select pg_temp.mkvisit('eeeeeeee-0000-0000-0000-00000000e014',
  'eeeeeeee-0000-0000-0000-0000000000c2', 'eeeeeeee-0000-0000-0000-000000005001',
  date_trunc('day', now()) - interval '10 days' + interval '9 hours',
  date_trunc('day', now()) - interval '10 days' + interval '11 hours');

-- credential_invalid_at_service, the lapsed-mid-window face: 22:00 → 06:00 across
-- midnight, with cover that ends on the first of the two days.
select pg_temp.mkvisit('eeeeeeee-0000-0000-0000-00000000e015',
  'eeeeeeee-0000-0000-0000-0000000000c3', 'eeeeeeee-0000-0000-0000-000000005001',
  date_trunc('day', now()) - interval '3 days' + interval '22 hours',
  date_trunc('day', now()) - interval '2 days' + interval '6 hours');

-- The 0016 "unworked, unassigned visit" probe, rebuilt: nothing has happened to it.
select pg_temp.mkvisit('eeeeeeee-0000-0000-0000-00000000e016',
  null, null,
  date_trunc('day', now()) + interval '34 hours',
  date_trunc('day', now()) + interval '36 hours',
  p_status => 'scheduled', p_clock_in => false, p_clock_out => false,
  p_note => 'none', p_sign => false, p_segment => 'none',
  p_worker => 'eeeeeeee-0000-0000-0000-0000000000c1');

-- no_authorization: a service nothing on file grants.
select pg_temp.mkvisit('eeeeeeee-0000-0000-0000-00000000e017',
  'eeeeeeee-0000-0000-0000-0000000000c1', 'eeeeeeee-0000-0000-0000-000000005003',
  date_trunc('day', now()) - interval '10 days' + interval '9 hours',
  date_trunc('day', now()) - interval '10 days' + interval '11 hours');

-- authorization_exhausted: an authorised service whose grant is fully drawn. The draw is
-- written after the visit because authorization_draw.segment_id is NOT NULL and names a
-- real approved segment — you cannot consume authorised minutes without work somebody
-- approved, which is 0064's structural claim and this fixture honours it rather than
-- routing around it.
select pg_temp.mkvisit('eeeeeeee-0000-0000-0000-00000000e018',
  'eeeeeeee-0000-0000-0000-0000000000c1', 'eeeeeeee-0000-0000-0000-000000005004',
  date_trunc('day', now()) - interval '10 days' + interval '9 hours',
  date_trunc('day', now()) - interval '10 days' + interval '11 hours');

insert into public.authorization_draw
  (tenant_id, authorization_line_id, segment_id, kind, minutes_delta, created_by)
select 'eeeeeeee-0000-0000-0000-000000000001',
       'eeeeeeee-0000-0000-0000-00000000b004',
       s.id, 'draw', -30, 'eeeeeeee-0000-0000-0000-0000000000ad'
  from public.approved_work_segment s
 where s.visit_id = 'eeeeeeee-0000-0000-0000-00000000e018';

-- ── The date-of-service pair (D2). Both are worked ten days ago. ─────────────────────
-- e019's grant covered that day and its calendar has since run out — a gate asking the
-- question with now() would refuse to bill work a payer authorised.
select pg_temp.mkvisit('eeeeeeee-0000-0000-0000-00000000e019',
  'eeeeeeee-0000-0000-0000-0000000000c1', 'eeeeeeee-0000-0000-0000-000000005005',
  date_trunc('day', now()) - interval '10 days' + interval '9 hours',
  date_trunc('day', now()) - interval '10 days' + interval '11 hours');
-- e020's grant is live today and had not begun — the same gate would clear work nothing
-- authorised at the time.
select pg_temp.mkvisit('eeeeeeee-0000-0000-0000-00000000e020',
  'eeeeeeee-0000-0000-0000-0000000000c1', 'eeeeeeee-0000-0000-0000-000000005006',
  date_trunc('day', now()) - interval '10 days' + interval '9 hours',
  date_trunc('day', now()) - interval '10 days' + interval '11 hours');

-- ── The three credential-status faces (D2) ──────────────────────────────────────────
-- e021: cover ran through yesterday and the row says "expired" today. The work is inside
--       the cover, so the day worked is the question and the answer is yes.
select pg_temp.mkvisit('eeeeeeee-0000-0000-0000-00000000e021',
  'eeeeeeee-0000-0000-0000-0000000000c4', 'eeeeeeee-0000-0000-0000-000000005001',
  date_trunc('day', now()) - interval '10 days' + interval '9 hours',
  date_trunc('day', now()) - interval '10 days' + interval '11 hours');
-- e022: cover is current and verification was withdrawn — still a gap.
select pg_temp.mkvisit('eeeeeeee-0000-0000-0000-00000000e022',
  'eeeeeeee-0000-0000-0000-0000000000c5', 'eeeeeeee-0000-0000-0000-000000005001',
  date_trunc('day', now()) - interval '10 days' + interval '9 hours',
  date_trunc('day', now()) - interval '10 days' + interval '11 hours');
-- e023: cover ran through yesterday and nobody ever verified it — still a gap.
select pg_temp.mkvisit('eeeeeeee-0000-0000-0000-00000000e023',
  'eeeeeeee-0000-0000-0000-0000000000c6', 'eeeeeeee-0000-0000-0000-000000005001',
  date_trunc('day', now()) - interval '10 days' + interval '9 hours',
  date_trunc('day', now()) - interval '10 days' + interval '11 hours');

-- ── The three ORDER faces (D2b). Identical current status, identical cover, identical
--    set of verdicts for two of them; only the order differs. ──────────────────────────
-- e026: verdicts written in one transaction, so nothing orders them — refused.
select pg_temp.mkvisit('eeeeeeee-0000-0000-0000-00000000e026',
  'eeeeeeee-0000-0000-0000-0000000000c7', 'eeeeeeee-0000-0000-0000-000000005001',
  date_trunc('day', now()) - interval '10 days' + interval '9 hours',
  date_trunc('day', now()) - interval '10 days' + interval '11 hours');
-- e027: the withdrawal is the standing verdict — refused.
select pg_temp.mkvisit('eeeeeeee-0000-0000-0000-00000000e027',
  'eeeeeeee-0000-0000-0000-0000000000c8', 'eeeeeeee-0000-0000-0000-000000005001',
  date_trunc('day', now()) - interval '10 days' + interval '9 hours',
  date_trunc('day', now()) - interval '10 days' + interval '11 hours');
-- e028: the re-verification is the standing verdict — admitted.
select pg_temp.mkvisit('eeeeeeee-0000-0000-0000-00000000e028',
  'eeeeeeee-0000-0000-0000-0000000000c9', 'eeeeeeee-0000-0000-0000-000000005001',
  date_trunc('day', now()) - interval '10 days' + interval '9 hours',
  date_trunc('day', now()) - interval '10 days' + interval '11 hours');

-- ── The sufficiency pair (D3). Both visits are 120 approved minutes. ────────────────
-- e024 draws against a line holding 60 minutes: enough to be non-zero, not enough to
-- cover this visit. A `> 0` gate clears it and the ledger goes negative downstream.
select pg_temp.mkvisit('eeeeeeee-0000-0000-0000-00000000e024',
  'eeeeeeee-0000-0000-0000-0000000000c1', 'eeeeeeee-0000-0000-0000-000000005007',
  date_trunc('day', now()) - interval '10 days' + interval '9 hours',
  date_trunc('day', now()) - interval '10 days' + interval '11 hours');
-- e025 draws against a line holding exactly 120. At exactly remaining the grant still
-- covers the work — the same boundary 0068's shortfall detector draws ("strictly").
select pg_temp.mkvisit('eeeeeeee-0000-0000-0000-00000000e025',
  'eeeeeeee-0000-0000-0000-0000000000c1', 'eeeeeeee-0000-0000-0000-000000005008',
  date_trunc('day', now()) - interval '10 days' + interval '9 hours',
  date_trunc('day', now()) - interval '10 days' + interval '11 hours');

-- Tenant B's own visit, for the cross-tenant probe.
insert into public.visit
  (id, tenant_id, client_id, caregiver_id, scheduled_start, scheduled_end, status)
values ('ffffffff-0000-0000-0000-00000000e001', 'ffffffff-0000-0000-0000-000000000001',
        'ffffffff-0000-0000-0000-00000000c001', null,
        now() - interval '26 hours', now() - interval '24 hours', 'completed');

create function pg_temp.login(p_user uuid, p_aal text) returns void
language plpgsql as $$
begin
  execute 'set local role authenticated';
  perform set_config('request.jwt.claims',
    json_build_object('sub', p_user, 'role', 'authenticated', 'aal', p_aal)::text, true);
end $$;

-- ═══ D-029: the old symbol is gone, not overloaded ══════════════════════════════════
select ok(
  not exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
               where n.nspname = 'app' and p.proname = 'denial_risk'),
  'D-029: app.denial_risk is dropped, not left behind as an overload');
select is(
  (select count(*)::int from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'app' and p.proname = 'billing_readiness'),
  1, 'D-029: exactly one app.billing_readiness exists (no overload)');

-- ═══ Grants (carried forward from 0016's two privilege assertions) ═══════════════════
select ok(has_function_privilege('authenticated', 'app.billing_readiness(uuid)', 'execute'),
  'authenticated can call app.billing_readiness');
select ok(not has_function_privilege('anon', 'app.billing_readiness(uuid)', 'execute'),
  'anon cannot call app.billing_readiness');
select ok(has_function_privilege('authenticated', 'app.billing_readiness_batch(uuid[])', 'execute'),
  'authenticated can call app.billing_readiness_batch');
select ok(not has_function_privilege('anon', 'app.billing_readiness_batch(uuid[])', 'execute'),
  'anon cannot call app.billing_readiness_batch');
-- app.billing_gap is the gate's internal refusal, not a client surface.
select ok(not has_function_privilege('authenticated', 'app.billing_gap(text, jsonb)', 'execute'),
  'authenticated cannot call app.billing_gap (it is internal to the gate)');
select ok(not has_function_privilege('anon', 'app.billing_gap(text, jsonb)', 'execute'),
  'anon cannot call app.billing_gap');

-- ═══ Fixture canaries on the authorisation ledger (run as postgres) ═════════════════
-- app.authorization_balance_internal is ungranted by 0064 — no anon, no authenticated —
-- so these two run before the session narrows. They exist so the two authorisation
-- assertions further down cannot pass for the wrong reason.
select is(
  app.authorization_balance_internal('eeeeeeee-0000-0000-0000-00000000b004'),
  0, 'fixture canary: the exhausted line really has zero minutes left');
select is(
  app.authorization_balance_internal('eeeeeeee-0000-0000-0000-00000000b001'),
  1500, 'fixture canary: the healthy line really has 1500 minutes left');
select ok(
  not has_function_privilege('authenticated',
    'app.authorization_balance_internal(uuid)', 'execute'),
  '0064''s inner balance stays ungranted — the gate reaches it as definer, a client never does');

-- ═══ The structural refusal: a gap param that is not an id or a number cannot exist ══
select throws_like(
  $$select app.billing_gap('credential_invalid_at_service',
      '{"reason":"Zephyrine Quillfeather has no Bletchley Aide Certification"}'::jsonb)$$,
  '%CAREOS_PHI_LEAK%',
  'billing_gap -: a free-text param is refused, so the gate fails closed rather than leaking');
select throws_like(
  $$select app.billing_gap('Credential Invalid')$$,
  '%CAREOS_BAD_KIND%',
  'billing_gap -: a gap code that is not a lowercase identifier is refused');
select is(
  app.billing_gap('clock_in_missing'),
  '{"code": "clock_in_missing", "params": {}}'::jsonb,
  'billing_gap +: a bare code carries an empty params object, never a null');

-- ═══ The gate, as an ordinary AAL2 principal ═════════════════════════════════════════
reset role;
select pg_temp.login('eeeeeeee-0000-0000-0000-0000000000ad', 'aal2');

-- ── The contract ─────────────────────────────────────────────────────────────────────
select is(
  app.billing_readiness('eeeeeeee-0000-0000-0000-00000000e001') ->> 'gate_version',
  '0065_billing_readiness',
  'gate_version is the migration id, so "why did we let this through" is answerable in git');
select is(
  app.billing_readiness('eeeeeeee-0000-0000-0000-00000000e001') ->> 'basis',
  'deterministic',
  'the verdict declares itself deterministic (invariant 13: no model decides billability)');

-- ── The baseline is ready, and it is ready under a strictly wider gate than 0016's ────
-- (0016: "a clocked, finalized, signed visit by a credentialed caregiver is ready")
select is(
  app.billing_readiness('eeeeeeee-0000-0000-0000-00000000e001') ->> 'ready',
  'true', 'billing_readiness +: a clocked, finalised, signed, approved visit by a caregiver '
       || 'credentialed on the day worked is ready');
-- (0016: "a ready visit reports no gaps")
select is(
  jsonb_array_length(app.billing_readiness('eeeeeeee-0000-0000-0000-00000000e001') -> 'gaps'),
  0, 'billing_readiness +: a ready visit reports no gaps');
select is(
  app.billing_readiness('eeeeeeee-0000-0000-0000-00000000e011') ->> 'ready',
  'true', 'billing_readiness +: a visit whose service requires EVV and has a complete '
       || 'record is ready (the EVV check does not fire on a good record)');

-- ── Each code fires on exactly its own fixture, asserted as an EXACT SET ─────────────
-- Exact sets rather than containment: containment would let a check leak into a fixture
-- it has no business firing on and still pass.
select is(pg_temp.codes('eeeeeeee-0000-0000-0000-00000000e002'),
  array['visit_not_completed'],            'gap -: visit_not_completed fires alone');
select is(pg_temp.codes('eeeeeeee-0000-0000-0000-00000000e003'),
  array['no_caregiver'],                   'gap -: no_caregiver fires alone');
select is(pg_temp.codes('eeeeeeee-0000-0000-0000-00000000e004'),
  array['clock_out_missing'],              'gap -: clock_out_missing fires alone');
select is(pg_temp.codes('eeeeeeee-0000-0000-0000-00000000e005'),
  array['clock_in_missing'],               'gap -: clock_in_missing fires alone');
select is(pg_temp.codes('eeeeeeee-0000-0000-0000-00000000e006'),
  array['note_not_final'],                 'gap -: note_not_final fires alone');
select is(pg_temp.codes('eeeeeeee-0000-0000-0000-00000000e007'),
  array['signature_missing'],              'gap -: signature_missing fires alone');
select is(pg_temp.codes('eeeeeeee-0000-0000-0000-00000000e008'),
  array['service_type_missing'],           'gap -: service_type_missing fires alone');
select is(pg_temp.codes('eeeeeeee-0000-0000-0000-00000000e009'),
  array['hours_not_approved'],             'gap -: hours_not_approved fires alone');
select is(pg_temp.codes('eeeeeeee-0000-0000-0000-00000000e012'),
  array['evv_incomplete'],                 'gap -: evv_incomplete fires alone when no record exists');
select is(pg_temp.codes('eeeeeeee-0000-0000-0000-00000000e013'),
  array['evv_incomplete'],                 'gap -: an EVV record that is not complete is the same gap');
select is(pg_temp.codes('eeeeeeee-0000-0000-0000-00000000e014'),
  array['credential_invalid_at_service'],  'gap -: credential_invalid_at_service fires alone');
select is(pg_temp.codes('eeeeeeee-0000-0000-0000-00000000e017'),
  array['no_authorization'],               'gap -: no_authorization fires alone');
select is(pg_temp.codes('eeeeeeee-0000-0000-0000-00000000e018'),
  array['authorization_exhausted'],        'gap -: authorization_exhausted fires alone');

-- ═══ As of the DATE OF SERVICE, never as of now (D2) ═════════════════════════════════
-- Two grants, one worked day, opposite answers. The canaries run as the row owner — the
-- same authority the definer gate reads these rows with — because public.service_
-- authorization's SELECT policy demands `authorization.read`, which this synthetic
-- principal deliberately does not hold. Asserting the planted window through a policy
-- that returns no rows would assert nothing at all.
reset role;
select is(
  (select a.effective_to from public.service_authorization a
    where a.id = 'eeeeeeee-0000-0000-0000-0000000a1002'),
  (current_date - 5)::date,
  'fixture canary: the grant behind e019 really has run out of calendar (its window '
  || 'ended five days ago, and the work is ten days old)');
select is(
  (select a.effective_from from public.service_authorization a
    where a.id = 'eeeeeeee-0000-0000-0000-0000000a1003'),
  (current_date - 2)::date,
  'fixture canary: the grant behind e020 really began after the work (two days ago)');
select pg_temp.login('eeeeeeee-0000-0000-0000-0000000000ad', 'aal2');

select is(pg_temp.codes('eeeeeeee-0000-0000-0000-00000000e019'), '{}'::text[],
  'billing_readiness +: a grant that covered the DAY WORKED still clears the gate after '
  || 'its calendar has run out — the question is asked as of the date of service');
select is(
  app.billing_readiness('eeeeeeee-0000-0000-0000-00000000e019') ->> 'authorization_line_id',
  'eeeeeeee-0000-0000-0000-00000000b005',
  'and the line it names is the one whose window covered that day');
select is(pg_temp.codes('eeeeeeee-0000-0000-0000-00000000e020'),
  array['no_authorization'],
  'billing_readiness -: a grant that is live TODAY but had not begun on the day worked '
  || 'authorises nothing — a now() gate would have cleared this');

-- ═══ Enough minutes for THIS visit, not merely some (D3) ═════════════════════════════
-- The gap says the grant cannot fund this visit; it has never meant "the balance is
-- exactly zero". A line with one minute left funds an eight-hour visit under a `> 0`
-- test, and the draw 0067 writes afterwards takes the ledger negative.
reset role;
select is(app.authorization_balance_internal('eeeeeeee-0000-0000-0000-00000000b007'),
  60, 'fixture canary: the short line really holds 60 minutes — non-zero, and less than '
   || 'the 120 approved minutes of the visit that draws on it');
select is(app.authorization_balance_internal('eeeeeeee-0000-0000-0000-00000000b008'),
  120, 'fixture canary: the exact line really holds exactly the visit''s 120 minutes');
select is(
  (select s.approved_minutes from public.approved_work_segment s
    where s.visit_id = 'eeeeeeee-0000-0000-0000-00000000e024'),
  120, 'fixture canary: the visit really does carry 120 approved minutes, so 60 is a '
    || 'shortfall and not a rounding argument');
select pg_temp.login('eeeeeeee-0000-0000-0000-0000000000ad', 'aal2');

select is(pg_temp.codes('eeeeeeee-0000-0000-0000-00000000e024'),
  array['authorization_exhausted'],
  'billing_readiness -: a grant with minutes left but FEWER than this visit needs is a '
  || 'hold — sufficiency, not non-emptiness');
select is(
  (select g -> 'params'
     from jsonb_array_elements(
            app.billing_readiness('eeeeeeee-0000-0000-0000-00000000e024') -> 'gaps') g
    where g ->> 'code' = 'authorization_exhausted'),
  jsonb_build_object('authorization_line_id', 'eeeeeeee-0000-0000-0000-00000000b007'),
  'and it names the short line — still an id and nothing else, no minute count');
select is(pg_temp.codes('eeeeeeee-0000-0000-0000-00000000e025'), '{}'::text[],
  'billing_readiness +: a grant holding EXACTLY this visit''s minutes still covers it — '
  || 'the boundary 0068''s detector draws ("strictly exceeds"), drawn the same way here');

-- ── The authorisation rung, and the 0067 return contract it feeds ────────────────────
-- A fully-drawn grant is exhausted, not absent: the two are different holds routing to
-- different people, and reporting either as the other sends a coordinator to the wrong
-- screen.
-- The exhausted gap names the LINE and nothing else. The minutes a surface renders come
-- back through app.authorization_balance, which enforces `authorization.read` — putting
-- them here would hand a client's remaining minutes to any AAL2 reader of this gate.
select is(
  (select g -> 'params'
     from jsonb_array_elements(
            app.billing_readiness('eeeeeeee-0000-0000-0000-00000000e018') -> 'gaps') g
    where g ->> 'code' = 'authorization_exhausted'),
  jsonb_build_object('authorization_line_id', 'eeeeeeee-0000-0000-0000-00000000b004'),
  'params carries the authorisation LINE id and no minute count — IDs travel, content is '
  'refetched under RLS');

-- 0067's app.derive_charge and app.correct_charge raise CAREOS_READINESS_CONTRACT on a
-- ready verdict that does not name the line. This is that contract, asserted from this
-- side so a change here fails here rather than three files later.
select is(
  app.billing_readiness('eeeeeeee-0000-0000-0000-00000000e001') ->> 'authorization_line_id',
  'eeeeeeee-0000-0000-0000-00000000b001',
  'the gate names the exact authorisation line it checked coverage against (0067 contract)');
select ok(
  app.billing_readiness('eeeeeeee-0000-0000-0000-00000000e017') -> 'authorization_line_id'
    = 'null'::jsonb,
  'and it names none when none resolved, rather than guessing one');
select is(
  (select count(*)::int from (values
     ('eeeeeeee-0000-0000-0000-00000000e001'::uuid),('eeeeeeee-0000-0000-0000-00000000e002'),
     ('eeeeeeee-0000-0000-0000-00000000e003'),('eeeeeeee-0000-0000-0000-00000000e004'),
     ('eeeeeeee-0000-0000-0000-00000000e005'),('eeeeeeee-0000-0000-0000-00000000e006'),
     ('eeeeeeee-0000-0000-0000-00000000e007'),('eeeeeeee-0000-0000-0000-00000000e008'),
     ('eeeeeeee-0000-0000-0000-00000000e009'),('eeeeeeee-0000-0000-0000-00000000e010'),
     ('eeeeeeee-0000-0000-0000-00000000e011'),('eeeeeeee-0000-0000-0000-00000000e012'),
     ('eeeeeeee-0000-0000-0000-00000000e013'),('eeeeeeee-0000-0000-0000-00000000e014'),
     ('eeeeeeee-0000-0000-0000-00000000e015'),('eeeeeeee-0000-0000-0000-00000000e016'),
     ('eeeeeeee-0000-0000-0000-00000000e017'),('eeeeeeee-0000-0000-0000-00000000e018'),
     ('eeeeeeee-0000-0000-0000-00000000e019'),('eeeeeeee-0000-0000-0000-00000000e020'),
     ('eeeeeeee-0000-0000-0000-00000000e021'),('eeeeeeee-0000-0000-0000-00000000e022'),
     ('eeeeeeee-0000-0000-0000-00000000e023'),('eeeeeeee-0000-0000-0000-00000000e024'),
     ('eeeeeeee-0000-0000-0000-00000000e025')
   ) v(id)
   where (app.billing_readiness(v.id) ->> 'ready')::boolean
     and app.billing_readiness(v.id) ->> 'authorization_line_id' is null),
  0, 'invariant made structural: no fixture is ever ready without naming its authorisation '
     'line — 0067 could not derive a charge from such a verdict anyway');

-- A rejection is a decision, and it is not an approval. Same code, second face.
select is(pg_temp.codes('eeeeeeee-0000-0000-0000-00000000e010'),
  array['hours_not_approved'],
  'gap -: a REJECTED head-of-chain segment is not an approval — nobody approved these hours');

-- ── The worked window, which is the whole point of the story ─────────────────────────
-- Face 1: valid today, invalid then. The shipped scheduling authority CLEARS this
-- caregiver even when handed the worked window, because its lateral picks the credential
-- with the greatest expires_on and the renewal hides the lapse it replaced. This pair of
-- assertions is why the gate asks its own point-in-time question instead of delegating.
select is(
  app.assert_schedulable(
    'eeeeeeee-0000-0000-0000-0000000000c2',
    'eeeeeeee-0000-0000-0000-00000000c001',
    tstzrange(date_trunc('day', now()) - interval '10 days' + interval '9 hours',
              date_trunc('day', now()) - interval '10 days' + interval '11 hours', '[)')
  ) ->> 'schedulable',
  'true',
  'assert_schedulable CLEARS the renewed caregiver even for the worked window '
  || '(the most-current-pick quirk 0024 names) — delegating to it would miss this');
select ok(
  pg_temp.codes('eeeeeeee-0000-0000-0000-00000000e014') @> array['credential_invalid_at_service'],
  'billing_readiness -: and the gate catches it — a credential valid TODAY was not valid '
  || 'on the day the work was done');

-- Face 2: lapsed mid-window. Cover ends on the first of the shift's two calendar days, so
-- a gate testing only the day the work started would clear this and a span does not.
select is(pg_temp.codes('eeeeeeee-0000-0000-0000-00000000e015'),
  array['credential_invalid_at_service'],
  'billing_readiness -: cover that lapses between the two calendar days of an overnight '
  || 'shift is a gap (a first-day-only check would pass this fixture)');
-- The canary reads public.credential, whose SELECT policy admits a holder of
-- `credential.read.all` or the credential's own owner and nobody else — and this
-- synthetic admin is neither, so under the logged-in session the row simply is not there
-- and the canary reports NULL. A canary that cannot see the value it is checking proves
-- nothing about the fixture, so it runs as the row owner: exactly the authority the
-- definer gate reads the row with, which is what the claim is about.
reset role;
select is(
  (select c.expires_on from public.credential c
    where c.id = 'eeeeeeee-0000-0000-0000-000000cd0004'),
  (date_trunc('day', now()) - interval '3 days')::date,
  'fixture canary: the overnight credential really does expire on the FIRST worked day, '
  || 'so the assertion above cannot pass for the wrong reason');

-- ── Face 3: the status on the row is a fact about TODAY; the dates are the fact about
--    the day worked (D2). Three rows, one worked day, three answers. ────────────────
select is(
  (select c.status || ' ' || c.expires_on::text from public.credential c
    where c.id = 'eeeeeeee-0000-0000-0000-000000cd0005'),
  'expired ' || (current_date - 1)::text,
  'fixture canary: c4''s credential really is marked expired today AND really did cover '
  || 'the day worked');
select ok(
  exists (select 1 from public.credential_event e
           where e.credential_id = 'eeeeeeee-0000-0000-0000-000000cd0005'
             and e.to_status = 'verified'),
  'fixture canary: and the append-only history really does record that somebody verified '
  || 'it — which is what makes the lapsed dates evidence rather than a bare status');
select is(
  (select c.status from public.credential c
    where c.id = 'eeeeeeee-0000-0000-0000-000000cd0006'),
  'rejected',
  'fixture canary: c5''s credential really is rejected, with cover that is current');
select ok(
  not exists (select 1 from public.credential_event e
               where e.credential_id = 'eeeeeeee-0000-0000-0000-000000cd0007'
                 and e.to_status = 'verified'),
  'fixture canary: c6''s credential really was never verified by anyone');
select pg_temp.login('eeeeeeee-0000-0000-0000-0000000000ad', 'aal2');

select is(pg_temp.codes('eeeeeeee-0000-0000-0000-00000000e021'), '{}'::text[],
  'billing_readiness +: a credential whose cover included the day worked still clears '
  || 'the gate after the calendar has passed and the row has been marked expired — '
  || 'otherwise correctly credentialed care becomes permanently unbillable');
select is(pg_temp.codes('eeeeeeee-0000-0000-0000-00000000e022'),
  array['credential_invalid_at_service'],
  'billing_readiness -: verification WITHDRAWN is a statement about the evidence, not '
  || 'about the calendar, and it blocks however current the dates are');
select is(pg_temp.codes('eeeeeeee-0000-0000-0000-00000000e023'),
  array['credential_invalid_at_service'],
  'billing_readiness -: "expired" on a credential nobody ever verified is not evidence '
  || 'of anything — the widening fails closed');

-- ── The ORDER faces (D2b). A history is a sequence, not a set. ──────────────────────
-- Canaries first, run as the row owner: all three rows really do end in 'expired', really
-- do carry cover that spans the day worked, and really do contain a to_status='verified'
-- event — so an existence test on 'verified' cannot tell them apart, and the assertions
-- below cannot pass for the wrong reason. If any canary fails, the three assertions after
-- it are proving nothing.
reset role;
select is(
  (select array_agg(c.status order by c.id)
     from public.credential c
    where c.id in ('eeeeeeee-0000-0000-0000-000000cd0008',
                   'eeeeeeee-0000-0000-0000-000000cd0009',
                   'eeeeeeee-0000-0000-0000-000000cd0010')),
  array['expired','expired','expired'],
  'fixture canary: all three ORDER faces really are ''expired'' right now');
select is(
  (select count(*)::int from public.credential c
    where c.id in ('eeeeeeee-0000-0000-0000-000000cd0008',
                   'eeeeeeee-0000-0000-0000-000000cd0009',
                   'eeeeeeee-0000-0000-0000-000000cd0010')
      and c.issued_on <= current_date - 10 and c.expires_on >= current_date - 10),
  3, 'fixture canary: all three really are covered on the day worked, so the DATES '
     || 'cannot be what separates them');
select is(
  (select count(*)::int from public.credential c
    where c.id in ('eeeeeeee-0000-0000-0000-000000cd0008',
                   'eeeeeeee-0000-0000-0000-000000cd0009',
                   'eeeeeeee-0000-0000-0000-000000cd0010')
      and exists (select 1 from public.credential_event e
                   where e.credential_id = c.id and e.to_status = 'verified')),
  3, 'fixture canary: all three really were verified at some point — so the order-blind '
     || 'existence test admits all three, and only ORDER can refuse any of them');
select is(
  (select array_agg(e.to_status order by e.occurred_at)
     from public.credential_event e
    where e.credential_id = 'eeeeeeee-0000-0000-0000-000000cd0009'
      and e.to_status in ('verified','rejected')),
  array['verified','rejected'],
  'fixture canary: cd0009''s verdicts really are ordered verified → rejected');
select is(
  (select array_agg(e.to_status order by e.occurred_at)
     from public.credential_event e
    where e.credential_id = 'eeeeeeee-0000-0000-0000-000000cd0010'
      and e.to_status in ('verified','rejected')),
  array['rejected','verified'],
  'fixture canary: cd0010''s verdicts really are ordered rejected → verified');
select is(
  (select count(distinct e.occurred_at)::int
     from public.credential_event e
    where e.credential_id = 'eeeeeeee-0000-0000-0000-000000cd0008'
      and e.to_status in ('verified','rejected')),
  1, 'fixture canary: cd0008''s two verdicts really do share one instant — nothing in '
     || 'this schema orders them');
select pg_temp.login('eeeeeeee-0000-0000-0000-0000000000ad', 'aal2');

select is(pg_temp.codes('eeeeeeee-0000-0000-0000-00000000e026'),
  array['credential_invalid_at_service'],
  'billing_readiness -: a withdrawal followed by an administrative expiry does not erase '
  || 'the withdrawal — an ever-verified existence test is order-blind and fails OPEN here');
select is(pg_temp.codes('eeeeeeee-0000-0000-0000-00000000e027'),
  array['credential_invalid_at_service'],
  'billing_readiness -: verified then withdrawn then closed out is still withdrawn — the '
  || 'newest verdict is the standing one');
select is(pg_temp.codes('eeeeeeee-0000-0000-0000-00000000e028'), '{}'::text[],
  'billing_readiness +: withdrawn then RE-verified then closed out is acceptable evidence '
  || '— so the rule reads the newest verdict and is not "any rejection ever, anywhere"');

-- The gap names the credential TYPE by id and says nothing else about it.
select is(
  (select g -> 'params'
     from jsonb_array_elements(
            app.billing_readiness('eeeeeeee-0000-0000-0000-00000000e014') -> 'gaps') g
    where g ->> 'code' = 'credential_invalid_at_service'),
  jsonb_build_object('credential_type_id', 'eeeeeeee-0000-0000-0000-0000000c7001'),
  'params carries the credential TYPE id and nothing else — enough to route, not enough to leak');

-- ── PHI: params carries ids and numbers only, proven three ways ──────────────────────
-- Canary first: the planted strings really are in the source rows, so an absence
-- assertion cannot pass because the value was never there (the ST-266 discipline).
-- As the row owner, and for the same reason as the credential canary above:
-- public.client's SELECT policy admits `client.read.all` or a member of the care team,
-- and this synthetic principal is neither, so the logged-in session sees no row and the
-- canary passes vacuously — proving the name is absent from the gaps because it was
-- never anywhere. The gate reads this row as definer; the owner is the right authority.
reset role;
select ok(
  exists (select 1 from public.client c
           where c.id = 'eeeeeeee-0000-0000-0000-00000000c001'
             and c.first_name = 'Zephyrine' and c.last_name = 'Quillfeather'),
  'canary: the client name really is on the row this gate reads');
select ok(
  exists (select 1 from public.credential_type ct
           where ct.id = 'eeeeeeee-0000-0000-0000-0000000c7001'
             and ct.name = 'Bletchley Aide Certification'),
  'canary: the credential name really is on the row — the exact field 0016 interpolated');
select pg_temp.login('eeeeeeee-0000-0000-0000-0000000000ad', 'aal2');

select is(
  (select count(*)::int from (values
     ('eeeeeeee-0000-0000-0000-00000000e001'::uuid),('eeeeeeee-0000-0000-0000-00000000e002'),
     ('eeeeeeee-0000-0000-0000-00000000e003'),('eeeeeeee-0000-0000-0000-00000000e004'),
     ('eeeeeeee-0000-0000-0000-00000000e005'),('eeeeeeee-0000-0000-0000-00000000e006'),
     ('eeeeeeee-0000-0000-0000-00000000e007'),('eeeeeeee-0000-0000-0000-00000000e008'),
     ('eeeeeeee-0000-0000-0000-00000000e009'),('eeeeeeee-0000-0000-0000-00000000e010'),
     ('eeeeeeee-0000-0000-0000-00000000e011'),('eeeeeeee-0000-0000-0000-00000000e012'),
     ('eeeeeeee-0000-0000-0000-00000000e013'),('eeeeeeee-0000-0000-0000-00000000e014'),
     ('eeeeeeee-0000-0000-0000-00000000e015'),('eeeeeeee-0000-0000-0000-00000000e016'),
     ('eeeeeeee-0000-0000-0000-00000000e017'),('eeeeeeee-0000-0000-0000-00000000e018'),
     ('eeeeeeee-0000-0000-0000-00000000e019'),('eeeeeeee-0000-0000-0000-00000000e020'),
     ('eeeeeeee-0000-0000-0000-00000000e021'),('eeeeeeee-0000-0000-0000-00000000e022'),
     ('eeeeeeee-0000-0000-0000-00000000e023'),('eeeeeeee-0000-0000-0000-00000000e024'),
     ('eeeeeeee-0000-0000-0000-00000000e025')
   ) v(id)
   where pg_temp.gaps_text(v.id) like '%Zephyrine%'
      or pg_temp.gaps_text(v.id) like '%Quillfeather%'
      or pg_temp.gaps_text(v.id) like '%Bletchley%'),
  0, 'invariant 5: no fixture''s gaps contain the client''s name or the credential''s name');

select is(
  (select sum(pg_temp.bad_params(v.id))::int from (values
     ('eeeeeeee-0000-0000-0000-00000000e001'::uuid),('eeeeeeee-0000-0000-0000-00000000e002'),
     ('eeeeeeee-0000-0000-0000-00000000e003'),('eeeeeeee-0000-0000-0000-00000000e004'),
     ('eeeeeeee-0000-0000-0000-00000000e005'),('eeeeeeee-0000-0000-0000-00000000e006'),
     ('eeeeeeee-0000-0000-0000-00000000e007'),('eeeeeeee-0000-0000-0000-00000000e008'),
     ('eeeeeeee-0000-0000-0000-00000000e009'),('eeeeeeee-0000-0000-0000-00000000e010'),
     ('eeeeeeee-0000-0000-0000-00000000e011'),('eeeeeeee-0000-0000-0000-00000000e012'),
     ('eeeeeeee-0000-0000-0000-00000000e013'),('eeeeeeee-0000-0000-0000-00000000e014'),
     ('eeeeeeee-0000-0000-0000-00000000e015'),('eeeeeeee-0000-0000-0000-00000000e016'),
     ('eeeeeeee-0000-0000-0000-00000000e017'),('eeeeeeee-0000-0000-0000-00000000e018'),
     ('eeeeeeee-0000-0000-0000-00000000e019'),('eeeeeeee-0000-0000-0000-00000000e020'),
     ('eeeeeeee-0000-0000-0000-00000000e021'),('eeeeeeee-0000-0000-0000-00000000e022'),
     ('eeeeeeee-0000-0000-0000-00000000e023'),('eeeeeeee-0000-0000-0000-00000000e024'),
     ('eeeeeeee-0000-0000-0000-00000000e025')
   ) v(id)),
  0, 'invariant 5: every param value across every fixture is a uuid or a number — '
     'mechanically, not by inspection');

-- A date of service is not a name, and it is still not allowed: the AI allowlist for the
-- readiness brief is "no identity, no dates of service, no free text", and a params object
-- is the thing that reaches it. The uuid-or-number rule above already excludes dates; this
-- states it as its own claim so a future widening has to argue with a named assertion.
select is(
  (select count(*)::int
     from jsonb_array_elements(
            app.billing_readiness('eeeeeeee-0000-0000-0000-00000000e014') -> 'gaps') g,
          lateral jsonb_each(g -> 'params') kv
    where (kv.value #>> '{}') ~ '^\d{4}-\d{2}-\d{2}'),
  0, 'invariant 5: no date of service reaches a gap param');

-- ── The closed vocabulary: nothing outside it is ever emitted ────────────────────────
select is(
  (select count(*)::int from (values
     ('eeeeeeee-0000-0000-0000-00000000e001'::uuid),('eeeeeeee-0000-0000-0000-00000000e002'),
     ('eeeeeeee-0000-0000-0000-00000000e003'),('eeeeeeee-0000-0000-0000-00000000e004'),
     ('eeeeeeee-0000-0000-0000-00000000e005'),('eeeeeeee-0000-0000-0000-00000000e006'),
     ('eeeeeeee-0000-0000-0000-00000000e007'),('eeeeeeee-0000-0000-0000-00000000e008'),
     ('eeeeeeee-0000-0000-0000-00000000e009'),('eeeeeeee-0000-0000-0000-00000000e010'),
     ('eeeeeeee-0000-0000-0000-00000000e011'),('eeeeeeee-0000-0000-0000-00000000e012'),
     ('eeeeeeee-0000-0000-0000-00000000e013'),('eeeeeeee-0000-0000-0000-00000000e014'),
     ('eeeeeeee-0000-0000-0000-00000000e015'),('eeeeeeee-0000-0000-0000-00000000e016'),
     ('eeeeeeee-0000-0000-0000-00000000e017'),('eeeeeeee-0000-0000-0000-00000000e018'),
     ('eeeeeeee-0000-0000-0000-00000000e019'),('eeeeeeee-0000-0000-0000-00000000e020'),
     ('eeeeeeee-0000-0000-0000-00000000e021'),('eeeeeeee-0000-0000-0000-00000000e022'),
     ('eeeeeeee-0000-0000-0000-00000000e023'),('eeeeeeee-0000-0000-0000-00000000e024'),
     ('eeeeeeee-0000-0000-0000-00000000e025'),('eeeeeeee-0000-0000-0000-00000000e026'),
     ('eeeeeeee-0000-0000-0000-00000000e027'),('eeeeeeee-0000-0000-0000-00000000e028')
   ) v(id),
   lateral unnest(pg_temp.codes(v.id)) code
   where code not in ('visit_not_found','visit_not_completed','no_caregiver',
                      'clock_in_missing','clock_out_missing','note_not_final',
                      'signature_missing','credential_invalid_at_service',
                      'service_type_missing','hours_not_approved','evv_incomplete',
                      'no_authorization','authorization_exhausted')),
  0, 'the gap vocabulary is closed: no code outside the thirteen this gate declares');

-- ── The 0016 "unworked, unassigned visit" assertions, carried forward ────────────────
select is(
  app.billing_readiness('eeeeeeee-0000-0000-0000-00000000e016') ->> 'ready',
  'false', 'billing_readiness -: an unworked, unassigned visit is not claim-ready');
-- The EXACT set, not a floor. `>= 4` let an implementation drop three of the seven rungs
-- and still pass, and it registered nothing when this epic's D4 change removed an eighth
-- code from this verdict — a count-with-slack cannot notice either. Every other verdict in
-- this file is asserted with pg_temp.codes() as an exact set; this one now is too, so a
-- gap that stops firing here fails loudly instead of being absorbed by the margin.
select is(
  pg_temp.codes('eeeeeeee-0000-0000-0000-00000000e016'),
  array['clock_in_missing','clock_out_missing','hours_not_approved','no_caregiver',
        'note_not_final','service_type_missing','visit_not_completed'],
  'billing_readiness -: an unworked, unassigned visit names every gap it has and no '
  || 'others — status, caregiver, both clock ends, the note, the hours, the service');
-- 0016 asserted the English sentence "No clock-in was recorded for the visit". The design
-- replaced the sentence with a code; the property it protected is unchanged.
select ok(
  app.billing_readiness('eeeeeeee-0000-0000-0000-00000000e016') -> 'gaps'
    @> '[{"code":"clock_in_missing"}]'::jsonb,
  'billing_readiness -: the missing clock-in is named as its own gap code');
select is(
  app.billing_readiness('eeeeeeee-0000-0000-0000-0000000e0000') ->> 'ready',
  'false', 'billing_readiness -: an unknown visit is reported, not assumed ready');
select is(
  pg_temp.codes('eeeeeeee-0000-0000-0000-0000000e0000'),
  array['visit_not_found'],
  'billing_readiness -: an unknown visit reports exactly visit_not_found');

-- ── Tenant isolation (0016: "indistinguishable from a missing one") ──────────────────
select is(
  pg_temp.codes('ffffffff-0000-0000-0000-00000000e001'),
  array['visit_not_found'],
  'billing_readiness -: another tenant''s visit is indistinguishable from a missing one');
reset role;
select pg_temp.login('ffffffff-0000-0000-0000-0000000000ad', 'aal2');
select is(
  pg_temp.codes('eeeeeeee-0000-0000-0000-00000000e001'),
  array['visit_not_found'],
  'billing_readiness -: isolation holds in both directions');

-- ── The batch variant ────────────────────────────────────────────────────────────────
reset role;
select pg_temp.login('eeeeeeee-0000-0000-0000-0000000000ad', 'aal2');
select is(
  (select count(*)::int from app.billing_readiness_batch(array[
     'eeeeeeee-0000-0000-0000-00000000e001'::uuid,
     'eeeeeeee-0000-0000-0000-00000000e009',
     'eeeeeeee-0000-0000-0000-00000000e016'])),
  3, 'billing_readiness_batch +: one row per visit asked for');
select is(
  (select b.ready from app.billing_readiness_batch(array[
     'eeeeeeee-0000-0000-0000-00000000e001'::uuid]) b),
  true, 'billing_readiness_batch +: the ready baseline comes back ready');
-- The reason the batch delegates to the scalar rather than re-expressing the rules
-- set-based: two implementations can disagree, and the disagreement is invisible until
-- somebody reconciles a queue count against a detail screen.
select is(
  (select count(*)::int from app.billing_readiness_batch(array[
     'eeeeeeee-0000-0000-0000-00000000e001'::uuid,'eeeeeeee-0000-0000-0000-00000000e002',
     'eeeeeeee-0000-0000-0000-00000000e003','eeeeeeee-0000-0000-0000-00000000e004',
     'eeeeeeee-0000-0000-0000-00000000e005','eeeeeeee-0000-0000-0000-00000000e006',
     'eeeeeeee-0000-0000-0000-00000000e007','eeeeeeee-0000-0000-0000-00000000e008',
     'eeeeeeee-0000-0000-0000-00000000e009','eeeeeeee-0000-0000-0000-00000000e010',
     'eeeeeeee-0000-0000-0000-00000000e011','eeeeeeee-0000-0000-0000-00000000e012',
     'eeeeeeee-0000-0000-0000-00000000e013','eeeeeeee-0000-0000-0000-00000000e014',
     'eeeeeeee-0000-0000-0000-00000000e015','eeeeeeee-0000-0000-0000-00000000e016',
     'eeeeeeee-0000-0000-0000-00000000e017','eeeeeeee-0000-0000-0000-00000000e018',
     'eeeeeeee-0000-0000-0000-00000000e019','eeeeeeee-0000-0000-0000-00000000e020',
     'eeeeeeee-0000-0000-0000-00000000e021','eeeeeeee-0000-0000-0000-00000000e022',
     'eeeeeeee-0000-0000-0000-00000000e023','eeeeeeee-0000-0000-0000-00000000e024',
     'eeeeeeee-0000-0000-0000-00000000e025']) b
    where b.ready is distinct from (app.billing_readiness(b.visit_id) ->> 'ready')::boolean
       or b.gaps is distinct from (app.billing_readiness(b.visit_id) -> 'gaps')
       or b.authorization_line_id is distinct from
            (app.billing_readiness(b.visit_id) ->> 'authorization_line_id')::uuid
       or b.gate_version is distinct from '0065_billing_readiness'),
  0, 'billing_readiness_batch: the batch and the scalar can never disagree — '
     'one rule set, one implementation, called in a loop');

-- The batch carries the field 0067 treats as mandatory. A worklist that had to call the
-- scalar again per row to learn which authorisation a ready visit draws down would be the
-- N round trips this function exists to remove, and the two shapes would drift.
select ok(
  (select p.proargnames from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'app' and p.proname = 'billing_readiness_batch')
  @> array['visit_id','ready','gaps','authorization_line_id','gate_version','basis'],
  'billing_readiness_batch +: the row shape carries every field the scalar''s return '
  || 'contract names, authorization_line_id included');
select is(
  (select b.authorization_line_id from app.billing_readiness_batch(array[
     'eeeeeeee-0000-0000-0000-00000000e001'::uuid]) b),
  'eeeeeeee-0000-0000-0000-00000000b001'::uuid,
  'billing_readiness_batch +: and it names the line for a ready visit, exactly as the '
  || 'scalar does');
select is(
  (select count(*)::int from app.billing_readiness_batch('{}'::uuid[])),
  0, 'billing_readiness_batch +: an empty page is a page, not an error');
select is(
  (select count(*)::int from app.billing_readiness_batch(null::uuid[])),
  0, 'billing_readiness_batch +: a null argument yields no rows rather than raising');
select throws_like(
  $$select * from app.billing_readiness_batch(
      (select array_agg(gen_random_uuid()) from generate_series(1, 501)))$$,
  '%CAREOS_BATCH_TOO_LARGE%',
  'billing_readiness_batch -: an over-large page is refused loudly, never truncated '
  || 'silently (a short worklist under-reports unbilled work)');
-- A cross-tenant id inside a batch is the same non-answer the scalar gives.
select is(
  (select b.ready from app.billing_readiness_batch(array[
     'ffffffff-0000-0000-0000-00000000e001'::uuid]) b),
  false, 'billing_readiness_batch -: a cross-tenant id in the array is not readable');

-- ── AAL2 (invariant 3), carried forward from 0016 ────────────────────────────────────
reset role;
select pg_temp.login('eeeeeeee-0000-0000-0000-0000000000ad', 'aal1');
select throws_ok(
  $$select app.billing_readiness('eeeeeeee-0000-0000-0000-00000000e001')$$,
  '42501', null,
  'billing_readiness -: an AAL1 session is refused (invariant 3)');
select throws_ok(
  $$select * from app.billing_readiness_batch(array['eeeeeeee-0000-0000-0000-00000000e001'::uuid])$$,
  '42501', null,
  'billing_readiness_batch -: an AAL1 session is refused (invariant 3)');

reset role;
select * from finish();
rollback;
