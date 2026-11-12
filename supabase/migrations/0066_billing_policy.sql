-- ST-267 · Migration 0066 — the bill-rate ladder: what an agency charges, and since when
-- The rate half of the revenue-cycle record D-034 clause 1 puts inside Selmou AI. 0044
-- answered "by whose rules is a visit measured"; this migration answers the narrower and
-- more expensive question "and at what rate is the approved work priced" — a bill rate,
-- the unit shape that rate is quoted in, how a partial unit converts, and the smallest
-- increment worth charging for.
--
-- NUMBERING, RECONCILED IN THE OPEN RATHER THAN LEFT TO BE DISCOVERED. The revenue-cycle
-- plan's own story table schedules this work as ST-268 at migration 0067, with 0066
-- reserved for a Vault column-crypto security story (ST-267), and `0065:144` was written
-- against that expectation — it names the reserved `no_rate` gap as needing
-- "public.billing_policy (ST-268, mig 0067)". The tree disagrees with the plan: 0063 was
-- never written, 0064 and 0065 landed, and 0066 is the next free slot, which is the number
-- this story was issued under. The file is placed at 0066 because that is where it applies
-- cleanly. IF THE INTEGRATOR PREFERS THE PLAN'S NUMBERING, this is a rename of two files
-- plus the matrix line and nothing else — nothing here depends on its own number. Either
-- way `0065:144` needs its parenthetical corrected, and one of ST-267 / ST-268 needs to
-- stop naming two different pieces of work.
--
-- WHAT THIS FILE IS ALLOWED TO DECIDE, AND WHAT IT IS NOT (invariant 13, the 0050
-- register). Every number here is a policy constant a human authored on a row, resolved
-- by a deterministic ladder, and stamped with the instant it took effect. No model
-- participates and none ever may: a payer audit is answered with a multiplication a
-- biller can reproduce on paper against a rate row with an author and a date on it, not
-- with a probability. This file computes no amount at all — it stores the multiplicand.
--
-- WHAT THIS FILE MAY NOT CONTAIN, BY CONCEPT AND NOT MERELY BY NAME (D-034 clause 1).
-- Selmou AI records no cash receipt, no payment, no remittance, no receivable balance or
-- aging, no adjustment against a receivable, no write-off, no general-ledger account, no
-- trial balance and no card or bank credential — and no column, no enum value and no
-- account name that expresses one. Grep this file: there is no such column and no such
-- enum value. That single refusal is the whole of what keeps "never the accounting book
-- of record" true, and it is stated by concept because an enum value named `cash` on a
-- ledger table satisfies a table-name refusal and defeats its entire purpose.
--
-- WHAT THIS FILE MAY NOT CONTAIN, BECAUSE THE QUESTION IS STILL OPEN (D-034 clause 2,
-- gated V10/V17). No Maryland field name, no transaction set, no segment layout, no
-- procedure code, no modifier, no payer's unit definition and no filing window appears
-- here — not in a column, not in a CHECK, not in a default, not in the seed, not in the
-- pgTAP fixtures. `unit_grain` is a LABEL a human types for their own reading;
-- `minutes_per_unit` is the arithmetic; neither is seeded with any payer's rule, and no
-- constraint maps one to the other, because writing that mapping would be answering V10
-- from memory inside a migration. `0064:37-42` made the same call on the authorisation
-- line and for the same reason: the grain is open text a human transcribes, and only the
-- remainder rule is closed, because how a remainder folds is arithmetic rather than a
-- payer's vocabulary.
--
-- NOTHING LEAVES THE BUILDING (D-034 clause 3). No transmission, no vendor, no worker,
-- no new queue, no `service_role` anywhere in this layer. The only egress this file
-- creates is one outbox `domain_event` carrying a scope and a version number.
--
-- NO RETENTION BEHAVIOUR (D-034 condition 7). V14 — COMAR five years against
-- Health-General seven — is unruled, so this table ships the seam and implements
-- nothing: no `retention_until`, no `legal_hold`, no registration in any sweep. The
-- `-- 6-year COMAR default` comment at `docs/07:1103` is NOT inherited, and no COMAR
-- provision is cited here from memory (D-017; docs/02 is absent, V13).
--
-- APPEND-ONLY, on purpose (invariant 1, the D-014 binding precedent, and the same
-- argument 0044 makes about a yardstick). A rate is a rule an agency set at a moment
-- that a specific piece of work was measured against. Editing it in place would silently
-- restate the price of every hour ever billed under it, so a charge computed in March
-- could not be re-derived in June and "arithmetic a caregiver could reproduce on paper"
-- becomes unreproducible on its first birthday. Each change appends a new version
-- carrying supersedes_id; the charge binds `policy_id` + `policy_version_no` so history
-- keeps pointing at what it always pointed at.
--
-- THE ARITHMETIC THIS FILE FEEDS, STATED HERE BECAUSE THE RATE LIVES HERE. A later
-- migration computes `amount = round(units * rate, 2)`, rounded HALF AWAY FROM ZERO, and
-- makes any other value unrepresentable with a CHECK. That CHECK belongs to
-- `billable_charge`, not to this table — this file owns no amount. Two things must stay
-- true of it and are recorded now rather than rediscovered: money is `numeric(12,2)`
-- (`docs/07 §1.2`) and the whole computation stays in `numeric`, because Postgres
-- `round(double precision)` is banker's rounding and would quietly disagree with the
-- constraint; and `numeric` crosses the wire as a decimal STRING, which the display layer
-- never passes to Number(), never sums, never multiplies and never rounds.
--
-- Resolution is the 0044 five-rung specificity ladder — client → service_type →
-- payer_kind → program → tenant — folded field by field, with the tenant row as the
-- mandatory floor. Same names, same shapes, same semantics, so an engineer who knows
-- app.resolve_visit_policy knows this one.
--
-- WHERE THIS FILE DELIBERATELY STOPS COPYING 0044, AND WHY (all four are money, and none
-- of them changes the ratified ladder — they change what a WRITE is allowed to leave
-- unsaid, and who a READ is allowed to answer). The reasoning for each sits at its code
-- site so it cannot drift from the code: DN-0066f, the resolver fails CLOSED for a
-- principal with no session tenant, because unlike 0044 it has no system caller and
-- app.current_tenant_id() is null for exactly the separated principals a rate must be
-- shut to. DN-0066g, the unit LABEL and the minutes DIVISOR move as one statement.
-- DN-0066h, `minimum_billable_minutes` is refused rather than stored, because nothing
-- applies it. DN-0066b′, a `program` rate is refused rather than stored inert, because a
-- price nobody can resolve still reads as configured. DN-0066i, a new narrower scope
-- states its own rate and unit — it never inherits a price nobody authored.
--
-- Five further notes are surfaced here rather than discovered later:
--
--   DN-0066a · Every setting column is NOT NULL with a default, so a narrower row can
--     never be "unset" in a field and the read-time fold is in practice "the most
--     specific applicable row wins". The coalesce chain is still written out because it
--     is what makes the tenant row a genuine FLOOR and what keeps the resolver correct
--     if a field ever becomes nullable. The real inheritance happens at WRITE time:
--     app.upsert_billing_policy merges the caller's delta over the current row for that
--     scope, or — when a scope is authored for the first time — over the tenant floor,
--     so raising one service type's rate cannot silently reset its unit shape to the
--     column default. (0044's DN-0044a, verbatim in reasoning.) WITH ONE EXCEPTION THIS
--     FILE ADDS: the two fields that ARE the price — bill_rate, and the unit it is
--     quoted in — are never inherited into a brand-new scope, because that scope
--     outranks everything beneath it (DN-0066i). What a new scope still inherits from
--     the floor is the remainder rule, which is arithmetic rather than a figure.
--
--   DN-0066b · `program` is in the scope CHECK because the ladder is pinned, but no
--     program entity exists in the corpus, so the resolver has nothing to join a client
--     to a program with and a program row could never become a candidate. 0044 stores
--     such a row inert; THIS FILE REFUSES TO AUTHOR ONE (DN-0066b′, at the write path),
--     because what would sit there unread is a price. When a program table lands, the
--     rung is one union branch in app.billing_policy_chain and the refusal is deleted —
--     not a migration of stored policy.
--
--   DN-0066c · THE FLOOR SHIPS AT 0.00, AND 0.00 IS NOT A PRICE — IT IS THE ABSENCE OF
--     ONE. Every other setting in this file has a defensible engineering default; a bill
--     rate does not, because any non-zero number would be an invented figure that works
--     quietly and wrongly (the D-017 posture: an invented number is labelled as one, and
--     this one is labelled by being zero). Two alternatives were considered and
--     rejected. A NULLable rate would let the fold distinguish "unset" from "deliberately
--     zero", but it breaks the floor's guarantee that every field has a value and pushes
--     the failure downstream into a nullable read. Seeding a rate per service type would
--     make every charge's `basis` report that the service_type rung fired when in fact
--     nobody ever set a rate there, destroying the one field whose job is to say which
--     rung fired. So exactly one row is seeded per tenant, at the tenant rung, at 0.00.
--     THE OBLIGATION THIS HANDS FORWARD, NAMED SO IT IS NOT LOST, AND NOW WITH ITS EXACT
--     MECHANISM: `app.billing_readiness` already reserves the gap code `no_rate` and
--     records that it "needs public.billing_policy" and "lands by re-issuing this function
--     from that migration, which bumps gate_version" (`0065:144-145`). THIS FILE DOES NOT
--     RE-ISSUE IT — that is a drop-and-recreate of another story's function under D-029
--     and belongs to whoever owns the gate. Until it happens the table exists and the gap
--     is still reserved, so a zero rate resolves silently. A charge derivation that lands
--     before `no_rate` does would bill 0.00 without complaint, and that would be this
--     table's failure to have said so, not the gate's.
--
--   DN-0066d · THE READ GATE IS `billing.amounts`, WHICH IS THE ONE DELIBERATE DIVERGENCE
--     FROM 0044. A visit policy is readable by any tenant member at AAL1 because a
--     caregiver on a porch needs their own grace period. A bill rate is the agency's
--     negotiated commercial term: the ratified permission split separates `billing.read`
--     (readiness, holds, charges, batches — and not rates or amounts) from
--     `billing.amounts` precisely so a coordinator clearing a hold does not thereby learn
--     what the agency negotiated. So the SELECT policy predicates on
--     app.has_perm('billing.amounts'), and app.resolve_billing_policy carries the same
--     gate inside — a definer resolver without one would hand back through a function
--     exactly what the policy withholds from the table.
--     NO AAL2 ON READ, argued rather than defaulted: this row class names no client, no
--     caregiver and no coordinate, so it is not PHI, and the precedent is stated in words
--     at `0018:88` — "Deliberately no app.is_aal2() — this row class contains no PHI".
--     AAL2 is not a general hardening dial; attaching it where there is no PHI trains
--     people to read it as noise. The WRITE takes AAL2 anyway, for the 0044 reason:
--     authoring what the agency charges is the strongest administrative act in this
--     layer, and every other Lane-B writer in the corpus gates the same way.
--
--   DN-0066e · `p_at` IS THE DATE THE WORK WAS DONE, NOT now(). 0044 resolves at now()
--     because the rule governing a clock event is the rule in force when it happens. A
--     charge is the opposite: the rate that governs is the rate in force on the service
--     date, resolved possibly weeks later. The default of now() exists for the settings
--     surface asking "what applies today"; a charge derivation must always pass the work
--     date. For the same reason there is deliberately NO app.billing_policy_for(visit)
--     twin of app.visit_policy_for: a visit-keyed helper defaulting to now() is a trap
--     that would price late-billed work at today's rate, and the story that derives
--     charges should be made to name its instant.
--
-- Precedents copied rather than reinvented: the D-034 clause-1 refusal register and the
-- open-grain/closed-remainder split from its sibling `0064_service_authorization.sql`
-- (which states outright that "the first place a dollar may appear in this epic is
-- `billing_policy`"); the whole 0044 ladder (table shape,
-- `unique nulls not distinct`, scope CHECKs, chain + resolve + upsert, write-time
-- inheritance, idempotency as a RETURN VALUE); the seed-guarded definer audit trigger
-- (0011); IDs-and-enums outbox payloads (0027); the idempotent `select app.<seed>(t.id)
-- from public.tenant t` seeder (0038); the argued no-AAL2 exception for a non-PHI row
-- class (0018).
-- @trace: ST-267, D-014, D-017, D-024, D-027, D-034, docs/07 §1.2

-- ── Permission catalog (real config, so it belongs in the migration and not the
--    synthetic seed — the 0011/0044 precedent; per-tenant role grants are wired in the
--    seed / 0031). Exactly ONE key is added here, because exactly one is needed to read
--    and author a rate. `billing.read`, `billing.manage` and `billing.submit` belong to
--    the stories that need them; `billing.submit` in particular is granted to no role by
--    design and this file must not be the place it quietly appears. ─────────────────────
insert into public.permission (key, description) values
  ('billing.amounts', 'Read and author bill rates and the unit shape they are quoted in')
on conflict (key) do nothing;

-- ── Audit trigger (definer; IDs, enums and the unit shape only — invariant 5) ─────────
-- Append-only ⇒ INSERT is the only event there is. Seed guard first: migrations and
-- synthetic seeding run with no session tenant and must never fork the audit chain (0011).
--
-- TWO THINGS ARE DELIBERATELY ABSENT FROM THE PAYLOAD.
--   change_reason is staff free text and stays out, the 0011/0043/0044 posture — its
--     lawful home is the column on this row.
--   bill_rate stays out too, and this one is a judgement worth stating. The ledger's job
--     here is "which scope moved to which version superseding which row", which is the
--     question a surveyor actually asks. The rate itself lives on the row behind
--     `billing.amounts`, and the provenance path for "what rate was applied to this
--     charge" is the charge's own snapshot (policy_id + policy_version_no +
--     resolved_rate), not this event. Putting the negotiated figure in an audit payload
--     would push it into every future audit-trail surface, whose read gate is a different
--     permission from the one that protects the rate — so nothing is lost by omitting it
--     and a confidentiality split is kept honest.
--   unit_grain is absent too, and that is 0064's call rather than a new one: it is free
--     text a human typed off a payer document, "not a closed vocabulary, so it is an
--     unbounded text channel" (`0064:221-225`), and its lawful home is the column. The
--     CLOSED half of the unit shape — minutes_per_unit, unit_rounding and the minimum —
--     IS included, exactly as `app.audit_service_authorization_line` includes
--     minutes_per_unit and partial_unit_rule, so "why did the units change in March" stays
--     answerable from the ledger without opening a text channel into it.
create or replace function app.audit_billing_policy() returns trigger
language plpgsql security definer set search_path = public, audit, extensions as $$
begin
  if app.current_tenant_id() is null then
    return null;                                  -- seed / system path: not a user action
  end if;
  perform app.emit_audit('billing_policy.version_created', 'billing_policy', new.id,
    jsonb_build_object('scope_kind', new.scope_kind,
                       'scope_id', new.scope_id,
                       'scope_value', new.scope_value,
                       'version_no', new.version_no,
                       'supersedes_id', new.supersedes_id,
                       'minutes_per_unit', new.minutes_per_unit,
                       'unit_rounding', new.unit_rounding,
                       'minimum_billable_minutes', new.minimum_billable_minutes));
  return null;                                    -- AFTER trigger: result ignored
