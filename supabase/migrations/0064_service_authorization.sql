-- ST-261 · Migration 0064 — the service authorisation: what a payer granted, in
-- minutes, attested by a named human, drawn down by an append-only ledger.
--
-- This is the highest-value object in the revenue cycle and it contains no dollars.
-- Knowing whether a payer will pay for a visit is a fact a coordinator needs BEFORE
-- scheduling it, not sixty days after delivering it: care is given, a caregiver is
-- paid, and the agency then learns the hour was never going to be reimbursed. That
-- check is the client-side twin of the credential check `app.assert_schedulable`
-- already performs, and it needs no payer connection, no vendor and no BAA. D-034
-- clause 1 puts it here.
--
-- ══ WHAT THIS FILE IS ALLOWED TO DECIDE, AND WHAT IT IS NOT ═══════════════════════════
--
-- ALLOWED: what a payer authorised, for whom, over what span, on whose word, and how
-- much of it has been consumed. All of that is minutes, integers, enums and ids.
--
-- NOT ALLOWED — D-034 clause 1, by CONCEPT and not merely by table name. This file
-- records no cash receipt, no payment, no remittance, no receivable balance or aging,
-- no adjustment against a receivable, no write-off, no general-ledger account, no trial
-- balance and no card or bank credential — and no column, no enum value and no account
-- name that expresses one. There is no rate here, no amount, and no money of any kind:
-- an authorisation is a grant of TIME, and the first place a dollar may appear in this
-- epic is `billing_policy` (ST-268), behind its own story. The refusal is stated by
-- concept because the concept is the boundary: an enum value named `cash` on a ledger
-- table satisfies a table-name refusal and defeats its entire purpose. That single
-- refusal is what keeps doc 01's "never the accounting book of record" non-goal intact.
--   Read `authorization_draw.kind` below with that in mind. Its two values are `draw`
--   and `release`, and the word `adjustment` is absent on purpose — not because a
--   minutes correction is a receivable adjustment, but because the vocabulary of this
--   layer must not drift toward the boundary it is protecting, and because
--   `scripts/spec-drift-gate.sh` rule 5 lists that word among the names whose
--   appearance IS the drift.
--
-- NOT ALLOWED — D-034 clause 2, held open on V10/V17/D-Q16. No Maryland field name, no
-- transaction set, no segment layout, no procedure code, no modifier, no unit definition
-- and no filing window enters this schema, and none does. This has one visible
-- consequence, and it is deliberate: **`service_authorization_line.unit_grain` is open
-- text, not a CHECK-closed vocabulary.** A closed set of unit grains IS a unit
-- definition, and writing one here would be answering V10 from memory inside a
-- migration — the same mistake as seeding `billing_adapter.target='isas'`. The grain is
-- whatever the payer's document says it is, transcribed by a human who read it. What IS
-- closed is `partial_unit_rule`, because how a remainder folds is an arithmetic rule
-- this file must be able to reason about, not a payer's name for a quantity.
--
-- NOT ALLOWED — D-034 clause 3. Nothing leaves the building. No transmission, no vendor,
-- no worker, no new queue, and no `service_role` anywhere in this layer.
--
-- NOT ALLOWED — D-034 condition 7. **No retention behaviour on any table in this file.**
-- `docs/00 §4`'s V14 row records the underlying conflict as UNRULED and names compliance
-- counsel as its owner; the two authorities it puts in tension are reproduced there and
-- are deliberately not restated here as fact, because D-017 is explicit that a regulatory
-- citation is unverified until a named human promotes it. The `-- 6-year COMAR default` comment at
-- `docs/07:1103` is NOT inherited here, and neither is `docs/14:50`'s six-year line.
-- The design also names a gate `V21` alongside V14; **V21 is not recorded in
-- `docs/00 §4` at the time this file was written** — it arrives with the rest of the
-- D-034 condition pack (ST-257). Named here so the gap is visible rather than assumed.
-- The seam is: these tables ship with no sweep, no TTL, no `expires_at` and no delete
-- path of any kind, so whatever V14 and V21 rule can be implemented additively.
--
-- ══ WHY ALL THREE TABLES ARE APPEND-ONLY (invariant 1) ════════════════════════════════
--
-- An amendment is the payer changing what it will pay for. A claim filed last month was
-- filed against the OLD grant, and a surveyor asking "what were you authorised to do on
-- 3 March" must get the answer that was true on 3 March — so both the antecedent and the
-- amendment survive, and the amendment carries `supersedes_id` pointing at what it
-- replaced. This is `service_location_version` (0043), `evv_record` (0049) and
-- `approved_work_segment` (0050) correcting themselves, run again for a payer grant.
-- There is no status that moves, there is no `void`, and there is no revocation flag: a
-- revocation is an append with `kind='revocation'`, conventionally carrying zero-unit
-- lines. CONVENTIONALLY — nothing structural forces those lines to exist, so no reader may
-- depend on them being there. A revocation that carries no lines at all must still read as
-- zero authorised minutes, which is why 0068 resolves a balance from the head of the chain
-- rather than from whichever line row it happens to be handed.
--
-- `kind` and `supersedes_id` are bound to each other by CHECK — a grant supersedes
-- nothing and an amendment or revocation must supersede something — so the label cannot
-- disagree with the chain. The head of a chain is "the row nothing supersedes" (an
-- anti-join), NEVER `supersedes_id is null`, which is the chain's ROOT. `seq` exists for
-- the same reason it does on `approved_work_segment`: `now()` is the transaction
-- timestamp, so a correction that supersedes and re-asserts inside one transaction
-- writes rows with an identical `created_at`, and a tiebreak on `gen_random_uuid()` is
-- not a chain.
--
-- ══ THE HUMAN-ATTESTATION CONTROL, AND A CORRECTION TO HOW IT IS USUALLY DESCRIBED ════
--
-- Invariant 8 says a licensed human disposes. Here that means: **no authorisation enters
-- this system on a machine's word.** Every source except an adapter-backed feed requires
-- `attested_by` and `attested_at`, enforced by `chk_service_authorization_attested`.
--
-- The FK on `attested_by` is NOT what makes this structural, and the corpus has said
-- otherwise more than once. `public.app_user` carries `kind in ('staff','family',
-- 'system')`, and `app.provision_agent` (0035:79-80) inserts a `kind='system'` `app_user`
-- row for **every** agent — a real auth principal with a real row. So an FK to
-- `public.app_user` does not exclude an AI agent; it never did. The technique that works
-- is the one 0035 itself uses on the other side of the same invariant:
-- `app.guard_human_disposer` refuses any `ai_proposal_event` whose actor is not
-- `kind='staff'`, with `CAREOS_HUMAN_REQUIRED`. A CHECK cannot subquery, so the class
-- test must be a trigger. `trg_service_authorization_human_attester` is that trigger,
-- raising the same error code for the same reason.
--
-- Two layers on purpose, the 0050 belt-and-braces posture: the CHECK makes an
-- unattested human-sourced authorisation unrepresentable, and the trigger makes a
-- machine-attested one unrepresentable. Both are asserted in pgTAP. `kind='family'` is
-- refused too — a family member is a human and still not the agency's attester of what
-- a payer granted.
--
-- `created_by` is deliberately NOT class-gated. It is provenance (who wrote the row);
-- `attested_by` is the claim (who says this is what the payer granted). Only the claim
-- needs a person behind it.
--
-- ══ MINUTES, NOT UNITS — THE DIMENSIONAL RULE THAT EXISTS BECAUSE OF A REAL BUG ═══════
--
-- Three separate designs stored `authorized_units int` beside a loose `unit_grain`, and
-- then subtracted approved MINUTES from it. That is dimensionally invalid arithmetic in
-- the one function the entire critical path depends on, and it fails silently: the
-- number goes down, it just goes down by the wrong amount.
--
-- So: authorisations are stored in MINUTES. The payer's unit grain is carried as a
-- human-attested triple ON THE LINE — `unit_grain`, `minutes_per_unit`,
-- `partial_unit_rule` — and `partial_unit_rule` has **no default**, which forces the
-- transcribing human to choose. Whether a 7-minute visit against a 15-minute grain
-- consumes one unit, zero, or a fraction is a payer rule, not an engineering default;
-- whichever an engineer picks silently becomes the product's eligibility decision, wrong
-- in one direction (phantom exhaustion, care held for nothing) or the other
-- (over-scheduling that denies in sixty days). It is data on a row, correctable by
-- supersession, never a constant in a function. The mapping from a given payer's stated
-- unit to that triple is V10 pointed at money and is not answered here.
--
-- `authorized_minutes` is derived at record time and `chk_sal_minutes_are_the_product`
-- binds the derivation — `authorized_minutes = authorized_units * minutes_per_unit` —
-- so a line whose minutes disagree with its own triple cannot be written by any future
-- writer, importer or fixture. This is the same idiom the epic later applies to money
-- with `chk_billable_charge_amount_is_the_product`: state the multiplication as a
-- constraint and a wrong answer stops being representable.
--
-- ══ THERE IS NO STORED BALANCE, ANYWHERE ══════════════════════════════════════════════
--
-- Remaining minutes are a `sum()` over this ledger and never a counter, because a counter
-- can disagree with its own history and a `sum()` cannot. Deltas are SIGNED: a draw is
-- negative, a release is positive, and the sign is bound to `kind` by CHECK so the two
-- cannot disagree. There is no counter column, no cached total and no `remaining_minutes`
-- anywhere in this file. `app.authorization_balance` (0068) reads this ledger; it does not
-- maintain a copy of it.
--
-- WHAT THAT SUM IS TAKEN OVER — and the correction that had to be made here (D1).
-- The obvious reading — `authorized_minutes + sum(minutes_delta)` over ONE LINE ROW — is
-- wrong the moment an amendment exists, and it is wrong in the most expensive direction.
-- An amendment appends a fresh set of lines (see §5), so the head-of-chain line has ZERO
-- draws against it: 600 authorised minutes with 120 already consumed, amended upward to
-- 900, would read as 900 remaining instead of 780. The agency then over-schedules against
-- minutes it has already spent, and `app.detect_authorization_shortfall` never fires —
-- which is exactly the "care given, caregiver paid, hour never reimbursable" failure the
-- opening paragraph of this file says the table exists to prevent.
--
-- So a balance is a property of a GRANT CHAIN AND A SERVICE, not of a row:
--
--   remaining = (the minutes the HEAD version authorises for that service, or zero if the
--                head no longer authorises it at all)
--             + (every signed delta ever drawn against that service anywhere in the chain)
--
-- The chain is the transitive closure of `supersedes_id`, which `uq_service_authorization_
-- supersedes` below keeps linear. The identity of "the same line across versions" is
-- `service_type_id`, which `uq_sal_authorization_service` already makes unique within a
-- version — so no new column, no carry-forward row and no line-level supersession chain is
-- needed, and "remaining" stays a `sum()` that cannot disagree with its own history. The
-- arithmetic is written once, in `app.authorization_balance_internal` (0068 §2), and every
-- reader in the epic goes through it.
--
-- ══ WHAT THIS FILE DOES NOT CREATE, STATED RATHER THAN IMPLIED ════════════════════════
--
--   · **No write path.** Zero INSERT grants to `authenticated` on all three tables. The
--     recording, amending and revoking RPCs land with ST-262, and they carry the invariant-7
--     outbox half (`authorization.recorded` / `.superseded` / `.revoked`) and the 0023
--     Lane-B order. The AUDIT half of invariant 7 is already structural here: an AFTER
--     INSERT trigger on each table emits it, so no future writer can append one of these
--     rows without an audit event, whatever the RPC forgets. Until ST-262 lands these
--     tables are readable and unwritable, which is the correct resting state for a
--     ledger nobody has an approved way to write yet.
--   · **No balance function, no shortfall detector, no readiness gate.** ST-262 and
--     ST-263.
--   · **No role grants.** The two permission keys enter the catalog here because this is
--     the migration that ENFORCES them (the 0011/0050 posture), but per-tenant role
--     grants are the seed's job — `supabase/seeds/zz_verified_visit.sql` and
--     `scripts/repair-tenant-rbac.sql` are where the payroll keys landed. ST-238 found
--     seven permissions in this codebase granted to nobody, so this is named as an
--     obligation of the story that ships the surfaces (ST-264) rather than left silent.
--
-- ══ DEPENDENCY, STATED LOUDLY: THIS FILE DOES NOT APPLY WITHOUT 0063 ══════════════════
--
-- `service_authorization.payer_id` references `public.payer(id)`, and `public.payer`
-- does not exist yet — it is ST-260 / migration 0063, which is itself gated on Q-C
-- (which of `client.payer_type` (0004:22) and `service_type.payer_kind` (0043:260) is
-- authoritative; they are two closed sets that are not mutually mappable, and a third
-- merged superset invented in a migration is not an answer). This file does NOT invent
-- `payer`: doing so would answer Q-C from memory and collide with ST-260. **0063 must be
-- applied before 0064.** Deliberately NOT referenced: `public.client_coverage`. The
-- story's column list is payer, client, span, reference, attestation — an authorisation
-- names the payer directly, and a second unresolved dependency buys nothing here.
--
-- PRECEDENTS COPIED RATHER THAN REINVENTED: the `kind='staff'` disposer trigger and
-- CAREOS_HUMAN_REQUIRED (0035); the attestation CHECK shape of
-- `chk_slv_verified_needs_human` (0043); append-only trigger on ONE line so
-- `scripts/check-matrix.sh` rule 4 can see it, seed-guarded definer audit emitters,
-- select-only grants on a ledger a client could otherwise forge, `seq` as the chain
-- tiebreak, and mandatory reasons living in a column on an AAL2 PHI table rather than in
-- a payload (0050); IDs-and-enums audit payloads (0027, invariant 5); the head-of-chain
-- "the row nothing supersedes" read (0049).
-- @trace: ST-261, D-034 (clause 1; clauses 2 and 3 held open; condition 7), D-020, D-029

