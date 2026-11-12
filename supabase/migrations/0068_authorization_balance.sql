-- ST-262 · Migration 0068 — authorisation burn-down: minutes in, minutes out, and the
-- shortfall the calendar can already see coming. D-034 clause 1 draws the line this file
-- works inside. *Knowing whether a payer will still pay for the care on next week's
-- calendar* is a care-operations fact you need BEFORE you schedule, not sixty days after
-- you deliver — it is the client-side twin of the credential check app.assert_schedulable
-- already performs, and it needs no payer connection, no vendor, no BAA and no answer from
-- Maryland. *Being paid* is not here and is not coming: clause 1 records what is OWED and
-- never what was PAID, and clause 3 keeps every artifact inside the building.
--
-- NUMBERING. The story brief called this 0064, and docs/designs/revenue-cycle.md §10 puts
-- ST-261 and ST-262 in one migration. ST-261 landed on its own as
-- 0064_service_authorization.sql while this was being written, and 0063 / 0065–0067 were
-- taken by ST-260 / ST-263 / ST-268 / ST-269 in the same window. This file must sort AFTER
-- 0064 because §1 refuses to apply without it, so it is 0068. Nothing else moved.
--
-- A DOWNSTREAM READER ALREADY DEPENDS ON THIS FILE, AND THE ORDER IS FINE. 0065's readiness
-- gate calls app.authorization_balance_internal from a `language plpgsql` body, whose names
-- resolve at EXECUTION and not at CREATE — the same relationship 0044 documents with 0046
-- ("splitting the function across two migrations to avoid the reference would have hidden
-- the dependency instead of naming it"). So 0065 applies before this file exists and works
-- the moment it does, which is before anything can call the gate. Two consequences for
-- whoever renumbers next: 0065's header calls this function "migration 0064" and is now
-- stale by a number, and this file may never be reordered above 0064 or dropped.
--
-- WHAT THIS FILE IS ALLOWED TO DECIDE, AND WHAT IT IS NOT (invariant 13).
--   It decides: a sum, a subtraction, and a comparison. That is the whole file.
--   It does not decide: a rate, a dollar, a unit, a payer's unit grain, whether a partial
--   unit rounds up or down, whether a visit is billable, or what an authorisation covers
--   for billing purposes. Those are ST-261 data on a row, ST-263's readiness gate and
--   ST-268/269's arithmetic, and none of them is this file's to invent.
--
-- ═══ WHAT NO MODEL DOES HERE, AT ANY TIER, EVER ══════════════════════════════════════
-- No model computes a rate. No model decides how many units a visit is worth. No model
-- decides whether a visit is billable. No model adjudicates anything. No model approves,
-- releases or reverses a charge. No model decides that an authorisation covers a service,
-- that a service date falls inside a window, or that a caregiver's credential was valid at
-- the time of service. No model computes, converts, sums, prorates, estimates or rounds a
-- dollar, a minute, a unit, a percentage or a date. No model supplies the meaning of a
-- payer's code from anything but a row a named human verified, and where no such row
-- exists it says so and stops.
--
-- Every one of those is arithmetic or a rule, computed in SQL over an append-only ledger,
-- in numeric, with boundary-probing pgTAP, exactly as 0050 computes a paid minute.
--
-- WHAT A MODEL MAY DO: read finished numbers and write the why. Narrate a queue it may not
-- reorder; explain a gap it did not find. That is all. Strip every model out of this epic
-- and the money still moves; only the sentences go missing. That is the test.
-- ═════════════════════════════════════════════════════════════════════════════════════
--
-- ONE DIMENSION IN, ONE DIMENSION OUT. app.authorization_balance consumes an authorisation
-- line and returns MINUTES. It never sees a unit, a grain, a rounding rule or a rate. That
-- is not fastidiousness: three design lanes stored `authorized_units int` beside a separate
-- `unit_grain` and then subtracted approved MINUTES from it, which is dimensionally invalid
-- arithmetic in the one function the whole critical path depends on. Whether a 7-minute
-- visit against a 15-minute grain consumes one unit, zero, or a fraction is a PAYER RULE,
-- not an engineering default — it lives as the human-attested triple (unit_grain,
-- minutes_per_unit, partial_unit_rule) on the ST-261 line, where a named person chose it
-- and a supersession can correct it, and `chk_sal_minutes_are_the_product` makes a line
-- whose minutes disagree with its own triple unrepresentable
-- (0064_service_authorization.sql §5). Everything downstream of that line — this file
-- included — is minutes and only minutes.
--
-- THERE IS NO STORED BALANCE AND THERE NEVER WILL BE. "Remaining" is authorised minutes
-- plus the signed sum of `authorization_draw.minutes_delta`, computed on every read — taken
-- over the whole GRANT CHAIN for one service rather than over a single line row, because an
-- amendment appends fresh lines and a per-row sum silently hands every consumed minute back
-- (section 2 states that correction in full).
-- Deltas are SIGNED and the sign is enforced by `chk_authorization_draw_sign`: a draw is
-- negative, a release is positive, and a correction is a release of the old figure followed
-- by a draw of the new one (D-034 design §4.3). A cached counter is a second answer that
-- can disagree with its own history, and the first time it disagrees nobody can tell which
-- one is lying. The pgTAP file proves the correction case specifically: a visit corrected
-- from 95 minutes to 90 nets to 90 across three ledger rows, and any implementation that
-- reads only the latest draw, or filters releases out, or trusts a counter, gets a
-- different number and fails.
--
-- NOT CLAMPED AT ZERO, DELIBERATELY. A negative balance means the agency has already
-- committed more care than the payer authorised. That is a real and expensive fact, and
-- 0045's reasoning applies unchanged: an incoherent position should read as incoherent
-- rather than be laundered into a comfortable zero.
--
-- RETENTION: NONE, AND THAT IS THE RULING. D-034 condition 7 — no retention behaviour on
-- any table in this decision until V14 (COMAR five-year vs Health-General seven-year) and
-- V21 rule. This file creates no table, so it inherits no obligation; it also inherits NO
-- default, and specifically not the `6-year COMAR default` comment at docs/07:1103 or the
-- `within 6-yr retention` line at docs/14:50. The gate is named here so a future reader
-- does not mistake silence for a decision.
--
-- PHI POSTURE (invariant 5, D-030). The exception this file raises carries UUIDs and
-- INTEGERS and nothing else: an authorisation line id, a service_type_id (catalog config,
-- not PHI — the 0051 §13 position), and four minute figures. It carries no client name, no
-- dates of service, no free text, no `authorization_ref` and no dollar figure — there are
-- no dollars in wave 2 at all. `authorization_ref` and `unit_grain` in particular are the
-- two unbounded text channels on ST-261's rows and 0064 §3 keeps them out of every payload
-- for exactly this reason; this file never selects either. ST-266's canary plants an
-- authorisation reference and an amount and proves neither reaches
-- visit_exception.evidence; this file gives that canary nothing to find.
--
-- NO service_role, NO WORKER, NO QUEUE, NO EGRESS (D-034 clause 3). The only new scheduled
-- work is one more rule inside the sweep that already runs, on the cron registration 0047
-- already made. Nothing leaves the building.
--
-- PRECEDENTS COPIED RATHER THAN REINVENTED: the definer-with-explicit-reach read gate
-- (0050 app.compute_visit_minutes — "definer only so that the ledger walk does not depend
-- on the caller's RLS", with AAL2, tenant and permission re-asserted in the body); the
-- internal/public split so one no-grants body serves both the cron path and a gated wrapper
-- (0047 app.raise_visit_exception_internal, 0027 app.emit_event_internal); the injectable
-- clock on every detector (D-016, 0047 §7); dedupe-keyed idempotent detection that returns
-- a COUNT and never raises (0047 §7); the sweep re-declared to add a rule exactly as 0047
-- re-declared app.queue_notification to add template keys; the agency-local work date from
-- app.tenant_work_date (0061) rather than a UTC ::date cast; expand-only CHECK widening by
-- drop-and-add (D-034 design §4.1).
--
-- ═══ DEPENDENCY CONTRACT — VERIFIED, AND ASSERTED SO IT CANNOT REGRESS ═══════════════
-- ST-261 (0064_service_authorization.sql) MUST be applied before this migration. Every
-- column below was read in that file rather than assumed:
--   public.service_authorization (id, tenant_id, client_id, effective_from, effective_to,
--     supersedes_id)                                        [0064 §4, lines 294-333]
--     — plus the FORK GUARD uq_service_authorization_supersedes, which is what makes the
--       chain walk in section 2 linear and single-headed rather than merely usually so.
--   public.service_authorization_line (id, tenant_id, authorization_id, service_type_id,
--     authorized_minutes, seq)                              [0064 §5, lines 423-445]
--   public.authorization_draw (authorization_line_id, minutes_delta)
--                                                           [0064 §6, lines 497-512]
--   permission key 'authorization.read'                     [0064 §1, line 188]
-- Section 1 asserts the columns anyway, and the two `language sql` bodies below bind them
-- at CREATE time, so a rename in a later expand migration fails THIS migration rather than
-- becoming a silently red sweep — which is the most expensive shape of bug available in a
-- compliance engine, because the queue looks calm while the detector has stopped looking
-- (0047 §7's own words).
-- @trace: ST-262, D-034 (clause 1), D-016, D-024, D-029, D-030, docs/designs/revenue-cycle.md §4.2 §4.4 §6.2

-- ══ 1 · The ST-261 contract, asserted before anything is created ══════════════════════
do $$
declare
  v_missing text[] := array[]::text[];
  v_pair text;
begin
  foreach v_pair in array array[
    'service_authorization.id','service_authorization.tenant_id',
    'service_authorization.client_id','service_authorization.effective_from',
    'service_authorization.effective_to','service_authorization.supersedes_id',
    'service_authorization_line.id','service_authorization_line.tenant_id',
    'service_authorization_line.authorization_id',
    'service_authorization_line.service_type_id',
    'service_authorization_line.authorized_minutes','service_authorization_line.seq',
    'authorization_draw.authorization_line_id','authorization_draw.minutes_delta'
  ] loop
    if not exists (
      select 1 from information_schema.columns c
       where c.table_schema = 'public'
         and c.table_name = split_part(v_pair, '.', 1)
         and c.column_name = split_part(v_pair, '.', 2))
    then
      v_missing := v_missing || v_pair;
    end if;
  end loop;
  if cardinality(v_missing) > 0 then
    raise exception
      'CAREOS_MIGRATION_ORDER: 0068 requires ST-261 (0064_service_authorization). Missing: %',
      array_to_string(v_missing, ', ') using errcode = 'P0001';
  end if;
end $$;

-- ══ 2 · app.authorization_balance_internal — the one definition of a balance ══════════
-- No grants of any kind, the 0027 app.emit_event_internal / 0047 raiser posture. This body
-- is shared by the AAL2-gated wrapper below (a request path) and by the scan behind the
-- detector (a cron path with no session at all), so there is exactly ONE piece of
-- arithmetic in the product and the two callers are structurally unable to disagree about a
-- client's remaining minutes.
--
-- `language sql` is load-bearing twice over: it binds the ST-261 column names at CREATE
-- time, so a contract regression fails this migration instead of the sweep; and it lets the
-- planner inline the call inside the scan in section 6, where it runs once per live
-- authorisation line. idx_authorization_draw_line (line, seq) is that sum's access path.
--
-- STABLE, not IMMUTABLE and not VOLATILE. It reads tables, so IMMUTABLE would be a lie the
-- planner is entitled to act on — it would be free to cache a balance across a ledger
-- append, which is precisely the failure this whole design exists to prevent. It writes
-- nothing and depends on nothing outside the database, so VOLATILE would buy no correctness
-- and would forbid its use inside the scan. STABLE is the exact truth: fixed within a
-- statement, free to change between statements, which is what an append-only ledger
-- guarantees.
--
-- Returns NULL when the line does not exist. Not an oversight: a caller asking about a line
-- that is not there has asked a question with no answer, and 0 would be a confident wrong
-- one that reads as "fully consumed".
--
-- ─── A BALANCE IS A PROPERTY OF A CHAIN, NOT OF A ROW (the D1 correction) ──────────────
-- The first version of this function summed the draws whose `authorization_line_id` equals
-- the line asked about. That is right for a grant nobody has amended and silently, badly
-- wrong for one that has been. 0064 §5 is explicit that an amendment appends a complete
-- FRESH set of lines, so the head-of-chain line has zero draws against it: 600 authorised
-- minutes with 120 consumed, amended up to 900, read as 900 remaining rather than 780. Every
-- minute already spent came back. `app.detect_authorization_shortfall` below then never
-- fires, the readiness gate in 0065 reports a healthy grant, and the agency schedules
-- against minutes it has already used — the exact failure 0064's opening paragraph says the
-- table exists to prevent, reintroduced by the arithmetic that reads it.
--
-- So the sum is taken over the CHAIN, and the authorised figure is read from the HEAD:
--
--   remaining(line L) = authorized_minutes of the head version's line for L's service,
--                       or ZERO if the head no longer authorises that service at all
--                     + every signed delta ever drawn against that service anywhere in
--                       L's authorisation chain
--
-- Three things fall out of that, and all three are the reason it is written this way:
--
--   · IT IS CORRECT ACROSS A CHAIN OF ANY LENGTH, not just one amendment. Draws written
--     against v1's line and v2's line both count when v3 is asked, because the chain walk
--     is transitive rather than a single hop to the antecedent.
--   · A WITHDRAWN SERVICE READS AS ZERO. A revocation carrying no lines, and an amendment
--     that simply drops a service, are the same shape: the head authorises nothing for it.
--     Reading the last version that DID mention it would report minutes no payer will pay
--     for, and would silence the loudest case the detector has (0064 §5's note).
--   · EVERY VERSION'S LINE ANSWERS WITH THE SAME NUMBER. There is one live position per
--     grant chain per service, so two callers holding two different versions' line ids
--     cannot come away with two different balances. That class of disagreement is what the
--     original defect was.
--
-- WHAT WAS REJECTED, AND WHY. (a) A `supersedes_line_id` on the line, i.e. a second
-- independent chain: two chains that can disagree, and it contradicts 0064 §5's "lines do
-- not supersede individually". (b) A carry-forward draw appended at amendment time: it is a
-- stored figure wearing a ledger's clothes, it can disagree with the history it summarises,
-- and it is not even representable — `authorization_draw.segment_id` is NOT NULL and a
-- carry-forward names no approved work segment. (c) Summing over `(client, service_type)`
-- rather than over the chain: that pools two different payers' independent grants into one
-- balance, and the 0068 pgTAP fixture holds two live grants for one client precisely so
-- that mistake fails loudly.
--
-- The line identity across versions is `service_type_id`. `uq_sal_authorization_service`
-- (0064 §5) already makes it unique within a version, so no new column is needed and no
-- writer gains a new obligation. The chain is the transitive closure of `supersedes_id`,
-- kept linear and terminating by `uq_service_authorization_supersedes` (0064 §4); the walk
-- uses `union` rather than `union all` so that even a chain some future writer manages to
-- make cyclic terminates rather than hanging the sweep.
create or replace function app.authorization_balance_internal(p_authorization_line uuid)
returns int
language sql stable security definer set search_path = public as $$
  with recursive target as (
    select l.id, l.authorization_id, l.service_type_id
      from public.service_authorization_line l
     where l.id = p_authorization_line
  ),
  -- Both directions from the line's own version: up to the root and down to the head. One
  -- reference to the recursive term, which is what Postgres allows.
  chain (id, supersedes_id) as (
    select a.id, a.supersedes_id
      from public.service_authorization a
      join target t on t.authorization_id = a.id
    union
    select a.id, a.supersedes_id
      from public.service_authorization a
      join chain c on a.supersedes_id = c.id or a.id = c.supersedes_id
  ),
  -- The head is "the row nothing supersedes" (the 0049/0050 anti-join), never
  -- `supersedes_id is null`, which is the ROOT. At most one row: one head per chain, and
  -- at most one line per (authorization, service_type).
  head_line as (
    select l.authorized_minutes
      from chain c
      join public.service_authorization_line l on l.authorization_id = c.id
      join target t on t.service_type_id = l.service_type_id
     where not exists (select 1 from public.service_authorization s
                        where s.supersedes_id = c.id)
  ),
  consumed as (
    select coalesce(sum(d.minutes_delta), 0)::int as minutes
      from public.authorization_draw d
      join public.service_authorization_line l on l.id = d.authorization_line_id
      join chain c on c.id = l.authorization_id
      join target t on t.service_type_id = l.service_type_id
  )
  select coalesce((select h.authorized_minutes from head_line h), 0)
       + (select x.minutes from consumed x)
    from target
$$;
revoke all on function app.authorization_balance_internal(uuid)
from public, anon, authenticated;

-- ══ 2b · app.authorization_positions — what is live for a client, and what is left ════
-- ONE definition of "the grants that are in force for this client, and the minutes left on
-- each". The shortfall detector, the attribution rule below and (see the note in section 6)
-- 0065's readiness gate all need the same answer to that question, and the concrete defect
-- this closes is two of them having computed it differently.
--
-- One row per (grant chain, service type). The row reports:
--   · the HEAD authorisation's window and tenant — a superseded version's dates are history;
--   · a REPRESENTATIVE LINE ID: the head's own line for that service when the head still
--     authorises it, and otherwise the newest line in the chain that did. The second case is
--     a service the payer withdrew, and it must still produce a row — a withdrawn grant with
--     a full calendar is the loudest thing this engine can find, and dropping it because the
--     head happens to carry no line is how the detector went silent on a revocation;
--   · `remaining_minutes` from app.authorization_balance_internal, so there is exactly one
--     piece of arithmetic and no caller can hold a second opinion.
--
-- No grants: definer plumbing, the 0027 emit_event_internal / 0047 raiser posture. p_client
-- null means every client, which is the sweep's call.
create or replace function app.authorization_positions(p_client uuid)
returns table (
  tenant_id uuid, client_id uuid, service_type_id uuid,
  authorization_line_id uuid, line_seq bigint,
  effective_from date, effective_to date, remaining_minutes int
)
language sql stable security definer set search_path = public as $$
  with recursive head_auth as (
    select a.id, a.tenant_id, a.client_id, a.supersedes_id,
           a.effective_from, a.effective_to
      from public.service_authorization a
     where (p_client is null or a.client_id = p_client)
       and not exists (select 1 from public.service_authorization s
                        where s.supersedes_id = a.id)
  ),
  -- Head first, then each antecedent in turn. `union` rather than `union all` so a chain a
  -- future writer manages to make cyclic terminates instead of hanging the five-minute
  -- sweep; uq_service_authorization_supersedes (0064 §4) is what makes it linear.
  chain (head_id, id, supersedes_id) as (
    select h.id, h.id, h.supersedes_id
      from head_auth h
    union
    select c.head_id, a.id, a.supersedes_id
      from public.service_authorization a
      join chain c on a.id = c.supersedes_id
  ),
  live_line as (
    select distinct on (c.head_id, l.service_type_id)
           c.head_id      as head_id,
           l.service_type_id as service_type_id,
           l.id           as line_id,
           l.seq          as line_seq
      from chain c
      join public.service_authorization_line l on l.authorization_id = c.id
     order by c.head_id, l.service_type_id,
              (l.authorization_id = c.head_id) desc,   -- the head's own line wins
              l.seq desc                               -- else the newest that authorised it
  )
  select h.tenant_id, h.client_id, k.service_type_id,
         k.line_id, k.line_seq, h.effective_from, h.effective_to,
         app.authorization_balance_internal(k.line_id)
    from live_line k
    join head_auth h on h.id = k.head_id
$$;
revoke all on function app.authorization_positions(uuid)
from public, anon, authenticated;

-- ══ 2c · app.authorization_line_for — WHICH grant a visit draws from, decided once ════
-- Two engines used to answer this question and they did not agree. 0065 §3.7 attributes a
-- delivered visit to a single line — head of chain, service matching, work date inside the
-- window, "the one with the most left" and `seq` as the tiebreak — and that attribution is
-- the one that BECOMES a charge and a draw, because app.derive_charge (0067 §12/§13) reads
-- it verbatim out of the readiness gate's result. So it is authoritative, and this function
-- is that rule extracted, in the same order, so that the detector below stops re-deciding it.
--
-- What the detector used to do instead: attribute every upcoming visit to EVERY live line
-- that matched the client, the service and the window, and run a separate running total on
-- each. A client with two live grants of 240 minutes and 360 minutes on the calendar — fully
-- funded, 360 of 480 — collected TWO shortfall findings, one of them against a grant no
-- charge would ever have drawn from. False accusations are how an exception queue dies, and
-- that is the shape of this one. One visit, one line, and the same line the gate would name.
--
-- ONE DELIBERATE DIFFERENCE FROM THE GATE, and it is the D5 fix. The gate excludes
-- `kind = 'revocation'` because it needs to tell a coordinator "there is no authorisation"
-- rather than "this authorisation has no time left" — different copy for a different fact.
-- This function does NOT exclude it: a revoked grant is a real position of zero or less, and
-- the detector must see it. Ordering by remaining minutes descending means a revoked head
-- loses to any funded grant, so wherever the gate would produce a charge at all the two
-- functions name the same line. Where no funded grant exists the gate says
-- `no_authorization` and the detector raises `authorization_shortfall`: two sentences about
-- one true fact, and neither of them is silence.
--
-- KNOWN RESIDUAL — DN-0068b, named rather than hidden. When a client holds two or more live
-- grants for the same service over overlapping windows, every visit is attributed to the
-- single line with the most left, so the calendar can outrun that ONE grant while the client
-- is in fact funded across both. The detector then raises one advisory finding a human will
-- close. That is strictly better than the two it raised before and it is still not exact.
-- Closing it needs a sequential allocation that rolls over to the next grant as each is
-- exhausted — and, before any of that, a founder ruling on whether two payers' grants are
-- interchangeable for one visit at all. It is not an engineering choice to make quietly.
create or replace function app.authorization_line_for(
  p_client uuid, p_service_type uuid, p_work_date date
) returns uuid
language sql stable security definer set search_path = public as $$
  select k.authorization_line_id
    from app.authorization_positions(p_client) k
   where k.service_type_id = p_service_type
     and p_work_date between k.effective_from and k.effective_to
   order by k.remaining_minutes desc nulls last, k.line_seq
   limit 1
$$;
revoke all on function app.authorization_line_for(uuid, uuid, date)
from public, anon, authenticated;

-- ══ 3 · app.authorization_balance — the granted read, gated to the caller's reach ═════
-- MINUTES IN, MINUTES OUT. p_authorization_line identifies a line; the return is whole
-- minutes remaining on it. No unit, no grain, no rate and no dollar crosses this boundary
-- in either direction.
--
-- SECURITY DEFINER, AND WHY THAT IS NOT PRIVILEGED RETRIEVAL (invariant 9). Invariant 9
-- forbids a retrieval path that sees more than its requester. This function sees more than
-- the requester's RLS would compose to, and then refuses to answer unless the requester's
-- own reach covers the question — the same trade 0050's app.compute_visit_minutes makes and
-- states in words: "definer only so that the ledger walk does not depend on the caller's
-- visit_event RLS". The reason it is necessary here is arithmetic, not convenience. RLS
-- composes PER TABLE (0045's note). An invoker-rights sum over authorization_draw would
-- silently drop any draw row the caller cannot see and return a LARGER remaining figure
-- than the truth — a partial sum that looks exactly like a complete one, erring in the
-- direction of over-scheduling care a payer will not fund. A balance that is quietly too
-- generous is worse than no balance at all.
--
-- So the body re-asserts the caller's reach explicitly, in the order 0050 uses:
--   AAL2      — this is a number about an identified person's care (invariant 3);
--   tenant    — a foreign line answers NOT_FOUND, never FORBIDDEN, so a cross-tenant probe
--               cannot confirm that a line exists (the 0044 app.visit_policy_for posture);
--   permission— 'authorization.read', seeded and role-wired by ST-261 (0064 §1), which is
--               the same key authorization_draw's own SELECT policy predicates on.
-- The gate is deliberately NARROWER than the row policy in one respect: ST-261 also admits
-- 'authorization.manage'. A manager without the read key is refused here and reads the rows
-- directly. Narrower fails closed; broader would be the bug.
--
-- No advisory lock and no `for update`: this is a read, and a balance is a sum over an
-- append-only ledger, so a concurrent append means the next read returns a newer true
-- number rather than this one returning a wrong one.
create or replace function app.authorization_balance(p_authorization_line uuid)
returns int
language plpgsql stable security definer set search_path = public as $$
declare
  v_tenant uuid := app.current_tenant_id();
  v_line_tenant uuid;
begin
  if not app.is_aal2() then
    raise exception
      'CAREOS_AAL2_REQUIRED: a verified session is required to read authorised minutes'
      using errcode = '42501';
  end if;

  select l.tenant_id into v_line_tenant
    from public.service_authorization_line l
   where l.id = p_authorization_line;

  if v_line_tenant is null or v_tenant is null or v_line_tenant <> v_tenant then
    raise exception 'CAREOS_NOT_FOUND: authorization line' using errcode = 'P0001';
  end if;

  if not app.has_perm('authorization.read') then
    raise exception
      'CAREOS_FORBIDDEN: these authorised minutes are not yours to read'
      using errcode = '42501';
  end if;

  return app.authorization_balance_internal(p_authorization_line);
end $$;
revoke all on function app.authorization_balance(uuid) from public, anon;
grant execute on function app.authorization_balance(uuid) to authenticated;

-- ══ 4 · visit_exception.kind — expand-only widening ═══════════════════════════════════
-- Drop-and-add, additive in both directions: all seventeen shipped kinds are carried
-- forward verbatim, so no existing row can be invalidated and no detector can stop writing.
-- The constraint keeps its system-assigned name so nothing that greps the catalog for it
-- has to learn a new one.
--
--   authorization_shortfall — raised by section 7 of this file.
--   billing_hold            — the readiness gate's finding. Verified: 0065_billing_readiness
--                             computes gaps but raises no exception, so nothing writes this
--                             value yet. It is added here because the story asks for it and
--                             because a CHECK widening is expand-phase work that belongs
--                             with the first migration in this epic that touches the
--                             constraint. Nothing in this file writes it.
--
-- billing_takeback, which the D-034 design lists as "(reserved)", is deliberately NOT added.
-- A reserved enum value nobody writes is a promise living in a schema, and D-034's method is
-- that a boundary is stated by concept and enforced structurally rather than reserved in
-- advance. It arrives with its writer or not at all.
alter table public.visit_exception drop constraint visit_exception_kind_check;
alter table public.visit_exception add constraint visit_exception_kind_check check (kind in (
  'location_unverified','low_accuracy','outside_geofence','location_unavailable',
  'late_start','early_end','long_visit','short_visit','missing_clock_out','missed_visit',
  'overlapping_visits','impossible_travel','manual_correction','duplicate_visit',
  'evv_rejected','payroll_mismatch','documentation_missing',
  'billing_hold','authorization_shortfall'));

-- ══ 5 · The raiser, re-declared for one narrow reason: the D-024 projection ═══════════
-- Re-declared exactly as 0047 re-declared app.queue_notification to add template keys, and
-- as 0061 and 0062 re-declare 0050's approval RPC. The signature is unchanged, so D-029's
-- drop-and-recreate rule does not apply — that rule exists because `create or replace` with
-- NEW arguments overloads and breaks PostgREST named-argument resolution, and there are no
-- new arguments here. Every line below is byte-identical to 0047 except the guard, which is
-- the entire point of this section.
--
-- WHY. app.raise_visit_exception_internal projects verification_status='exception' onto the
-- visit and bumps visit.row_version. For the seventeen shipped kinds that is exactly right:
-- every one of them is a finding about evidence on work that has already happened, and 0045
-- §1 defines verification_status as "did the evidence hold up?".
--
-- The two billing kinds are not that, and letting them through the same projection does two
-- concrete harms:
--   * A visit scheduled for next Tuesday would be marked 'exception' on the verification
--     axis before anyone attempted it. The evidence has not failed; it does not exist yet.
--     That puts a payer-coverage problem into the clinical verification queue and makes the
--     queue less trustworthy, which is how an exception queue dies.
--   * row_version is the SCHEDULING surface's optimistic-concurrency token. A back-office
--     sweep bumping it on a FUTURE visit manufactures a keep-both conflict for a coordinator
--     who changed nothing — precisely the failure D-034's design names when it forbids the
--     billing_status projection from touching row_version. A cron job that hands schedulers
--     merge conflicts every five minutes is worse than no detector.
-- So the projection is skipped for these two kinds and for these two only. The audit event,
-- the outbox event and the PHI guard are untouched: invariant 7 holds identically for a
-- machine-detected shortfall and for a machine-detected missed clock-out.
create or replace function app.raise_visit_exception_internal(
  p_tenant uuid, p_visit uuid, p_caregiver uuid, p_kind text, p_severity text,
  p_detected_by text, p_rule_key text, p_evidence jsonb, p_dedupe_key text,
  p_source_event uuid, p_actor uuid
) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  v_id uuid;
  -- No session tenant ⇒ this is the cron sweep, where the audit/outbox triggers no-op
  -- by design (the 0011 seed-guard). The system emitters carry those paths instead, so
  -- invariant 7 holds for a machine-detected exception exactly as for a human act.
  v_system boolean := app.current_tenant_id() is null;
begin
  -- Invariant 5 / D-030, stated legibly before the CHECK states it structurally.
  -- Two clauses because they catch different mistakes: the `?|` test is the exact
  -- predicate the CHECK enforces (top-level keys), and the regex reaches keys nested
  -- inside an evidence object, which a CHECK cannot express cheaply. The regex matches
  -- a QUOTED key, so 'latency' and 'geofence_radius_m' are unaffected.
  if p_evidence ?| array['lat','lng','latitude','longitude',
                         'coordinates','geo','point']::text[]
     or p_evidence::text ~ '"(lat|lng|latitude|longitude|coordinates|geo|point)"[[:space:]]*:'
  then
    raise exception
      'CAREOS_PHI_LEAK: exception evidence carries IDs and numbers, never coordinates'
      using errcode = 'P0001';
  end if;

  insert into public.visit_exception
    (tenant_id, visit_id, caregiver_id, kind, severity, detected_by, rule_key,
     dedupe_key, evidence, source_event_id, created_by)
  values
    (p_tenant, p_visit, p_caregiver, p_kind, p_severity, p_detected_by, p_rule_key,
     coalesce(p_dedupe_key, 'visit:' || p_visit::text), coalesce(p_evidence, '{}'::jsonb),
     p_source_event, p_actor)
  on conflict on constraint uq_visit_exception_dedupe do nothing
  returning id into v_id;

  if v_id is null then
    return null;                        -- already raised: the sweep is idempotent
  end if;

  -- D-024: the projection follows the ledger. Promote from pending/verified only —
  -- a visit already under manual_review is not demoted by a second finding, and the
  -- column is definer-writable only (the 0045 column-grant tightening).
  -- ST-262: the verification axis answers "did the evidence hold up?" (0045 §1). The two
  -- billing kinds are findings about a payer's grant, not about evidence, and are routinely
  -- raised on visits nobody has worked yet — so they do not move that axis and do not touch
  -- the scheduler's row_version. Their own axis is visit.billing_status, a fifth and
  -- independent projection that arrives with its writer in ST-269 (D-024).
  if p_kind not in ('billing_hold','authorization_shortfall') then
    update public.visit
       set verification_status = 'exception',
           updated_at = now(), row_version = row_version + 1
     where id = p_visit and verification_status in ('pending','verified');
  end if;

  if v_system then
    perform app.emit_audit_system(p_tenant, 'system', 'visit_exception.' || p_kind,
      'visit_exception', v_id,
      jsonb_build_object('visit_id', p_visit, 'caregiver_id', p_caregiver,
                         'kind', p_kind, 'severity', p_severity));
  end if;                               -- session path: trg_visit_exception_audit fired

  perform app.emit_event_internal(p_tenant, p_actor, 'visit.exception.raised',
    'visit_exception', v_id,
    jsonb_build_object('visit_id', p_visit, 'kind', p_kind, 'severity', p_severity));

  -- docs/17 §9, management by exception: a location that could not be verified is the
  -- one raise that pages the desk from here. missing_clock_out and missed_visit are
  -- notified by their own detectors (caregiver first, then the desk), so notifying
  -- again here would double-page. DN-0047b: §9 also asks for overlap and
  -- impossible-travel nudges; those need their own registered template keys and are
  -- deferred with the rest of the §9 catalog — both kinds are 'critical' and surface at
  -- the top of the queue meanwhile.
  if p_kind in ('location_unverified','low_accuracy','outside_geofence',
                'location_unavailable') then
    perform app.notify_visit_verifiers(p_tenant, 'visit.location_unverified', p_visit,
      p_kind || ':' || v_id::text);
  end if;

  return v_id;
end $$;
revoke all on function app.raise_visit_exception_internal(
  uuid, uuid, uuid, text, text, text, text, jsonb, text, uuid, uuid)
from public, anon, authenticated;

-- ══ 6 · app.authorization_shortfall_scan — the arithmetic, and the one join ═══════════
-- Every ST-261 column this file reads beyond the balance itself is referenced HERE and
-- nowhere else. No grants: definer plumbing behind the detector, exactly as
-- app.notify_visit_verifiers sits behind 0047's raiser.
--
-- THE ARITHMETIC, IN THREE LINES OF ENGLISH:
--   remaining  = app.authorization_balance_internal on one live authorisation line. One
--                definition of a balance, reused — the detector and the granted read cannot
--                disagree about a client's position.
--   committed  = the running total of scheduled-but-unworked minutes for that line's client
--                and service type, inside that authorisation's own window, in chronological
--                order.
--   shortfall  = the FIRST visit at which committed STRICTLY exceeds remaining.
-- Strictly: at exactly remaining the grant still covers the work and there is nothing to
-- say. The pgTAP file probes that boundary from both sides, because a rule that fires one
-- minute early is a false accusation and false accusations are how an exception queue dies.
--
-- ATTRIBUTION IS NOT THIS FUNCTION'S TO DECIDE. A visit is eligible for an authorisation
-- when it is the same client, the same service type, and its agency work date falls inside
-- [effective_from, effective_to] — three facts ST-261 put on the rows, none of them invented
-- here. `effective_to` is NOT NULL by ST-261's deliberate choice, so there is no open-ended
-- grant to reason about. WHICH of the eligible grants the visit actually draws from is
-- app.authorization_line_for (§2c), which is 0065's rule extracted rather than a second
-- opinion — one visit, one line, and the same line a charge would use. Superseded versions
-- never appear because app.authorization_positions is built from heads.
--
-- A REVOCATION IS NOT A SPECIAL CASE, BUT IT IS NOT A NO-OP EITHER. The previous version of
-- this scan said a revocation needs no handling because "a revocation's lines carry zero
-- units". That is a convention 0064 states and nothing enforces, and where it does not hold
-- the detector went silent on the loudest case it has: a revocation carrying no lines at all
-- joined to nothing, so a client whose grant had been withdrawn and whose calendar was still
-- full produced zero findings. app.authorization_positions closes that by keying a position
-- to the (chain, service) rather than to a line row, and reporting zero authorised minutes
-- when the head no longer authorises the service — which is a revocation, and equally an
-- amendment that simply drops a service. Verified both ways in pgTAP: zero-unit lines and no
-- lines at all now both raise.
--
-- THE DATE IS THE AGENCY'S, NOT UTC's. app.tenant_work_date (0061) is the same function
-- that decides which day a shift lands on for payroll, and an authorisation window is a
-- calendar span a human read off a payer document. A `::date` cast here would run in the
-- cron session's zone and could push an evening visit into the day after the grant expires.
-- Using the shipped helper means the billing calendar and the payroll calendar are the same
-- calendar, which is the only version of this anyone can explain to a surveyor.
--
-- MINUTES ARE WHOLE AND FLOORED, matching 0045 and 0050: a 90-minute-and-40-second window
-- commits 90 minutes. Rounding up would silently invent commitment the schedule does not
-- contain.
--
-- KNOWN GAP, NAMED RATHER THAN HIDDEN — DN-0068a. Work already delivered and approved but
-- not yet charged has written no draw (ST-269's app.derive_charge writes it), so `remaining`
-- overstates the true position for exactly as long as a visit sits approved-and-uncharged.
-- The detector therefore UNDER-fires. That is the safe direction for an advisory rule — it
-- misses a warning, it never manufactures one — and D-034's design is explicit that this
-- posture is advisory and never blocking, because a product that refuses to schedule care
-- because a unit count ran out is a product that hurts a client to protect an invoice.
-- Closing the gap means adding a pending term over head-of-chain approved_work_segment rows
-- with no matching authorization_draw.segment_id, and it must read approved_minutes — the
-- human's decision — and never public.verified_visit.verified_minutes, which deliberately
-- does not fold corrections in (0050 §7). That belongs with ST-269, which owns the draw.
--
-- p_now is the injectable clock (D-016), and it is load-bearing rather than decorative:
-- only visits scheduled at or after it count as committed, so the same fixture at two
-- clocks yields two answers and temporal correctness is testable without waiting for the
-- wall clock. A visit whose start has already passed with no clock-in is not counted — that
-- is a lateness or missed-visit question and 0047's detectors own it. It is also why
-- section 8 runs this rule LAST: detect_missed_visits moves stale rows out of 'scheduled'
-- first, so a no-show is not counted as committed care.
create or replace function app.authorization_shortfall_scan(
  p_client uuid, p_now timestamptz
) returns table (
  tenant_id uuid, client_id uuid, service_type_id uuid, authorization_line_id uuid,
  visit_id uuid, remaining_minutes int, committed_minutes int, visit_minutes int
)
language sql stable security definer set search_path = public as $$
  with live as (
    select k.tenant_id            as tenant_id,
           k.client_id            as client_id,
           k.service_type_id      as service_type_id,
           k.authorization_line_id as line_id,
           k.line_seq             as line_seq,
           k.effective_from       as effective_from,
           k.effective_to         as effective_to,
           k.remaining_minutes    as remaining_minutes
      from app.authorization_positions(p_client) k
  ),
  upcoming as (
    select v.tenant_id       as tenant_id,
           v.client_id       as client_id,
           v.service_type_id as service_type_id,
           v.id              as visit_id,
           v.scheduled_start as scheduled_start,
           app.tenant_work_date(v.tenant_id, v.scheduled_start) as work_date,
           floor(extract(epoch from (v.scheduled_end - v.scheduled_start)) / 60)::int
                             as visit_minutes
      from public.visit v
     where v.status = 'scheduled'
       and v.service_type_id is not null
       and v.scheduled_start >= p_now
       and (p_client is null or v.client_id = p_client)
       and not exists (select 1 from public.visit_event e
                        where e.visit_id = v.id and e.event_type = 'clock_in')
  ),
  -- ONE VISIT, ONE LINE. This is §2c's rule — most minutes left, `seq` as the tiebreak —
  -- applied to the whole calendar in a single pass rather than called once per visit.
  --
  -- WHY IT IS WRITTEN OUT HERE INSTEAD OF CALLING app.authorization_line_for. It was called
  -- per visit first, and that is a chain walk per visit: measured on 500 clients with
  -- three-version chains and 5,000 upcoming visits, the per-visit call took 6.4 seconds
  -- against 0.22 for this `distinct on`, and 1.8 for the wrong implementation it replaces.
  -- A five-minute sweep can afford the second one and should not be asked to afford the
  -- first. The ordering below is byte-identical to §2c's and the pgTAP file ties them
  -- together on output rather than on trust: the finding raised for the two-grant client is
  -- asserted to name exactly the line app.authorization_line_for returns for that visit, so
  -- the two cannot drift apart without a test going red. §2c remains the canonical
  -- single-visit statement of the rule and the form 0065 §3.7 should adopt.
  attributed as (
    select distinct on (u.visit_id)
           k.tenant_id, k.client_id, k.service_type_id, k.line_id, k.remaining_minutes,
           u.visit_id, u.scheduled_start, u.visit_minutes
      from upcoming u
      join live k on k.tenant_id = u.tenant_id
                 and k.client_id = u.client_id
                 and k.service_type_id = u.service_type_id
                 and u.work_date between k.effective_from and k.effective_to
     order by u.visit_id, k.remaining_minutes desc nulls last, k.line_seq
  ),
  running as (
    select a.tenant_id, a.client_id, a.service_type_id, a.line_id,
           a.visit_id, a.visit_minutes, a.remaining_minutes,
           (sum(a.visit_minutes) over (
              partition by a.line_id
              order by a.scheduled_start, a.visit_id
              rows between unbounded preceding and current row))::int as committed_minutes
      from attributed a
  )
  select r.tenant_id, r.client_id, r.service_type_id, r.line_id, r.visit_id,
         r.remaining_minutes, r.committed_minutes, r.visit_minutes
    from running r
   where r.committed_minutes > r.remaining_minutes
$$;
revoke all on function app.authorization_shortfall_scan(uuid, timestamptz)
from public, anon, authenticated;

-- ══ 7 · app.detect_authorization_shortfall — the detector ═════════════════════════════
-- The 0047 §7 detector contract, honoured exactly: returns the count of NEW exceptions,
-- never raises on a finding, safe to run concurrently, safe to run every five minutes
-- forever. Idempotency is the dedupe key, not an error (the 0023 assign_visit posture).
--
-- ONE FINDING PER AUTHORISATION LINE, on the visit where the position first goes negative.
-- Every later visit in that run restates the same fact, and a detector that raised on all of
-- them would bury the one row a coordinator can act on under nine they cannot. `distinct on
-- (line) order by committed_minutes` picks the tipping visit because the running total is
-- monotonic in scheduled order. The dedupe key names the line, so if a client genuinely
-- holds two live grants with overlapping windows, each short grant is its own finding rather
-- than one silently swallowing the other.
--
-- caregiver_id is NULL, deliberately. visit_exception.caregiver_id means "the person this
-- finding is about", and 0047's read policy shows that person their own findings. An
-- authorisation shortfall is the agency's position with a payer: it is not the caregiver's
-- conduct, it is not something they can fix, and putting it in their queue would both
-- misattribute it and tell a field worker something about a client's payer coverage their
-- job does not require. Verified against the two consumers of visit_exception.kind — 0048's
-- trust score deducts only for ('impossible_travel','overlapping_visits'), and 0051's
-- workforce analytics counts by explicitly named kinds with no catch-all total — so neither
-- new kind can silently cost a caregiver a point.
--
-- No notification. app.queue_notification validates template_key against a CLOSED map and
-- raises CAREOS_BAD_TEMPLATE on an unregistered key (0047 M4), so "Claim denied for
-- Evelyn M." is structurally unreachable rather than merely discouraged. The
-- billing.authorization_low key is ST-265's to register, in the same migration that
-- re-declares the map; inventing it here would mean two lanes re-declaring one function.
create or replace function app.detect_authorization_shortfall(
  p_client uuid default null, p_now timestamptz default now()
) returns int
language plpgsql security definer set search_path = public as $$
declare
  r record;
  v_new int := 0;
  v_id uuid;
begin
  for r in
    select distinct on (s.authorization_line_id)
           s.tenant_id, s.client_id, s.service_type_id, s.authorization_line_id,
           s.visit_id, s.remaining_minutes, s.committed_minutes, s.visit_minutes
      from app.authorization_shortfall_scan(p_client, p_now) s
     order by s.authorization_line_id, s.committed_minutes
  loop
    -- IDs and integers only (invariant 5). No client name, no dates of service, no
    -- authorization_ref, no unit_grain, no amount — there are no amounts in wave 2 to leak.
    -- client_id is omitted as redundant rather than as unsafe: visit_id already resolves to
    -- it under RLS, and a payload should carry what a reader needs and not one field more.
    v_id := app.raise_visit_exception_internal(
      r.tenant_id, r.visit_id, null, 'authorization_shortfall', 'warning', 'rule',
      'sweep.authorization_shortfall',
      jsonb_build_object(
        'authorization_line_id', r.authorization_line_id,
        'service_type_id',       r.service_type_id,
        'remaining_minutes',     r.remaining_minutes,
        'committed_minutes',     r.committed_minutes,
        'visit_minutes',         r.visit_minutes,
        'overage_minutes',       r.committed_minutes - r.remaining_minutes),
      'line:' || r.authorization_line_id::text, null, null);
    if v_id is not null then v_new := v_new + 1; end if;
  end loop;
  return v_new;
end $$;
revoke all on function app.detect_authorization_shortfall(uuid, timestamptz)
from public, anon, authenticated;

-- ══ 8 · Registered in the sweep that already runs ═════════════════════════════════════
-- No second sweep, no second cron entry, no second heartbeat. 0047 already schedules
-- careos_visit_sweep every five minutes through app.run_job with a pre-seeded heartbeat;
-- this re-declares the sweep body to call one more rule and leaves the registration, the
-- interval and the heartbeat exactly where they are.
--
-- LAST IN THE SEQUENCE, on 0047's own stated reason: "the order matters, because marking a
-- visit missed changes what the later rules see". detect_missed_visits moves stale
-- 'scheduled' rows to 'missed' before this rule reads them.
--
-- The result gains one key and the total gains one term. Nothing asserts on the object as a
-- whole — 0047's pgTAP reads individual keys — and no application code consumes the return
-- value at all; app.run_job discards it and records the heartbeat.
--
-- A NOTE FOR WHOEVER ADDS THE SEVENTH RULE: app.run_job wraps the whole tick in one
-- exception handler, so a detector that RAISES does not merely fail itself — it rolls the
-- entire tick back and reds the heartbeat. That is the correct loud failure, and it is why
-- every rule in this sweep returns a count and swallows nothing.
create or replace function app.sweep_visit_exceptions(p_now timestamptz default now())
returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_missing_clock_out int;
  v_missed int;
  v_overlap int;
  v_travel int;
  v_docs int;
  v_auth_shortfall int;
begin
  v_missing_clock_out := app.detect_missing_clock_out(p_now);
  v_missed            := app.detect_missed_visits(p_now);
  v_overlap           := app.detect_overlapping_visits(null, p_now);
  v_travel            := app.detect_impossible_travel(null, p_now);
  v_docs              := app.detect_documentation_gaps(null, p_now);
  v_auth_shortfall    := app.detect_authorization_shortfall(null, p_now);
  return jsonb_build_object(
    'ok', true,
    'swept_at', p_now,
    'missing_clock_out', v_missing_clock_out,
    'missed_visit', v_missed,
    'overlapping_visits', v_overlap,
    'impossible_travel', v_travel,
    'documentation_missing', v_docs,
    'authorization_shortfall', v_auth_shortfall,
    'total', v_missing_clock_out + v_missed + v_overlap + v_travel + v_docs
             + v_auth_shortfall);
end $$;
revoke all on function app.sweep_visit_exceptions(timestamptz)
from public, anon, authenticated;
-- No grant at all: the only caller is app.run_job under pg_cron, which executes as the job
-- owner. A client that wants a fresh queue reads the tables; it does not drive the engine
-- (invariant 6 — service_role never appears in a request path either).
