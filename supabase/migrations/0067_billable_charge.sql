-- ST-268 · Migration 0067 — billable_charge: the monetary assertion, and the single
-- foreign key that makes billing for work nobody approved structurally impossible.
--
-- D-034 clause 1 draws the line this file implements. The record of *what care a payer
-- authorised, what care was verified and approved, and what is owed for it* lives here.
-- Everything past that is out of scope BY CONCEPT, not merely by table name: this file
-- records no cash receipt, no payment, no remittance, no receivable balance or aging, no
-- adjustment against a receivable, no write-off, no general-ledger account, no trial
-- balance and no card or bank credential — and no column, no enum value and no account
-- name that expresses one. That distinction is the whole control: an enum value named
-- `cash` on a ledger table satisfies a table-name refusal and defeats its entire purpose.
-- `kind` therefore admits exactly two values, 'charge' and 'reversal', and a third naming
-- money movement may not be added to it. Doc 01's "never the accounting book of record"
-- non-goal survives on one refusal — Selmou AI records no payment, so it cannot age a
-- receivable, reconcile to cash, or produce a trial balance.
--
-- ═══ THE ANTI-FRAUD SPINE, AND IT COSTS ONE FOREIGN KEY ══════════════════════════════
-- `segment_id uuid not null references public.approved_work_segment(id)`.
-- public.approved_work_segment has NO INSERT GRANT TO `authenticated` AT ALL, refuses
-- self-approval by a TOTAL CHECK (`chk_approved_work_segment_no_self`, total because
-- caregiver_id is NOT NULL), and is append-only behind app.forbid_mutation()
-- [0050 §3, :152-231]. Therefore billing for work nobody approved requires forging a row
-- on a table with no write grant, a total no-self constraint, and an immutability
-- trigger. That is the strongest anti-fraud claim in the product and it costs one
-- foreign key. `caregiver_id` and `visit_id` are carried on the charge and pinned to the
-- segment by a COMPOSITE foreign key (§2), so the denormalisation cannot lie, and
-- `chk_billable_charge_no_self` refuses at the constraint layer what the RPC refuses with
-- a legible CAREOS_SELF_BILLING: you cannot bill your own work.
--
-- ═══ WHAT NO MODEL DOES HERE, AT ANY TIER, EVER (invariant 13) ═══════════════════════
-- No model computes a rate. No model decides how many units a visit is worth. No model
-- decides whether a visit is billable. No model adjudicates anything. No model approves,
-- releases or reverses a charge. No model decides that an authorisation covers a service,
-- that a service date falls inside a window, or that a caregiver's credential was valid
-- at the time of service. No model computes, converts, sums, prorates, estimates or
-- rounds a dollar, a minute, a unit, a percentage or a date. No model supplies the
-- meaning of a payer's code from anything but a row a named human verified, and where no
-- such row exists it says so and stops.
--
-- Every number in this file is arithmetic over an append-only ledger, computed in SQL, in
-- `numeric`, with boundary-probing pgTAP, exactly as 0050 computes a paid minute. Strip
-- every model out of this epic and the money still moves; only the sentences go missing.
-- That is the test. app.derive_charge takes one uuid and reads rows; there is no seam
-- here for a completion to enter, and none may be added.
--
-- ═══ ROUNDING, AND WHY `numeric` IS LOAD-BEARING ═════════════════════════════════════
-- Money is `numeric(12,2)` (docs/07 §1.2, ratified explicitly in D-034 rather than
-- defaulted into) and it crosses the wire as a DECIMAL STRING — PostgREST returns numeric
-- as a JSON string precisely to preserve it, and every RPC in this file returns amounts,
-- rates and units as text for the same reason. The display layer never calls Number() on
-- them, never sums, never multiplies, never rounds.
--
--   amount = round(units * resolved_rate, 2), HALF AWAY FROM ZERO, in numeric.
--
-- The ::numeric discipline is load-bearing and not decoration, exactly as 0050 says of
-- app.round_minutes [0050:360-374]: round(double precision) is BANKER'S rounding in
-- Postgres (round(2.5::float8) = 2), so a float path would round half of all boundary
-- cases toward even and quietly shave money off half the invoices in the agency.
-- round(numeric, int) is half-away-from-zero. `chk_billable_charge_amount_is_the_product`
-- makes any other value UNREPRESENTABLE by any future writer, importer or fixture — a
-- charge whose amount does not equal its own multiplication cannot be written at all.
-- `chk_billable_charge_units_is_the_conversion` does the same one step earlier, for the
-- minutes→units conversion, so the entire arithmetic chain is a constraint rather than a
-- convention. The pgTAP file probes the boundaries specifically, because this is the kind
-- of defect that is invisible in every test that does not sit exactly on one.
--
-- ═══ MINUTES IN, UNITS ON THE ROW — AND THERE ARE TWO GRAINS, NOT ONE ════════════════
-- Authorisations are stored in MINUTES. Subtracting approved *minutes* from authorised
-- *units* is dimensionally invalid arithmetic, and that bug is the reason the whole
-- discipline exists: `authorization_draw.minutes_delta` is SIGNED MINUTES, so the
-- burn-down never converts at all — one dimension in, one dimension out.
--
-- THE TRAP, NAMED (DN-0067f). TWO tables carry a unit shape and they are not the same
-- shape. `service_authorization_line` carries unit_grain / minutes_per_unit /
-- partial_unit_rule: that is the shape THE PAYER GRANTED IN, and its only arithmetic job
-- is `authorized_minutes = authorized_units * minutes_per_unit` (0064's
-- chk_sal_minutes_are_the_product). `billing_policy` carries unit_grain /
-- minutes_per_unit / unit_rounding, and 0066 says in words that this is "the unit shape
-- THE RATE IS QUOTED IN". A charge prices minutes at a rate, so the conversion it must
-- use is the RATE's — pricing a 15-minute grant at an hourly rate through the grant's
-- grain overstates the bill FOURFOLD, silently, on every visit, and every CHECK in this
-- file would still hold because the row would be internally consistent about the wrong
-- number. So: the charge snapshots the POLICY's grain, and the authorisation line is read
-- for exactly one thing, the payer the grant belongs to. The two vocabularies are
-- deliberately the same closed set ('floor','ceil','exact') because, as 0066 puts it,
-- they are the same question asked on two rows.
--
-- Whether a 7-minute visit against a 15-minute rate grain bills one unit, zero or a
-- fraction stays a PAYER RULE and not an engineering default — it is `unit_rounding` on
-- the rate row a human configured, snapshotted onto the charge.
--
-- ═══ EVERY CHARGE SNAPSHOTS WHAT IT WAS COMPUTED FROM ════════════════════════════════
-- billing_policy is versioned but resolvable-live and `payer` is mutable config, so an
-- append-only charge storing only a payer id and an amount cannot be re-derived after
-- anyone edits a rate — which happens at minimum annually — and "arithmetic a caregiver
-- could reproduce on paper" becomes unreproducible on its first birthday. policy_id,
-- policy_version_no, resolved_rate, units, unit_grain, unit_rounding, minutes_per_unit,
-- approved_minutes, payer_id, authorization_line_id and `basis` are ALL NOT NULL.
-- D-014's binding idiom; `evv_submission.adapter_version` is the shipped precedent.
--
-- ═══ AND IT SNAPSHOTS THE RATE IN FORCE ON THE DATE OF SERVICE, NOT TODAY'S ══════════
-- The ladder is resolved at the segment's `work_date`, never at now(). 0066 states the
-- contract in DN-0066e and this file is the story it was written for: "`p_at` IS THE DATE
-- THE WORK WAS DONE, NOT now() … a charge derivation must always pass the work date …
-- a visit-keyed helper defaulting to now() is a trap that would price late-billed work at
-- today's rate." A January visit billed in March priced at March's rate is unreproducible
-- from the visit's own facts, contradicts the "re-derives identically after the policy row
-- changes" property this whole snapshot exists to give, and is exactly what a payer audit
-- finds. work_date is the human's attested calendar day, frozen on the append-only segment
-- the charge names; `(work_date::timestamp at time zone 'UTC')` is the exact inverse of
-- the `(instant at time zone 'UTC')::date` map 0050 and 0061 use, so the instant is a pure
-- function of stored rows and the same charge re-derives to the same rate in any session,
-- in any zone, years later. The consequence is deliberate and is the correct one: if no
-- rate was in force on the service date, the ladder says so and the derivation stops. An
-- agency that back-dates its rate ladder can bill back-dated work; one that cannot, gets a
-- refusal rather than an invented number (DN-0067e's posture, applied to time).
--
-- ═══ AND IT CANNOT DRAW MORE THAN THE AUTHORISATION HAS LEFT ═════════════════════════
-- The readiness gate asks only the binary question — "is there anything left on this
-- line" — and says in words that "enough minutes for THIS visit" is deliberately not its
-- question [0065 §3]. Nothing else stood between a 90-minute charge and a line with 10
-- minutes on it, so the burn-down could go NEGATIVE: an agency asserting it is owed for
-- care a payer never authorised, with the evidence of the overdraw sitting in its own
-- ledger. Both writing RPCs now refuse it with CAREOS_AUTHORIZATION_SHORTFALL, computed
-- from app.authorization_balance_internal — the SAME inner body the readiness gate and the
-- shortfall detector share, never a second sum, so the three engines are structurally
-- unable to disagree about a client's remaining minutes. The boundary is inclusive: a draw
-- that lands exactly on zero is authorised time used exactly, and is allowed.
--
-- ═══ THE CHARGE READS THE HUMAN'S DECISION, NOT THE CLOCK ════════════════════════════
-- `approved_minutes` comes off the head-of-chain approved_work_segment and is NEVER
-- recomputed from app.compute_visit_minutes at charge time, because a correction landing
-- after approval would then silently bypass the approver. And it must never read
-- public.verified_visit.verified_minutes, which DELIBERATELY does not fold corrections in
-- while app.compute_visit_minutes does — 0050 says outright that the latter "is the one
-- that feeds money" [0050:392-397; 0045:240-247]. This is the easiest way for a billing
-- build to be silently and expensively wrong, and it is invisible except on corrected
-- visits. Hence the comment at the one call site, and the pgTAP case that approves 90
-- minutes on a visit whose clock ledger says 95 and asserts the charge says 90.
--
-- ═══ CORRECTIONS: THERE IS NO VOID AND NO STATUS THAT MOVES ══════════════════════════
-- Every correction is an APPEND (invariant 1). Correcting an amount is a new charge with
-- supersedes_id, a MANDATORY change_reason, a `release` draw on the antecedent's line and
-- a `draw` on the new one. A never-should-have-been-billed charge is a `kind='reversal'`
-- row with units = 0, amount = 0, a mandatory reason and a compensating release — the
-- mirror of approved_work_segment.decision='rejected' with zero minutes and a mandatory
-- note. AND A REVERSED VISIT CAN BE BILLED AGAIN: app.correct_charge takes the reversal as
-- its antecedent and appends a fresh charge over it, with a reason — because a reversal
-- entered by mistake is an ordinary event and "this visit is unbillable forever" is not an
-- outcome a ledger may reach by accident. It writes no release in that case: the reversal
-- already gave the minutes back, and crediting them twice would make the ledger claim a
-- grant has more time on it than the payer granted.
-- Both antecedents survive; nothing is rewritten. `change_reason` is staff free text
-- about a named person's care and stays OUT of every payload — its lawful home is this
-- column, on an AAL2-gated PHI table, the same posture 0050 took with approval_note.
--
-- ═══ WHAT THIS FILE IS NOT ALLOWED TO DECIDE ═════════════════════════════════════════
-- (a) RETENTION — condition 7 of D-034. V14 (COMAR 10.07.05.15's five years after
--     discharge vs Health-General §4-403's seven years after the record is made) and V21
--     (whether financial and claims records carry a clock distinct from the clinical
--     record) are BOTH UNRULED. No retention behaviour of any kind is implemented on this
--     table: no purge, no expiry column, no TTL, no archival job. The `6-year COMAR
--     default` comment at docs/07:1103 is expressly NOT inherited. When counsel rules,
--     retention arrives as its own migration with its own evidence path.
-- (b) ANY MARYLAND SPECIFIC — clause 2 is held open on V10/V17/D-Q16. No Maryland field
--     name, transaction set, segment layout, procedure code, modifier, unit definition or
--     filing window appears in this file, in its seeds, in its fixtures or in its tests.
--     `unit_grain` is free text supplied by a human transcribing a payer's own document;
--     this file neither enumerates grains nor knows what any of them mean.
-- (c) ANY EGRESS — clause 3 is held open on V12 and a docs/09 §6 register row. Nothing
--     here transmits. There is no vendor, no worker, no new queue, no pg_net call and NO
--     `service_role` anywhere in this layer (invariant 6). Billing rides the existing
--     outbox when clause 2 opens, for the same reason docs/13 §5 records that a dedicated
--     q_evv "would have bought nothing the outbox does not already guarantee".
-- (d) CAREOS_CHARGE_FROZEN — a charge already inside a CLOSED batch may not be
--     superseded; the correction must land in a LATER batch. public.billing_batch_line
--     does not exist yet, so this file CANNOT enforce it and does not pretend to. It is
--     owed by the batch migration, and the cheapest correct shape there is a BEFORE
--     INSERT trigger on public.billable_charge refusing a supersedes_id that already has
--     a batch line — additive, and it does not re-sign any function here (D-029).
-- (e) THE billing.read / billing.amounts COLUMN SPLIT — D-034 §5.1 splits reading holds
--     from reading the agency's negotiated rates. RLS gates ROWS, not columns, so this
--     file does the honest thing and refuses the whole table to `billing.read`: SELECT
--     requires `billing.amounts` or `billing.manage`. Every column of this table either
--     is money or points at money, and a coordinator clearing a hold reads
--     public.visit_exception, not this. The column-level posture for bill rates belongs
--     with the docs/09 §4 sensitive-column story that gives pay rates the same treatment;
--     a half-built version here would collide with it.
--
-- ═══ NAMED DESIGN NOTES (surfaced, not smuggled) ═════════════════════════════════════
-- DN-0067a · THE ADVISORY LOCK IS KEYED ON THE VISIT, NOT THE SEGMENT. The plan names
--   `careos_billing:<segment>`. A segment is per-visit, but a CORRECTED approval appends
--   a NEW segment — so the charge chain for one visit spans segments, and a per-segment
--   lock does not serialise the two writers who race across an approval correction. The
--   lock is therefore `careos_billing:<visit>`, which serialises exactly the set the
--   chain covers. Surfaced for the decision log; the namespace is an implementation
--   detail, not a ratified interface. AND IT IS NOT ENOUGH ON ITS OWN: a visit-keyed lock
--   does not serialise two visits drawing the same authorisation line, so both writing
--   RPCs additionally take `careos_auth:<client>` — the second namespace D-034 §4.3 names
--   — in that fixed order, immediately before the balance is read and the draw appended.
-- DN-0067b · A SECOND UNIQUENESS INDEX, STRICTLY STRONGER THAN THE RATIFIED ONE. The
--   plan ratifies `uq_billable_charge_live (segment_id, authorization_line_id) where
--   supersedes_id is null`. That is implemented VERBATIM below. It has a hole: because
--   the key is the SEGMENT, a re-approval (which appends a new segment) admits a SECOND
--   chain root for the same visit and the same authorisation line — a double bill that
--   no constraint refuses. `uq_billable_charge_live_visit_line (visit_id,
--   authorization_line_id) where supersedes_id is null` closes it, refuses strictly more,
--   and still permits the split billing across two authorisation lines that the ratified
--   key deliberately allows. Both ship. The ratified one becomes redundant and the
--   decision log should retire it; that is a decision entry, not a migration's to make.
-- DN-0067c · minutes_per_unit IS SNAPSHOTTED although the plan's column list omits it.
--   Without it `units` cannot be re-derived from `approved_minutes` after the
--   authorisation line is superseded, which defeats the snapshot's entire stated purpose.
--   It is also what makes chk_billable_charge_units_is_the_conversion expressible.
-- DN-0067d · NEITHER `amount` NOR `resolved_rate` REACHES AN AUDIT OR OUTBOX PAYLOAD.
--   D-034 §5.3's egress table marks Amount ✗ for outbox, audit, notification and
--   telemetry: it is the one number whose disclosure has independent value and which no
--   subscriber needs. A rate is the agency's negotiated position and travels no further.
--   IDs, enums, minutes and units travel; money is refetched under RLS by a principal
--   holding billing.amounts. This is a deliberate TIGHTENING relative to 0050's
--   visit.hours.approved, and the pgTAP canary proves it in both directions.
-- DN-0067e · A ZERO RESOLVED RATE IS AN ERROR, NOT A FREE VISIT. The rate ladder seeds a
--   zero-rate tenant floor so the failure is loud at first use rather than an invented
--   number quietly working. app.derive_charge raises CAREOS_RATE_MISSING on a resolved
--   rate of zero. A genuinely unbilled service is a scheduling fact, not a $0.00 charge.
--
-- ═══ THE ONE-WAY DOOR THIS FILE WALKS THROUGH, NAMED BEFORE IT CLOSES ════════════════
-- THE BILLING GRAIN IS A PER-VISIT APPROVED SEGMENT, and public.visit is one caregiver to
-- one client (D-023). If the agency runs SHARED OR GROUP SHIFTS — one caregiver, two
-- clients, billing derived from a ratio — this grain is wrong, and correcting it on an
-- append-only ledger costs a new table plus a live-ledger migration plus every screen's
-- row shape. That question is open (Q-D) and it is a phone call. It is named here rather
-- than discovered later; this file invents no ratio, no divisor and no group entity.
--
-- ═══ PRECEDENTS COPIED RATHER THAN REINVENTED ════════════════════════════════════════
-- The Lane-B definer order — gate → sanity → existence → self-dealing refusal → advisory
-- lock → for update → state → arithmetic → idempotency → append → projection →
-- audit+outbox (0023); IDEMPOTENCY AS A RETURN VALUE, NEVER AN ERROR (0023 assign_visit,
-- 0050 approve_visit_hours); the head-of-chain "the row nothing supersedes" read ordered
-- by created_at then `seq` — seq, NOT id, because now() is the transaction timestamp and
-- a tiebreak on gen_random_uuid() is not a chain (0049, 0050:189); the seed-guarded
-- definer audit trigger (0011); IDs-and-enums payloads (0027, 0030); select-only grants
-- on a ledger a client could otherwise forge (0048, 0050); the one-line append-only
-- trigger form scripts/check-matrix.sh greps for (0048); the fifth orthogonal status axis
-- projecting an append-only ledger, never a widening of payroll_status whose terminal
-- 'exported' already means something else (D-024, 0045 §1); NOT bumping visit.row_version
-- from a back-office projection, because it is the scheduling surface's
-- optimistic-concurrency token and consuming it manufactures keep-both conflicts for
-- schedulers who changed nothing (0049, 0050:689).
-- @trace: ST-268, D-014, D-023, D-024, D-027, D-029, D-030, D-034

-- ══ 0 · Preconditions — this file states what it needs and refuses to apply without ═══
-- Five sibling migrations in this epic land ahead of this one (payer + coverage, the
-- authorisation ledger, the readiness gate, the rate ladder). PL/pgSQL resolves column
-- names at EXECUTION, not at CREATE, so a shape mismatch in any of them would apply
-- cleanly here and then fail at the first attempt to bill a real visit. That is the worst
-- available failure mode for money, so the dependency is asserted at apply time and named
-- exactly. Everything this block checks is an interface D-034 §4 states in words; if one
-- of these fires, the answer is a conversation between the two lanes, never a quiet
-- widening here.
do $$
declare
  v_missing text[] := '{}';
  v_scale   int;
  v_col     text;
begin
  -- Tables.
  if to_regclass('public.approved_work_segment') is null then
    v_missing := v_missing || 'table public.approved_work_segment (0050)'::text; end if;
  if to_regclass('public.payer') is null then
    v_missing := v_missing || 'table public.payer (D-034 wave 2)'::text; end if;
  if to_regclass('public.service_authorization') is null then
    v_missing := v_missing || 'table public.service_authorization (D-034 wave 2)'::text; end if;
  if to_regclass('public.service_authorization_line') is null then
    v_missing := v_missing || 'table public.service_authorization_line (D-034 wave 2)'::text;
  end if;
  if to_regclass('public.authorization_draw') is null then
    v_missing := v_missing || 'table public.authorization_draw (D-034 wave 2)'::text; end if;
  if to_regclass('public.billing_policy') is null then
    v_missing := v_missing || 'table public.billing_policy (D-034 wave 3)'::text; end if;

  -- Columns this file reads or writes by name.
  if to_regclass('public.service_authorization') is not null then
    if not exists (select 1 from information_schema.columns c
                    where c.table_schema = 'public'
                      and c.table_name = 'service_authorization'
                      and c.column_name = 'payer_id') then
      v_missing := v_missing || 'public.service_authorization.payer_id'::text; end if;
    if not exists (select 1 from information_schema.columns c
                    where c.table_schema = 'public'
                      and c.table_name = 'service_authorization'
                      and c.column_name = 'client_id') then
      v_missing := v_missing || 'public.service_authorization.client_id'::text; end if;
  end if;
  -- The authorisation line is read for ONE thing: the payer the grant belongs to. Its
  -- unit shape is the shape the PAYER GRANTED IN and is deliberately NOT consumed here
  -- (see DN-0067f in the header) — so it is not asserted here either, because asserting a
  -- column this file must not read would invite a future writer to start reading it.
  if to_regclass('public.authorization_draw') is not null then
    if not exists (select 1 from information_schema.columns c
                    where c.table_schema = 'public' and c.table_name = 'authorization_draw'
                      and c.column_name = 'authorization_line_id') then
      v_missing := v_missing || 'public.authorization_draw.authorization_line_id'::text; end if;
    if not exists (select 1 from information_schema.columns c
                    where c.table_schema = 'public' and c.table_name = 'authorization_draw'
                      and c.column_name = 'segment_id') then
      v_missing := v_missing || 'public.authorization_draw.segment_id'::text; end if;
    if not exists (select 1 from information_schema.columns c
                    where c.table_schema = 'public' and c.table_name = 'authorization_draw'
                      and c.column_name = 'minutes_delta') then
      v_missing := v_missing || 'public.authorization_draw.minutes_delta (SIGNED MINUTES)'::text;
    end if;
    if not exists (select 1 from information_schema.columns c
                    where c.table_schema = 'public' and c.table_name = 'authorization_draw'
                      and c.column_name = 'kind') then
      v_missing := v_missing || 'public.authorization_draw.kind (draw|release)'::text; end if;
    if not exists (select 1 from information_schema.columns c
                    where c.table_schema = 'public' and c.table_name = 'authorization_draw'
                      and c.column_name = 'change_reason') then
      v_missing := v_missing || 'public.authorization_draw.change_reason'::text; end if;
    if not exists (select 1 from information_schema.columns c
                    where c.table_schema = 'public' and c.table_name = 'authorization_draw'
                      and c.column_name = 'created_by') then
      v_missing := v_missing || 'public.authorization_draw.created_by'::text; end if;
    -- §3 adds authorization_draw.charge_id. If the authorisation lane already defined it,
    -- the two lanes have diverged on provenance and that is a conversation, not a merge.
    if exists (select 1 from information_schema.columns c
                where c.table_schema = 'public' and c.table_name = 'authorization_draw'
                  and c.column_name = 'charge_id') then
      v_missing := v_missing ||
        'public.authorization_draw.charge_id ALREADY EXISTS — 0067 §3 adds it; reconcile'::text;
    end if;
  end if;
  if to_regclass('public.billing_policy') is not null then
    foreach v_col in array array['version_no','bill_rate','unit_grain','minutes_per_unit',
                                 'unit_rounding','minimum_billable_minutes'] loop
      if not exists (select 1 from information_schema.columns c
                      where c.table_schema = 'public' and c.table_name = 'billing_policy'
                        and c.column_name = v_col) then
        v_missing := v_missing || ('public.billing_policy.' || v_col)::text;
      end if;
    end loop;
    -- THE RATE'S SCALE IS LOAD-BEARING. A rate stored finer than the charge snapshots it
    -- would be silently truncated on assignment, and chk_billable_charge_amount_is_the_
    -- product would then hold against a number nobody configured. Loud beats subtle where
    -- money is concerned (docs/07 §1.2 ratifies numeric(12,2) for money).
    select c.numeric_scale into v_scale from information_schema.columns c
     where c.table_schema = 'public' and c.table_name = 'billing_policy'
       and c.column_name = 'bill_rate';
    if v_scale is null or v_scale > 2 then
      v_missing := v_missing ||
        ('public.billing_policy.bill_rate must be numeric with scale <= 2 (found scale '
         || coalesce(v_scale::text, 'none') || ')')::text;
    end if;
  end if;

  -- Functions, by exact signature (D-029: a signature is an interface).
  if to_regprocedure('app.billing_readiness(uuid)') is null then
    v_missing := v_missing || 'function app.billing_readiness(uuid) (D-034 wave 2)'::text; end if;
  if to_regprocedure('app.resolve_billing_policy(uuid, uuid, timestamptz)') is null then
    v_missing := v_missing ||
      'function app.resolve_billing_policy(uuid, uuid, timestamptz) (D-034 wave 3)'::text;
  end if;

  if array_length(v_missing, 1) > 0 then
    raise exception
      'CAREOS_MIGRATION_PRECONDITION: 0067 (billable_charge) needs interfaces that are '
      'absent or differently shaped: %. 0067 states its dependencies rather than failing '
      'at the first real charge.', array_to_string(v_missing, '; ')
      using errcode = 'P0001';
  end if;
end $$;

-- ══ 1 · Permission catalog — seeded in the migration that enforces them ══════════════
-- Real config, so it belongs in the migration and not the synthetic seed (the 0011 / 0026
-- / 0047 precedent), with the per-tenant role wiring in the same breath so no key ships
-- orphaned — ST-238 found seven permissions in this codebase granted to nobody. Only the
-- two keys THIS file enforces are seeded; billing.read, billing.submit,
-- authorization.read and authorization.manage belong to the migrations that enforce them,
-- and `on conflict do nothing` keeps the order between the lanes irrelevant.
--
-- billing.submit is deliberately absent from this file: it is granted to NOBODY, which is
-- how "we do not transmit" becomes a fact about the database rather than a promise in a
-- document. It arrives with the batch migration that could otherwise use it.
insert into public.permission (key, description) values
  ('billing.amounts', 'See bill rates and the dollar figures derived from them'),
  ('billing.manage',  'Derive, correct and reverse charges')
on conflict (key) do nothing;

-- Wiring by role KEY across every tenant's system roles, idempotent (0026 §A / 0047 §1).
-- OWNER ONLY, and deliberately so. D-034 §5.1 puts these keys on a Biller and an Owner;
-- there is no `biller` system role in this codebase, and whether the agency has enough
-- back-office staff to separate charge creation from batch release is an OPEN FOUNDER
-- QUESTION (Q-E) whose answer changes who signs what. `payroll.manage` is explicitly NOT
-- reused: the payroll desk and the billing desk are different jobs even when they are the
-- same chair. Granting one correct role beats granting two speculative ones — the second
-- principal arrives with the maker-checker story that actually needs it.
insert into public.role_permission (role_id, permission_key)
select r.id, v.perm
from public.role r
join lateral (values
  ('owner', 'billing.amounts'),
  ('owner', 'billing.manage')
) as v(role_key, perm) on v.role_key = r.key
where r.is_system
on conflict do nothing;

-- ══ 2 · The composite key that stops the denormalisation lying ═══════════════════════
-- billable_charge carries visit_id and caregiver_id as well as segment_id. Both are
-- functionally determined by the segment, and both are needed at the constraint layer:
-- visit_id for DN-0067b's uniqueness index (Postgres has no cross-table unique index) and
-- caregiver_id so chk_billable_charge_no_self can be TOTAL. A denormalised copy that can
-- disagree with its source is a liability, so it is pinned by a COMPOSITE foreign key
-- rather than by a convention — which needs these unique constraints on the parent.
--
-- Additive DDL on an append-only table: a unique constraint builds an index and rewrites
-- no row, so this is expand-safe (invariant 12) and every existing segment already
-- satisfies it (id is the primary key, so both supersets are trivially unique).
alter table public.approved_work_segment
  add constraint uq_approved_work_segment_id_visit unique (id, visit_id);
alter table public.approved_work_segment
  add constraint uq_approved_work_segment_id_caregiver unique (id, caregiver_id);

-- ══ 3 · authorization_draw.charge_id — provenance, added from this side ══════════════
-- The draw ledger is created before this table exists, so it cannot carry a forward
-- reference to it. The column is added here, where the referent finally exists. NULLABLE
-- on purpose: not every draw comes from a charge — an opening position, a manual release
-- and a correction recorded by a coordinator are all lawful draws with no charge behind
-- them. A draw that DOES come from a charge says so, which is what makes the provenance
-- trail able to answer "which charge consumed these minutes" without inference.
--
-- AND IT CARRIES THE FOREIGN KEY, which the first cut of this file omitted. A bare uuid
-- named `charge_id` is not provenance — it is a number that can name a charge which does
-- not exist, or one in another tenant, and "which charge consumed these minutes" then has
-- an answer that cannot be checked. Two things follow from adding it, and both matter:
--   · the trail is real. A draw either names a charge that exists or names none.
--   · and 0064's D-034 clause-1 scanner passes for the right reason. That test flags any
--     money-named column on the authorisation tables UNLESS it is a single-column foreign
--     key to a table clause 1 explicitly admits — "a foreign key to an in-scope table is
--     provenance, not money", in its own words. Without the FK this column matched
--     `charge` and was flagged, correctly: the scanner was reading the schema and the
--     schema did not say what the comment said. The fix is the constraint, never the
--     scanner's pattern.
-- ON DELETE is deliberately absent: public.billable_charge is append-only and no row is
-- ever deleted, so a cascade rule would describe an act the product cannot perform.
--
-- THE STATEMENT ITSELF LIVES IN §5b, AFTER public.billable_charge EXISTS. It was written
-- here first and that was a forward reference: this file creates billable_charge in §5,
-- some 170 lines below, so a sequential apply into a clean database died here with
-- `relation "public.billable_charge" does not exist`. It survived review because it was
-- applied out-of-band against a database where the table already existed, and because
-- **pgTAP is structurally blind to this class of defect** — the suite runs against an
-- already-migrated database, so all 2623 assertions passed while a fresh deploy was
-- broken. Ordering is now checked by a from-scratch sequential apply, not by the suite.

-- ══ 4 · Audit emitter (definer; IDs, enums, minutes and units — never money) ═════════
-- The seed guard comes first (0011): migrations and synthetic seeding run with no session
-- tenant and must never fork the per-tenant audit chain.
--
-- DN-0067d, restated where a reader looks for it: `amount` and `resolved_rate` are NOT in
-- this payload and may not be added. D-034 §5.3 marks Amount ✗ for the audit ledger, the
-- outbox, notifications and telemetry — it is the one number whose disclosure has
-- independent value and which no subscriber needs. The audit row names the entity; a
-- principal holding billing.amounts refetches the number under RLS. `change_reason` is
-- staff free text about a person's care and stays out for the same reason 0050 keeps
-- approval_note out and 0047 keeps evidence out (invariant 5).
create or replace function app.audit_billable_charge() returns trigger
language plpgsql security definer set search_path = public, audit, extensions as $$
begin
  if app.current_tenant_id() is null then
    return null;                                  -- seed / system path: not a user action
  end if;
  -- Three actions, not two: 'created', 'corrected' and 'reversed' are three different
  -- things to answer for, and an audit ledger that cannot tell a first assertion from a
  -- restatement of one makes the surveyor read the rows to find out. (Concatenating the
  -- kind, the 0050 `'visit.hours_' || new.decision` shortcut, yields 'charge_charge'
  -- here and loses the correction entirely — the kind is not the act.)
  perform app.emit_audit(
    case when new.kind = 'reversal'        then 'billing.charge_reversed'
         when new.supersedes_id is not null then 'billing.charge_corrected'
         else                                   'billing.charge_created' end,
    'billable_charge', new.id,
    jsonb_build_object('visit_id', new.visit_id,
                       'segment_id', new.segment_id,
                       'client_id', new.client_id,
                       'caregiver_id', new.caregiver_id,
                       'payer_id', new.payer_id,
                       'authorization_line_id', new.authorization_line_id,
                       'policy_id', new.policy_id,
                       'policy_version_no', new.policy_version_no,
                       'approved_minutes', new.approved_minutes,
                       'minutes_per_unit', new.minutes_per_unit,
                       'unit_grain', new.unit_grain,
                       'unit_rounding', new.unit_rounding,
                       'kind', new.kind,
                       'supersedes_id', new.supersedes_id));
  return null;                                    -- AFTER trigger: result ignored
end $$;
revoke all on function app.audit_billable_charge() from public;

-- ══ 5 · public.billable_charge — the monetary assertion ══════════════ [AO] PHI ══════
-- A monetary assertion about a named person's care: PHI by content as well as by linkage,
-- and AAL2 on every policy (invariant 3). Append-only, because "what we billed" and "what
-- we later decided we should have billed" must both survive (invariant 1) — the same
-- reasoning approved_work_segment, service_location_version and evv_record carry.
create table public.billable_charge (                                 -- [AO] PHI
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenant(id),

  -- ── The anti-fraud spine (see the header) ──
  -- No INSERT grant exists on approved_work_segment for `authenticated`, so a charge
  -- cannot be pointed at approved work that was never approved.
  segment_id uuid not null references public.approved_work_segment(id),
  -- Denormalised from the segment and PINNED to it by the composite FKs below, so the
  -- copies cannot drift. visit_id exists for DN-0067b's index; caregiver_id exists so the
  -- self-billing CHECK is total.
  visit_id uuid not null references public.visit(id),
  caregiver_id uuid not null references public.app_user(id),
  client_id uuid not null references public.client(id),

  -- ── What was billed, and to whom ──
  kind text not null default 'charge' check (kind in ('charge','reversal')),
  -- D-034, by concept: 'charge' and 'reversal' are the whole vocabulary. A value naming
  -- cash, payment, receipt, remittance, adjustment against a receivable or a write-off is
  -- forbidden — an enum value satisfies a table-name refusal and defeats its purpose.
  payer_id uuid not null references public.payer(id),
  authorization_line_id uuid not null
    references public.service_authorization_line(id),

  -- ── The snapshot: everything the arithmetic consumed, so it re-derives forever ──
  policy_id uuid not null references public.billing_policy(id),
  policy_version_no int not null check (policy_version_no > 0),
  -- Money. numeric(12,2), never float, never a JavaScript number (docs/07 §1.2, D-034).
  resolved_rate numeric(12,2) not null check (resolved_rate >= 0),
  -- The human's decision, off the head-of-chain segment — never app.compute_visit_minutes
  -- at charge time and NEVER public.verified_visit.verified_minutes (see the header).
  -- STRICTLY POSITIVE, not merely non-negative. A visit a human approved at zero minutes
  -- has nothing to bill, and 0064's authorization_draw refuses a zero minutes_delta by
  -- CHECK — so a zero-minute charge could only ever be a charge with no draw behind it,
  -- i.e. a monetary assertion consuming no authorised time. Making it unrepresentable
  -- here is also what proves a reversal's compensating release is always non-zero.
  approved_minutes int not null check (approved_minutes > 0),
  -- The payer's unit grain, human-attested on the authorisation line and snapshotted
  -- whole. unit_grain is the payer's own word for it and is deliberately unconstrained:
  -- this file does not enumerate grains and does not know what any of them mean.
  unit_grain text not null check (btrim(unit_grain) <> ''),
  minutes_per_unit int not null check (minutes_per_unit > 0),
  unit_rounding text not null
    check (unit_rounding in ('floor','ceil','exact')),
  -- The conversion result. Four decimal places so an 'exact' rule against an awkward
  -- grain is representable; the value is rounded to that scale BEFORE amount is computed
  -- from it, which is what keeps the two CHECKs below mutually satisfiable.
  units numeric(12,4) not null check (units >= 0),
  amount numeric(12,2) not null check (amount >= 0),
  -- Which ladder rung fired, and what the gate was when it fired. IDs, enums and a
  -- migration id — no PHI, no free text.
  basis jsonb not null,

  -- ── The correction chain ──
  supersedes_id uuid references public.billable_charge(id),
  change_reason text,
  created_by uuid not null references public.app_user(id),
  created_at timestamptz not null default now(),
  -- APPEND ORDER (0050:189). now() is the transaction timestamp, so a correction that
  -- supersedes and re-asserts inside ONE transaction writes rows with identical
  -- created_at, and a tiebreak on gen_random_uuid() is not a chain. Ordering only: never
  -- an FK target, never surfaced, and the uuid stays the identity.
  seq bigint generated always as identity,

  -- The denormalisation cannot lie: these two say the visit and the caregiver on this
  -- charge are the visit and the caregiver on the segment it was billed from.
  constraint fk_billable_charge_segment_visit
    foreign key (segment_id, visit_id)
    references public.approved_work_segment (id, visit_id),
  constraint fk_billable_charge_segment_caregiver
    foreign key (segment_id, caregiver_id)
    references public.approved_work_segment (id, caregiver_id),

  -- D-034 §5.2 control 1, made structural. TOTAL, because caregiver_id is NOT NULL — the
  -- trick approved_work_segment uses at [0050:156-159], whose comment says a nullable
  -- caregiver "would make the self-approval CHECK below only partly total". You cannot
  -- bill your own work, and a future RPC that forgets the discipline still cannot.
  constraint chk_billable_charge_no_self check (created_by <> caregiver_id),

  -- D-034 §5.2 control 3. THE CHECK THAT MAKES A WRONG AMOUNT UNREPRESENTABLE.
  -- round(numeric, int) is half away from zero; round(double precision, int) is banker's
  -- rounding, which would round half of all boundary cases toward even and quietly shave
  -- money off half the invoices in the agency. Staying in numeric is load-bearing.
  constraint chk_billable_charge_amount_is_the_product
    check (amount = round(units * resolved_rate, 2)),

  -- One step earlier in the same chain: units is the minutes→units conversion the payer's
  -- own rule prescribes, and nothing else. Whether a 7-minute visit against a 15-minute
  -- grain consumes one unit, zero or a fraction is a PAYER RULE carried as data on the
  -- authorisation line — this constraint says only that whatever rule the row names was
  -- the rule actually applied. A reversal is exempt because it asserts zero units against
  -- the minutes it is reversing, which is the point of the row.
  constraint chk_billable_charge_units_is_the_conversion
    check (kind = 'reversal' or units = case unit_rounding
             when 'floor' then floor(approved_minutes::numeric / minutes_per_unit)
             when 'ceil'  then ceil(approved_minutes::numeric / minutes_per_unit)
             else round(approved_minutes::numeric / minutes_per_unit, 4) end),

  -- A reversal asserts nothing owed and must say why — the mirror of
  -- chk_approved_work_segment_rejection_zero / _rejection_reason (0050 §3). Without both
  -- halves a reversal could quietly carry money, or carry no explanation at all.
  constraint chk_billable_charge_reversal_zero
    check (kind <> 'reversal' or (units = 0 and amount = 0)),
  constraint chk_billable_charge_reversal_reason
    check (kind <> 'reversal' or btrim(coalesce(change_reason, '')) <> ''),
  -- Every correction says why, in the one place free text about a person may live.
  constraint chk_billable_charge_correction_reason
    check (supersedes_id is null or btrim(coalesce(change_reason, '')) <> ''),
  -- A correction supersedes some OTHER charge. Self-reference is a cycle of one and would
  -- make the head-of-chain read (the row nothing supersedes) return nothing.
  constraint chk_billable_charge_supersedes_other
    check (supersedes_id is distinct from id),
  -- `basis` names the rung that fired, or it is not a basis.
  constraint chk_billable_charge_basis_names_a_rung
    check (basis ? 'rung')
);

-- ══ 5b · The draw→charge provenance link (moved down from §3) ═══════════════════════
-- Deliberately here and not §3: the referenced table is created immediately above, and a
-- foreign key cannot precede its target in a sequential apply. Everything §3 argues about
-- this column still holds — a draw either names a charge that exists or names none, and
-- the single-column FK to an in-scope table is what makes 0064's D-034 clause-1 scanner
-- pass for the right reason rather than by pattern-matching on a name.
alter table public.authorization_draw
  add column charge_id uuid
    references public.billable_charge(id);

-- D-034 §4.3, VERBATIM: one chain root per approved segment per authorisation line.
-- Because a segment is per visit, two shifts to the same client on the same day are two
-- segments and never collide — the split-shift defect that would otherwise make ordinary
-- Maryland RSA work unbillable.
create unique index uq_billable_charge_live
  on public.billable_charge (segment_id, authorization_line_id)
  where supersedes_id is null;
-- DN-0067b: strictly stronger, and it closes the hole the ratified key leaves. A
-- re-approval appends a NEW segment, so the ratified key would admit a second chain root
-- for the same visit and the same authorisation line — a double bill no constraint
-- refuses. Keyed on the visit it cannot, while still permitting the split across two
-- authorisation lines the ratified key deliberately allows.
create unique index uq_billable_charge_live_visit_line
  on public.billable_charge (visit_id, authorization_line_id)
  where supersedes_id is null;
-- A chain must never fork. The advisory lock in §7 makes a fork unreachable through the
-- RPCs; this is the layer that still refuses it when a future writer forgets the
-- discipline (the belt-and-braces posture 0050 takes with self-approval).
create unique index uq_billable_charge_supersedes
  on public.billable_charge (supersedes_id)
  where supersedes_id is not null;

-- The head-of-chain read's access path: one visit, newest first.
create index idx_billable_charge_visit
  on public.billable_charge (visit_id, created_at desc);
-- The authorisation burn-down's access path: everything drawn against one line.
create index idx_billable_charge_line
  on public.billable_charge (authorization_line_id, created_at desc);
-- The billing worklist's access path: one tenant, one payer, by service date.
create index idx_billable_charge_tenant_payer
  on public.billable_charge (tenant_id, payer_id, created_at desc);

-- One line on purpose (the 0048 note): scripts/check-matrix.sh detects append-only tables
-- by grepping this exact trigger form, so a wrapped declaration makes the table invisible
-- to the gate — a false PASS on an invariant-1 check.
create trigger trg_billable_charge_ao before update or delete on public.billable_charge
  for each row execute function app.forbid_mutation();
create trigger trg_billable_charge_audit after insert
  on public.billable_charge
  for each row execute function app.audit_billable_charge();

alter table public.billable_charge enable row level security;
alter table public.billable_charge force row level security;

-- Read: the billing desk only. Care-team membership is deliberately NOT sufficient — a
-- nurse on the case has clinical business with this client and no business with what the
-- agency charges for her; nor is schedule.read, nor payroll.read, which is a different
-- desk (D-034 §5.1). `billing.read` alone does not open this table either: every column
-- here is money or points at money, and the column-level split that would let a
-- hold-clearing coordinator read the row without the rate belongs to the sensitive-column
-- story (see the header, (e)). PHI ⇒ AAL2 (invariant 3), and unlike payroll_period this
-- row class names a client, so the 0018:88 no-AAL2 reasoning does not transfer.
create policy billable_charge_select_billing on public.billable_charge
  for select to authenticated
  using (tenant_id = app.current_tenant_id() and app.is_aal2()
         and (app.has_perm('billing.amounts') or app.has_perm('billing.manage')));

grant select on public.billable_charge to authenticated;
  -- no insert/update/delete: append-only, and stricter than the usual [AO] select+insert
  -- (the 0048 posture) — a client that could insert a charge could assert that an agency
  -- is owed money for care nobody approved. app.derive_charge / app.correct_charge /
  -- app.reverse_charge only.

-- ══ 6 · visit.billing_status — the FIFTH axis (D-024) ════════════════════════════════
-- D-024's claim is that each axis is an independent projection of an append-only ledger.
-- This is the fifth: it projects public.billable_charge. It is NOT a widening of
-- payroll_status, whose terminal 'exported' already means something else entirely — a
-- visit can be exported to payroll and unbillable, or billed and unpaid-out, and one enum
-- cannot say both without a state explosion.
--
-- The vocabulary is enumerated whole, with its writer named per value, on the 0045
-- precedent (evv_status shipped enumerating 'reconciled' before anything wrote it). The
-- alternative is a CHECK dropped and re-added once per story in this epic, which is three
-- DDL churns on the same constraint for no gain. Expand-only either way.
--
--   not_ready  default; and what a reversal returns a visit to        ← THIS FILE
--   held       the readiness gate found a gap                         ← readiness lane
--   ready      the gate passed; nothing is charged yet                ← readiness lane
--   charged    a live head-of-chain, non-reversal charge exists       ← THIS FILE
--   batched    that charge sits in a closed batch                     ← batch lane
--   released   the batch was handed to a human                        ← batch lane
alter table public.visit
  add column billing_status text not null default 'not_ready'
    check (billing_status in
      ('not_ready','held','ready','charged','batched','released'));

-- The headline metric's access path: work delivered, approved, and not yet billed — the
-- backlog and the queue (buckets B and C). Partial, because 'charged' and 'not_ready'
-- unapproved visits are the overwhelming majority and an index over them would be a
-- sequential scan wearing a costume (the 0045 posture).
create index idx_visit_billing_open on public.visit (tenant_id, scheduled_start)
  where approval_status = 'approved' and billing_status in ('not_ready','held','ready');

-- D-024's tightening, restated so this file's postcondition stands on its own and a
-- future re-grant has to argue with a line of SQL rather than with a paragraph in a doc.
-- The table-wide revoke in 0045 already covers a newly added column, so this is a no-op
-- against today's catalog — and that is precisely why it is worth writing down.
revoke update (billing_status) on public.visit from authenticated;

-- ══ 6b · app.assert_authorization_covers — the overdraw refusal, in ONE body ══════════
-- THE CONTROL THIS FUNCTION IS: a draw may not take an authorisation line negative, and
-- the check that says so runs in the SAME TRANSACTION AS THE DRAW, under the
-- `careos_auth:<client>` advisory lock both writing RPCs hold. app.billing_readiness
-- (0065) asks the same sufficiency question one layer earlier and holds the visit with
-- `authorization_exhausted`; that is the reachable refusal and it carries the
-- coordinator's plain-language hold copy. This one is the last thing between the ledger
-- and a negative balance, and it survives a writer who never asked the gate.
--
-- WHY IT IS A FUNCTION AND NOT TWO INLINE IFS. It was two, and the second copy was
-- unreachable and untested: pgTAP could not fail either one, because on every path a test
-- can construct the gate refuses first, so a probe disabling both guards left 115 of 115
-- assertions green. Two copies of one comparison in two RPCs is the thing 0065 and 0068
-- already refuse in words — "engines that each write their own sum are engines that come
-- to disagree about one client". One body, two call sites, and the boundary, the
-- fail-closed branch and the credit arithmetic are all directly assertable.
--
-- WHAT IT IS FOR, STATED HONESTLY, because the last reviewer of this file could not make
-- it fail and neither can pgTAP through either RPC. Both RPCs take the
-- `careos_auth:<client>` lock BEFORE they ask the gate, and READ COMMITTED gives the gate a
-- fresh snapshot once the lock is granted, so a competing derivation cannot slip between a
-- correct gate verdict and this check by way of those two RPCs. What remains, and what this
-- exists for, is everything that writes public.authorization_draw or amends a grant WITHOUT
-- holding that lock — a future writer, a repair script, an amendment path — and the writer
-- who adds a third RPC and forgets the gate entirely. It is the same belt-and-braces
-- posture chk_billable_charge_no_self takes against app.derive_charge §4. A control whose
-- only proof is that nothing currently reaches it is a control one refactor from being
-- deleted as dead code, which is why the pgTAP file now asserts this body's behaviour
-- directly and asserts that both RPCs still call it.
--
-- THE BOUNDARY IS `>` AND NOT `>=`, matching 0065's `<` and 0068's "strictly exceeds"
-- exactly: a draw that lands on zero is authorised time used exactly, and refusing it
-- would hold the last visit of every grant for nothing.
--
-- IT FAILS CLOSED. A null line, a null figure, or a balance the engine cannot compute
-- (the line does not exist, so app.authorization_balance_internal returns no row) is
-- refused, never waved through. A money control that cannot compute its own precondition
-- says no.
--
-- p_credit is the correction term and nothing else: app.correct_charge releases its
-- antecedent's minutes in the same transaction it draws the new ones, so on the SAME line
-- that release is room available to this draw. Moving a charge to a DIFFERENT line credits
-- the old one and must find the room on the new one, so the caller passes 0. The default
-- is 0, which is app.derive_charge's case — a first charge releases nothing.
--
-- p_act picks between two fixed sentences and is a CLOSED SET, validated here. It is not a
-- message the caller composes: an error string is read by strictly more eyes than a gap
-- param, and the one way a future writer breaches invariant 5 is by reaching for a name to
-- make a message friendlier (0065 §2 takes the same posture with app.billing_gap). Neither
-- sentence carries minutes and neither carries an id, for the same reason 0065 keeps
-- remaining minutes out of its gap params: they would hand a client's remaining minutes to
-- any reader of an error.
--
-- Internal only, no grant to authenticated — the RPCs are definers and call it as such.
-- app.authorization_balance_internal arrives in migration 0068, one file after this one; a
-- plpgsql body resolves names at execution, so this applies without it (the same call this
-- function replaces already depended on that, and 0065 §3.7 documents the pattern).
create or replace function app.assert_authorization_covers(
  p_line uuid, p_minutes int, p_credit int default 0, p_act text default 'derive')
returns void
language plpgsql security definer set search_path = public as $$
declare
  v_left int;
begin
  if p_act is null or p_act not in ('derive', 'correct') then
    raise exception
      'CAREOS_BAD_INPUT: the overdraw refusal names the act it is refusing from a closed '
      'set, so that no caller can compose an error message'
      using errcode = 'P0001';
  end if;
  -- Fail closed on every input, before the balance is even asked for.
  if p_line is null or p_minutes is null or p_credit is null then
    raise exception
      'CAREOS_AUTHORIZATION_SHORTFALL: the authorisation this draw would consume could not '
      'be established — nothing is billed against an authorisation nobody can measure'
      using errcode = 'P0001';
  end if;
  v_left := app.authorization_balance_internal(p_line);
  if v_left is null then
    raise exception
      'CAREOS_AUTHORIZATION_SHORTFALL: the authorisation this draw would consume could not '
      'be established — nothing is billed against an authorisation nobody can measure'
      using errcode = 'P0001';
  end if;
  if p_minutes > v_left + p_credit then
    if p_act = 'derive' then
      raise exception
        'CAREOS_AUTHORIZATION_SHORTFALL: this visit needs more authorised time than the '
        'authorisation has left — record the amended authorisation, or bill the minutes it '
        'covers'
        using errcode = 'P0001';
    else
      raise exception
        'CAREOS_AUTHORIZATION_SHORTFALL: this correction needs more authorised time than '
        'the authorisation has left — record the amended authorisation, or correct to the '
        'minutes it covers'
        using errcode = 'P0001';
    end if;
  end if;
end $$;
revoke all on function app.assert_authorization_covers(uuid, int, int, text)
from public, anon, authenticated;

-- ══ 7 · app.derive_charge — the arithmetic, and nothing else ═════════════════════════
-- ONE visit, one charge, no opinions. Called only when app.billing_readiness returns
-- ready; it re-asks the gate itself rather than trusting a caller's word, because a gate
-- a caller can skip is not a gate.
--
-- No model participates and none ever may (invariant 13, and the header's forbidden
-- list). Everything below is a division, a multiplication and a rounding over rows a
-- named human wrote: a payer's grain a human transcribed, a rate a human configured,
-- minutes a licensed human approved. A billing challenge is answered with arithmetic a
-- caregiver can check on paper, not with a probability.
--
-- Errors beyond the docs/08 §2 catalog, enumerated because the ledger can be in states
-- the contract did not:
--   CAREOS_NOT_BILLABLE     the readiness gate says no, and which gap codes said so
--   CAREOS_SELF_BILLING     the actor is the caregiver (also a CHECK, see §5)
--   CAREOS_NO_APPROVAL      no head-of-chain APPROVED segment — nobody approved these
--                           hours, and there is no path to a charge without one
--   CAREOS_NO_HOURS         the approved figure is zero — nothing to bill, and 0064
--                           refuses a zero-minute draw by CHECK
--   CAREOS_RATE_MISSING     the ladder resolved to a zero rate (DN-0067e)
--   CAREOS_POLICY_UNSUPPORTED  the resolved rate sets a minimum billable time, a lever
--                           this version does not apply and refuses rather than ignores
--   CAREOS_CHARGE_EXISTS    a live charge already exists with different inputs — that is
--                           a correction, and a correction requires a reason
--   CAREOS_CHARGE_REVERSED  the chain head is a reversal; billing withdrawn care again is
--                           app.correct_charge's act, because it must say why
--   CAREOS_AUTHORIZATION_SHORTFALL  the draw would take the authorisation line negative —
--                           the gate asks whether anything is left, this asks whether
--                           enough is
--   CAREOS_READINESS_CONTRACT  the gate returned ready without naming the authorisation
--                           line it checked coverage against; fail closed, never guess
-- Deriving is a HUMAN act (D-020, invariant 8): an agent principal holding billing.manage
-- is refused, the same gate app.approve_visit_hours and app.dispose_visit_exception apply.
create or replace function app.derive_charge(p_visit uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_tenant      uuid := app.current_tenant_id();
  v_client      uuid;
  v_caregiver   uuid;
  v_service     uuid;
  v_status      text;
  v_billing     text;
  v_ready       jsonb;
  v_gaps        text;
  v_line        uuid;
  v_seg_id      uuid;
  v_seg_minutes int;
  v_seg_decision text;
  v_work_date   date;
  v_grain       text;
  v_mpu         int;
  v_rule        text;
  v_payer       uuid;
  v_policy      public.billing_policy;
  v_rate        numeric(12,2);
  v_units       numeric(12,4);
  v_amount      numeric(12,2);
  v_basis       jsonb;
  -- The live head-of-chain charge, read column by column. No `select *` anywhere in this
  -- file: a rowtype fetch would silently pick up whatever a future column happens to be,
  -- and on a money ledger "whatever happens to be there" is not a contract.
  v_prior_id    uuid;
  v_prior_kind  text;
  v_prior_seg   uuid;
  v_prior_line  uuid;
  v_prior_units numeric(12,4);
  v_prior_rate  numeric(12,2);
  v_prior_amt   numeric(12,2);
  v_charge_id   uuid;
  v_draw_id     uuid;
begin
  -- 1 · Gate.
  if not app.is_aal2() then
    raise exception
      'CAREOS_AAL2_REQUIRED: a verified session is required to bill for care'
      using errcode = '42501';
  end if;
  if not app.has_perm('billing.manage') then
    raise exception 'CAREOS_FORBIDDEN: billing.manage is required' using errcode = '42501';
  end if;
  if not exists (select 1 from public.app_user u
                  where u.id = auth.uid() and u.kind = 'staff' and u.status = 'active') then
    raise exception
      'CAREOS_HUMAN_REQUIRED: charges are created by people — agents only propose'
      using errcode = '42501';
  end if;

  -- 2 · Input sanity.
  if p_visit is null then
    raise exception 'CAREOS_BAD_INPUT: a visit is required' using errcode = 'P0001';
  end if;

  -- 3 · Existence, inside the caller's tenant.
  select v.client_id, v.caregiver_id, v.service_type_id, v.status, v.billing_status
    into v_client, v_caregiver, v_service, v_status, v_billing
    from public.visit v
   where v.id = p_visit and v.tenant_id = v_tenant;
  if v_status is null then
    raise exception 'CAREOS_NOT_FOUND: visit' using errcode = 'P0001';
  end if;

  -- 4 · Self-dealing refusal, before any lock so it is cheap and unambiguous. The CHECK
  --     refuses it again at the constraint layer (D-034 §5.2 control 1).
  if v_caregiver = auth.uid() then
    raise exception
      'CAREOS_SELF_BILLING: a caregiver cannot bill for their own work'
      using errcode = '42501';
  end if;

  -- 5 · Serialize every charge act on this visit (DN-0067a: the chain spans segments, so
  --     the lock is keyed on the visit, not on a segment).
  perform pg_advisory_xact_lock(hashtextextended('careos_billing:' || p_visit::text, 0));

  -- 5b · Serialize the AUTHORISATION LEDGER for this client — the second lock D-034 §4.3
  --      names (`careos_auth:<client>`), taken in this order in both writing RPCs so the
  --      two can never deadlock against each other. The visit lock above cannot do this
  --      job: two visits for the same client draw the SAME authorisation line, so without
  --      it two derivations can each read a sufficient balance and then both write, taking
  --      the grant negative with two correct gate verdicts behind them. An authorisation
  --      belongs to exactly one client, so the client is the whole contention set.
  --      app.reverse_charge deliberately does NOT take it: a release only ever gives
  --      minutes back, so it cannot overdraw and cannot invalidate another writer's read.
  perform pg_advisory_xact_lock(hashtextextended('careos_auth:' || v_client::text, 0));

  -- 6 · The gate. Deterministic, versioned by migration id, and re-asked here rather than
  --     trusted from a caller. `gaps` carry closed gap codes; only the CODES enter the
  --     message, never their params, so an id cannot ride an error string out (invariant
  --     5) and the surface maps codes to the plain-language strings in D-034 §7.3.
  v_ready := app.billing_readiness(p_visit);
  if not coalesce((v_ready ->> 'ready')::boolean, false) then
    select string_agg(distinct g ->> 'code', ', ' order by g ->> 'code')
      into v_gaps
      from jsonb_array_elements(coalesce(v_ready -> 'gaps', '[]'::jsonb)) g;
    raise exception
      'CAREOS_NOT_BILLABLE: this visit is not ready to bill (%)',
      coalesce(v_gaps, 'no reason given') using errcode = 'P0001';
  end if;
  v_line := (v_ready ->> 'authorization_line_id')::uuid;
  if v_line is null then
    raise exception
      'CAREOS_READINESS_CONTRACT: the readiness gate reported ready without naming the '
      'authorisation line it checked coverage against — refusing to guess which '
      'authorisation this draws down'
      using errcode = 'P0001';
  end if;

  -- 7 · The human's decision. Head of chain: the segment nothing supersedes. This is
  --     read from public.approved_work_segment and NOT from app.compute_visit_minutes and
  --     NEVER from public.verified_visit.verified_minutes — the view deliberately does
  --     not fold corrections in, and a charge that reads it disagrees with the timesheet
  --     on exactly the visits somebody is already disputing (see the header).
  --     `work_date` comes off the same row and is THE DATE OF SERVICE (§9): the human's
  --     attested calendar day, which app.approve_visit_hours derives once through
  --     app.tenant_work_date and freezes on the segment.
  select s.id, s.approved_minutes, s.decision, s.work_date
    into v_seg_id, v_seg_minutes, v_seg_decision, v_work_date
    from public.approved_work_segment s
   where s.visit_id = p_visit and s.tenant_id = v_tenant
     and not exists (select 1 from public.approved_work_segment t
                      where t.supersedes_id = s.id)
   order by s.created_at desc, s.seq desc      -- seq, not id: a chain, not a coin toss
   limit 1;
  if v_seg_id is null or v_seg_decision <> 'approved' then
    raise exception
      'CAREOS_NO_APPROVAL: nobody has approved these hours — there is no path to a charge '
      'without an approved work segment'
      using errcode = 'P0001';
  end if;
  if v_seg_minutes is null or v_seg_minutes <= 0 then
    raise exception
      'CAREOS_NO_HOURS: the approved hours on this visit are zero — there is nothing to '
      'bill, and an authorisation draw of zero minutes is not a record of anything'
      using errcode = 'P0001';
  end if;

  -- 8 · The payer's grain, human-attested on the authorisation line, and the payer the
  --     authorisation belongs to. Read explicitly, column by column (no select *).
  select a.payer_id into v_payer
    from public.service_authorization_line l
    join public.service_authorization a on a.id = l.authorization_id
   where l.id = v_line and l.tenant_id = v_tenant;
  if v_payer is null then
    raise exception 'CAREOS_NOT_FOUND: authorization line' using errcode = 'P0001';
  end if;

  -- 9 · The rate. The five-rung specificity ladder, RESOLVED AS OF THE DATE OF SERVICE —
  --     never now(). DN-0066e states the contract this call has to honour, in 0066's own
  --     words: "`p_at` IS THE DATE THE WORK WAS DONE, NOT now() … a charge derivation must
  --     always pass the work date … a visit-keyed helper defaulting to now() is a trap
  --     that would price late-billed work at today's rate". A January visit billed in
  --     March must be priced at January's rate, or the amount is not reproducible from the
  --     visit's own facts and a re-derivation after the next annual rate review answers a
  --     different number than the charge says. That is the defect a payer audit finds.
  --     THE INSTANT IS A PURE FUNCTION OF STORED ROWS, which is what makes it repeatable
  --     forever: work_date is frozen on the append-only segment this charge names, and
  --     `at time zone 'UTC'` is the exact inverse of the `(instant at time zone 'UTC')::date`
  --     map 0050/0061 use — so the same charge re-derives to the same rate in any session,
  --     in any zone, years later. A tenant-local inversion would not: re-declaring
  --     tenant.timezone would silently re-price history.
  v_policy := app.resolve_billing_policy(
                v_client, v_service, (v_work_date::timestamp at time zone 'UTC'));
  -- DN-0067f: the conversion comes from the RATE's unit shape, never the grant's.
  v_rate  := v_policy.bill_rate;
  v_grain := v_policy.unit_grain;
  v_mpu   := v_policy.minutes_per_unit;
  v_rule  := v_policy.unit_rounding;
  -- `minimum_billable_minutes` is a rate-ladder lever this file does NOT implement, and
  -- it refuses rather than ignoring it. A minimum changes which minutes are priced, so
  -- `units` would stop being the conversion of `approved_minutes` and
  -- chk_billable_charge_units_is_the_conversion would have to be loosened to admit it —
  -- which is exactly the wrong direction on a money constraint. Its seeded value is 0, so
  -- nothing is blocked today; setting one must land with the second snapshot column and
  -- the widened CHECK that make it re-derivable, not by quietly changing what a charge
  -- means. Ignoring it would ship a configured lever that does nothing, which is worse.
  if coalesce(v_policy.minimum_billable_minutes, 0) <> 0 then
    raise exception
      'CAREOS_POLICY_UNSUPPORTED: this rate sets a minimum billable time, which this '
      'version does not apply — a charge must remain the exact conversion of the minutes '
      'a human approved. Clear the minimum, or wait for the version that snapshots it'
      using errcode = 'P0001';
  end if;
  if coalesce(v_rate, 0) = 0 then
    -- DN-0067e. The ladder seeds a zero-rate tenant floor precisely so this fires loudly
    -- at first use rather than an invented number quietly working. A genuinely unbilled
    -- service is a scheduling fact, not a $0.00 charge.
    raise exception
      'CAREOS_RATE_MISSING: there is no rate on file for this service and payer — set '
      'one in the billing rules before billing this visit'
      using errcode = 'P0001';
  end if;
  -- `service_date` is in the basis so the row states, in its own words, WHICH INSTANT the
  -- ladder was asked about. Re-deriving a charge is then a closed question over stored
  -- values: resolve at this date, convert these minutes by this rule, multiply.
  v_basis := jsonb_build_object(
    'rung', v_policy.scope_kind,
    'policy_scope_id', v_policy.scope_id,
    'policy_scope_value', v_policy.scope_value,
    'service_date', v_work_date,
    'gate_version', v_ready ->> 'gate_version',
    'derived_by', '0067_billable_charge');

  -- 10 · The arithmetic. Minutes → units by the PAYER'S rule, then units → money.
  --      The rounding to scale 4 happens BEFORE the multiplication and is load-bearing:
  --      `units` is stored as numeric(12,4), so computing the amount from an unrounded
  --      quotient would produce a row whose amount is not the product of its own stored
  --      units, and chk_billable_charge_amount_is_the_product would refuse it.
  v_units := case v_rule
    when 'floor' then floor(v_seg_minutes::numeric / v_mpu)
    when 'ceil'  then ceil(v_seg_minutes::numeric / v_mpu)
    else round(v_seg_minutes::numeric / v_mpu, 4) end;
  -- round(numeric, int) is HALF AWAY FROM ZERO. round(double precision, int) is banker's
  -- rounding. There is no float anywhere on this path and none may be introduced.
  v_amount := round(v_units * v_rate, 2);

  -- 11 · Head of chain, for update. Idempotency is a RETURN VALUE, never an error (the
  --      0023 assign_visit / 0050 approve_visit_hours posture): a double-submitted
  --      derivation of the same charge is the same charge, not a second one.
  select c.id, c.kind, c.segment_id, c.authorization_line_id,
         c.units, c.resolved_rate, c.amount
    into v_prior_id, v_prior_kind, v_prior_seg, v_prior_line,
         v_prior_units, v_prior_rate, v_prior_amt
    from public.billable_charge c
   where c.visit_id = p_visit and c.tenant_id = v_tenant
     and not exists (select 1 from public.billable_charge t
                      where t.supersedes_id = c.id)
   order by c.created_at desc, c.seq desc
   limit 1
     for update;
  if v_prior_id is not null then
    if v_prior_kind = 'charge'
       and v_prior_seg = v_seg_id
       and v_prior_line = v_line
       and v_prior_units = v_units
       and v_prior_rate = v_rate
       and v_prior_amt = v_amount then
      return jsonb_build_object('ok', true, 'unchanged', true,
                                'visit_id', p_visit,
                                'charge_id', v_prior_id,
                                'segment_id', v_prior_seg,
                                'kind', v_prior_kind,
                                'units', v_prior_units::text,
                                'resolved_rate', v_prior_rate::text,
                                'amount', v_prior_amt::text,
                                'billing_status', v_billing);
    end if;
    if v_prior_kind = 'reversal' then
      -- Named separately because the generic message below sends the reader looking for a
      -- live charge that is not there, and because this is the ordinary "we reversed that
      -- one by mistake" case. app.correct_charge takes the reversal as its antecedent and
      -- appends a fresh charge over it, with the reason this act obviously requires.
      raise exception
        'CAREOS_CHARGE_REVERSED: the charge on this visit was withdrawn — bill it again '
        'with a reason, so the record says why it is back'
        using errcode = 'P0001';
    end if;
    -- Anything else is a CORRECTION, and a correction must say why. Refusing here is what
    -- keeps change_reason mandatory: a second derivation that silently superseded the
    -- first would be an unexplained restatement of what an agency says it is owed.
    raise exception
      'CAREOS_CHARGE_EXISTS: this visit already has a live charge that differs from what '
      'would be derived now — correct it with a reason rather than deriving a second one'
      using errcode = 'P0001';
  end if;

  -- 11b · THE OVERDRAW REFUSAL, AND IT IS THE SECOND ONE, NOT THE FIRST. The whole
  --       comparison, its boundary and its fail-closed branch live in §6b; the reasoning
  --       is there too. What matters HERE is the position: this call is the last statement
  --       before the append and the draw, inside the `careos_auth:<client>` lock taken at
  --       §5b, so the balance it reads is the balance the draw lands on. Moving it above
  --       the lock, or below the insert, silently converts a control into a comment.
  --       p_credit is 0: a first charge releases nothing (contrast app.correct_charge §9b).
  perform app.assert_authorization_covers(v_line, v_seg_minutes, 0, 'derive');

  -- 12 · Append (never update — invariant 1). The audit row rides the insert trigger.
  insert into public.billable_charge
    (tenant_id, segment_id, visit_id, caregiver_id, client_id, kind, payer_id,
     authorization_line_id, policy_id, policy_version_no, resolved_rate, approved_minutes,
     unit_grain, minutes_per_unit, unit_rounding, units, amount, basis, supersedes_id,
     change_reason, created_by)
  values
    (v_tenant, v_seg_id, p_visit, v_caregiver, v_client, 'charge', v_payer,
     v_line, v_policy.id, v_policy.version_no, v_rate, v_seg_minutes,
     v_grain, v_mpu, v_rule, v_units, v_amount, v_basis, null,
     null, auth.uid())
  returning id into v_charge_id;

  -- 13 · The draw. SIGNED MINUTES, negative because a charge consumes authorised time.
  --      "Remaining" is a sum() over this ledger and never a stored counter that can
  --      disagree with its own history.
  insert into public.authorization_draw
    (tenant_id, authorization_line_id, segment_id, minutes_delta, kind, charge_id,
     created_by)
  values
    (v_tenant, v_line, v_seg_id, -v_seg_minutes, 'draw', v_charge_id, auth.uid())
  returning id into v_draw_id;

  -- 14 · Project onto the fifth axis (D-024). row_version is DELIBERATELY not bumped: it
  --      is the scheduling surface's optimistic-concurrency token, and a back-office
  --      projection consuming it manufactures keep-both conflicts for schedulers who
  --      changed nothing (0049/0050:689). pgTAP asserts it is unchanged.
  update public.visit
     set billing_status = 'charged',
         updated_at     = now()
   where id = p_visit;

  -- 15 · Outbox (invariant 7). IDs, enums, minutes and units — and NO money (DN-0067d).
  --      Consumers refetch the amount under RLS with billing.amounts.
  perform app.emit_event('charge.created', 'billable_charge', v_charge_id,
    jsonb_build_object('visit_id', p_visit,
                       'charge_id', v_charge_id,
                       'segment_id', v_seg_id,
                       'client_id', v_client,
                       'caregiver_id', v_caregiver,
                       'payer_id', v_payer,
                       'authorization_line_id', v_line,
                       'approved_minutes', v_seg_minutes,
                       'minutes_delta', -v_seg_minutes,
                       'kind', 'charge'));

  return jsonb_build_object('ok', true, 'unchanged', false,
                            'visit_id', p_visit,
                            'charge_id', v_charge_id,
                            'segment_id', v_seg_id,
                            'payer_id', v_payer,
                            'authorization_line_id', v_line,
                            'policy_id', v_policy.id,
                            'policy_version_no', v_policy.version_no,
                            'approved_minutes', v_seg_minutes,
                            'minutes_per_unit', v_mpu,
                            'unit_grain', v_grain,
                            'unit_rounding', v_rule,
                            -- Money and quantities cross the wire as DECIMAL STRINGS
                            -- (D-034 §4.2). The display layer never calls Number() on
                            -- them, never sums, never multiplies, never rounds.
                            'units', v_units::text,
                            'resolved_rate', v_rate::text,
                            'amount', v_amount::text,
                            'kind', 'charge',
                            'supersedes_id', null,
                            'draw_id', v_draw_id,
                            'billing_status', 'charged');
end $$;

-- ══ 8 · app.correct_charge — a correction is an append, and it says why ══════════════
-- Re-derives from the CURRENT head-of-chain segment and the current ladder, appends a new
-- charge superseding the live head, and writes BOTH compensating draws: a `release` of
-- the antecedent's minutes on the antecedent's line, and a `draw` of the new minutes on
-- the new one. When the line is unchanged the two net to the difference, which is exactly
-- what an append-only ledger should say happened. Both antecedents survive; nothing is
-- rewritten; there is no void and no status that moves.
--
-- The reason is MANDATORY and durable: it lands in billable_charge.change_reason, a column
-- on an AAL2-gated PHI table — not an audit payload and not an outbox payload, both of
-- which are IDs and enums only (invariant 5, and the posture 0050 took with
-- approval_note). Idempotency is a RETURN VALUE: correcting to what is already there
-- returns unchanged rather than appending a second identical restatement.
create or replace function app.correct_charge(p_visit uuid, p_reason text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_tenant      uuid := app.current_tenant_id();
  v_client      uuid;
  v_caregiver   uuid;
  v_service     uuid;
  v_status      text;
  v_ready       jsonb;
  v_gaps        text;
  v_line        uuid;
  v_seg_id      uuid;
  v_seg_minutes int;
  v_seg_decision text;
  v_work_date   date;
  v_credit      int;
  v_same_line_credit int;
  v_released    int;
  v_grain       text;
  v_mpu         int;
  v_rule        text;
  v_payer       uuid;
  v_policy      public.billing_policy;
  v_rate        numeric(12,2);
  v_units       numeric(12,4);
  v_amount      numeric(12,2);
  v_basis       jsonb;
  -- The live head, column by column (see app.derive_charge on why there is no `select *`).
  v_prior_id      uuid;
  v_prior_kind    text;
  v_prior_seg     uuid;
  v_prior_line    uuid;
  v_prior_units   numeric(12,4);
  v_prior_rate    numeric(12,2);
  v_prior_amt     numeric(12,2);
  v_prior_minutes int;
  v_prior_sup     uuid;
  v_charge_id   uuid;
begin
  -- 1 · Gate.
  if not app.is_aal2() then
    raise exception
      'CAREOS_AAL2_REQUIRED: a verified session is required to correct a charge'
      using errcode = '42501';
  end if;
  if not app.has_perm('billing.manage') then
    raise exception 'CAREOS_FORBIDDEN: billing.manage is required' using errcode = '42501';
  end if;
  if not exists (select 1 from public.app_user u
                  where u.id = auth.uid() and u.kind = 'staff' and u.status = 'active') then
    raise exception
      'CAREOS_HUMAN_REQUIRED: charges are corrected by people — agents only propose'
      using errcode = '42501';
  end if;

  -- 2 · Input sanity. The reason is the whole point of this RPC existing separately from
  --     app.derive_charge; a blank one is refused before anything is read.
  if p_visit is null then
    raise exception 'CAREOS_BAD_INPUT: a visit is required' using errcode = 'P0001';
  end if;
  if btrim(coalesce(p_reason, '')) = '' then
    raise exception
      'CAREOS_REASON_REQUIRED: a correction to what an agency says it is owed must say why'
      using errcode = 'P0001';
  end if;

  -- 3 · Existence, inside the caller's tenant.
  select v.client_id, v.caregiver_id, v.service_type_id, v.status
    into v_client, v_caregiver, v_service, v_status
    from public.visit v
   where v.id = p_visit and v.tenant_id = v_tenant;
  if v_status is null then
    raise exception 'CAREOS_NOT_FOUND: visit' using errcode = 'P0001';
  end if;

  -- 4 · Self-dealing refusal (also a CHECK).
  if v_caregiver = auth.uid() then
    raise exception
      'CAREOS_SELF_BILLING: a caregiver cannot bill for their own work'
      using errcode = '42501';
  end if;

  -- 5 · Serialize (DN-0067a).
  perform pg_advisory_xact_lock(hashtextextended('careos_billing:' || p_visit::text, 0));

  -- 5b · Serialize the AUTHORISATION LEDGER for this client — the second lock D-034 §4.3
  --      names (`careos_auth:<client>`), taken in this order in both writing RPCs so the
  --      two can never deadlock against each other. The visit lock above cannot do this
  --      job: two visits for the same client draw the SAME authorisation line, so without
  --      it two derivations can each read a sufficient balance and then both write, taking
  --      the grant negative with two correct gate verdicts behind them. An authorisation
  --      belongs to exactly one client, so the client is the whole contention set.
  --      app.reverse_charge deliberately does NOT take it: a release only ever gives
  --      minutes back, so it cannot overdraw and cannot invalidate another writer's read.
  perform pg_advisory_xact_lock(hashtextextended('careos_auth:' || v_client::text, 0));

  -- 6 · Head of chain, for update. A correction needs something to correct.
  select c.id, c.kind, c.segment_id, c.authorization_line_id, c.units,
         c.resolved_rate, c.amount, c.approved_minutes, c.supersedes_id
    into v_prior_id, v_prior_kind, v_prior_seg, v_prior_line, v_prior_units,
         v_prior_rate, v_prior_amt, v_prior_minutes, v_prior_sup
    from public.billable_charge c
   where c.visit_id = p_visit and c.tenant_id = v_tenant
     and not exists (select 1 from public.billable_charge t
                      where t.supersedes_id = c.id)
   order by c.created_at desc, c.seq desc
   limit 1
     for update;
  if v_prior_id is null then
    raise exception
      'CAREOS_NOT_FOUND: there is no live charge on this visit to correct'
      using errcode = 'P0001';
  end if;
  -- A REVERSED CHAIN IS CORRECTABLE, and this is the only path back. app.reverse_charge
  -- leaves a kind='reversal' row as the head; app.derive_charge cannot start a second
  -- chain over it (uq_billable_charge_live refuses a second root, and rightly). Before
  -- this branch existed the two RPCs pointed at each other — derive said "correct it with
  -- a reason", correct said "derive a new one" — and a visit reversed BY MISTAKE could
  -- never be billed again by any path in the product. Re-billing withdrawn care is
  -- precisely an act that must say why, which is this RPC's whole reason for existing
  -- separately, so it belongs here rather than in a reason-less derivation.
  -- The compensating draw is the one thing that differs: a reversal consumed nothing, so
  -- there is nothing to release (§11). Releasing again would credit the line a second time
  -- for minutes app.reverse_charge already gave back.
  v_credit := case when v_prior_kind = 'charge' then v_prior_minutes else 0 end;

  -- 7 · The gate, re-asked. A correction that lands on a visit which has since stopped
  --     being billable is not a correction, it is a new assertion about care we can no
  --     longer prove.
  v_ready := app.billing_readiness(p_visit);
  if not coalesce((v_ready ->> 'ready')::boolean, false) then
    select string_agg(distinct g ->> 'code', ', ' order by g ->> 'code')
      into v_gaps
      from jsonb_array_elements(coalesce(v_ready -> 'gaps', '[]'::jsonb)) g;
    raise exception
      'CAREOS_NOT_BILLABLE: this visit is not ready to bill (%)',
      coalesce(v_gaps, 'no reason given') using errcode = 'P0001';
  end if;
  v_line := (v_ready ->> 'authorization_line_id')::uuid;
  if v_line is null then
    raise exception
      'CAREOS_READINESS_CONTRACT: the readiness gate reported ready without naming the '
      'authorisation line it checked coverage against'
      using errcode = 'P0001';
  end if;

  -- 8 · Re-derive from the current head segment (see the header on why this is the
  --     approved figure and never the view's).
  select s.id, s.approved_minutes, s.decision, s.work_date
    into v_seg_id, v_seg_minutes, v_seg_decision, v_work_date
    from public.approved_work_segment s
   where s.visit_id = p_visit and s.tenant_id = v_tenant
     and not exists (select 1 from public.approved_work_segment t
                      where t.supersedes_id = s.id)
   order by s.created_at desc, s.seq desc
   limit 1;
  if v_seg_id is null or v_seg_decision <> 'approved' then
    raise exception
      'CAREOS_NO_APPROVAL: the hours on this visit are no longer approved — reverse the '
      'charge rather than correcting it'
      using errcode = 'P0001';
  end if;
  if v_seg_minutes is null or v_seg_minutes <= 0 then
    raise exception
      'CAREOS_NO_HOURS: the approved hours on this visit are zero — there is nothing to '
      'bill, and an authorisation draw of zero minutes is not a record of anything'
      using errcode = 'P0001';
  end if;

  select a.payer_id into v_payer
    from public.service_authorization_line l
    join public.service_authorization a on a.id = l.authorization_id
   where l.id = v_line and l.tenant_id = v_tenant;
  if v_payer is null then
    raise exception 'CAREOS_NOT_FOUND: authorization line' using errcode = 'P0001';
  end if;

  -- The rate, AS OF THE DATE OF SERVICE and never now() — see app.derive_charge §9 and
  -- DN-0066e. A correction must land on the SAME rate the original derivation would find
  -- today, or "correct the minutes" would quietly re-price the visit at this year's rate
  -- as a side effect, which is the one thing a correction with a stated reason must not do.
  v_policy := app.resolve_billing_policy(
                v_client, v_service, (v_work_date::timestamp at time zone 'UTC'));
  -- DN-0067f: the conversion comes from the RATE's unit shape, never the grant's.
  v_rate  := v_policy.bill_rate;
  v_grain := v_policy.unit_grain;
  v_mpu   := v_policy.minutes_per_unit;
  v_rule  := v_policy.unit_rounding;
  -- `minimum_billable_minutes` is a rate-ladder lever this file does NOT implement, and
  -- it refuses rather than ignoring it. A minimum changes which minutes are priced, so
  -- `units` would stop being the conversion of `approved_minutes` and
  -- chk_billable_charge_units_is_the_conversion would have to be loosened to admit it —
  -- which is exactly the wrong direction on a money constraint. Its seeded value is 0, so
  -- nothing is blocked today; setting one must land with the second snapshot column and
  -- the widened CHECK that make it re-derivable, not by quietly changing what a charge
  -- means. Ignoring it would ship a configured lever that does nothing, which is worse.
  if coalesce(v_policy.minimum_billable_minutes, 0) <> 0 then
    raise exception
      'CAREOS_POLICY_UNSUPPORTED: this rate sets a minimum billable time, which this '
      'version does not apply — a charge must remain the exact conversion of the minutes '
      'a human approved. Clear the minimum, or wait for the version that snapshots it'
      using errcode = 'P0001';
  end if;
  if coalesce(v_rate, 0) = 0 then
    raise exception
      'CAREOS_RATE_MISSING: there is no rate on file for this service and payer — set '
      'one in the billing rules before correcting this charge'
      using errcode = 'P0001';
  end if;
  v_basis := jsonb_build_object(
    'rung', v_policy.scope_kind,
    'policy_scope_id', v_policy.scope_id,
    'policy_scope_value', v_policy.scope_value,
    'service_date', v_work_date,
    'gate_version', v_ready ->> 'gate_version',
    'derived_by', '0067_billable_charge');

  v_units := case v_rule
    when 'floor' then floor(v_seg_minutes::numeric / v_mpu)
    when 'ceil'  then ceil(v_seg_minutes::numeric / v_mpu)
    else round(v_seg_minutes::numeric / v_mpu, 4) end;
  v_amount := round(v_units * v_rate, 2);

  -- 9 · Idempotency as a return value: correcting to what is already on the row is not a
  --     correction. This also makes a double-submitted form harmless.
  --     `v_prior_kind = 'charge'` is load-bearing and not decoration: a reversal carries
  --     units 0 and amount 0, and a 'floor' rate grain coarser than the visit derives a
  --     legitimate charge of 0 units and 0.00 (7 approved minutes against an hourly grain).
  --     Without the kind test, re-billing that visit after a reversal would match on every
  --     other field and return `unchanged:true` over a row that asserts nothing is owed.
  if v_prior_kind = 'charge'
     and v_prior_seg = v_seg_id
     and v_prior_line = v_line
     and v_prior_units = v_units
     and v_prior_rate = v_rate
     and v_prior_amt = v_amount then
    return jsonb_build_object('ok', true, 'unchanged', true,
                              'visit_id', p_visit,
                              'charge_id', v_prior_id,
                              'supersedes_id', v_prior_sup,
                              'kind', v_prior_kind,
                              'units', v_prior_units::text,
                              'resolved_rate', v_prior_rate::text,
                              'amount', v_prior_amt::text,
                              'billing_status', 'charged');
  end if;

  -- 9b · THE OVERDRAW REFUSAL (§6b holds the comparison; §11b of app.derive_charge holds
  --      the note on position, which applies here unchanged). The arithmetic differs by
  --      exactly one term: this act releases the antecedent's minutes before it draws the
  --      new ones, so when the correction stays on the SAME authorisation line the release
  --      is room available to the draw. Moving a charge to a DIFFERENT line credits the old
  --      line and must find the room on the new one, so no credit applies.
  --      (Assigned, not inlined into the call: the CASE reads as one fact with a name.)
  v_same_line_credit := case when v_prior_line = v_line then v_credit else 0 end;
  perform app.assert_authorization_covers(v_line, v_seg_minutes, v_same_line_credit,
                                          'correct');

  -- 10 · Append the correction. Both rows survive and are linked (invariant 1).
  insert into public.billable_charge
    (tenant_id, segment_id, visit_id, caregiver_id, client_id, kind, payer_id,
     authorization_line_id, policy_id, policy_version_no, resolved_rate, approved_minutes,
     unit_grain, minutes_per_unit, unit_rounding, units, amount, basis, supersedes_id,
     change_reason, created_by)
  values
    (v_tenant, v_seg_id, p_visit, v_caregiver, v_client, 'charge', v_payer,
     v_line, v_policy.id, v_policy.version_no, v_rate, v_seg_minutes,
     v_grain, v_mpu, v_rule, v_units, v_amount, v_basis, v_prior_id,
     p_reason, auth.uid())
  returning id into v_charge_id;

  -- 11 · Compensating draws, both of them, in the same transaction. Release what the
  --      antecedent consumed on the antecedent's OWN line; draw what this charge consumes
  --      on the new one. When the line is unchanged the pair nets to the difference — and
  --      the history says what actually happened rather than only where it ended up.
  -- 0064 requires a reason on a `release` by CHECK, for the same reason this file
  -- requires one on a correction: giving authorised time back is an assertion somebody
  -- has to stand behind. The correction's own reason is the honest answer to "why".
  -- NO RELEASE WHEN THE ANTECEDENT IS A REVERSAL: it consumed nothing, because
  -- app.reverse_charge already released every minute the charge it withdrew had drawn.
  -- A second release would credit the line twice for one visit — the ledger would say a
  -- grant has more time on it than the payer ever granted, which is the exact failure
  -- "remaining is a sum(), never a stored counter" exists to make impossible.
  v_released := 0;
  if v_credit > 0 then
    insert into public.authorization_draw
      (tenant_id, authorization_line_id, segment_id, minutes_delta, kind, change_reason,
       charge_id, created_by)
    values
      (v_tenant, v_prior_line, v_prior_seg, v_credit, 'release', p_reason,
       v_charge_id, auth.uid());
    v_released := v_credit;
  end if;
  insert into public.authorization_draw
    (tenant_id, authorization_line_id, segment_id, minutes_delta, kind, charge_id,
     created_by)
  values
    (v_tenant, v_line, v_seg_id, -v_seg_minutes, 'draw', v_charge_id, auth.uid());

  update public.visit
     set billing_status = 'charged',
         updated_at     = now()
   where id = p_visit;

  -- 12 · Outbox. No money (DN-0067d); no reason text (invariant 5).
  perform app.emit_event('charge.superseded', 'billable_charge', v_charge_id,
    jsonb_build_object('visit_id', p_visit,
                       'charge_id', v_charge_id,
                       'supersedes_id', v_prior_id,
                       'segment_id', v_seg_id,
                       'client_id', v_client,
                       'payer_id', v_payer,
                       'authorization_line_id', v_line,
                       'approved_minutes', v_seg_minutes,
                       'released_minutes', v_released,
                       'supersedes_kind', v_prior_kind,
                       'kind', 'charge'));

  return jsonb_build_object('ok', true, 'unchanged', false,
                            'visit_id', p_visit,
                            'charge_id', v_charge_id,
                            'supersedes_id', v_prior_id,
                            'segment_id', v_seg_id,
                            'payer_id', v_payer,
                            'authorization_line_id', v_line,
                            'approved_minutes', v_seg_minutes,
                            'units', v_units::text,
                            'resolved_rate', v_rate::text,
                            'amount', v_amount::text,
                            'kind', 'charge',
                            'billing_status', 'charged');
end $$;

-- ══ 9 · app.reverse_charge — this should never have been billed ══════════════════════
-- A `kind='reversal'` row with units = 0 and amount = 0, superseding the live head, with a
-- MANDATORY reason and a compensating `release` draw. It mirrors
-- approved_work_segment.decision='rejected' exactly: zero, a reason, and a row that
-- survives. There is no void, no delete, and no status that moves.
--
-- The reversal keeps the antecedent's snapshot — its policy, its rate, its approved
-- minutes — because the row's job is to say WHAT is being withdrawn. It asserts zero
-- units against those minutes, which is why chk_billable_charge_units_is_the_conversion
-- exempts a reversal and chk_billable_charge_reversal_zero pins it instead.
create or replace function app.reverse_charge(p_visit uuid, p_reason text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_tenant    uuid := app.current_tenant_id();
  v_client    uuid;
  v_caregiver uuid;
  v_status    text;
  -- The live head, column by column (see app.derive_charge on why there is no
  -- `select *`). A reversal carries the antecedent's whole snapshot forward, so it reads
  -- more of the row than the other two RPCs do — every field named on purpose.
  v_prior_id      uuid;
  v_prior_kind    text;
  v_prior_seg     uuid;
  v_prior_payer   uuid;
  v_prior_line    uuid;
  v_prior_policy  uuid;
  v_prior_pver    int;
  v_prior_rate    numeric(12,2);
  v_prior_minutes int;
  v_prior_grain   text;
  v_prior_mpu     int;
  v_prior_round   text;
  v_prior_basis   jsonb;
  v_prior_units   numeric(12,4);
  v_prior_amt     numeric(12,2);
  v_charge_id uuid;
  v_draw_id   uuid;
begin
  -- 1 · Gate.
  if not app.is_aal2() then
    raise exception
      'CAREOS_AAL2_REQUIRED: a verified session is required to reverse a charge'
      using errcode = '42501';
  end if;
  if not app.has_perm('billing.manage') then
    raise exception 'CAREOS_FORBIDDEN: billing.manage is required' using errcode = '42501';
  end if;
  if not exists (select 1 from public.app_user u
                  where u.id = auth.uid() and u.kind = 'staff' and u.status = 'active') then
    raise exception
      'CAREOS_HUMAN_REQUIRED: charges are reversed by people — agents only propose'
      using errcode = '42501';
  end if;

  -- 2 · Input sanity.
  if p_visit is null then
    raise exception 'CAREOS_BAD_INPUT: a visit is required' using errcode = 'P0001';
  end if;
  if btrim(coalesce(p_reason, '')) = '' then
    raise exception
      'CAREOS_REASON_REQUIRED: withdrawing a charge must say why'
      using errcode = 'P0001';
  end if;

  -- 3 · Existence.
  select v.client_id, v.caregiver_id, v.status
    into v_client, v_caregiver, v_status
    from public.visit v
   where v.id = p_visit and v.tenant_id = v_tenant;
  if v_status is null then
    raise exception 'CAREOS_NOT_FOUND: visit' using errcode = 'P0001';
  end if;

  -- 4 · Self-dealing refusal (also a CHECK).
  if v_caregiver = auth.uid() then
    raise exception
      'CAREOS_SELF_BILLING: a caregiver cannot act on charges for their own work'
      using errcode = '42501';
  end if;

  -- 5 · Serialize (DN-0067a).
  perform pg_advisory_xact_lock(hashtextextended('careos_billing:' || p_visit::text, 0));

  -- 6 · Head of chain, for update. Idempotency as a return value: an already-reversed
  --     chain is already withdrawn, and saying so is not an error (the 0023 posture).
  select c.id, c.kind, c.segment_id, c.payer_id, c.authorization_line_id, c.policy_id,
         c.policy_version_no, c.resolved_rate, c.approved_minutes, c.unit_grain,
         c.minutes_per_unit, c.unit_rounding, c.basis, c.units, c.amount
    into v_prior_id, v_prior_kind, v_prior_seg, v_prior_payer, v_prior_line,
         v_prior_policy, v_prior_pver, v_prior_rate, v_prior_minutes, v_prior_grain,
         v_prior_mpu, v_prior_round, v_prior_basis, v_prior_units, v_prior_amt
    from public.billable_charge c
   where c.visit_id = p_visit and c.tenant_id = v_tenant
     and not exists (select 1 from public.billable_charge t
                      where t.supersedes_id = c.id)
   order by c.created_at desc, c.seq desc
   limit 1
     for update;
  if v_prior_id is null then
    raise exception
      'CAREOS_NOT_FOUND: there is no live charge on this visit to reverse'
      using errcode = 'P0001';
  end if;
  if v_prior_kind = 'reversal' then
    return jsonb_build_object('ok', true, 'unchanged', true,
                              'visit_id', p_visit,
                              'charge_id', v_prior_id,
                              'kind', 'reversal',
                              'units', v_prior_units::text,
                              'amount', v_prior_amt::text,
                              'billing_status', 'not_ready');
  end if;

  -- 7 · Append the reversal, carrying the antecedent's snapshot so the row says what it
  --     is withdrawing. Zero units, zero amount, a mandatory reason.
  insert into public.billable_charge
    (tenant_id, segment_id, visit_id, caregiver_id, client_id, kind, payer_id,
     authorization_line_id, policy_id, policy_version_no, resolved_rate, approved_minutes,
     unit_grain, minutes_per_unit, unit_rounding, units, amount, basis, supersedes_id,
     change_reason, created_by)
  values
    (v_tenant, v_prior_seg, p_visit, v_caregiver, v_client, 'reversal',
     v_prior_payer, v_prior_line, v_prior_policy,
     v_prior_pver, v_prior_rate, v_prior_minutes,
     v_prior_grain, v_prior_mpu, v_prior_round,
     0, 0, v_prior_basis || jsonb_build_object('reverses', v_prior_id), v_prior_id,
     p_reason, auth.uid())
  returning id into v_charge_id;

  -- 8 · Release what the antecedent consumed. Positive signed minutes: the ledger gives
  --     the time back, and "remaining" is a sum() that cannot disagree with its history.
  insert into public.authorization_draw
    (tenant_id, authorization_line_id, segment_id, minutes_delta, kind, change_reason,
     charge_id, created_by)
  values
    (v_tenant, v_prior_line, v_prior_seg, v_prior_minutes, 'release', p_reason,
     v_charge_id, auth.uid())
  returning id into v_draw_id;

  -- 9 · Project. A reversed visit is not billed; it returns to the axis's floor and the
  --     readiness gate decides where it goes next. row_version is not bumped.
  update public.visit
     set billing_status = 'not_ready',
         updated_at     = now()
   where id = p_visit;

  -- 10 · Outbox. No money, no reason text.
  perform app.emit_event('charge.superseded', 'billable_charge', v_charge_id,
    jsonb_build_object('visit_id', p_visit,
                       'charge_id', v_charge_id,
                       'supersedes_id', v_prior_id,
                       'segment_id', v_prior_seg,
                       'client_id', v_client,
                       'payer_id', v_prior_payer,
                       'authorization_line_id', v_prior_line,
                       'released_minutes', v_prior_minutes,
                       'kind', 'reversal'));

  return jsonb_build_object('ok', true, 'unchanged', false,
                            'visit_id', p_visit,
                            'charge_id', v_charge_id,
                            'supersedes_id', v_prior_id,
                            'kind', 'reversal',
                            'released_minutes', v_prior_minutes,
                            'units', '0.0000',
                            'amount', '0.00',
                            'draw_id', v_draw_id,
                            'billing_status', 'not_ready');
end $$;

-- ══ 10 · app.rebuild_billing_status — the projection is legal because it is falsifiable ═
-- visit.billing_status is a projection, and a projection is only legal if something can
-- prove it still agrees with the ledger it projects. This recomputes the CHARGE-DERIVED
-- half from public.billable_charge and repairs any disagreement. If the projection and
-- the ledger ever differ, THE LEDGER WINS. pgTAP asserts zero disagreements after every
-- derive, correct and reverse; if that assertion is ever weakened, the projection stops
-- being legal and the column should go.
--
-- SCOPE, STATED SO IT IS NOT MISREAD: this function repairs only the two values this
-- migration writes — 'charged' and 'not_ready'. 'held' and 'ready' belong to the
-- readiness gate and 'batched'/'released' to the batch lane; a visit sitting in one of
-- those with no live charge is left exactly where its own owner put it and is REPORTED,
-- not overwritten. A repair function that reaches past its own ledger is how a projection
-- silently becomes the source of truth.
--
-- Read-repair, not a request path: it takes no user input beyond a tenant, and holds no
-- advisory lock because a repair that races a legitimate write loses harmlessly — the next
-- run repairs it again.
--
-- INVARIANT 7, BOTH HALVES. A repair WRITES to public.visit, on a column the surfaces
-- schedule and queue off, at the request of a named principal holding billing.manage. That
-- is a consequential action by every test this codebase applies to the phrase, so it emits
-- `billing.status_repaired` to the audit ledger AND `billing.status_changed` to the outbox,
-- IN THE SAME TRANSACTION as the UPDATE — all three roll back together, and a rebuild that
-- raises leaves neither row behind. It shipped with only the outbox half, which is the
-- easier half to notice missing and the wrong one to keep: the outbox tells subscribers
-- what happened, and the audit ledger is what answers a surveyor asking who changed this
-- visit's billing state and when. A projection repair with no audit row is a state change
-- with no author. The action verb is deliberately NOT 'billing.status_changed': that is the
-- event vocabulary D-034 §4.1 ratified for the outbox, and an audit ledger that cannot tell
-- a charge moving a visit from a sweep repairing one makes the surveyor read the rows to
-- find out (the same argument app.audit_billable_charge makes for its three verbs).
create or replace function app.rebuild_billing_status(p_tenant uuid default null)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_tenant   uuid := coalesce(p_tenant, app.current_tenant_id());
  v_checked  int := 0;
  v_repaired int := 0;
  v_foreign  int := 0;
  r          record;
begin
  if not app.is_aal2() then
    raise exception
      'CAREOS_AAL2_REQUIRED: a verified session is required to rebuild billing status'
      using errcode = '42501';
  end if;
  if not app.has_perm('billing.manage') then
    raise exception 'CAREOS_FORBIDDEN: billing.manage is required' using errcode = '42501';
  end if;
  if v_tenant is null then
    raise exception 'CAREOS_NO_TENANT_CONTEXT: a tenant is required' using errcode = 'P0001';
  end if;
  if app.current_tenant_id() is distinct from v_tenant then
    raise exception 'CAREOS_FORBIDDEN: cross-tenant rebuild' using errcode = '42501';
  end if;

  for r in
    select v.id as visit_id,
           v.billing_status as stored,
           -- The ledger's answer: a live head-of-chain charge that is not a reversal.
           (exists (select 1 from public.billable_charge c
                     where c.visit_id = v.id and c.tenant_id = v_tenant
                       and c.kind = 'charge'
                       and not exists (select 1 from public.billable_charge t
                                        where t.supersedes_id = c.id))) as should_be_charged
      from public.visit v
     where v.tenant_id = v_tenant
  loop
    v_checked := v_checked + 1;
    if r.should_be_charged and r.stored <> 'charged' then
      if r.stored in ('batched','released') then
        -- Downstream of 'charged' and owned elsewhere: agreement, not a disagreement.
        continue;
      end if;
      update public.visit set billing_status = 'charged', updated_at = now()
       where id = r.visit_id;
      perform app.emit_audit('billing.status_repaired', 'visit', r.visit_id,
        jsonb_build_object('visit_id', r.visit_id, 'from', r.stored, 'to', 'charged',
                           'source', 'rebuild'));
      perform app.emit_event('billing.status_changed', 'visit', r.visit_id,
        jsonb_build_object('visit_id', r.visit_id, 'from', r.stored, 'to', 'charged',
                           'source', 'rebuild'));
      v_repaired := v_repaired + 1;
    elsif not r.should_be_charged and r.stored = 'charged' then
      update public.visit set billing_status = 'not_ready', updated_at = now()
       where id = r.visit_id;
      perform app.emit_audit('billing.status_repaired', 'visit', r.visit_id,
        jsonb_build_object('visit_id', r.visit_id, 'from', r.stored, 'to', 'not_ready',
                           'source', 'rebuild'));
      perform app.emit_event('billing.status_changed', 'visit', r.visit_id,
        jsonb_build_object('visit_id', r.visit_id, 'from', r.stored, 'to', 'not_ready',
                           'source', 'rebuild'));
      v_repaired := v_repaired + 1;
    elsif not r.should_be_charged and r.stored in ('batched','released') then
      -- A batched visit with no live charge is a real anomaly and NOT this function's to
      -- resolve: a charge inside a closed batch cannot lawfully have been superseded.
      -- Counted and returned so an operator sees it; never silently rewritten.
      v_foreign := v_foreign + 1;
    end if;
  end loop;

  return jsonb_build_object('ok', true, 'tenant_id', v_tenant,
                            'checked', v_checked,
                            'repaired', v_repaired,
                            'unresolved_downstream', v_foreign);
end $$;

-- ══ 11 · Grants — the Lane-B catalog in, everything else out ═════════════════════════
-- Belt-and-suspenders against the default PUBLIC execute grant on new functions
-- (0001/0007), and the paired revoke/grant form every migration since 0011 uses.
-- service_role appears nowhere: none of these is a worker lane, D-034 clause 3 keeps the
-- worker plane out of this layer entirely, and invariant 6 keeps service_role out of
-- every request path.
revoke all on function
  app.derive_charge(uuid),
  app.correct_charge(uuid, text),
  app.reverse_charge(uuid, text),
  app.rebuild_billing_status(uuid)
from public, anon;
grant execute on function
  app.derive_charge(uuid),
  app.correct_charge(uuid, text),
  app.reverse_charge(uuid, text),
  app.rebuild_billing_status(uuid)
to authenticated;