-- ══ 1 · Permission catalog ════════════════════════════════════════════════════════════
-- Real config, so it belongs in the migration and not the synthetic seed (0011/0050).
-- Only the two keys the policies below actually enforce. The billing.* keys of D-034's
-- wave 3 are NOT seeded here: a key with no policy behind it is exactly the orphan
-- ST-238 went looking for.
insert into public.permission (key, description) values
  ('authorization.read',   'Read service authorisations and remaining authorised minutes'),
  ('authorization.manage', 'Record, amend and revoke service authorisations')
on conflict (key) do nothing;

-- ══ 2 · Human-attester guard (invariant 8, made structural) ═══════════════════════════
-- A CHECK cannot subquery, so the class test is a trigger — the 0035 technique, because
-- the FK alone does not do the job an FK is usually claimed to do here (see the header).
create or replace function app.guard_authorization_attester() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.attested_by is not null
     and not exists (select 1 from public.app_user u
                      where u.id = new.attested_by and u.kind = 'staff') then
    raise exception
      'CAREOS_HUMAN_REQUIRED: what a payer granted is attested by a member of staff — agents propose, people attest'
      using errcode = 'P0001';
  end if;
  return new;
end $$;
revoke all on function app.guard_authorization_attester() from public;

-- ══ 3 · Audit emitters (definer; ids, enums and integers only — invariant 5) ══════════
-- The seed guard comes first in all three: migrations and synthetic seeding run with no
-- session tenant and must never fork the per-tenant audit chain (0011).
--
-- WHAT IS DELIBERATELY ABSENT FROM THESE PAYLOADS, and why each one:
--   · `authorization_ref` — the payer's identifier for a named person's grant. D-034's
--     field-level egress table marks it present ONLY in the clause-3 artifact and absent
--     from audit, outbox, notification, telemetry and every AI prompt. It is one of the
--     two values the ST-266 canary plants and proves absent, so it must not be here.
--   · `effective_from` / `effective_to` — dates about an identified individual are Safe
--     Harbor identifiers, and the same egress table marks dates ✗ for audit payloads.
--     The window is on the row, under RLS, where a reader who is entitled to it refetches
--     it. IDs travel; content does not.
--   · `change_reason` and `unit_grain` — free text a human typed. `unit_grain` in
--     particular is transcribed off a payer document and is not a closed vocabulary, so
--     it is an unbounded text channel; its lawful home is the column on this PHI-gated,
--     AAL2-read, append-only table. Same posture 0011 took with `schedule_exception.note`,
--     0044 with `change_reason` and 0050 with `approval_note`.
create or replace function app.audit_service_authorization() returns trigger
language plpgsql security definer set search_path = public, audit, extensions as $$
declare v_action text;
begin
  if app.current_tenant_id() is null then
    return null;                                  -- seed / system path: not a user action
  end if;
  v_action := case new.kind
                when 'grant'      then 'authorization.recorded'
                when 'amendment'  then 'authorization.superseded'
                when 'revocation' then 'authorization.revoked'
              end;
  perform app.emit_audit(v_action, 'service_authorization', new.id,
    jsonb_build_object('client_id', new.client_id,       -- id only; never PHI content
                       'payer_id', new.payer_id,
                       'kind', new.kind,
                       'source', new.source,
                       'attested_by', new.attested_by,
                       'supersedes_id', new.supersedes_id));
  return null;                                    -- AFTER trigger: result ignored