end $$;
revoke all on function app.audit_billing_policy() from public;

-- ═══ billing_policy — the rate a piece of work is priced at ══════════════ [AO] CFG
create table public.billing_policy (                                     -- [AO] CFG
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenant(id),
  -- Scope identity, identical in shape to visit_policy (0044). scope_id is the
  -- client/service_type/program row the rate attaches to; scope_value carries the
  -- payer_kind literal.
  --
  -- THE PAYER RUNG READS `service_type.payer_kind` AND NOT A `payer` ROW, DELIBERATELY.
  -- Which of client.payer_type and service_type.payer_kind is authoritative is an open
  -- ratification question, and the two are closed sets that are not mutually mappable. A
  -- rate ladder is not the place that gets answered, so this file takes the same source
  -- 0044 already takes and stays out of it: payer_kind is a property of the SERVICE,
  -- because one client can have a Medicaid personal-care hour and a private-pay
  -- companion hour on the same day. When the payer entity lands, a payer rung is one
  -- more union branch here — not a migration of stored rates.
  scope_kind text not null check (scope_kind in
    ('tenant','program','payer_kind','service_type','client')),
  scope_id uuid,                                  -- NULL for tenant / payer_kind scopes
  scope_value text,                               -- payer_kind literal, else NULL
  version_no int not null,                        -- server-assigned by the RPC, 1-based
  -- A version may be scheduled ahead ("the new rate starts on the first"): it simply is
  -- not a resolution candidate until effective_from arrives. Superseded versions are
  -- never closed off with an UPDATE — they cannot be — so resolution takes the highest
  -- version_no among the rows actually in force at the instant asked about.
  effective_from timestamptz not null default now(),
  effective_until timestamptz,
  -- ── the rate ──
  -- 0.00 is the seeded floor and means "nobody has set this yet" (DN-0066c). There is no
  -- upper bound because a bill rate has no defensible ceiling the way a geofence radius
  -- has a physical one; numeric(12,2) is the only limit, and it is the ratified money
  -- type (docs/07 §1.2).
  bill_rate numeric(12,2) not null default 0.00,
  -- ── the unit shape the rate is quoted in ──
  -- unit_grain is the human's LABEL. minutes_per_unit is the arithmetic. unit_rounding
  -- says what happens to a partial unit; its vocabulary is deliberately the same closed
  -- set the authorisation line's partial_unit_rule uses, because they are the same
  -- question asked on two rows and two vocabularies would guarantee a mismatch.
  unit_grain text not null default 'hour',
  minutes_per_unit int not null default 60,
  unit_rounding text not null default 'exact'
    check (unit_rounding in ('floor','ceil','exact')),
  minimum_billable_minutes int not null default 0,
  supersedes_id uuid references public.billing_policy(id),
  change_reason text,
  created_by uuid not null references public.app_user(id),
  created_at timestamptz not null default now(),
  -- NULLS NOT DISTINCT is load-bearing, not decoration: scope_id and scope_value are
  -- NULL for every tenant-scope row, and under default NULL semantics a unique
  -- constraint would treat each of them as distinct — i.e. it would enforce nothing at
  -- all on exactly the scope that matters most, the mandatory floor.
  constraint uq_billing_policy_scope_version unique nulls not distinct
    (tenant_id, scope_kind, scope_id, scope_value, version_no),
  -- Scope shape, enforced at the constraint layer so a direct INSERT (seeds, fixtures, a
  -- future importer) cannot create a row the resolver can never match.
  constraint chk_billing_policy_scope_id
    check ((scope_id is null) = (scope_kind in ('tenant','payer_kind'))),
  constraint chk_billing_policy_scope_value
    check (case when scope_kind = 'payer_kind'
                then scope_value in ('medicaid','medicare','private','waiver','other')
                else scope_value is null end),
  constraint chk_billing_policy_effective_window
    check (effective_until is null or effective_until > effective_from),
  -- A negative rate is not a discount, it is a data-entry accident — and under D-034
  -- there is no credit, no adjustment and no write-off for it to mean instead. A
  -- correction is a new version; a reversal is a later story's zero-amount charge.
  constraint chk_billing_policy_bill_rate check (bill_rate >= 0),
  -- A zero-minute unit would make the units division undefined in the one function the
  -- whole critical path depends on. A blank grain label is a transcription that lost the
  -- thing it was recording.
  constraint chk_billing_policy_unit_shape check (
    minutes_per_unit > 0 and minimum_billable_minutes >= 0
    and btrim(unit_grain) <> '')
);
create index idx_billing_policy_tenant on public.billing_policy (tenant_id);
-- No separate resolver index: uq_billing_policy_scope_version already indexes
-- (tenant_id, scope_kind, scope_id, scope_value, version_no), which is exactly the
-- chain query's access path — and a partial "still in force" index is impossible anyway,
-- because the predicate would have to call now() (not IMMUTABLE).

