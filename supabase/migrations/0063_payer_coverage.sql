-- ST-260 · Migration 0063 — the payer dimension and client coverage: who agreed to pay
-- for this named person's care, and from when.
--
-- D-034 clause 1 puts "the record of what care a payer authorised, what care was verified
-- and approved, and what is owed for it" in Selmou AI. These are the first two of that
-- clause's tables, and the only two that carry no money at all. No rate, no amount, no
-- unit, no currency and no dollar sign appears anywhere in this file, and none may until
-- the rate ladder and the charge land under their own stories. A reviewer can check that
-- claim by grepping this file for `numeric`: there is none.
--
-- ══ THE QUESTION THIS FILE HAD TO ANSWER BEFORE IT COULD BE WRITTEN ══════════════════
--
-- Two closed sets already describe "payer" in this schema, and they are NOT mutually
-- mappable. Both were re-read from the live catalog before this file was written:
--
--   public.client.payer_type   ('private','medicaid','ltc_insurance','va','other')   0004
--   public.service_type.payer_kind ('medicaid','medicare','private','waiver','other') 0043
--
-- `medicare` and `waiver` exist only in the second; `ltc_insurance` and `va` exist only
-- in the first. There is no total function from either to the other, so any code that
-- treats one as the other is guessing, and a third merged superset invented inside a
-- migration is not an answer — it is an engineer answering a payer question from memory
-- and freezing it into an append-only ledger.
--
-- THE RULING THIS FILE IMPLEMENTS, and the reasoning, so a later reader can disagree with
-- the argument rather than reverse-engineer it:
--
--   (1) The two sets answer DIFFERENT questions about DIFFERENT subjects, which is why
--       they never mapped. `client.payer_type` is an intake label about a household:
--       broadly, how does this person pay? `service_type.payer_kind` is a property of a
--       SERVICE LINE, and it is already the literal the 0044 five-rung specificity ladder
--       resolves a policy against. Neither is wrong; they were built for different jobs.
--
--   (2) For RESOLUTION — which rule applies to a piece of work — payer is a property of
--       the service, not of the person. One client can have a Medicaid personal-care hour
--       and a private-pay companion hour on the same day, so a single label on the client
--       row cannot answer "what does THIS hour bill as" without being wrong for one of
--       them. `service_type.payer_kind` is therefore authoritative for resolution, and it
--       already is: `app.visit_policy_chain` (0044) derives the payer rung from the
--       service type and from nothing else.
--
--   (3) `client.payer_type` becomes a DISPLAY LABEL. Nothing in the revenue cycle reads
--       it — not this migration, not the readiness gate, not the charge. It keeps its
--       intake meaning on the client chart and it is annotated below (the D-015
--       `cadence_rule.comar_source_ref` idiom: deprecated in role, not dropped).
--
--   (4) NEITHER SET ANSWERS THE QUESTION BILLING ACTUALLY ASKS, which is "which payer,
--       exactly?" Medicaid is not one payer. Private is not one payer. A kind is a class;
--       a claim is filed against an entity. `public.payer` is that entity and
--       `client_coverage.payer_id` is the precise, row-level answer neither enum can give.
--       This is the whole reason the table exists, and it is why the ruling above costs
--       nothing: the enums stay exactly as they are and the FK carries the precision.
--
-- WHAT THIS FILE DELIBERATELY DOES NOT DO WITH THOSE TWO SETS, stated so the omission
-- reads as a decision rather than an oversight:
--
--   * It does NOT contract, widen, merge or re-order either CHECK. A contraction of a
--     shipped CHECK is destructive DDL and needs its own decision-log entry (invariant
--     12); a widening would be inventing payer vocabulary in a migration, which is the
--     thing the story exists to refuse.
--   * It does NOT write a mapping function between them. `va` → `other` and
--     `ltc_insurance` → `private` are the two guesses an engineer would reach for, and
--     whichever one is picked silently becomes the product's classification of a real
--     payer. Instead, `public.payer` carries BOTH vocabularies as two separate NOT NULL
--     columns with NO DEFAULT, each constrained to the exact set of its source column, so
--     the mapping is a choice a named human made on a row — auditable, correctable, and
--     visible to the founder as data when Q-C is answered. This is the same idiom D-034's
--     plan ratified for a payer's unit grain: an attested triple on the row, no default,
--     because a payer rule is not an engineering default.
--   * It does NOT backfill `client.payer_type` into anything, and it creates no payer
--     rows at all — not even a placeholder. A payer is real agency data; fabricating one
--     outside the synthetic seed system would violate invariant 4, and naming a Maryland
--     program in a migration would answer clause 2 from memory (see below).
--
-- The pgTAP file asserts the two CHECK sets are still EQUAL to their source columns'
-- sets, so this "by construction" claim is enforced rather than merely stated: if anyone
-- widens `service_type.payer_kind` without widening `payer.kind`, the test goes red.
--
-- ══ `payer.kind` DECIDES NOTHING TODAY, AND THAT IS THE RULING ═══════════════════════
--
-- Read this before building on that column. `payer.kind` is transcribed by a human, it is
-- validated, it is audited, and it is read by NO resolver, NO policy, NO view and NO
-- index. It is inert on purpose, not by oversight, and the pgTAP file asserts the
-- inertness both ways — a control proving the lookup finds something, then the zero — so
-- the day anything starts resolving against it, the test goes red and whoever did it has
-- to come back and rewrite this paragraph.
--
-- WHY IT IS STORED AT ALL. It is the honest half of a mapping nobody is authorised to
-- invent. Q-C — which payer vocabulary is authoritative for a charge, and what becomes of
-- `ltc_insurance`/`va` and `medicare`/`waiver` — is an open founder question on the
-- critical path, and until it is answered every row records both labels a human chose so
-- the founder can see the real distribution rather than an engineer's default. A column
-- that captures a choice and waits is a different thing from a column that looks
-- authoritative and quietly decides.
--
-- WHO CONSUMES IT WHEN Q-C IS ANSWERED, named so this is a deferral and not a dangling
-- column: the rate ladder's payer rung, `public.billing_policy.scope_kind = 'payer_kind'`
-- (0066), whose own header states the position in writing — the payer rung reads
-- `service_type.payer_kind` and NOT a `payer` row, "because one client can have a Medicaid
-- personal-care hour and a private-pay companion hour on the same day. When the payer
-- entity lands, a payer rung is one more union branch here — not a migration of stored
-- rates." That union branch is the consumer. It is deliberately not written yet, because
-- writing it would answer Q-C in a migration, which is the exact act this whole file
-- exists to refuse. Q-C is a docs/00 §3 decision entry alongside D-034's outstanding
-- conditions, and it is the founder's to make.
--
-- ══ WHAT THIS FILE IS ALLOWED TO DECIDE, AND WHAT IT IS NOT ══════════════════════════
--
-- MONEY (invariant 13, D-034 clause 1). There is no money here to get wrong, and that is
-- deliberate: coverage is who pays, not how much. When amounts arrive they arrive as
-- SQL arithmetic over an append-only ledger, in `numeric`, checked by a constraint. No
-- model participates in any of it and none ever may.
--
-- MONEY MOVEMENT (D-034 clause 1, by concept and not merely by table name). This file
-- records no cash receipt, no payment, no remittance, no receivable balance or aging, no
-- adjustment against a receivable, no write-off, no general-ledger account, no trial
-- balance and no card or bank credential — and no column, enum value or account name that
-- expresses one. Every column below is an id, a date, a small integer, a boolean or a
-- name, and there is no ledger here for a posting to land on.
--
-- MARYLAND (D-034 clause 2, held open on V10/V17/D-Q16). No Maryland field name,
-- transaction set, segment layout, procedure code, modifier, unit definition or filing
-- window enters this schema, this migration, a seed, a fixture or a UI string.
-- `payer.kind` is a class of payer, not a program: it re-uses a vocabulary that has been
-- in this schema since 0043 and adds nothing to it. No payer row is seeded, so nothing
-- here names a state program, and `payer.name` is free text a human types about their own
-- agency's relationships.
--
-- TRANSMISSION (D-034 clause 3, held open on V12 and a docs/09 §6 register row). Nothing
-- leaves the building. There is no adapter in this file, no worker, no queue beyond the
-- outbox that already exists, no vendor and NO `service_role` anywhere in this layer —
-- none of these functions is a worker lane, and invariant 6 keeps service_role out of
-- every request path.
--
-- A MEMBER IDENTIFIER, refused by name because it is the obvious thing to add here and
-- adding it would be a security incident in waiting. `client_coverage` carries NO member
-- id, policy number, group number or subscriber id, in any column, encrypted or not.
-- 0004 already refused the same field on `public.client` — `medicaid_id` "must never
-- exist as a plaintext column, so it does not exist yet at all" — and deferred it to the
-- docs/09 §4 Vault column-crypto migration, which has never been written. Coverage
-- without a member id is still the whole of what this story needs: it says which payer,
-- in what order, from when. The identifier is a separate SECURITY story with an audited
-- accessor RPC, revoked column privileges and its own pgTAP matrix.
--
-- RETENTION (D-034 condition 7). Neither table carries retention behaviour: no retention
-- column, no expiry, no sweep, and no inherited default. The `6-year COMAR default`
-- comment at docs/07:1103 and the `within 6-yr retention` line at docs/14:50 are NOT
-- inherited here. V14 records the underlying conflict as unruled (COMAR 10.07.05.15 says
-- five years after discharge; Health-General §4-403 says seven years after the record is
-- made) and V21 asks whether financial records carry a distinct clock at all. Until both
-- rule, this layer keeps everything and deletes nothing. No regulation is cited from
-- memory here (D-017): the two gates are named, not resolved.
--
-- ══ WHY `payer` IS CFG AND NOT APPEND-ONLY, AND WHY ITS READ TAKES NO AAL2 ═══════════
--
-- NOT APPEND-ONLY, on purpose. An agency renames a payer, deactivates one, and corrects a
-- classification it transcribed wrong. Each of those must be an UPDATE of one row, because
-- the alternative — a version chain — would mean every historical coverage row, and later
-- every charge, points at a version rather than at the payer, and a rename would become a
-- data migration across an append-only ledger. This is exactly the reasoning `evv_adapter`
-- (0049) states for itself: the whole claim is that a posture change is a single-column
-- update, and making the table immutable turns the cheapest possible change into the most
-- expensive one. Nothing of consequence is lost: `payer` holds no decision and no history
-- — the decisions live on `client_coverage`, which IS append-only, and every row of it
-- names the payer by id, so a rename never changes what a past coverage record meant.
--
-- NO AAL2 ON THE READ, argued rather than assumed. A payer row names no client, carries no
-- amount and holds no PHI: it is the agency's own list of who it does business with. The
-- precedent is stated in words at 0018:88 — "Deliberately no `app.is_aal2()` — this row
-- class contains no PHI" — and repeated by `payroll_period` and `evv_adapter`, both of
-- which are permission-gated without MFA because there is nothing behind them to protect
-- with MFA. AAL2 is not a general hardening dial. Attaching it where there is no PHI
-- teaches people that the prompt is noise, which is how it stops working on the surfaces
-- where it matters. `client_coverage`, one table down, is PHI and IS AAL2-gated, and the
-- contrast between the two is the point.
--
-- WRITES STILL TAKE AAL2, which is not a contradiction. The read gate answers "is there
-- PHI behind this row?"; the write gate answers "is this an administrative act on the
-- agency's configuration?". Every administrative write RPC in this codebase requires a
-- verified session regardless of PHI — `app.set_feature_flag` (0026) gates a table with no
-- PHI on it at all the same way — and this file follows that convention rather than
-- inventing an exception for itself.
--
-- READ SCOPE: any member of the tenant, the `service_type_select_member` posture (0043),
-- and narrower than it looks. A nurse on a client's care team may lawfully read that
-- client's coverage (below); a coverage row that renders as a bare uuid because the payer
-- catalog is hidden from her is not a coverage read. Withholding the dimension while
-- disclosing the fact it decorates is security theatre. The catalog names no client, no
-- rate and no amount, so tenant-wide read discloses nothing a tenant member does not
-- already know about their own employer.
--
-- ══ WHY `client_coverage` IS [AO] PHI AND AAL2 ═══════════════════════════════════════
--
-- "This named person is on Medicaid" is health-plan enrolment about an identified
-- individual. It is PHI by content, not merely by linkage, and it takes AAL2 (invariant
-- 3) on every policy that exposes it.
--
-- APPEND-ONLY, because a coverage record is evidence about what the agency believed at
-- the moment it scheduled, delivered and approved care. A correction is a NEW row
-- carrying `supersedes_id` and a mandatory reason, exactly as `service_location_version`
-- (0043), `evv_record` (0049) and `approved_work_segment` (0050) correct themselves, so
-- "what we recorded" and "what we later learned" both survive (invariant 1). There is no
-- status that moves, no `void`, and no UPDATE path for an administrator.
--
-- COORDINATION OF BENEFITS IS AN ORDER, NOT AN ADJUDICATION. `coverage_order` is a small
-- integer meaning "the sequence the agency was told to bill in": 1 first, 2 next. It is
-- transcribed by a human from what a payer or a client said. Nothing in this product
-- decides it, derives it, or acts on it as a benefit determination — Selmou AI does not
-- adjudicate, and clause 1 keeps it that way. The column is named `coverage_order` rather
-- than `primary`/`secondary` for that reason: a rank is a fact somebody stated, and the
-- other two words carry a determination this system never makes.
--
-- OVERLAP IS NOT CONSTRAINED, and the omission is deliberate rather than forgotten. Two
-- live coverages at the same order with overlapping windows is a data-quality question
-- for the readiness gate and the coverage surface, not a constraint, because on an
-- append-only supersession chain an exclusion constraint either fires against a row's own
-- antecedent or — restricted to chain roots, the only form that does not — silently stops
-- covering every correction, which is the worse failure of the two: a control that
-- renders as green while checking nothing. Named here so it is on the record as an open
-- data-quality behaviour owed to the readiness gate, not a hole nobody saw.
--
-- ══ PRECEDENTS COPIED RATHER THAN REINVENTED ═════════════════════════════════════════
-- Permission keys seeded in the migration that ENFORCES them, with per-tenant role wiring
-- in the same breath so no key ships orphaned (0026 §A / 0047 §1 — and ST-238, where nine
-- keys reached production granted to nobody because the grants lived in a seed that does
-- not run against a hosted project). Lane-B definer RPCs in the 0023 order: gate → sanity
-- → existence → advisory lock → `for update` → state → append → audit+outbox. Idempotency
-- as a RETURN VALUE, never an error (0023 `assign_visit`; docs/08 §2). Append order by
-- `seq bigint generated always as identity`, because `now()` is the transaction timestamp
-- and a head of chain decided by `gen_random_uuid()` is not a chain (0050:189). The
-- head-of-chain read as "the row nothing supersedes" (0049). Audit and outbox both
-- trigger-driven on a single-row delta, so a future write path cannot forget either
-- (0027). The seed guard first in every emitter: migrations and synthetic seeding run
-- with no session tenant and must never fork the per-tenant audit chain (0011). Free text
-- about a person stays in a column on an AAL2-gated table and out of every payload (0050
-- `approval_note`, 0044 `change_reason`). `security_invoker` on the read surface so the
-- perimeter still applies (0018:172, 0009:127).
--
-- Two new error codes enter the catalog and are owed to docs/08 §2.1 in the ST-257
-- doc-delta pack: `CAREOS_NAME_REQUIRED` and `CAREOS_BAD_ORDER`, both `P0001`, both
-- following the naming already in that catalog. Everything else reuses existing codes;
-- `CAREOS_STALE_VERSION` in particular already means exactly "the row you targeted is no
-- longer current — re-read and re-target; history is never rewritten". `CAREOS_STALE` —
-- the mutable-row concurrency refusal `app.update_payer` raises, and 0031's
-- `app.update_employee` has raised since it shipped — is missing from docs/08 §2.1
-- altogether and is owed to the same doc-delta pack: it is a catalog gap, not a new code,
-- and the two mean different things (a version token that no longer matches, versus a
-- chain row that is no longer the head).
--
-- STILL OPEN, and this file does not pretend otherwise. Q-C ("which payer vocabulary is
-- authoritative, and what maps ltc_insurance/va and medicare/waiver?") is a founder
-- question with no external lead time and it has not been answered. This migration is
-- written so that the answer costs nothing either way: both vocabularies are preserved
-- intact, the mapping between them is data on a row rather than code, and the FK is what
-- actually resolves. The ruling in the header is this file's argument, not a decision-log
-- entry — promoting it to one is the founder's act, and belongs in docs/00 §3 alongside
-- D-034's outstanding conditions 1 and 3.
-- @trace: ST-260, D-034, D-015, D-017, D-018, D-023, invariants 1, 3, 4, 5, 7, 12, 13

-- ══ 1 · Permission vocabulary and role wiring ════════════════════════════════════════
-- Two keys, and only two, because a migration seeds the keys it ENFORCES. `billing.read`,
-- `billing.amounts`, `billing.manage` and `billing.submit` are wave-3 keys that gate rates,
-- amounts, charges and batches — none of which exists yet — and seeding them here would
-- ship four permissions granted to nobody guarding nothing, which is the ST-238 defect
-- reproduced on purpose. They belong in the migrations that enforce them.
--
-- WHY THESE TWO ARE ON THE AUTHORISATION AXIS AND NOT THE BILLING ONE. D-034's own
-- rationale (i) is that authorisation tracking is a care-operations act rather than an
-- accounting one — it is the client-side twin of the credential check that already refuses
-- a caregiver whose licence lapsed. Coverage is the same class of thing: recorded at
-- intake from a card or a letter, read by a coordinator planning care, and containing no
-- money whatsoever. Putting it behind a `billing.*` key would mean a coordinator needs a
-- billing permission to do intake, and — worse — that whoever later gates charge
-- derivation on `billing.manage` silently hands charge derivation to everyone who was
-- granted it here for a reason that had nothing to do with money.
insert into public.permission (key, description) values
  ('authorization.read',
   'See payers and what a payer has agreed to cover for a client'),
  ('authorization.manage',
   'Record and correct payers and client coverage')
on conflict (key) do nothing;

-- Grant wiring by role KEY across every tenant's system roles, idempotent (0026 §A).
-- Owner and admin get both. The coordinator gets both because the coordinator does intake:
-- the person holding the insurance card is the person who discovers the agency has a payer
-- it has never billed before.
--
-- The RN is deliberately NOT granted `authorization.read`. Her lawful access to a client's
-- coverage arrives through `app.on_care_team` in the policy below, which is scoped to her
-- own caseload; the org-wide key would widen her to every client on the roster to buy
-- exactly nothing she cannot already see. D-034's plan sketched an RN grant here; this is
-- a narrowing of that sketch and it is named rather than absorbed.
insert into public.role_permission (role_id, permission_key)
select r.id, v.perm
from public.role r
join lateral (values
  ('owner',       'authorization.read'), ('owner',       'authorization.manage'),
  ('admin',       'authorization.read'), ('admin',       'authorization.manage'),
  ('coordinator', 'authorization.read'), ('coordinator', 'authorization.manage')
) as v(role_key, perm) on v.role_key = r.key
where r.is_system
on conflict do nothing;

-- ══ 2 · Emitters (definer; IDs, enums and small integers only — invariant 5) ═════════
-- The seed guard comes first in all three: migrations and synthetic seeding run with no
-- session tenant and must never fork the per-tenant audit chain (0011).

-- A payer is a business relationship of the agency, not a person, so the whole row is
-- legible in the payload — the same choice `app.audit_payroll_period` (0050) makes for a
-- container of two dates and a status. `is distinct from` on each delta so a no-op UPDATE
-- that somehow reached the table would still say nothing happened.
create or replace function app.audit_payer() returns trigger
language plpgsql security definer set search_path = public, audit, extensions as $$
begin
  if app.current_tenant_id() is null then
    return null;                                  -- seed / system path: not a user action
  end if;
  if tg_op = 'INSERT' then
    perform app.emit_audit('payer.recorded', 'payer', new.id,
      jsonb_build_object('name', new.name,
                         'kind', new.kind,
                         'intake_payer_type', new.intake_payer_type,
                         'active', new.active));
  elsif tg_op = 'UPDATE' then
    perform app.emit_audit('payer.changed', 'payer', new.id,
      jsonb_build_object('name_from', case when new.name is distinct from old.name
                                           then old.name end,
                         'name_to',   case when new.name is distinct from old.name
                                           then new.name end,
                         'kind_from', case when new.kind is distinct from old.kind
                                           then old.kind end,
                         'kind_to',   case when new.kind is distinct from old.kind
                                           then new.kind end,
                         'intake_from',
                           case when new.intake_payer_type
                                     is distinct from old.intake_payer_type
                                then old.intake_payer_type end,
                         'intake_to',
                           case when new.intake_payer_type
                                     is distinct from old.intake_payer_type
                                then new.intake_payer_type end,
                         'active_from', case when new.active is distinct from old.active
                                             then old.active end,
                         'active_to',   case when new.active is distinct from old.active
                                             then new.active end));
  end if;
  return null;                                    -- AFTER trigger: result ignored
end $$;
revoke all on function app.audit_payer() from public;

-- Coverage: ids, one small integer and the supersession link. Nothing else.
--
-- WHAT IS DELIBERATELY ABSENT FROM THIS PAYLOAD, and why it is a tightening rather than an
-- oversight. `effective_from` / `effective_to` are dates about an identified individual's
-- health-plan enrolment; D-034's egress table places dates outside audit and outbox
-- payloads, which is stricter than 0050's `work_date`, and the values' lawful home is the
-- AAL2-gated column on the row (invariant 5: ids travel, content is refetched under RLS).
-- `change_reason` is staff free text about a person and stays out for the same reason
-- `approval_note` (0050) and `change_reason` (0044) do. No client name reaches this
-- payload at any point — `client_id` is a uuid.
create or replace function app.audit_client_coverage() returns trigger
language plpgsql security definer set search_path = public, audit, extensions as $$
begin
  if app.current_tenant_id() is null then
    return null;                                  -- seed / system path: not a user action
  end if;
  perform app.emit_audit(
    case when new.supersedes_id is null then 'coverage.recorded'
         else 'coverage.superseded' end,
    'client_coverage', new.id,
    jsonb_build_object('client_id', new.client_id,        -- id only; never PHI content
                       'payer_id', new.payer_id,
                       'coverage_order', new.coverage_order,
                       'recorded_by', new.recorded_by,
                       'supersedes_id', new.supersedes_id));
  return null;                                    -- AFTER trigger: result ignored
end $$;
revoke all on function app.audit_client_coverage() from public;

-- The outbox half of invariant 7, trigger-driven for the 0027 reason: a coverage row is a
-- single-row delta, so a trigger emits by construction and a future write path cannot
-- forget it. Same payload discipline as the audit emitter above.
--
-- `payer` gets no outbox event: renaming a business relationship has no downstream side
-- effect, nothing subscribes, and D-034's ratified event vocabulary names none. Inventing
-- one here to look thorough would fork a vocabulary for no consumer. Invariant 7's outbox
-- half is conditional on side effects; its audit half is not, and `payer` has that.
create or replace function app.client_coverage_domain_events() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if app.current_tenant_id() is null then
    return null;                                  -- seed / system path: no work to enqueue
  end if;
  perform app.emit_event_internal(new.tenant_id, auth.uid(),
    case when new.supersedes_id is null then 'coverage.recorded'
         else 'coverage.superseded' end,
    'client_coverage', new.id,
    jsonb_build_object('client_id', new.client_id,
                       'payer_id', new.payer_id,
                       'coverage_order', new.coverage_order,
                       'supersedes_id', new.supersedes_id));
  return null;                                    -- AFTER trigger: result ignored
end $$;
revoke all on function app.client_coverage_domain_events() from public;

-- ══ 3 · public.payer — the entity a coverage record names ════════════════════ CFG ═══
-- Mutable by design (see the header). Names no client, holds no amount.
create table public.payer (                                                    -- CFG
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenant(id),
  -- Free text a human types about their own agency's relationships. No Maryland program,
  -- payer id, trading-partner id or external reference is stored here or anywhere in this
  -- file — an external identifier is clause 2's business and it is held open.
  name text not null,
  -- THE RESOLUTION VOCABULARY. This value set is `public.service_type.payer_kind`'s value
  -- set, character for character, and it is a RE-USE rather than a new vocabulary: the
  -- 0044 ladder already resolves policy against that literal, so a payer whose kind cannot
  -- be compared with the rung that priced its work is a payer the resolver cannot use.
  -- pgTAP asserts the two sets are still equal, so a later widening of one without the
  -- other fails CI rather than drifting.
  kind text not null check (kind in
    ('medicaid','medicare','private','waiver','other')),
  -- THE INTAKE VOCABULARY. This value set is `public.client.payer_type`'s value set,
  -- character for character. NOT NULL and NO DEFAULT, so the human transcribing the payer
  -- chooses which intake label it presents as instead of inheriting an engineer's guess.
  -- The two columns exist side by side precisely because no total mapping between the sets
  -- exists: `va` and `ltc_insurance` have no counterpart on the left, `medicare` and
  -- `waiver` have none on the right, and recording both keeps the loss visible instead of
  -- silent. When Q-C is answered, the founder can see exactly which payers landed where.
  intake_payer_type text not null check (intake_payer_type in
    ('private','medicaid','ltc_insurance','va','other')),
  active boolean not null default true,
  created_by uuid not null references public.app_user(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  row_version int not null default 1,
  constraint chk_payer_name_present check (btrim(name) <> '')
);
-- One payer per name per tenant, case- and whitespace-insensitive: two rows called
-- "Medicaid" and "medicaid " are a transcription accident, and on a dimension every future
-- charge points at, a duplicate is a split history nobody notices for a year.
create unique index uq_payer_tenant_name on public.payer
  (tenant_id, lower(btrim(name)));
-- The catalog surface's access path, and the only one that matters: the live list.
create index idx_payer_tenant_active on public.payer (tenant_id) where active;

create trigger trg_payer_audit after insert or update on public.payer
  for each row execute function app.audit_payer();

alter table public.payer enable row level security;
alter table public.payer force row level security;

-- No AAL2, argued in the header on the 0018:88 grounds. Readable by any member of the
-- tenant, the `service_type_select_member` (0043) posture: a payer names no client, no
-- rate and no amount, and hiding it would render a lawful coverage read as a bare uuid.
create policy payer_select_member on public.payer for select to authenticated
  using (tenant_id = app.current_tenant_id());

grant select on public.payer to authenticated;
  -- no insert/update/delete: writes are app.record_payer / app.update_payer only, so the
  -- classification gate and the audit event cannot be walked around (the 0023 lesson —
  -- a guard outside the perimeter is not a guard).

-- ══ 4 · public.client_coverage — enrolment, effective-dated ════════ [AO] PHI ═════════
create table public.client_coverage (                                   -- [AO] PHI
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenant(id),
  client_id uuid not null references public.client(id),
  payer_id uuid not null references public.payer(id),
  -- Coordination-of-benefits ORDER, transcribed from what somebody was told. Not an
  -- adjudication and not a benefit determination — see the header. Bounded so a typo is
  -- refused rather than stored; the RPC raises first so a human never meets the CHECK.
  coverage_order int not null check (coverage_order between 1 and 9),
  effective_from date not null,
  effective_to date,                     -- null ⇒ open-ended, the ordinary live case
  -- The human who put this on the record. FK to public.app_user, which is what makes "no
  -- AI-recorded coverage" structural rather than a prompt instruction: an agent identity
  -- is a `kind='system'` app_user, and D-020/0035 already pin dispositions to staff — the
  -- same D-015/D-025 device that keeps a model from ever satisfying `verified_by`.
  recorded_by uuid not null references public.app_user(id),
  -- Free text about a person. Lives HERE, on an AAL2-gated PHI table, and in no payload.
  change_reason text,
  supersedes_id uuid references public.client_coverage(id),
  created_at timestamptz not null default now(),
  -- APPEND ORDER (0050:189). now() is the transaction timestamp, so a correction that
  -- supersedes and re-asserts inside ONE transaction writes rows sharing an identical
  -- created_at, and the tiebreak would otherwise fall to a random uuid. Ordering only:
  -- never an FK target, never surfaced, and the uuid stays the identity.
  seq bigint generated always as identity,
  constraint chk_client_coverage_window
    check (effective_to is null or effective_to >= effective_from),
  -- A correction supersedes some OTHER row. Self-reference would be a cycle of one and
  -- would make the head-of-chain query (the row nothing supersedes) return nothing.
  constraint chk_client_coverage_supersedes_other
    check (supersedes_id is distinct from id),
  -- Correcting what a payer covers for a named person is consequential; it says why.
  -- Enforced at the constraint layer as well as in the RPC, the 0050 belt-and-braces
  -- posture: the legible error is for humans, the constraint is for time.
  constraint chk_client_coverage_correction_reason
    check (supersedes_id is null or btrim(coalesce(change_reason, '')) <> '')
);
-- The chart tab's access path and the head-of-chain walk's: one client, newest first.
create index idx_client_coverage_client on public.client_coverage
  (client_id, created_at desc, seq desc);
create index idx_client_coverage_tenant on public.client_coverage (tenant_id, client_id);
-- "Which clients does this payer cover?" and the FK's own maintenance path.
create index idx_client_coverage_payer on public.client_coverage (payer_id);
-- ONE live chain per (client, payer, start date). Partial on the chain ROOT, so
-- corrections extend the single chain rather than starting a rival one — the same shape
-- D-034's plan ratified for one live charge per approved segment. Coverage that ends and
-- later restarts has a different `effective_from` and is a different chain, correctly.
create unique index uq_client_coverage_chain_root on public.client_coverage
  (tenant_id, client_id, payer_id, effective_from) where supersedes_id is null;
-- A chain may not FORK. Two coordinators correcting the same row concurrently would
-- otherwise produce two heads, and "current coverage" would have no answer. The advisory
-- lock in the RPC serialises them so the loser gets CAREOS_STALE_VERSION instead of a
-- constraint violation; this index is what still holds when a future writer forgets the
-- lock. It also makes the head-of-chain walk provably terminating.
create unique index uq_client_coverage_supersedes on public.client_coverage
  (supersedes_id) where supersedes_id is not null;

-- One line on purpose (the 0048 note): scripts/check-matrix.sh classifies append-only
-- tables by this exact trigger form, and the manifest must not be able to lie about
-- immutability in either direction.
create trigger trg_client_coverage_ao before update or delete on public.client_coverage
  for each row execute function app.forbid_mutation();
create trigger trg_client_coverage_audit after insert on public.client_coverage
  for each row execute function app.audit_client_coverage();
create trigger trg_client_coverage_events after insert on public.client_coverage
  for each row execute function app.client_coverage_domain_events();

alter table public.client_coverage enable row level security;
alter table public.client_coverage force row level security;

-- PHI ⇒ AAL2 (invariant 3). Three lawful readers and no fourth: the authorisation desk,
-- the people who record coverage, and the clinicians actually on this client's care team —
-- whose access is scoped to their own caseload by app.on_care_team rather than widened to
-- the whole roster by an org-wide key. Note the asymmetry with 0050's
-- `approved_work_segment`, which deliberately excludes care-team membership: that table is
-- a CAREGIVER's pay and a nurse on the case has no business with it, while this table is
-- the CLIENT's own record and she does.
create policy client_coverage_select_scoped on public.client_coverage
  for select to authenticated
  using (tenant_id = app.current_tenant_id() and app.is_aal2() and (
    app.has_perm('authorization.read')
    or app.has_perm('authorization.manage')
    or app.on_care_team(client_id)));

grant select on public.client_coverage to authenticated;
  -- no insert/update/delete: append-only, and stricter than select+insert. A client that
  -- could insert a coverage row could assert that a person is enrolled with a payer, which
  -- is the assertion every later authorisation and charge is built on.
  -- app.record_client_coverage / app.supersede_client_coverage only.

-- ══ 5 · The demotion of client.payer_type, recorded where a reader will meet it ═══════
-- Annotated, not dropped and not contracted — the D-015 `cadence_rule.comar_source_ref`
-- idiom. The column keeps its intake meaning on the client chart; what changes is that
-- nothing in the revenue cycle reads it, and a future engineer who reaches for it finds
-- out why before they build on it.
comment on column public.client.payer_type is
  'Intake display label about the household. NOT authoritative for billing resolution '
  '(ST-260, D-034): the resolving literal is public.service_type.payer_kind, because one '
  'client can carry a Medicaid hour and a private-pay hour on the same day, and the '
  'precise payer is public.client_coverage.payer_id. Its value set and '
  'service_type.payer_kind''s are not mutually mappable and neither is being merged; '
  'no revenue-cycle code reads this column. Contraction would require its own migration '
  'and decision entry.';

-- ══ 6 · The shared gate ══════════════════════════════════════════════════════════════
-- Mirrors app.assert_scheduler (0023) and app.assert_location_manager (0043). AAL2 on
-- every write, including the ones that touch no PHI — see the header.
create or replace function app.assert_authorization_manager() returns void
language plpgsql stable security definer set search_path = public as $$
begin
  if not app.is_aal2() then
    raise exception
      'CAREOS_AAL2_REQUIRED: a verified session is required to change payer coverage'
      using errcode = '42501';
  end if;
  if not app.has_perm('authorization.manage') then
    raise exception 'CAREOS_FORBIDDEN: authorization.manage is required'
      using errcode = '42501';
  end if;
end $$;

-- Shared classification validation, so both payer RPCs refuse the same values the same
-- way and the two vocabularies stay legible side by side at the one place they are typed.
create or replace function app.assert_payer_classification(
  p_kind text, p_intake_payer_type text
) returns void
language plpgsql immutable set search_path = pg_catalog as $$
begin
  if p_kind is null or p_kind not in
     ('medicaid','medicare','private','waiver','other') then
    raise exception
      'CAREOS_BAD_KIND: % is not a payer kind (the service_type.payer_kind vocabulary)',
      coalesce(p_kind, '(null)') using errcode = 'P0001';
  end if;
  if p_intake_payer_type is null or p_intake_payer_type not in
     ('private','medicaid','ltc_insurance','va','other') then
    raise exception
      'CAREOS_BAD_KIND: % is not an intake payer type (the client.payer_type vocabulary)',
      coalesce(p_intake_payer_type, '(null)') using errcode = 'P0001';
  end if;
end $$;

-- ══ 7 · Payer write paths ════════════════════════════════════════════════════════════

-- app.record_payer — add a payer to the agency's catalog.
-- Idempotent as a RETURN VALUE (docs/08 §2): calling it twice with the same name and the
-- same classification returns the existing row flagged `unchanged: true` rather than
-- raising a unique violation. Calling it with the same name and a DIFFERENT classification
-- is not a replay — it is a re-classification, and it is refused with a pointer at the RPC
-- that does that, because silently returning the old row would tell the caller their edit
-- landed when it did not.
create or replace function app.record_payer(
  p_name text, p_kind text, p_intake_payer_type text
) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_tenant uuid := app.current_tenant_id();
  v_name text := btrim(coalesce(p_name, ''));
  v_id uuid;
  v_kind text;
  v_intake text;
  v_version int;
begin
  perform app.assert_authorization_manager();
  if v_name = '' then
    raise exception 'CAREOS_NAME_REQUIRED: a payer needs a name' using errcode = 'P0001';
  end if;
  perform app.assert_payer_classification(p_kind, p_intake_payer_type);

  -- Per-name advisory lock: two coordinators adding the same payer at the same moment must
  -- serialize, or uq_payer_tenant_name decides the winner by error instead of by order.
  -- Same key shape as the 0023/0043 locks.
  perform pg_advisory_xact_lock(
    hashtextextended('careos_payer:' || v_tenant::text || ':' || lower(v_name), 0));

  select p.id, p.kind, p.intake_payer_type, p.row_version
    into v_id, v_kind, v_intake, v_version
    from public.payer p
   where p.tenant_id = v_tenant and lower(btrim(p.name)) = lower(v_name)
   for update;
  if v_id is not null then
    if v_kind = p_kind and v_intake = p_intake_payer_type then
      -- The concurrency token rides back out, so a caller that wanted to record and then
      -- immediately correct does not have to re-read the row to find it (0031's posture).
      return jsonb_build_object('ok', true, 'payer_id', v_id, 'unchanged', true,
                                'row_version', v_version);
    end if;
    raise exception
      'CAREOS_DUPLICATE: a payer with that name already exists with a different '
      'classification — correct it with app.update_payer' using errcode = 'P0001';
  end if;

  insert into public.payer (tenant_id, name, kind, intake_payer_type, created_by)
  values (v_tenant, v_name, p_kind, p_intake_payer_type, auth.uid())
  returning id, row_version into v_id, v_version;

  return jsonb_build_object('ok', true, 'payer_id', v_id, 'unchanged', false,
                            'row_version', v_version);
end $$;

-- app.update_payer — rename, re-classify, or deactivate. A full restatement of the row,
-- the `revise_service_location` (0043) shape: the caller sends what the payer IS, not a
-- diff, so a partial write cannot leave a half-corrected classification behind.
--
-- No reason parameter, deliberately. There is nowhere lawful to put one: `payer` carries
-- no note column, and a free-text field piped into an audit payload is exactly the
-- unbounded PHI sink 0049 bounded `evv_submission.response_message` to 500 characters to
-- prevent. The audit event already records the actor, the moment and the before/after of
-- every field that moved, which is what "why did this change" is actually asked against.
--
-- `p_row_version` IS CHECKED, and the parameter exists for that and nothing else. This is
-- the one mutable row in the layer: a full restatement means every save overwrites every
-- field, so two coordinators holding the same form both save and the second silently
-- reverses the first — including reversing `active`, which is the gate
-- app.record_client_coverage and the supersession rule below both lean on. A version
-- column nothing compares is worse than no column, because it reads as a control while
-- controlling nothing. The idiom is app.update_employee (0031): the caller sends the
-- version it read, a mismatch is CAREOS_STALE rather than a lost update, and the RPC
-- returns the token to send next so "reload and retry" is an instruction a caller can
-- actually follow. Invariant 11's keep-both merge is a chain behaviour and belongs to
-- client_coverage, which has one; `payer` is CFG by ratified design (see the header) and
-- holds no history for a merge to keep, so the mutable-row form is the right one here.
create or replace function app.update_payer(
  p_payer uuid, p_row_version int, p_name text, p_kind text,
  p_intake_payer_type text, p_active boolean
) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_tenant uuid := app.current_tenant_id();
  v_name text := btrim(coalesce(p_name, ''));
  v_id uuid;
  v_cur_name text;
  v_cur_kind text;
  v_cur_intake text;
  v_cur_active boolean;
  v_cur_version int;
  v_clash uuid;
begin
  perform app.assert_authorization_manager();
  if v_name = '' then
    raise exception 'CAREOS_NAME_REQUIRED: a payer needs a name' using errcode = 'P0001';
  end if;
  perform app.assert_payer_classification(p_kind, p_intake_payer_type);
  if p_active is null then
    raise exception 'CAREOS_BAD_STATE: active must be true or false'
      using errcode = 'P0001';
  end if;

  -- Keyed on the TARGET name, so two payers racing to claim the same name serialise; the
  -- row lock below is what serialises two edits to the same payer.
  perform pg_advisory_xact_lock(
    hashtextextended('careos_payer:' || v_tenant::text || ':' || lower(v_name), 0));

  select p.id, p.name, p.kind, p.intake_payer_type, p.active, p.row_version
    into v_id, v_cur_name, v_cur_kind, v_cur_intake, v_cur_active, v_cur_version
    from public.payer p
   where p.id = p_payer and p.tenant_id = v_tenant
   for update;
  -- NOT_FOUND is decided before the version token, so a wrong or out-of-tenant id never
  -- gets a different answer depending on what version was guessed alongside it.
  if v_id is null then
    raise exception 'CAREOS_NOT_FOUND: payer' using errcode = 'P0001';
  end if;
  if p_row_version is null or v_cur_version <> p_row_version then
    raise exception
      'CAREOS_STALE: this payer changed under you — reload it and make your change again'
      using errcode = 'P0001';
  end if;

  -- Idempotent no-op: a re-submitted form is not an event (docs/08 §2). A double-click
  -- sends the same token twice and nothing bumped it, so the replay still lands here.
  if v_cur_name = v_name and v_cur_kind = p_kind
     and v_cur_intake = p_intake_payer_type and v_cur_active = p_active then
    return jsonb_build_object('ok', true, 'payer_id', v_id, 'unchanged', true,
                              'row_version', v_cur_version);
  end if;

  if lower(v_cur_name) <> lower(v_name) then
    select p.id into v_clash from public.payer p
     where p.tenant_id = v_tenant and lower(btrim(p.name)) = lower(v_name)
       and p.id <> v_id;
    if v_clash is not null then
      raise exception 'CAREOS_DUPLICATE: another payer already carries that name'
        using errcode = 'P0001';
    end if;
  end if;

  update public.payer
     set name = v_name, kind = p_kind, intake_payer_type = p_intake_payer_type,
         active = p_active, updated_at = now(), row_version = row_version + 1
   where id = v_id;

  return jsonb_build_object('ok', true, 'payer_id', v_id, 'unchanged', false,
                            'row_version', v_cur_version + 1);
end $$;

-- ══ 8 · Coverage write paths (Lane-B order, 0023) ════════════════════════════════════

-- app.record_client_coverage — start a coverage chain for a client and a payer.
create or replace function app.record_client_coverage(
  p_client uuid, p_payer uuid, p_coverage_order int,
  p_effective_from date, p_effective_to date default null
) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_tenant uuid := app.current_tenant_id();
  v_root uuid;
  v_head uuid;
  v_head_order int;
  v_head_to date;
  v_id uuid;
  v_payer_active boolean;
begin
  -- gate
  perform app.assert_authorization_manager();

  -- sanity
  if p_coverage_order is null or p_coverage_order < 1 or p_coverage_order > 9 then
    raise exception
      'CAREOS_BAD_ORDER: coverage order must be between 1 and 9 (1 is billed first)'
      using errcode = 'P0001';
  end if;
  if p_effective_from is null then
    raise exception 'CAREOS_BAD_WINDOW: coverage needs a start date'
      using errcode = 'P0001';
  end if;
  if p_effective_to is not null and p_effective_to < p_effective_from then
    raise exception 'CAREOS_BAD_WINDOW: coverage cannot end before it starts'
      using errcode = 'P0001';
  end if;

  -- existence, in this tenant. Ids are not authority: an out-of-tenant id is NOT_FOUND.
  if not exists (select 1 from public.client c
                  where c.id = p_client and c.tenant_id = v_tenant) then
    raise exception 'CAREOS_NOT_FOUND: client' using errcode = 'P0001';
  end if;
  select p.active into v_payer_active from public.payer p
   where p.id = p_payer and p.tenant_id = v_tenant;
  if v_payer_active is null then
    raise exception 'CAREOS_NOT_FOUND: payer' using errcode = 'P0001';
  end if;
  if not v_payer_active then
    raise exception
      'CAREOS_BAD_STATE: that payer is no longer active and cannot take new coverage'
      using errcode = 'P0001';
  end if;

  -- advisory lock, per client: every coverage write for one person serialises, so two
  -- coordinators cannot interleave a start and a correction on the same chain.
  perform pg_advisory_xact_lock(hashtextextended('careos_coverage:' || p_client::text, 0));

  -- ── Idempotency as a return value, never an error (0023 assign_visit) ──────────────
  --
  -- A CHAIN HAS TWO ADDRESSES AND THEY ARE NOT THE SAME ROW, which is the whole reason
  -- this is two lookups and not one. The ROOT is the chain's permanent address:
  -- uq_client_coverage_chain_root pins (tenant, client, payer, effective_from) over rows
  -- nothing supersedes, so once a chain starts there, no second chain ever can. The HEAD
  -- is the chain's current STATEMENT, and app.supersede_client_coverage restates every one
  -- of those fields — a correction may legitimately move the payer (a card transcribed
  -- from the wrong insurer) or the start date (the letter says the fifteenth). After such
  -- a correction the root and the head no longer agree, and asking one of them a question
  -- about the other is how an append-only chain quietly acquires a second live head.
  --
  -- So: ask the head what is on file, then ask the root whether this address is taken.
  --
  -- (1) IS THIS ALREADY ON FILE? The live head that currently STATES this payer and this
  -- start date is the coverage on file, wherever its chain happens to have started. If it
  -- also agrees on the order and the end date the caller sent, this call is a replay and
  -- returns the row. If it disagrees on either, the caller is editing, not replaying, and
  -- is sent to the RPC that edits. Comparing a SUBSET of what the caller sent would answer
  -- "unchanged: true" to somebody whose record never landed.
  --
  -- `order by seq desc limit 1` because two chains CAN come to state the same payer and
  -- start date — a correction may restate one chain onto another's values, and overlap is
  -- deliberately unconstrained here (see the header: it is a readiness-gate question, not
  -- a constraint). Whichever head is newest, the answer to "may I start a new chain here?"
  -- is no either way, so the pick is deterministic rather than load-bearing, and it uses
  -- the same append order as everything else in this file (0050:189).
  select c.id, c.coverage_order, c.effective_to
    into v_head, v_head_order, v_head_to
    from public.client_coverage c
   where c.tenant_id = v_tenant and c.client_id = p_client
     and c.payer_id = p_payer and c.effective_from = p_effective_from
     and not exists (select 1 from public.client_coverage t
                      where t.supersedes_id = c.id and t.tenant_id = v_tenant)
   order by c.created_at desc, c.seq desc
   limit 1;
  if v_head is not null then
    if v_head_order = p_coverage_order and v_head_to is not distinct from p_effective_to
    then
      return jsonb_build_object('ok', true, 'coverage_id', v_head, 'unchanged', true);
    end if;
    raise exception
      'CAREOS_DUPLICATE: coverage with that payer and start date is already on file and '
      'says something different — correct the record on file with '
      'app.supersede_client_coverage' using errcode = 'P0001';
  end if;

  -- (2) IS THE ADDRESS TAKEN? No live head states these values, but a chain may still have
  -- STARTED here and since been corrected onto other values. uq_client_coverage_chain_root
  -- would refuse the insert below with a constraint violation; refusing it here says what
  -- happened and what to do instead. This is the case that used to return "unchanged:
  -- true" while writing nothing at all.
  select c.id into v_root from public.client_coverage c
   where c.tenant_id = v_tenant and c.client_id = p_client
     and c.payer_id = p_payer and c.effective_from = p_effective_from
     and c.supersedes_id is null;
  if v_root is not null then
    raise exception
      'CAREOS_DUPLICATE: coverage with that payer and start date was recorded before and '
      'has since been corrected onto different values — correct the record on file with '
      'app.supersede_client_coverage, or record this one from the date it really starts'
      using errcode = 'P0001';
  end if;

  -- append
  insert into public.client_coverage
    (tenant_id, client_id, payer_id, coverage_order,
     effective_from, effective_to, recorded_by)
  values (v_tenant, p_client, p_payer, p_coverage_order,
          p_effective_from, p_effective_to, auth.uid())
  returning id into v_id;
  -- audit + outbox ride the AFTER INSERT triggers, in this transaction (invariant 7).

  return jsonb_build_object('ok', true, 'coverage_id', v_id, 'unchanged', false);
end $$;

-- app.supersede_client_coverage — correct what is on file, or end it.
--
-- A full restatement, like app.update_payer: the caller sends what the coverage IS now,
-- and the row it replaces survives untouched beside it. There is no `void`, no status that
-- moves and no UPDATE path (invariant 1). Ending coverage is a supersession that carries
-- an `effective_to`; changing the payer is a supersession that carries a different
-- `payer_id`, which is the honest correction for a transcription error and is why the
-- parameter is required rather than derived.
--
-- p_reason precedes p_effective_to only because a defaulted parameter cannot come before a
-- required one; callers use named arguments through PostgREST.
create or replace function app.supersede_client_coverage(
  p_coverage uuid, p_payer uuid, p_coverage_order int,
  p_effective_from date, p_reason text, p_effective_to date default null
) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_tenant uuid := app.current_tenant_id();
  v_client uuid;
  v_head uuid;
  v_next uuid;
  v_head_payer uuid;
  v_head_order int;
  v_head_from date;
  v_head_to date;
  v_id uuid;
  v_payer_active boolean;
begin
  -- gate
  perform app.assert_authorization_manager();

  -- sanity. The reason is raised on first so a human never meets
  -- chk_client_coverage_correction_reason (the 0062 posture: the legible error is for
  -- people, the constraint is for time).
  if p_reason is null or btrim(p_reason) = '' then
    raise exception
      'CAREOS_REASON_REQUIRED: correcting coverage needs a reason'
      using errcode = 'P0001';
  end if;
  if p_coverage_order is null or p_coverage_order < 1 or p_coverage_order > 9 then
    raise exception
      'CAREOS_BAD_ORDER: coverage order must be between 1 and 9 (1 is billed first)'
      using errcode = 'P0001';
  end if;
  if p_effective_from is null then
    raise exception 'CAREOS_BAD_WINDOW: coverage needs a start date'
      using errcode = 'P0001';
  end if;
  if p_effective_to is not null and p_effective_to < p_effective_from then
    raise exception 'CAREOS_BAD_WINDOW: coverage cannot end before it starts'
      using errcode = 'P0001';
  end if;

  -- existence
  select c.client_id into v_client from public.client_coverage c
   where c.id = p_coverage and c.tenant_id = v_tenant;
  if v_client is null then
    raise exception 'CAREOS_NOT_FOUND: coverage' using errcode = 'P0001';
  end if;
  select p.active into v_payer_active from public.payer p
   where p.id = p_payer and p.tenant_id = v_tenant;
  if v_payer_active is null then
    raise exception 'CAREOS_NOT_FOUND: payer' using errcode = 'P0001';
  end if;
  -- The `active` gate is deliberately NOT applied here. It depends on the direction of
  -- travel, and the direction is not known until the head is read — see below.

  -- advisory lock, per client, before the head is read
  perform pg_advisory_xact_lock(hashtextextended('careos_coverage:' || v_client::text, 0));

  -- head of chain: the row nothing supersedes (0049). uq_client_coverage_supersedes makes
  -- the chain linear, so this walk terminates.
  v_head := p_coverage;
  loop
    select n.id into v_next from public.client_coverage n
     where n.supersedes_id = v_head and n.tenant_id = v_tenant;
    exit when v_next is null;
    v_head := v_next;
  end loop;
  if v_head <> p_coverage then
    raise exception
      'CAREOS_STALE_VERSION: this coverage record has already been corrected — re-read '
      'the current one and correct that instead; history is never rewritten'
      using errcode = 'P0001';
  end if;

  select c.payer_id, c.coverage_order, c.effective_from, c.effective_to
    into v_head_payer, v_head_order, v_head_from, v_head_to
    from public.client_coverage c where c.id = v_head
   for update;

  -- ── A RETIRED PAYER FREEZES NEW BUSINESS, NOT THE RECORD ALREADY ON FILE ──────────
  --
  -- `active = false` means "do not start anything new with this payer". Applying it to
  -- every supersession as well — which is what an active check before the head is read
  -- amounts to — makes deactivation a one-way door onto the CLIENT's record: this table
  -- has no UPDATE path by construction (invariant 1), so supersession is the only way to
  -- correct anything on it, and a chain naming a retired payer could then never be ended,
  -- never be re-dated, and never be moved off. An agency that retires a payer it still has
  -- open coverage with — or retires one by a mis-click — would have wrong rows it cannot
  -- fix, and the only exit would be to un-retire the payer, do the edit, and retire it
  -- again, with a window in the middle where the gate is off. Nothing about "we no longer
  -- do business with them" says "and what we already recorded may never be corrected".
  --
  -- So the gate is on the DIRECTION OF TRAVEL. Moving a chain ONTO a retired payer is new
  -- business through the back door and is refused. Correcting or ending a chain that
  -- already names one is the ordinary append-only correction and is allowed. Starting a
  -- fresh chain on a retired payer stays refused in app.record_client_coverage, which is
  -- where "new" is decided.
  --
  -- Deactivation also remains reversible by the desk rather than by a DBA:
  -- app.update_payer sets `active` back to true and the audit event carries the flag that
  -- moved, so a payer that comes back leaves a trail rather than needing a database
  -- session. Both exits exist on purpose; a coordinator needs neither of them to fix a
  -- date on a record that is already wrong.
  if not v_payer_active and p_payer is distinct from v_head_payer then
    raise exception
      'CAREOS_BAD_STATE: that payer is no longer active, so coverage cannot be moved onto '
      'it — a record that already names it can still be corrected or ended'
      using errcode = 'P0001';
  end if;

  -- idempotency as a return value: a re-submitted correction that changes nothing appends
  -- nothing, rather than growing the chain by one row per double-click.
  if v_head_payer = p_payer and v_head_order = p_coverage_order
     and v_head_from = p_effective_from
     and v_head_to is not distinct from p_effective_to then
    return jsonb_build_object('ok', true, 'coverage_id', v_head, 'unchanged', true);
  end if;

  -- append
  insert into public.client_coverage
    (tenant_id, client_id, payer_id, coverage_order, effective_from, effective_to,
     recorded_by, change_reason, supersedes_id)
  values (v_tenant, v_client, p_payer, p_coverage_order, p_effective_from, p_effective_to,
          auth.uid(), btrim(p_reason), v_head)
  returning id into v_id;
  -- audit + outbox ride the AFTER INSERT triggers, in this transaction (invariant 7).

  return jsonb_build_object('ok', true, 'coverage_id', v_id,
                            'supersedes_id', v_head, 'unchanged', false);
end $$;

-- ══ 9 · The read surface — one definition of "current coverage" ══════════════════════
-- SECURITY INVOKER, so the perimeter still applies (the 0018:172 / 0009:127 idiom) and
-- invariant 9 holds structurally: this reads as the caller, under
-- client_coverage_select_scoped, and there is no privileged retrieval path to add. It is
-- deliberately NOT `security definer` — a definer read of a PHI table is the exact shape
-- invariant 9 exists to forbid.
--
-- The date is a parameter rather than `current_date` inline, the D-016 clock-injection
-- idiom: a temporal answer nobody can pin a date to is a temporal answer nobody can test.
--
-- One caveat, stated because it is load-bearing: the anti-join runs under the caller's RLS
-- too, so a chain whose rows were differently visible would resolve wrongly. It cannot be:
-- every row of a chain carries the same `client_id`, and the policy predicate is a
-- function of `client_id` alone, so a reader who can see one row of a chain can see all
-- of them.
create or replace function app.current_client_coverage(
  p_client uuid, p_on date default current_date
) returns table (
  id uuid, client_id uuid, payer_id uuid, coverage_order int,
  effective_from date, effective_to date, recorded_by uuid, created_at timestamptz
)
language sql stable set search_path = public as $$
  select c.id, c.client_id, c.payer_id, c.coverage_order,
         c.effective_from, c.effective_to, c.recorded_by, c.created_at
    from public.client_coverage c
   where c.client_id = p_client
     and not exists (select 1 from public.client_coverage t
                      where t.supersedes_id = c.id)
     and c.effective_from <= p_on
     and (c.effective_to is null or c.effective_to >= p_on)
   order by c.coverage_order, c.created_at desc, c.seq desc;
$$;

-- ══ 10 · Grants — the Lane-B catalog in, everything else out ═════════════════════════
-- Belt-and-suspenders against the default PUBLIC execute grant on new functions
-- (0001/0007), and the paired revoke/grant form every migration since 0011 uses.
-- service_role appears nowhere: none of these is a worker lane, D-034 clause 3 puts no
-- transmission in this layer, and invariant 6 keeps service_role out of every request path.
-- app.assert_payer_classification is an internal validator with no client caller: it is
-- revoked from authenticated as well, the 0027 emit_event_internal posture. The definer
-- RPCs above reach it as the function owner.
revoke all on function app.assert_payer_classification(text, text)
  from public, anon, authenticated;
revoke all on function
  app.assert_authorization_manager(),
  app.record_payer(text, text, text),
  app.update_payer(uuid, int, text, text, text, boolean),
  app.record_client_coverage(uuid, uuid, int, date, date),
  app.supersede_client_coverage(uuid, uuid, int, date, text, date),
  app.current_client_coverage(uuid, date)
from public, anon;
grant execute on function
  app.assert_authorization_manager(),
  app.record_payer(text, text, text),
  app.update_payer(uuid, int, text, text, text, boolean),
  app.record_client_coverage(uuid, uuid, int, date, date),
  app.supersede_client_coverage(uuid, uuid, int, date, text, date),
  app.current_client_coverage(uuid, date)
to authenticated;