end $$;
revoke all on function app.audit_service_authorization() from public;

-- The line's integers ARE the evidence — they are the derivation a surveyor asks to see,
-- they identify nobody on their own, and the row they describe is reachable by id.
create or replace function app.audit_service_authorization_line() returns trigger
language plpgsql security definer set search_path = public, audit, extensions as $$
begin
  if app.current_tenant_id() is null then
    return null;
  end if;
  perform app.emit_audit('authorization.line_recorded',
    'service_authorization_line', new.id,
    jsonb_build_object('authorization_id', new.authorization_id,
                       'service_type_id', new.service_type_id,
                       'minutes_per_unit', new.minutes_per_unit,
                       'partial_unit_rule', new.partial_unit_rule,
                       'authorized_units', new.authorized_units,
                       'authorized_minutes', new.authorized_minutes));
  return null;
end $$;
revoke all on function app.audit_service_authorization_line() from public;

-- Signed minutes and two ids. No dates, no reference, no free text: the whole point of a
-- draw is legible from integers, and the row it describes is reachable by id under RLS.
create or replace function app.audit_authorization_draw() returns trigger
language plpgsql security definer set search_path = public, audit, extensions as $$
begin
  if app.current_tenant_id() is null then
    return null;
  end if;
  perform app.emit_audit(
    case new.kind when 'draw' then 'authorization.drawn'
                  when 'release' then 'authorization.released' end,
    'authorization_draw', new.id,
    jsonb_build_object('authorization_line_id', new.authorization_line_id,
                       'segment_id', new.segment_id,
                       'kind', new.kind,
                       'minutes_delta', new.minutes_delta));
  return null;