create trigger trg_billing_policy_ao before update or delete on public.billing_policy
  for each row execute function app.forbid_mutation();
create trigger trg_billing_policy_audit after insert on public.billing_policy
  for each row execute function app.audit_billing_policy();

alter table public.billing_policy enable row level security;
alter table public.billing_policy force row level security;

-- Read: tenant members holding billing.amounts, at AAL1 (DN-0066d — this row class
-- carries no PHI, and the confidentiality that matters here is commercial, which is what
-- the permission is for). app.current_tenant_id() already fails closed for a suspended
-- tenant or a separated principal (0022).
create policy billing_policy_select_amounts on public.billing_policy
  for select to authenticated
  using (tenant_id = app.current_tenant_id() and app.has_perm('billing.amounts'));

grant select on public.billing_policy to authenticated;  -- no update/delete: append-only
-- No INSERT grant either: version_no assignment, scope inheritance and the supersedes
-- chain are invariants a direct write could violate — the RPC below is the only way in.

-- ═══ The tenant floor, from one source of truth ═══════════════════════════════════════
-- Every column above already carries its default, so this seeder inserts ONLY the
-- identity columns and lets the DDL supply the values. There is exactly one place the
-- zero rate lives, and it is the table definition.
--
-- Idempotent (the 0038 `select app.<seed>(t.id) from public.tenant t` pattern): a tenant
-- that already has a tenant-scope row is left alone, so this is safe from a migration,
-- from the synthetic seed system, and from the bootstrap branch of the RPC below.
--
-- TWO ENTRY POINTS, ONE SOURCE — and the second one is owed, exactly as 0044 recorded it:
-- this migration seeds the tenants that exist WHEN IT RUNS, which covers hosted. Local
-- and preview run seeds AFTER migrations, so the Meadowbrook universe's tenants are
-- created later and need `select app.seed_billing_policy(t.id) from public.tenant t;` in
-- supabase/seeds/. Until that line lands, a synthetic tenant raises CAREOS_RATE_MISSING
-- at its first resolution — loudly, which is the intended failure. A real agency is never
-- stuck: the first save on the billing-rules surface takes the bootstrap branch below.
--
-- created_by is NOT NULL and FKs a real principal, which is correct (a rate is authored
-- by somebody) and awkward at seed time. Resolution order: the caller's actor if it
-- belongs to the tenant, else the tenant's system principal (0035 agent identity), else
-- its earliest active member. A tenant with no principals at all is skipped and returns 0
-- rather than inventing an author — visible as CAREOS_RATE_MISSING at the first
-- resolution, which is a far better failure than a fabricated attribution.
create or replace function app.seed_billing_policy(p_tenant uuid, p_actor uuid default null)
returns int
language plpgsql security definer set search_path = public as $$
declare
  v_actor uuid := p_actor;
  v_count int;
begin
  if exists (select 1 from public.billing_policy bp
              where bp.tenant_id = p_tenant and bp.scope_kind = 'tenant') then
    return 0;                                     -- the floor is already laid
  end if;
  if v_actor is null or not exists (select 1 from public.app_user u
                                     where u.id = v_actor and u.tenant_id = p_tenant) then
    select u.id into v_actor
      from public.app_user u
     where u.tenant_id = p_tenant and u.status = 'active'
     order by (u.kind <> 'system'), u.created_at, u.id
     limit 1;
  end if;
  if v_actor is null then
    return 0;                                     -- no principal to attribute it to
  end if;
  insert into public.billing_policy
    (tenant_id, scope_kind, version_no, created_by, change_reason)
  values (p_tenant, 'tenant', 1, v_actor,
          'Agency billing defaults established. The rate is 0.00 until somebody sets it.');
  get diagnostics v_count = row_count;
  return v_count;
end $$;
revoke all on function app.seed_billing_policy(uuid, uuid) from public, anon, authenticated;

select app.seed_billing_policy(t.id) from public.tenant t;

-- ═══ Resolution — deterministic, stable, and explainable ══════════════════════════════

-- The candidate ladder: at most one row per rung, each the highest version actually in
-- force at p_at. Internal plumbing — the resolver below is the only caller, so it carries
-- no grants at all (the 0027 emit_event_internal posture, and 0044's for the same
-- function). The `program` rung is absent by construction (DN-0066b).
create or replace function app.billing_policy_chain(
  p_tenant uuid, p_client uuid, p_service_type uuid, p_at timestamptz
) returns setof public.billing_policy
language sql stable security definer set search_path = public as $$
  with scope as (
    select 'client'::text as scope_kind, p_client as scope_id, null::text as scope_value
    union all
    select 'service_type', p_service_type, null::text
     where p_service_type is not null
    union all
    select 'payer_kind', null::uuid, st.payer_kind
      from public.service_type st
     where st.id = p_service_type and st.tenant_id = p_tenant
    union all
    select 'tenant', null::uuid, null::text
  )
  -- DISTINCT ON treats NULL scope keys as equal, which is exactly the grouping wanted:
  -- one winner per rung. The window filter runs first, so a version that has been
  -- superseded by a scheduled-ahead one still governs until that one starts.
  select distinct on (bp.scope_kind, bp.scope_id, bp.scope_value) bp.*
    from scope s
    join public.billing_policy bp
      on bp.tenant_id = p_tenant
     and bp.scope_kind = s.scope_kind
     and bp.scope_id is not distinct from s.scope_id
     and bp.scope_value is not distinct from s.scope_value
   where bp.effective_from <= p_at
     and (bp.effective_until is null or bp.effective_until > p_at)
   order by bp.scope_kind, bp.scope_id, bp.scope_value,
            bp.version_no desc, bp.created_at desc