end $$;
revoke all on function app.audit_authorization_draw() from public;

-- ══ 4 · service_authorization — the grant ═══════════════════════════ [AO] PHI ════════
-- PHI by content and by linkage at once: "this named person is authorised for this many
-- minutes of care by this payer" is health-plan information about an identified
-- individual. AAL2 (invariant 3).
create table public.service_authorization (                            -- [AO] PHI
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenant(id),
  -- 0063 (ST-260). See the dependency note in the header: this file does not invent it.
  payer_id uuid not null references public.payer(id),
  client_id uuid not null references public.client(id),
  -- The payer's own reference for the grant. NOT NULL and non-blank: a grant nobody can
  -- point at is not a grant, and this is the string a biller reads back to a payer on the
  -- phone. Never enters a payload (see §3).
  authorization_ref text not null,
  effective_from date not null,
  -- NOT NULL, deliberately, and this is a judgement worth naming. An open-ended grant is
  -- not representable here: the transcribing human has a document in front of them with a
  -- span on it, and an unbounded authorisation that should have ended bills care nobody
  -- authorised. If the founder establishes that a real payer issues genuinely open-ended
  -- authorisations, the fix is an explicit boolean plus a nullable column in a later
  -- expand migration — NEVER a sentinel date like 9999-12-31, which is an open-ended
  -- grant wearing a disguise that every date comparison silently believes.
  effective_to date not null,
  kind text not null default 'grant'
    check (kind in ('grant','amendment','revocation')),
  -- Provenance of the record, and the one axis the attestation CHECK below turns on.
  -- `transcribed` and `payer_portal` are both a human reading something and typing it —
  -- different provenance, identical attestation obligation. `adapter_feed` is the D-034
  -- clause-2 seam and is UNREACHABLE today: there is no ingest, no adapter table and no
  -- INSERT grant, and when clause 2 opens the RPC that writes it must first verify an
  -- enabled adapter row. Recorded here as an obligation so the exemption cannot quietly
  -- become a hole.
  source text not null default 'transcribed'
    check (source in ('transcribed','payer_portal','adapter_feed')),
  attested_by uuid references public.app_user(id),
  attested_at timestamptz,
  -- Mandatory on anything that changes an existing grant. Free text, so its lawful home
  -- is this column and not a payload (0044/0050).
  change_reason text,
  supersedes_id uuid references public.service_authorization(id),
  created_by uuid not null references public.app_user(id),
  created_at timestamptz not null default now(),
  -- APPEND ORDER. now() is the transaction timestamp, so a supersede-and-re-record inside
  -- ONE transaction writes rows sharing a created_at and the tiebreak would fall to a
  -- random uuid. Ordering only: never an FK target, never surfaced; the uuid stays the
  -- identity. (0047 / 0050.)
  seq bigint generated always as identity,
  -- D-034 invariant 8, made structural. Everything except the adapter seam needs a named
  -- human AND a time. The trigger below then refuses a human who is not one.
  constraint chk_service_authorization_attested
    check (source = 'adapter_feed'
           or (attested_by is not null and attested_at is not null)),
  -- The label cannot disagree with the chain: a grant supersedes nothing, and an
  -- amendment or a revocation must supersede something. Without this a revocation could
  -- be written as a fresh root and the antecedent would still read as live.
  constraint chk_service_authorization_kind_chain
    check ((supersedes_id is null) = (kind = 'grant')),
  -- A correction supersedes some OTHER row. Self-reference is a cycle of one and would
  -- make the head-of-chain query (the row nothing supersedes) return nothing.
  constraint chk_service_authorization_supersedes_other
    check (supersedes_id is distinct from id),
  -- Changing what a payer granted must say why. A grant needs no reason; it IS the reason.
  constraint chk_service_authorization_change_reason
    check (kind = 'grant' or btrim(coalesce(change_reason, '')) <> ''),
  constraint chk_service_authorization_ref_shape
    check (authorization_ref = btrim(authorization_ref) and authorization_ref <> ''),
  -- An inverted span authorises nothing and would silently match no visit. A one-day
  -- authorisation is legal.
  constraint chk_service_authorization_span check (effective_to >= effective_from)
);
-- The readiness gate's access path: "what authorises this client on this date".
create index idx_service_authorization_client
  on public.service_authorization (tenant_id, client_id, effective_from desc);
create index idx_service_authorization_tenant
  on public.service_authorization (tenant_id, effective_from desc);
-- A biller with a payer on the phone looks the grant up by its reference.
create index idx_service_authorization_ref
  on public.service_authorization (tenant_id, authorization_ref);
-- Chains are walked head-first ("the row nothing supersedes"), which is an anti-join on
-- this column; without an index that is a sequential scan per read.
--
-- UNIQUE, and that is the point rather than a bonus. A chain may not FORK. Two
-- coordinators amending the same grant concurrently would otherwise produce two rows
-- superseding one antecedent, two heads, and no answer at all to "what is authorised
-- now" — and the burn-down in 0068 resolves a balance by walking this chain, so a fork
-- makes a client's remaining minutes ambiguous rather than merely untidy. The advisory
-- lock in the recording RPC (ST-262) is what turns the loser into CAREOS_STALE_VERSION;
-- this index is the layer that still refuses a fork when a future writer forgets the
-- lock. It also makes the chain walk provably terminating. Copied verbatim in shape from
-- uq_client_coverage_supersedes (0063) and uq_billable_charge_supersedes (0067) — every
-- superseding chain in this epic carries the same guard, and this one was the exception.
-- A unique partial index serves the anti-join exactly as the plain one did, so nothing is
-- lost by tightening it.
create unique index uq_service_authorization_supersedes
  on public.service_authorization (supersedes_id)
  where supersedes_id is not null;