$$;
revoke all on function app.billing_policy_chain(uuid, uuid, uuid, timestamptz)
  from public, anon, authenticated;

-- app.resolve_billing_policy — fold the ladder into one row.
--
-- The fold: the most specific rung seeds the result (identity AND values), then each less
-- specific rung fills anything still null. With the NOT NULL DDL nothing is ever null, so
-- this is "most specific wins" with a structural safety net (DN-0066a) — and the tenant
-- rung is a hard requirement, not a fallback of last resort: without it there is no
-- guarantee every field has a value, so its absence is an error, not a degraded answer.
--
-- The returned composite carries the WINNING RUNG'S IDENTITY (id, version_no, scope_kind,
-- scope_id, scope_value) as well as its values, which is what lets a later charge record
-- policy_id, policy_version_no and a `basis` naming which rung fired, and re-derive
-- identically after a newer version lands.
--
-- p_at is the instant the work happened, not the instant the biller pressed the button
-- (DN-0066e).
--
-- Tenancy: the tenant comes from the client row, and when there IS a session principal it
-- must match. The permission gate is inside rather than on the grant, because a definer
-- function without it would return through a function exactly what the SELECT policy
-- withholds from the table (DN-0066d).
create or replace function app.resolve_billing_policy(
  p_client uuid, p_service_type uuid default null, p_at timestamptz default now()
) returns public.billing_policy
language plpgsql stable security definer set search_path = public as $$
declare
  v_tenant uuid;
  v_session uuid := app.current_tenant_id();
  v_out public.billing_policy;
  r public.billing_policy;
  v_floor boolean := false;
begin
  -- DN-0066f · THIS RESOLVER FAILS CLOSED, WHICH IS THE ONE PLACE IT DIVERGES FROM 0044'S
  -- CONTROL FLOW. 0044 tolerates a null session (`v_session is not null and ...`) because
  -- it genuinely has system callers: the 0047 exception sweeps iterate every tenant's
  -- visits from cron with no principal, and app.visit_policy_for must answer them. This
  -- function has no such caller and may never acquire one — `select app.resolve_billing_
  -- policy` appears twice in 0067 and both are inside user RPCs that have already gated
  -- on AAL2 and a permission. Copying 0044's tolerance without copying 0044's caller
  -- inverted the gate: app.current_tenant_id() is deliberately NULL for a SEPARATED
  -- principal, a member of a suspended tenant and a disabled agent identity (0022), so
  -- the tolerant form handed the agency's negotiated rate — in any tenant, for any client
  -- id — to exactly the principals the perimeter exists to shut out, while refusing a
  -- serving admin of another tenant. A money resolver that answers a stranger and refuses
  -- a member is not a degraded answer, it is the wrong one.
  if v_session is null then
    raise exception
      'CAREOS_NO_TENANT_CONTEXT: a bill rate can only be read by an active principal of '
      'the agency that owns the client'
      using errcode = 'P0001';
  end if;
  if not app.has_perm('billing.amounts') then
    raise exception 'CAREOS_FORBIDDEN: billing.amounts is required to read a rate'
      using errcode = '42501';
  end if;

  -- CAREOS_NOT_FOUND rather than CAREOS_FORBIDDEN for the cross-tenant case, deliberately:
  -- a refusal that distinguished "not yours" from "does not exist" would confirm another
  -- agency's client to somebody holding nothing but a uuid.
  select c.tenant_id into v_tenant from public.client c where c.id = p_client;
  if v_tenant is null or v_session <> v_tenant then
    raise exception 'CAREOS_NOT_FOUND: client' using errcode = 'P0001';
  end if;

  for r in
    select c.* from app.billing_policy_chain(v_tenant, p_client, p_service_type, p_at) c
     -- The specificity ladder, stated where a reader looks for it.
     order by case c.scope_kind
                when 'client'       then 1
                when 'service_type' then 2
                when 'payer_kind'   then 3
                when 'program'      then 4
                else                     5 end
  loop
    if v_out.id is null then
      v_out := r;                                 -- the head: whose rate this is
    else
      v_out.bill_rate :=
        coalesce(v_out.bill_rate, r.bill_rate);
      v_out.unit_grain :=
        coalesce(v_out.unit_grain, r.unit_grain);
      v_out.minutes_per_unit :=
        coalesce(v_out.minutes_per_unit, r.minutes_per_unit);
      v_out.unit_rounding :=
        coalesce(v_out.unit_rounding, r.unit_rounding);
      v_out.minimum_billable_minutes :=
        coalesce(v_out.minimum_billable_minutes, r.minimum_billable_minutes);
    end if;
    v_floor := v_floor or r.scope_kind = 'tenant';
  end loop;

  if not v_floor then
    raise exception
      'CAREOS_RATE_MISSING: this agency has no billing rules — set the defaults first'
      using errcode = 'P0001';
  end if;
  return v_out;
end $$;

revoke all on function app.resolve_billing_policy(uuid, uuid, timestamptz)
  from public, anon;
grant execute on function app.resolve_billing_policy(uuid, uuid, timestamptz)
  to authenticated;