-- A CHAIN MAY NOT CROSS A TENANT. `supersedes_id` is an FK to this table and nothing on it
-- says the antecedent belongs to the same agency — which was cosmetic while a balance was a
-- single row's arithmetic, and stopped being cosmetic the moment 0068 made the CHAIN the
-- unit of that arithmetic. A row in tenant B superseding tenant A's grant would put B's
-- draws inside A's sum, and a `kind='revocation'` in B would withdraw A's funding. The
-- composite foreign key is the fix and the idiom is 0067 §2's, one wave later in this same
-- epic: a superset unique constraint (trivially satisfied — `id` is already the primary
-- key) so a two-column reference has something to point at. The single-column FK on the
-- column declaration stays; this one narrows it.
alter table public.service_authorization
  add constraint uq_service_authorization_id_tenant unique (id, tenant_id);
alter table public.service_authorization
  add constraint fk_service_authorization_supersedes_same_tenant
  foreign key (supersedes_id, tenant_id)
  references public.service_authorization (id, tenant_id);
-- One chain per payer reference per client: a second ROOT for a grant that already exists
-- is a duplicate, not an amendment. Amendments carry supersedes_id and so are outside this
-- partial index by construction — which is exactly the `uq_billable_charge_live` idiom
-- D-034 uses one wave later, and it is a root constraint, not a head constraint.
create unique index uq_service_authorization_root
  on public.service_authorization (tenant_id, payer_id, client_id, authorization_ref)
  where supersedes_id is null;

-- One line on purpose (the 0048 note): scripts/check-matrix.sh rule 4 detects append-only
-- tables by matching this exact trigger form, and the manifest must not be able to lie
-- about immutability in either direction.
create trigger trg_service_authorization_ao before update or delete on public.service_authorization
  for each row execute function app.forbid_mutation();
create trigger trg_service_authorization_human_attester before insert
  on public.service_authorization
  for each row execute function app.guard_authorization_attester();
create trigger trg_service_authorization_audit after insert
  on public.service_authorization
  for each row execute function app.audit_service_authorization();

alter table public.service_authorization enable row level security;
alter table public.service_authorization force row level security;

-- Read: the authorisation desk and the billing desk, by permission. Care-team membership
-- is deliberately NOT sufficient — the 0050 reasoning run the other way round: an RN on
-- the case has clinical business with this client, and what a payer will reimburse is not
-- clinical business. D-034 §5.1 grants `authorization.read` to Coordinator, RN, Biller and
-- Owner, so a nurse who needs it holds the key rather than inheriting it from an
-- assignment. PHI ⇒ AAL2 (invariant 3).
create policy service_authorization_select_scoped on public.service_authorization
  for select to authenticated
  using (tenant_id = app.current_tenant_id() and app.is_aal2()
         and (app.has_perm('authorization.read')
              or app.has_perm('authorization.manage')));

grant select on public.service_authorization to authenticated;
  -- no insert/update/delete. Append-only, and stricter than the usual [AO] select+insert:
  -- a client that could insert an authorisation could grant itself hours no payer ever
  -- approved, which under wave 3 becomes money. app.record_service_authorization and its
  -- siblings (ST-262) only.

-- ══ 5 · service_authorization_line — one service, one grain ═════════ [AO] PHI ════════
-- Rows, not a jsonb blob. One authorisation grants several services at different grains,
-- and a blob makes minutes unqueryable by the balance sum and un-CHECKable by the
-- derivation constraint — which are the two things this table exists to make possible.
--
-- Lines do not supersede individually. An amendment appends a NEW authorisation row with
-- a complete fresh set of lines, so a line always belongs to exactly one version of the
-- grant and "what did the March authorisation say" is a single join, not a reconstruction
-- from two independent chains that could disagree.
--
-- THE CONSEQUENCE, STATED HERE BECAUSE IT IS EASY TO MISS AND EXPENSIVE TO GET WRONG:
-- because the lines are fresh, the head-of-chain line has no draws of its own, and the
-- consumption recorded against the antecedent's line is the SAME consumption. A balance is
-- therefore taken over the chain and not over the row (see "THERE IS NO STORED BALANCE" in
-- the header). `service_type_id` is what makes that possible without a new column: it is
-- unique per version by `uq_sal_authorization_service` below, so it is the stable identity
-- of "this service, across every version of this grant".
--
-- A head version may legitimately carry NO line for a service an earlier version did — a
-- revocation (zero-unit lines, or none) and an amendment that drops a service are the same
-- shape. The correct reading of that is ZERO authorised minutes for that service, never
-- "the last version that mentioned it", and 0068 §2 implements exactly that. Nothing here
-- forces a revocation to restate the antecedent's services as zero-unit lines, so the
-- arithmetic must not depend on the convention that it does.
create table public.service_authorization_line (                       -- [AO] PHI
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenant(id),
  authorization_id uuid not null references public.service_authorization(id),
  service_type_id uuid not null references public.service_type(id),
  -- THE ATTESTED TRIPLE. Open text by D-034 clause 2: a closed set of unit grains is a
  -- unit definition, and no unit definition may enter this schema. Whatever the payer's
  -- document calls the quantity, that is what a human types here.
  unit_grain text not null check (btrim(unit_grain) <> ''),
  minutes_per_unit int not null check (minutes_per_unit > 0),
  -- NO DEFAULT, and that is the whole point of this column. How a partial unit folds is a
  -- payer rule; a default would make an engineer's guess the product's silent eligibility
  -- decision on every authorisation nobody thought about. Not choosing is not an option
  -- the schema offers.
  partial_unit_rule text not null check (partial_unit_rule in ('floor','ceil','exact')),
  -- What the payer granted, in the payer's own unit, exactly as written on the document.
  -- Zero is legal and is how a revocation's lines say "nothing remains authorised".
  authorized_units int not null check (authorized_units >= 0),
  -- Derived at record time from the triple. Every consumer reads minutes and only minutes,
  -- so the conversion happens once, here, where a human can see it and correct it.
  authorized_minutes int not null check (authorized_minutes >= 0),
  created_by uuid not null references public.app_user(id),
  created_at timestamptz not null default now(),
  seq bigint generated always as identity,
  -- The derivation, made unrepresentable-if-wrong. A line whose minutes disagree with its
  -- own triple cannot be written by any RPC, importer, fixture or future writer. This is
  -- the minutes twin of chk_billable_charge_amount_is_the_product.
  constraint chk_sal_minutes_are_the_product
    check (authorized_minutes = authorized_units * minutes_per_unit),
  -- One grain per service per version of the grant. Two lines for the same service type
  -- with different grains is not a richer authorisation, it is an unresolvable one.
  constraint uq_sal_authorization_service unique (authorization_id, service_type_id)
);
create index idx_sal_authorization on public.service_authorization_line (authorization_id);
create index idx_sal_tenant_service
  on public.service_authorization_line (tenant_id, service_type_id);