-- ═══ Lane-B write path — the only way into a rate ═════════════════════════════════════
-- app.upsert_billing_policy — "upsert" in the 0044 sense: the caller states the scope and
-- the fields they want changed, and the engine APPENDS the next version of that scope.
-- Nothing is ever edited (invariant 1).
--
-- p_settings is a partial delta merged over a base (DN-0066a):
--   * the current version of this exact scope, when one exists — so changing the rate
--     leaves the unit shape exactly where the last author put it; or
--   * the tenant floor, when this scope is being authored for the first time — so a new
--     service-type rate inherits the agency's unit shape instead of the column defaults;
--     or
--   * for the tenant scope itself with no floor yet, app.seed_billing_policy lays version
--     1 at 0.00 first and this call becomes version 2. The ledger then reads "defaults
--     established, then priced", which is what happened.
-- 'effective_from' / 'effective_until' are accepted so a rate change can be scheduled
-- ahead or time-boxed; effective_from defaults to now() and effective_until is never
-- inherited (a new version is open-ended unless the author says otherwise).
--
-- AAL2 is required even though the row is not PHI (DN-0066d): this write sets what the
-- agency charges for care, which is the strongest administrative act in this layer, and
-- every other Lane-B writer in the corpus gates the same way.
create or replace function app.upsert_billing_policy(
  p_scope_kind text, p_scope_id uuid, p_scope_value text,
  p_settings jsonb, p_reason text
) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_tenant uuid := app.current_tenant_id();
  v_allowed text[] := array[
    'bill_rate','unit_grain','minutes_per_unit','unit_rounding',
    'minimum_billable_minutes','effective_from','effective_until'];
  v_unknown text;
  v_base public.billing_policy;
  v_new public.billing_policy;
  v_same_scope boolean := false;
  v_scheduled boolean := coalesce(p_settings ? 'effective_from', false);
  v_ignored text[] := array['id','tenant_id','scope_kind','scope_id','scope_value',
                            'version_no','effective_from','supersedes_id',
                            'change_reason','created_by','created_at'];
  v_id uuid;
  v_version int;
begin
  -- ── Gate (invariant 3 + the ratified permission split) ─────────────────────────────
  if not app.is_aal2() then
    raise exception
      'CAREOS_AAL2_REQUIRED: a verified session is required to change billing rules'
      using errcode = '42501';
  end if;
  if not app.has_perm('billing.amounts') then
    raise exception 'CAREOS_FORBIDDEN: billing.amounts is required'
      using errcode = '42501';
  end if;

  -- ── Input sanity ───────────────────────────────────────────────────────────────────
  if p_scope_kind is null or p_scope_kind not in
     ('tenant','program','payer_kind','service_type','client') then
    raise exception 'CAREOS_BAD_SCOPE: % is not a billing scope', p_scope_kind
      using errcode = 'P0001';
  end if;
  -- tenant and payer_kind name no row; the other three must.
  if (p_scope_id is null) <> (p_scope_kind in ('tenant','payer_kind')) then
    raise exception 'CAREOS_BAD_SCOPE: %',
      case when p_scope_kind in ('tenant','payer_kind')
           then 'a tenant or payer_kind rate takes no scope id'
           else 'a ' || p_scope_kind || ' rate needs a scope id' end
      using errcode = 'P0001';
  end if;
  if p_scope_kind = 'payer_kind' then
    if coalesce(p_scope_value, '') not in
       ('medicaid','medicare','private','waiver','other') then
      raise exception 'CAREOS_BAD_SCOPE: % is not a payer kind', p_scope_value
        using errcode = 'P0001';
    end if;
  elsif p_scope_value is not null then
    raise exception 'CAREOS_BAD_SCOPE: only a payer_kind rate carries a scope value'
      using errcode = 'P0001';
  end if;
  if p_reason is null or btrim(p_reason) = '' then
    raise exception 'CAREOS_REASON_REQUIRED: a rate change needs a reason'
      using errcode = 'P0001';
  end if;
  if p_settings is null or jsonb_typeof(p_settings) <> 'object' then
    raise exception 'CAREOS_BAD_SETTING: settings must be a json object'
      using errcode = 'P0001';
  end if;
  -- An unknown key is a typo that would otherwise be silently discarded, leaving the
  -- author certain they changed a rate they did not.
  select string_agg(k, ', ' order by k) into v_unknown
    from jsonb_object_keys(p_settings) k
   where k <> all (v_allowed);
  if v_unknown is not null then
    raise exception 'CAREOS_BAD_SETTING: unknown billing setting(s): %', v_unknown
      using errcode = 'P0001';
  end if;

  -- ── DN-0066g · THE UNIT SHAPE MOVES AS A PAIR ──────────────────────────────────────
  -- `unit_grain` is the LABEL a unit is quoted in and `minutes_per_unit` is the divisor
  -- the units are actually counted with. Nothing maps one to the other and nothing may
  -- (that is V10, and answering it here would be inventing a payer's unit definition in a
  -- migration) — so the only thing standing between the two is that an author states them
  -- together. A delta that moved one alone produced rows asserting "a visit is thirty
  -- minutes": the invoice line then reads `3 visits` for ninety minutes of work while the
  -- money was computed in half-hours. That is the dimensional error the plan names for
  -- the authorisation line — "subtracting approved MINUTES from authorised UNITS is
  -- dimensionally invalid" (`docs/designs/revenue-cycle.md:245`) — arriving on the rate
  -- side of the same arithmetic, and the plan's own remedy is the one taken here: the
  -- conversion is a human-attested triple on the row, with the transcribing human forced
  -- to choose rather than allowed to inherit half of it (`:247`).
  if (p_settings ->> 'unit_grain' is not null)
     <> (p_settings ->> 'minutes_per_unit' is not null) then
    raise exception
      'CAREOS_UNIT_SHAPE_REQUIRED: the unit a rate is quoted in and the minutes that unit '
      'stands for are one statement — change both, or neither'
      using errcode = 'P0001';
  end if;

  -- ── DN-0066h · A LEVER NOTHING READS IS NOT SAVED, IT IS REFUSED ───────────────────
  -- `minimum_billable_minutes` is stored, defaulted to 0, and applied by NOTHING: the
  -- charge derivation refuses outright to price a policy carrying one, because a minimum
  -- changes which minutes are priced and `units` would stop being the conversion of the
  -- approved minutes (`0067:834-848`). Accepting it here therefore bought a coordinator a
  -- green save, a row that reads as configured, and a total billing outage for that scope
  -- discovered weeks later at the first charge. The column stays — 0067's migration
  -- precondition asserts it exists, and dropping it would be a contraction of an
  -- interface another lane depends on — and the RPC is the only writer any authenticated
  -- principal has (no INSERT grant), so refusing here is the whole perimeter. The refusal
  -- borrows 0067's code rather than minting a new one, so the two ends of the same
  -- unimplemented lever answer with the same word. WHEN IT LANDS: with the charge story
  -- that adds the second snapshot column and widens
  -- chk_billable_charge_units_is_the_conversion to admit it — at which point this block
  -- is deleted, not loosened.
  if coalesce((p_settings ->> 'minimum_billable_minutes')::int, 0) <> 0 then
    raise exception
      'CAREOS_POLICY_UNSUPPORTED: a minimum billable time is not applied to any charge '
      'yet, so setting one would look configured and price nothing differently. It lands '
      'with the version that snapshots it onto the charge'
      using errcode = 'P0001';
  end if;

  -- ── Existence: the scope must name something real in this tenant ───────────────────
  if p_scope_kind = 'client'
     and not exists (select 1 from public.client c
                      where c.id = p_scope_id and c.tenant_id = v_tenant) then
    raise exception 'CAREOS_NOT_FOUND: client' using errcode = 'P0001';
  end if;
  if p_scope_kind = 'service_type'
     and not exists (select 1 from public.service_type st
                      where st.id = p_scope_id and st.tenant_id = v_tenant) then
    raise exception 'CAREOS_NOT_FOUND: service type' using errcode = 'P0001';
  end if;
  -- 'program' is REFUSED at authoring rather than stored inert, and this is a deliberate
  -- divergence from 0044, whose sentence this replaces. 0044 stores an inert program row
  -- because the thing that never fires is a grace period; here it is a PRICE, and a rate
  -- a coordinator authored, saw saved, and believes is in force — while the resolver can
  -- never make it a candidate, because nothing joins a client to a program (DN-0066b) —
  -- is the money-lever-that-does-nothing failure in its purest form. The rung stays
  -- pinned in the scope CHECK and in the resolver's ordering so that landing it is still
  -- one union branch and no stored row has to move; only the door is shut until then.
  if p_scope_kind = 'program' then
    raise exception
      'CAREOS_BAD_SCOPE: there is no program to attach a rate to yet — a program rate '
      'would be stored and never applied to any work'
      using errcode = 'P0001';
  end if;

  -- ── Serialize version assignment for this scope (the 0023/0044 lock idiom). The table
  --    is append-only, so there is no row to SELECT ... FOR UPDATE: the advisory lock IS
  --    the concurrency control, and it is what stops two authors from both computing
  --    "version 3" for the same rate. ─────────────────────────────────────────────────
  perform pg_advisory_xact_lock(hashtextextended(
    'careos_bpolicy:' || v_tenant::text || ':' || p_scope_kind || ':'
    || coalesce(p_scope_id::text, '-') || ':' || coalesce(p_scope_value, '-'), 0));

  -- ── The base to merge over. For this exact scope the base is the LATEST authored
  --    version, in force or scheduled ahead — edits stack on what the last author wrote,
  --    never on a version they already replaced. ─────────────────────────────────────
  select bp.* into v_base
    from public.billing_policy bp
   where bp.tenant_id = v_tenant
     and bp.scope_kind = p_scope_kind
     and bp.scope_id is not distinct from p_scope_id
     and bp.scope_value is not distinct from p_scope_value
   order by bp.version_no desc
   limit 1;
  v_same_scope := v_base.id is not null;

  if not v_same_scope then
    if p_scope_kind = 'tenant' then
      perform app.seed_billing_policy(v_tenant, auth.uid());   -- lay the floor first
    end if;
    select bp.* into v_base
      from public.billing_policy bp
     where bp.tenant_id = v_tenant and bp.scope_kind = 'tenant'
       and bp.effective_from <= now()
       and (bp.effective_until is null or bp.effective_until > now())
     order by bp.version_no desc
     limit 1;
    if v_base.id is null then
      raise exception
        'CAREOS_RATE_MISSING: this agency has no billing rules — set the defaults first'
        using errcode = 'P0001';
    end if;
    v_same_scope := (p_scope_kind = 'tenant');   -- the floor we just laid IS this scope
  end if;

  -- ── DN-0066i · A NARROWER RATE STATES ITS OWN PRICE. IT NEVER INHERITS ONE. ────────
  -- This is where write-time inheritance had to stop, and the reason is that a rate is
  -- not a grace period. The ladder is ratified and correct — D-034 names "billing_policy
  -- (the 0044 five-rung ladder)" and the client rung outranking service_type is the whole
  -- point of a per-client contract — but a rung that wins the WHOLE row while carrying
  -- values nobody authored turns "most specific wins" into "most recently touched wins".
  -- Measured on the fixture ladder: a save whose only stated field was a forty-five
  -- minute minimum created a client rung that inherited the FLOOR's 24.00/hour over that
  -- client's own 31.50/half-hour personal-care rate, and ninety approved minutes went
  -- from 94.50 to 36.00 with `ok: true` and no mention of a rate anywhere in the request,
  -- the response or the ledger. The author's intent was a minimum; the effect was a 62%
  -- price cut on every personal-care hour for that client.
  --
  -- Two ways to close it were weighed. Folding per-field across rungs (let the client row
  -- contribute only the fields it named, and take the rate from service_type) was
  -- rejected: it re-designs a ratified ladder, it makes `basis` — the field whose entire
  -- job is to name which rung fired — describe a row that no longer exists, and it means
  -- no stored row can be read as the price. So the ladder is left exactly as ratified and
  -- the WRITE is made honest instead: a new non-tenant scope must state what it charges
  -- and the unit it is quoted in. Repricing then remains available — it is often exactly
  -- what a contract requires — but it becomes a number a human typed, with a reason, on a
  -- row, which is the standard every other figure in this file is held to.
  --
  -- The tenant scope is exempt from the rate half because it is the FLOOR: it outranks
  -- nothing, and app.seed_billing_policy has already laid version 1 at 0.00 precisely so
  -- that "nobody has priced this agency" is a stored fact (DN-0066c). It is NOT exempt
  -- from the unit-shape half — see the first-pricing rule below.
  if not v_same_scope then                        -- a brand-new non-tenant scope
    if p_settings ->> 'bill_rate' is null then
      raise exception
        'CAREOS_RATE_REQUIRED: a % rate outranks every rate beneath it, so it must state '
        'its own rate — it cannot silently carry the agency default onto work that is '
        'priced differently today', p_scope_kind
        using errcode = 'P0001';
    end if;
    -- Testing unit_grain alone is sufficient: DN-0066g above has already refused any
    -- delta that carries one half of the pair without the other.
    if p_settings ->> 'unit_grain' is null then
      raise exception
        'CAREOS_UNIT_SHAPE_REQUIRED: a new % rate must state the unit it is quoted in — '
        'the same number is a different price per hour than it is per half hour',
        p_scope_kind
        using errcode = 'P0001';
    end if;
  end if;

  -- The first time any scope acquires a price, the price and its unit are one statement.
  -- This is the tenant floor's case (0.00 → its opening rate) and the plan's "no default,
  -- forcing the transcribing human to choose" (`docs/designs/revenue-cycle.md:247`)
  -- applied at the only moment where a defaulted divisor can quietly halve or double a
  -- figure somebody negotiated. Later edits inherit freely: by then the shape is a
  -- statement an author made and the ledger holds.
  if v_same_scope and coalesce(v_base.bill_rate, 0) = 0
     and coalesce((p_settings ->> 'bill_rate')::numeric, 0) <> 0
     and p_settings ->> 'unit_grain' is null then
    raise exception
      'CAREOS_UNIT_SHAPE_REQUIRED: the first rate on a scope must state the unit it is '
      'quoted in (unit_grain and minutes_per_unit) — a price and its unit are one '
      'statement'
      using errcode = 'P0001';
  end if;

  -- ── The delta, applied field by field over the base ────────────────────────────────
  v_new := v_base;
  v_new.bill_rate := coalesce(
    (p_settings ->> 'bill_rate')::numeric, v_base.bill_rate);
  v_new.unit_grain := coalesce(
    p_settings ->> 'unit_grain', v_base.unit_grain);
  v_new.minutes_per_unit := coalesce(
    (p_settings ->> 'minutes_per_unit')::int, v_base.minutes_per_unit);
  v_new.unit_rounding := coalesce(
    p_settings ->> 'unit_rounding', v_base.unit_rounding);
  v_new.minimum_billable_minutes := coalesce(
    (p_settings ->> 'minimum_billable_minutes')::int, v_base.minimum_billable_minutes);
  v_new.effective_from := coalesce(
    (p_settings ->> 'effective_from')::timestamptz, now());
  v_new.effective_until := (p_settings ->> 'effective_until')::timestamptz;
  if v_new.effective_until is not null
     and v_new.effective_until <= v_new.effective_from then
    raise exception 'CAREOS_BAD_WINDOW: a rate must end after it starts'
      using errcode = 'P0001';
  end if;

  -- Idempotence is a RETURN VALUE, never an error (the 0023 assign_visit posture): a save
  -- button pressed twice must not spawn a second identical version. A scheduled change
  -- (an explicit effective_from) is never "unchanged" — the schedule is the change.
  if v_same_scope and not v_scheduled
     and (to_jsonb(v_new) - v_ignored) = (to_jsonb(v_base) - v_ignored) then
    return jsonb_build_object('ok', true, 'unchanged', true,
                              'policy_id', v_base.id,
                              'scope_kind', v_base.scope_kind,
                              'scope_id', v_base.scope_id,
                              'scope_value', v_base.scope_value,
                              'version_no', v_base.version_no);
  end if;

  insert into public.billing_policy (
    tenant_id, scope_kind, scope_id, scope_value, version_no,
    effective_from, effective_until,
    bill_rate, unit_grain, minutes_per_unit, unit_rounding, minimum_billable_minutes,
    supersedes_id, change_reason, created_by)
  values (
    v_tenant, p_scope_kind, p_scope_id, p_scope_value,
    case when v_same_scope then v_base.version_no + 1 else 1 end,
    v_new.effective_from, v_new.effective_until,
    v_new.bill_rate, v_new.unit_grain, v_new.minutes_per_unit,
    v_new.unit_rounding, v_new.minimum_billable_minutes,
    -- A new scope inherits VALUES from the floor but supersedes nothing: it starts its
    -- own chain. Only a same-scope append carries supersedes_id.
    case when v_same_scope then v_base.id else null end,
    btrim(p_reason), auth.uid())
  returning id, version_no into v_id, v_version;

  -- Audit lands on the ledger through trg_billing_policy_audit; the outbox is the RPC's
  -- job (the 0043/0044 posture for RPC-only tables). IDs, enums and a version number
  -- only — the reason text and the rate itself are deliberately absent from both
  -- (invariant 5 for the first, DN-0066d's confidentiality split for the second).
  --
  -- `billing.policy.updated` is an ADDITION to the event vocabulary ratified with D-034,
  -- which enumerated the authorisation, charge, batch and adapter acts and did not
  -- anticipate a rate-authoring one. It is named here rather than borrowed, because
  -- invariant 7 requires a consequential act to emit and reusing a charge event would
  -- make the stream lie about what happened.
  perform app.emit_event_internal(v_tenant, auth.uid(), 'billing.policy.updated',
    'billing_policy', v_id,
    jsonb_build_object('scope_kind', p_scope_kind, 'scope_id', p_scope_id,
                       'scope_value', p_scope_value, 'version_no', v_version));

  return jsonb_build_object('ok', true, 'policy_id', v_id,
                            'scope_kind', p_scope_kind,
                            'scope_id', p_scope_id,
                            'scope_value', p_scope_value,
                            'version_no', v_version,
                            'supersedes_id',
                            case when v_same_scope then v_base.id else null end);
end $$;

revoke all on function app.upsert_billing_policy(text, uuid, text, jsonb, text)
  from public, anon;
grant execute on function app.upsert_billing_policy(text, uuid, text, jsonb, text)
  to authenticated;