create trigger trg_service_authorization_line_ao before update or delete on public.service_authorization_line
  for each row execute function app.forbid_mutation();
create trigger trg_service_authorization_line_audit after insert
  on public.service_authorization_line
  for each row execute function app.audit_service_authorization_line();

alter table public.service_authorization_line enable row level security;
alter table public.service_authorization_line force row level security;

-- Same readership as the parent, stated directly rather than through an EXISTS join: the
-- parent's scoping is by permission and not by client, so a join would add a plan node and
-- no restriction. PHI ⇒ AAL2.
create policy service_authorization_line_select_scoped on public.service_authorization_line
  for select to authenticated
  using (tenant_id = app.current_tenant_id() and app.is_aal2()
         and (app.has_perm('authorization.read')
              or app.has_perm('authorization.manage')));

grant select on public.service_authorization_line to authenticated;
  -- no insert/update/delete: lines are written by the same definer RPCs as their parent,
  -- in the same transaction, or the grant is half-recorded.

-- ══ 6 · authorization_draw — the signed minute ledger ═══════════════ [AO] PHI ════════
-- Consumption is NEGATIVE, release is POSITIVE, and the sign is bound to `kind` by CHECK
-- so a mislabelled row is unrepresentable. There is no balance column here and there is
-- none anywhere else either: remaining = authorized_minutes + sum(minutes_delta).
--
-- `segment_id` is NOT NULL and it is the strongest claim on this table. Every draw and
-- every release names the approved work segment it is about, and
-- `public.approved_work_segment` has no INSERT grant to `authenticated` at all, refuses
-- self-approval by CHECK, and is append-only (0050 §3) — so consuming an authorisation
-- for work nobody approved requires forging a row on a table with no write grant. That
-- costs one foreign key.
--   The tempting nullable case — "some of this authorisation was consumed before we went
--   live" — is NOT a draw with no segment. It is a smaller `authorized_units` on the
--   transcribed line, which is what the human reading "40 of 100 hours remain" would
--   write anyway, and it keeps the ledger's every row traceable to approved work.
create table public.authorization_draw (                               -- [AO] PHI
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenant(id),
  authorization_line_id uuid not null
    references public.service_authorization_line(id),
  segment_id uuid not null references public.approved_work_segment(id),
  kind text not null check (kind in ('draw','release')),
  -- Signed minutes. Zero is not a correction, it is a row that says nothing, and a ledger
  -- whose entries can say nothing is a ledger that can be padded.
  minutes_delta int not null check (minutes_delta <> 0),
  -- Giving minutes back must say why: minutes reappearing without a reason is the shape
  -- of a padded authorisation. Taking them is explained by the segment it names.
  change_reason text,
  created_by uuid not null references public.app_user(id),
  created_at timestamptz not null default now(),
  seq bigint generated always as identity,
  constraint chk_authorization_draw_sign
    check ((kind = 'draw' and minutes_delta < 0)
           or (kind = 'release' and minutes_delta > 0)),
  constraint chk_authorization_draw_release_reason
    check (kind = 'draw' or btrim(coalesce(change_reason, '')) <> '')
);
-- The balance sum's exact access path: one line, every delta, in append order.
create index idx_authorization_draw_line
  on public.authorization_draw (authorization_line_id, seq);
create index idx_authorization_draw_tenant
  on public.authorization_draw (tenant_id, created_at desc);
-- "What has this approved segment already consumed?" — the question app.derive_charge
-- (ST-269) and every correction path asks before writing.
create index idx_authorization_draw_segment on public.authorization_draw (segment_id);
-- NOT created: a unique index on (line, segment) for draws. A correction legitimately
-- releases and re-draws the same pair, so uniqueness would refuse the ordinary corrected
-- visit. Double-draw prevention is the RPC's job (ST-262), under the advisory lock.

create trigger trg_authorization_draw_ao before update or delete on public.authorization_draw
  for each row execute function app.forbid_mutation();
create trigger trg_authorization_draw_audit after insert
  on public.authorization_draw
  for each row execute function app.audit_authorization_draw();

alter table public.authorization_draw enable row level security;
alter table public.authorization_draw force row level security;

create policy authorization_draw_select_scoped on public.authorization_draw
  for select to authenticated
  using (tenant_id = app.current_tenant_id() and app.is_aal2()
         and (app.has_perm('authorization.read')
              or app.has_perm('authorization.manage')));

grant select on public.authorization_draw to authenticated;
  -- no insert/update/delete: a client that could append a `release` could restore
  -- authorised minutes that were legitimately consumed, which is manufacturing
  -- eligibility. Definer RPCs only (ST-262).
