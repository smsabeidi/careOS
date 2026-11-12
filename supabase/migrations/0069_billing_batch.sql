-- ST-269 · Migration 0069 — billing_batch, billing_batch_line, billing_adapter: the
-- artifact that says what left the building, and the switch that is wired to nothing.
--
-- D-034 clause 1 draws the line this file finishes. A batch is the last object on the
-- inside of that line: it assembles charges that already exist, fingerprints them, and
-- stops. Everything past it is out of scope BY CONCEPT, not merely by table name — this
-- file records no cash receipt, no payment, no remittance, no receivable balance or
-- aging, no adjustment against a receivable, no write-off, no general-ledger account, no
-- trial balance and no card or bank credential, and no column, no enum value and no
-- account name that expresses one. `status` therefore admits exactly three values,
-- 'open', 'closed' and 'released', and none of them means money moved: 'released' means
-- a human took the artifact, not that anybody was paid. A value naming settlement,
-- posting, remittance or collection may not be added to it. Doc 01's "never the
-- accounting book of record" non-goal survives on that refusal.
--
-- ═══ WHY MEMBERSHIP IS COMPUTED AT CLOSE AND NEVER ACCUMULATED ═══════════════════════
-- An open batch is a window, a payer and a filter. It has NO LINES — and that is a
-- CONSTRAINT (`chk_billing_batch_open_has_no_artifact`), not a convention.
-- app.close_billing_batch selects the qualifying head-of-chain charges, appends the
-- billing_batch_line rows, canonicalises them and takes the SHA-256, ALL IN ONE
-- TRANSACTION. The alternative — add lines as charges are derived, hash at close —
-- reads as more incremental and carries three defects this shape does not have:
--   (1) MUTABLE MEMBERSHIP ON AN APPEND-ONLY TABLE. Accumulating means removing a line
--       when a charge is corrected before close, and a delete on an [AO] table is an
--       invariant-1 violation dressed up as housekeeping. Computing at close means every
--       line is written once, at the only moment its membership is final.
--   (2) STALE-HASH-VERSUS-HEAD-OF-CHAIN DIVERGENCE. If lines accumulate, a correction
--       landing between accumulation and close leaves the batch pointing at a superseded
--       charge while the hash covers the old one. The batch then asserts a number that
--       no live record supports, and nothing detects it. Selecting head-of-chain rows AT
--       the close makes that state unreachable rather than merely unlikely.
--   (3) A RECONCILIATION CHECK THAT PAGES FOREVER. A "does the batch still match the
--       ledger?" monitor over accumulated membership fires on the FIRST correct
--       post-close correction and every day after, because a closed batch and a
--       corrected ledger are SUPPOSED to differ. An alert whose first true positive is
--       correct behaviour is an alert operators learn to close unread. Here the question
--       does not arise: the batch is a frozen record of what was assembled, the ledger
--       moves on, and app.verify_billing_batch asks the only question that has a right
--       answer — "are these still the lines we froze?".
-- A charge already inside a closed batch cannot be superseded at all: CAREOS_CHARGE_FROZEN
-- (§6). A closed batch is a record of what was assembled and is never rewritten.
-- AND THIS VERSION HAS NO CORRECTION PATH PAST THAT POINT — the "record the correction as a
-- new charge so it lands in a later batch" redirect this file used to instruct is refused
-- by the RATIFIED uq_billable_charge_live (not merely by DN-0067b) and would double-count
-- the visit in D-034 §4.4's "what is owed" even if it were not. §6 states the reasoning in
-- full and names the decision that has to precede a real fix. It is bounded rather than
-- urgent because clause 1 transmits nothing: a closed batch has not left the building.
--
-- ═══ THE HEADER/LINE SPLIT, WHICH IS THIS FILE'S MOST CONSEQUENTIAL DECISION ═════════
-- The batch HEADER carries a window, a payer, a line count, a total and a digest. IT
-- NAMES NO CLIENT. There is no PHI in it, so it takes NO `app.is_aal2()` — the reasoning
-- public.legal_authority states in words at [0018:88], "Deliberately no `app.is_aal2()` —
-- this row class contains no PHI", and the same posture payroll_period (0050 §4),
-- feature_flag (0026) and evv_adapter (0049) carry.
-- The LINES name the client. They are PHI, and every policy on them is AAL2-gated.
-- AAL2 IS NOT A GENERAL HARDENING DIAL. Attaching it where there is no PHI is not a free
-- safety margin: it trains people to read the gate as noise, and a gate people read as
-- noise stops protecting the rows that actually need it. The split costs one extra table
-- and buys a header an operator can open on an unverified session at 6am without an
-- MFA prompt, while the row that names a client still demands one.
-- The WRITE side is the opposite question and takes the opposite answer: 0050's
-- app.open_payroll_period demands AAL2 to create a row whose SELECT policy does not
-- [0050:973-977]. A read gate follows the PHI; a money-desk write demands a verified
-- session whatever the row contains. Both RPCs here copy that precedent exactly.
--
-- ═══ WHAT THIS FILE IS NOT ALLOWED TO DECIDE ═════════════════════════════════════════
-- (a) RETENTION — condition 7 of D-034. V14 (COMAR 10.07.05.15's five years after
--     discharge vs Health-General §4-403's seven years after the record is made) and V21
--     (whether financial records carry a clock distinct from the clinical record) are BOTH
--     UNRULED. No retention behaviour of any kind is implemented on these three tables: no
--     purge, no expiry column, no TTL, no archival job, no partition by age. The
--     `6-year COMAR default` comment at docs/07:1103 is expressly NOT inherited. When
--     counsel rules, retention arrives as its own migration with its own evidence path.
-- (b) ANY MARYLAND SPECIFIC — clause 2 is held open on V10/V17/D-Q16. No Maryland field
--     name, transaction set, segment layout, procedure code, modifier, unit definition or
--     filing window appears in this file, in its seed, in its fixtures or in its tests.
--     This is why `target` and `mode` are SINGLE-VALUED CHECKs rather than the enumerated
--     vocabularies 0049 shipped — see §5. Seeding target='isas' would answer V10 from
--     memory inside a migration; so, more quietly, would listing it as a legal value.
-- (c) ANY EGRESS — clause 3 is held open on V12 and a docs/09 §6 register row. Nothing
--     here transmits. There is no vendor, no worker, no new queue, no pg_net call, no
--     HTTP anything, and NO `service_role` anywhere in this layer (invariant 6). The
--     adapter is a column, not a client.
-- (d) app.release_billing_batch AND ITS MAKER-CHECKER — DELIBERATELY NOT IN THIS FILE.
--     'released' is enumerated in the status CHECK (the 0045 posture: evv_status shipped
--     enumerating 'reconciled' before anything wrote it, because a CHECK re-dropped once
--     per story is three DDL churns for no gain) but NOTHING WRITES IT. Release is the
--     act closest to clause 3, its separation-of-duties guard is a two-layer control
--     (an RPC refusal plus a deferrable constraint trigger re-checking the approver set
--     at commit), and neither the guard nor the refusal is in this story's acceptance
--     criteria. Shipping the RPC now would mean shipping a function whose only reachable
--     outcome today is an exception — which invites a later reader to "fix" it by
--     flipping the adapter. `billing.submit` is likewise NOT seeded here: an unenforced
--     permission key is exactly the orphan ST-238 found seven of. Both arrive together,
--     in the migration that enforces them.
-- (e) WHETHER `billing.read` OPENS THE BATCH HEADER — see DN-0069c. This file gates the
--     header on `billing.amounts`, which contradicts one row of D-034 §5.1, and says so
--     out loud rather than quietly picking a side.
--
-- ═══ WHAT NO MODEL DOES HERE, AT ANY TIER, EVER (invariant 13) ═══════════════════════
-- No model decides which charges belong in a batch. No model decides when a batch closes.
-- No model computes a total, a count or a digest. No model decides that a batch is ready,
-- that a window is complete, or that a payer should be billed. No model reads, writes or
-- summarises a line. Every number in this file is a count, a sum over numeric, or a
-- SHA-256 of a byte string — arithmetic a bookkeeper can reproduce by hand, exactly as
-- 0050 computes a paid minute. There is no seam here for a completion to enter and none
-- may be added.
--
-- ═══ NAMED DESIGN NOTES (surfaced, not smuggled) ═════════════════════════════════════
-- DN-0069a · THE UNIQUE KEY IS ONE OPEN BATCH PER PAYER, NOT ONE BATCH PER WINDOW.
--   payroll_period carries `uq_payroll_period_window unique (tenant_id, starts_on,
--   ends_on)` [0050:271]. Copying it here would be a DEFECT, and a subtle one: D-034 §7.2
--   requires that a correction to a charge inside a closed batch land in a LATER batch,
--   and a corrected visit's service date is by definition inside a window already closed.
--   A unique window key would therefore make the second batch — the one holding every
--   correction — unopenable, and corrections structurally unbillable. The constraint that
--   actually needs stating is that two coordinators cannot open competing batches that
--   would race for the same charges at close: `uq_billing_batch_open (tenant_id,
--   payer_id) where status = 'open'`. Overlapping CLOSED windows are not merely permitted,
--   they are the mechanism.
-- DN-0069b · `target` AND `mode` ARE SINGLE-VALUED CHECKS, WHICH 0049 IS NOT. 0049 ships
--   `target in ('isas','sandata','hhax','none')`. D-034 clause 2 says V10/V17/D-Q16
--   decides `billing_adapter.(target, mode)` AND NOTHING ELSE — so the vocabulary of both
--   columns IS the open question, and a CHECK listing candidate values is a migration
--   guessing at a ruling it was told to wait for. Enumerating 'isas' as a legal value also
--   puts a Maryland system name into a schema, which clause 2 forbids "anywhere, under any
--   circumstance". The consequence is deliberate and worth stating plainly: with
--   `mode = 'disabled'` and `chk_billing_adapter_enabled_mode`, **`enabled = true` is
--   unrepresentable**. "Nothing leaves the building" stops being a seed value that one
--   UPDATE could change and becomes a fact the constraint layer enforces. Widening is a
--   reviewable DDL change in the migration that implements the ruling, which is the one
--   place the widening can be checked against what was actually ruled.
-- DN-0069c · THE HEADER IS GATED ON `billing.amounts`, NOT `billing.read`, AND THAT
--   CONTRADICTS D-034 §5.1. §5.1 lists "batches" under `billing.read` and defines
--   `billing.read` as explicitly NOT including rates or amounts. Both cannot hold: the
--   ratified header carries `total_amount`, RLS gates ROWS and not COLUMNS (the finding
--   0067 records at its header (e)), and a `billing.read` policy on this table therefore
--   hands a coordinator the agency's billed revenue per payer per window. Money wins over
--   convenience until the docs/09 §4 sensitive-column story lands — the same story 0067
--   deferred the bill-rate column split to. THE DECISION LOG SHOULD RESOLVE THIS: either
--   §5.1's row is amended, or `total_amount` leaves the header and becomes a function
--   call. A migration should not pick silently, so this one picks loudly.
-- DN-0069d · NEITHER `total_amount` NOR ANY PER-LINE AMOUNT REACHES AN AUDIT OR OUTBOX
--   PAYLOAD. DN-0067d's tightening, continued: D-034 §5.3 marks Amount ✗ for outbox,
--   audit, notification and telemetry. An aggregate is still an amount — arguably a more
--   interesting one — so the close event carries the payer, the window, the line count and
--   the digest, and a subscriber who is entitled to the money refetches it under RLS. The
--   pgTAP canary proves it in both directions.
-- DN-0069e · THE DIGEST COVERS charge_id, WHERE 0050's DELIBERATELY COVERS NO ROW ID.
--   payroll_export hashes caregiver|work_date|minutes|pay_code and excludes ids because it
--   AGGREGATES many segments into one line, making the segment ids incidental to what the
--   file asserts [0050:1099-1104]. A batch line is 1:1 with a charge, so the charge is not
--   incidental — it IS what the line asserts, and it is the anchor of the provenance
--   trail. Including it also makes the digest a tamper-detector for the frozen set rather
--   than only for its contents.
--
-- ═══ PRECEDENTS COPIED RATHER THAN REINVENTED ════════════════════════════════════════
-- The `payroll_period` container posture verbatim, ARGUMENT INCLUDED: a container whose
-- only mutable field is a three-state status moving in place; making it immutable would
-- mean a new row per transition and a window constraint that could no longer be stated,
-- so it carries the 0036 sms_log `no_delete` trigger rather than [AO], and the trigger is
-- deliberately `before delete` and NOT `before update or delete` because that literal is
-- what scripts/check-matrix.sh greps to classify a table as append_only — the manifest
-- must not be able to lie about immutability in either direction (0050 §4). The canonical
-- serialisation and content hash, `unchanged:true` on replay, and idempotency AS A RETURN
-- VALUE NEVER AN ERROR (0050 §13, 0023 assign_visit). The Lane-B definer order: gate →
-- sanity → existence → advisory lock → `for update` → state → ledger → projection →
-- audit+outbox (0023). `chk_evv_adapter_config_non_secret` copied VERBATIM, including its
-- comment, so a clearinghouse credential in a config column is UNREPRESENTABLE rather than
-- discouraged (0049 §1). The seed-guarded definer audit trigger (0011). IDs-and-enums
-- payloads (0027, 0030). The head-of-chain "the row nothing supersedes" read (0049, 0050).
-- Select-only grants on a ledger a client could otherwise forge (0048, 0050, 0067).
-- @trace: ST-269, D-014, D-024, D-029, D-030, D-034

-- ══ 0 · Preconditions — this file states what it needs and refuses to apply without ═══
-- 0067 lands ahead of this one. PL/pgSQL resolves column names at EXECUTION, not at
-- CREATE, so a shape mismatch would apply cleanly here and then fail at the first attempt
-- to close a real batch — the worst available failure mode for money. The dependency is
-- asserted at apply time and named exactly (0067 §0's idiom). If one of these fires, the
-- answer is a conversation between the two lanes, never a quiet widening here.
do $$
declare
  v_missing text[] := '{}';
begin
  if to_regclass('public.billable_charge') is null then
    v_missing := v_missing || 'table public.billable_charge (0067)'::text; end if;
  if to_regclass('public.approved_work_segment') is null then
    v_missing := v_missing || 'table public.approved_work_segment (0050)'::text; end if;
  if to_regclass('public.payer') is null then
    v_missing := v_missing || 'table public.payer (0063)'::text; end if;

  if to_regclass('public.billable_charge') is not null then
    -- Every column app.close_billing_batch reads by name.
    if not exists (select 1 from information_schema.columns c
                    where c.table_schema = 'public' and c.table_name = 'billable_charge'
                      and c.column_name = 'segment_id') then
      v_missing := v_missing || 'public.billable_charge.segment_id'::text; end if;
    if not exists (select 1 from information_schema.columns c
                    where c.table_schema = 'public' and c.table_name = 'billable_charge'
                      and c.column_name = 'supersedes_id') then
      v_missing := v_missing || 'public.billable_charge.supersedes_id'::text; end if;
    if not exists (select 1 from information_schema.columns c
                    where c.table_schema = 'public' and c.table_name = 'billable_charge'
                      and c.column_name = 'kind') then
      v_missing := v_missing || 'public.billable_charge.kind (charge|reversal)'::text; end if;
    if not exists (select 1 from information_schema.columns c
                    where c.table_schema = 'public' and c.table_name = 'billable_charge'
                      and c.column_name = 'units') then
      v_missing := v_missing || 'public.billable_charge.units'::text; end if;
    if not exists (select 1 from information_schema.columns c
                    where c.table_schema = 'public' and c.table_name = 'billable_charge'
                      and c.column_name = 'amount') then
      v_missing := v_missing || 'public.billable_charge.amount'::text; end if;
  end if;

  -- The service date a batch window is measured against is the HUMAN'S work_date on the
  -- approved segment, never a clock reading and never visit.scheduled_start: a batch must
  -- select on the same date the approver decided, or a corrected visit files in the wrong
  -- window (the 0050:392-397 finding, applied to batching).
  if to_regclass('public.approved_work_segment') is not null then
    if not exists (select 1 from information_schema.columns c
                    where c.table_schema = 'public'
                      and c.table_name = 'approved_work_segment'
                      and c.column_name = 'work_date') then
      v_missing := v_missing || 'public.approved_work_segment.work_date'::text; end if;
  end if;

  -- §6 attaches a BEFORE INSERT trigger to public.billable_charge. If 0067 already
  -- shipped a frozen-charge guard, the two lanes have diverged and that is a
  -- conversation, not a merge (D-029: a trigger name is an interface too).
  if exists (select 1 from pg_trigger t
              where t.tgrelid = to_regclass('public.billable_charge')
                and t.tgname = 'trg_billable_charge_not_frozen') then
    v_missing := v_missing ||
      'trigger trg_billable_charge_not_frozen ALREADY EXISTS — 0069 §6 adds it; reconcile'::text;
  end if;

  if array_length(v_missing, 1) > 0 then
    raise exception
      'CAREOS_MIGRATION_PRECONDITION: 0069 (billing_batch) needs interfaces that are '
      'absent or differently shaped: %. 0069 states its dependencies rather than failing '
      'at the first real batch close.', array_to_string(v_missing, '; ')
      using errcode = 'P0001';
  end if;
end $$;

-- ══ 1 · Permission catalog — only the keys THIS file enforces ════════════════════════
-- Real config, so it belongs in the migration and not the synthetic seed (the 0011 / 0026
-- / 0047 / 0067 precedent), with the per-tenant role wiring in the same breath so no key
-- ships orphaned — ST-238 found seven permissions in this codebase granted to nobody.
--
-- NOTHING NEW IS SEEDED HERE. `billing.amounts` and `billing.manage` are 0067's keys and
-- this file reuses them rather than minting a batch-specific pair: a principal who may
-- derive and correct charges is the principal who assembles them, and inventing
-- `billing.batch.*` would split one desk across two keys for no gain.
-- `billing.read` is NOT seeded: this file enforces `billing.amounts` on both tables
-- (DN-0069c), so seeding `billing.read` here would orphan it. It belongs to the readiness
-- and holds surfaces that actually enforce it.
-- `billing.submit` is NOT seeded: see header (d). It is the key that gates release, this
-- file ships no release, and a permission key with no enforcement point is the ST-238
-- defect exactly. It arrives with app.release_billing_batch.
--
-- The `on conflict do nothing` form keeps the order between the billing lanes irrelevant,
-- and re-stating 0067's two keys means this file applies standalone if 0067's catalog
-- insert is ever reordered.
insert into public.permission (key, description) values
  ('billing.amounts', 'See bill rates and the dollar figures derived from them'),
  ('billing.manage',  'Derive, correct and reverse charges')
on conflict (key) do nothing;

-- ══ 2 · Audit emitters (definer; IDs, enums, counts and a digest — invariant 5) ══════
-- The seed guard comes first in all three: migrations and synthetic seeding run with no
-- session tenant and must never fork the per-tenant audit chain (0011).

-- A batch header is a window, a payer, a count and a digest — no client, no caregiver, no
-- visit — so the whole row is legible in the payload EXCEPT the money. DN-0069d: an
-- aggregate is still an amount, and D-034 §5.3 marks Amount ✗ for audit. The digest is
-- the single most useful thing a surveyor can be shown, and a digest is PHI-safe by
-- construction (the 0014/0015/0049/0050 "digest, never content" posture).
-- `is distinct from` on the status delta so a no-op UPDATE writes nothing (0050 §2).
create or replace function app.audit_billing_batch() returns trigger
language plpgsql security definer set search_path = public, audit, extensions as $$
begin
  if app.current_tenant_id() is null then
    return null;                                  -- seed / system path: not a user action
  end if;
  if tg_op = 'INSERT' then
    perform app.emit_audit('billing.batch_opened', 'billing_batch', new.id,
      jsonb_build_object('payer_id', new.payer_id,
                         'window_starts_on', new.window_starts_on,
                         'window_ends_on', new.window_ends_on,
                         'status', new.status));
  elsif tg_op = 'UPDATE' then
    if new.status is distinct from old.status then
      perform app.emit_audit('billing.batch_status_change', 'billing_batch', new.id,
        jsonb_build_object('payer_id', new.payer_id,
                           'window_starts_on', new.window_starts_on,
                           'window_ends_on', new.window_ends_on,
                           'from', old.status, 'to', new.status,
                           'line_count', new.line_count,
                           -- total_amount is DELIBERATELY ABSENT (DN-0069d).
                           'content_sha256', new.content_sha256,
                           'closed_by', new.closed_by));
    end if;
  end if;
  return null;                                    -- AFTER trigger: result ignored
end $$;
revoke all on function app.audit_billing_batch() from public;

-- A line names a client and carries money. Both stay out of the payload: client_id is an
-- id and travels (invariant 5's "IDs travel; content is refetched under RLS"), the amount
-- does not (DN-0067d, DN-0069d). charge_id is the provenance anchor and is the whole point
-- of auditing a line at all.
create or replace function app.audit_billing_batch_line() returns trigger
language plpgsql security definer set search_path = public, audit, extensions as $$
begin
  if app.current_tenant_id() is null then
    return null;                                  -- seed / system path: not a user action
  end if;
  perform app.emit_audit('billing.batch_line_frozen', 'billing_batch_line', new.id,
    jsonb_build_object('batch_id', new.batch_id,
                       'charge_id', new.charge_id,
                       'client_id', new.client_id,   -- id only; never PHI content
                       'service_date', new.service_date));
  return null;                                    -- AFTER trigger: result ignored
end $$;
revoke all on function app.audit_billing_batch_line() from public;

-- Adapter posture is the one thing in this layer a surveyor is most likely to ask about
-- ("what do you transmit, and to whom?"), so every change to it is on the record. `config`
-- is non-secret by CHECK, but it is still operator-supplied text and stays out of the
-- payload — only the KEYS travel, which is enough to answer "what shape was it?" without
-- carrying whatever an operator typed into a value.
create or replace function app.audit_billing_adapter() returns trigger
language plpgsql security definer set search_path = public, audit, extensions as $$
begin
  if app.current_tenant_id() is null then
    return null;                                  -- seed / system path: not a user action
  end if;
  perform app.emit_audit('billing.adapter_changed', 'billing_adapter', new.id,
    jsonb_build_object('target', new.target,
                       'state_code', new.state_code,
                       'mode', new.mode,
                       'enabled', new.enabled,
                       'adapter_version', new.adapter_version,
                       'config_keys', (select coalesce(jsonb_agg(k order by k), '[]'::jsonb)
                                         from jsonb_object_keys(new.config) as k)));
  return null;                                    -- AFTER trigger: result ignored
end $$;
revoke all on function app.audit_billing_adapter() from public;

-- ══ 3 · public.billing_batch — the container whose status moves in place ═════ OPS ════
-- Not append-only, and the argument is payroll_period's verbatim (0050 §4): open → closed
-- → released are transitions of ONE row. Making it immutable would mean a new row per
-- transition and a window constraint that could no longer be stated across a version
-- chain. It carries the 0036 sms_log `no_delete` posture instead — rows are never
-- destroyed and the transitions stay RPC-only.
--
-- NOT PHI: a payer, two calendar dates, a count, a total and a digest. It names no client,
-- no caregiver and no visit, which is why §3's SELECT policy has no `app.is_aal2()` — see
-- the header. The immutable half of a batch is billing_batch_line, which is where the
-- client is named and where AAL2 lives.
create table public.billing_batch (                                            -- OPS
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenant(id),
  -- One payer per batch. A batch mixing payers could not be sent to either of them, and
  -- the mixed total would be a number with no recipient.
  payer_id uuid not null references public.payer(id),
  -- The SERVICE-DATE window, measured against approved_work_segment.work_date — the date
  -- a human decided, never a clock reading (see §0).
  window_starts_on date not null,
  window_ends_on date not null,
  status text not null default 'open'
    check (status in ('open','closed','released')),
  -- 'released' is enumerated and NOTHING WRITES IT (header (d)). The 0045 posture:
  -- evv_status shipped enumerating 'reconciled' before anything wrote it, because a CHECK
  -- dropped and re-added once per story is three DDL churns on one constraint for no gain.

  -- ── The artifact. NULL while open, NOT NULL once closed, by CHECK below ──
  -- This is the structural statement that membership is computed at close: an open batch
  -- cannot carry a count, a total or a digest, so there is no state in which a partially
  -- accumulated batch exists to be reasoned about.
  line_count int check (line_count is null or line_count > 0),
  -- Money. numeric(12,2), never float, never a JavaScript number (docs/07 §1.2, D-034).
  -- It crosses the wire as a DECIMAL STRING; the display layer never calls Number() on it.
  total_amount numeric(12,2) check (total_amount is null or total_amount >= 0),
  content_sha256 text,
  closed_by uuid references public.app_user(id),
  closed_at timestamptz,

  created_by uuid not null references public.app_user(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  row_version int not null default 1,

  -- A one-day window is legal (a daily run); an inverted one is a data-entry accident
  -- that would silently assemble nothing (0050's chk_payroll_period_window).
  constraint chk_billing_batch_window check (window_ends_on >= window_starts_on),
  -- An OPEN batch is a window, a payer and a filter — and NOTHING ELSE. Membership is
  -- computed at close; this constraint is that sentence in SQL.
  constraint chk_billing_batch_open_has_no_artifact
    check (status <> 'open' or (line_count is null and total_amount is null
                                and content_sha256 is null and closed_by is null
                                and closed_at is null)),
  -- A closed batch without a count, a total, a digest and an attributed closer is a batch
  -- nobody assembled, which is the one fact the close is FOR. Unrepresentable rather than
  -- merely avoided (0050's chk_payroll_period_locked).
  constraint chk_billing_batch_closed_has_artifact
    check (status = 'open' or (line_count is not null and total_amount is not null
                               and content_sha256 is not null and closed_by is not null
                               and closed_at is not null)),
  constraint chk_billing_batch_hash
    check (content_sha256 is null or content_sha256 ~ '^[0-9a-f]{64}$')
);

-- DN-0069a: ONE OPEN BATCH PER PAYER, and deliberately NOT payroll_period's unique window.
-- A correction to a charge in a closed batch must land in a LATER batch (D-034 §7.2), and
-- its service date is by definition inside a window already closed — so a unique window
-- key would make corrections structurally unbillable. What actually needs preventing is
-- two coordinators opening competing batches that race for the same charges at close.
create unique index uq_billing_batch_open on public.billing_batch (tenant_id, payer_id)
  where status = 'open';
-- The batches surface asks "what is still open?" on every page load.
create index idx_billing_batch_tenant on public.billing_batch
  (tenant_id, window_starts_on desc);
create index idx_billing_batch_payer on public.billing_batch
  (tenant_id, payer_id, window_starts_on desc);

-- no_delete, not append-only: the status transitions in place, but a batch is never
-- destroyed. Deliberately NOT `before update or delete` — that literal is what
-- scripts/check-matrix.sh greps to classify a table as append_only, and this table is not
-- (the manifest must not be able to lie about immutability in either direction) [0050 §4].
create trigger trg_billing_batch_nodelete before delete on public.billing_batch
  for each row execute function app.forbid_mutation();
create trigger trg_billing_batch_audit after insert or update on public.billing_batch
  for each row execute function app.audit_billing_batch();

alter table public.billing_batch enable row level security;
alter table public.billing_batch force row level security;

-- NO AAL2, AND THAT IS THE POINT. There is no PHI in this row class — a payer, two dates,
-- a count, a total and a digest, naming no client — and public.legal_authority states the
-- reasoning in words at [0018:88]: "Deliberately no `app.is_aal2()` — this row class
-- contains no PHI". payroll_period (0050 §4), feature_flag (0026) and evv_adapter (0049)
-- carry the same posture. AAL2 is not a general hardening dial: attaching it here would
-- teach operators that the prompt is noise, and the rows that genuinely need it —
-- billing_batch_line, one table down — would be protected by a habit people had learned
-- to click through.
--
-- `billing.amounts` and NOT `billing.read`: see DN-0069c. `total_amount` is on this row,
-- RLS gates rows and not columns, and D-034 §5.1 defines `billing.read` as explicitly not
-- including amounts. The two cannot both hold and this file will not pretend otherwise.
create policy billing_batch_select_billing on public.billing_batch
  for select to authenticated
  using (tenant_id = app.current_tenant_id()
         and (app.has_perm('billing.amounts') or app.has_perm('billing.manage')));

grant select on public.billing_batch to authenticated;
  -- no insert/update/delete: the transitions are RPC-only. A direct UPDATE could mark a
  -- batch closed without ever computing its lines or its digest — which is precisely what
  -- app.close_billing_batch exists to do, and precisely the divergence
  -- chk_billing_batch_closed_has_artifact refuses to represent.

-- ══ 4 · public.billing_batch_line — frozen at close ══════════════════ [AO] PHI ══════
-- THE HALF THAT NAMES THE CLIENT. A monetary assertion about a named person's care, so
-- PHI by content as well as by linkage, and AAL2 on every policy (invariant 3).
-- Append-only: a line is what a batch asserted at the moment it closed, and a closed batch
-- is never rewritten (invariant 1). There is no removal path, no void column and no status
-- that moves — a line that should not have been billed is corrected by a new charge in a
-- LATER batch, never by editing this row.
create table public.billing_batch_line (                              -- [AO] PHI
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenant(id),
  batch_id uuid not null references public.billing_batch(id),
  -- The provenance anchor. Through it: the segment nobody could forge, the visit, the
  -- caregiver, the policy version, the rate and the basis — every one of them already
  -- snapshotted NOT NULL on the charge, so a line re-derives forever without this table
  -- carrying a second copy of anything (0050's "the rows themselves are NOT stored"
  -- reasoning: a second copy of billing data is a second thing to protect for no gain).
  charge_id uuid not null references public.billable_charge(id),
  -- Denormalised so the batch can be totalled, sorted and hashed without joining PHI
  -- tables at close time, and so the canonical serialisation depends on this table alone.
  client_id uuid not null references public.client(id),
  service_date date not null,
  units numeric(12,4) not null check (units >= 0),
  -- Money. numeric(12,2) (docs/07 §1.2, D-034), a decimal string on the wire.
  amount numeric(12,2) not null check (amount >= 0),
  created_at timestamptz not null default now(),
  -- APPEND ORDER (0050:189). now() is the transaction timestamp, and every line in a batch
  -- is written in ONE transaction, so created_at is identical across the whole batch and a
  -- tiebreak on gen_random_uuid() is not an order. Ordering only: never an FK target,
  -- never surfaced, and the uuid stays the identity.
  seq bigint generated always as identity
);

-- D-034 §7.4, VERBATIM: a charge lands in at most one batch, EVER. This is what makes
-- double-billing a refusal by the database rather than a finding in a report, and it is
-- what lets app.close_billing_batch select on "not already in a line" without a race.
create unique index uq_billing_batch_line_charge on public.billing_batch_line
  (tenant_id, charge_id);
-- The batch detail surface's access path, in canonical order so the read and the hash
-- walk the same index.
create index idx_billing_batch_line_batch on public.billing_batch_line
  (batch_id, client_id, service_date, charge_id);
-- "Which batch did this client's care go out in?" — the provenance drilldown.
create index idx_billing_batch_line_client on public.billing_batch_line
  (tenant_id, client_id, service_date desc);

-- One line on purpose (the 0048 note): scripts/check-matrix.sh detects append-only tables
-- by grepping this exact trigger form, so a wrapped declaration makes the table invisible
-- to the gate — a false PASS on an invariant-1 check.
create trigger trg_billing_batch_line_ao before update or delete on public.billing_batch_line
  for each row execute function app.forbid_mutation();
create trigger trg_billing_batch_line_audit after insert
  on public.billing_batch_line
  for each row execute function app.audit_billing_batch_line();

alter table public.billing_batch_line enable row level security;
alter table public.billing_batch_line force row level security;

-- PHI ⇒ AAL2 (invariant 3), and unlike the header this row class NAMES A CLIENT, so the
-- 0018:88 no-AAL2 reasoning does not transfer. Care-team membership is deliberately NOT
-- sufficient — a nurse on the case has clinical business with this client and no business
-- with what the agency charged for her — and neither is schedule.read nor payroll.read,
-- which is a different desk (D-034 §5.1). The permission set matches billable_charge's
-- exactly [0067 §5]: this table is a projection of that one and cannot be the easier door.
create policy billing_batch_line_select_billing on public.billing_batch_line
  for select to authenticated
  using (tenant_id = app.current_tenant_id() and app.is_aal2()
         and (app.has_perm('billing.amounts') or app.has_perm('billing.manage')));

grant select on public.billing_batch_line to authenticated;
  -- no insert/update/delete: append-only, and stricter than the usual [AO] select+insert
  -- (the 0048 posture). A client that could insert a line could place a charge into a
  -- closed batch after the digest was taken — which is the exact tamper
  -- app.verify_billing_batch exists to detect, and it should be unreachable rather than
  -- merely detectable. app.close_billing_batch only.

-- ══ 5 · public.billing_adapter — the switch wired to nothing ═════════════════ CFG ════
-- Deliberately NOT append-only, and the whole claim rests on that: changing posture is a
-- single-column UPDATE on one row, so "are we transmitting?" is answerable by reading one
-- row rather than by folding a version chain. The 0049 evv_adapter posture exactly.
--
-- CLAUSE 2 IS HELD OPEN, AND THIS TABLE IS THE PLACE THAT HOLDS IT. D-034: "whether a
-- Maryland Medicaid claim originates in ISAS or is filed against an ISAS-verified visit
-- decides `billing_adapter.(target, mode)` and nothing else". Both columns are therefore
-- SINGLE-VALUED CHECKs — see DN-0069b. 0049 enumerates four targets; this file enumerates
-- one, because there the vocabulary was known and here the vocabulary IS the open question.
create table public.billing_adapter (                                          -- CFG
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenant(id),
  -- DN-0069b. Not `in ('isas', ...)`: listing a Maryland system name as a legal value puts
  -- it in a schema, which clause 2 forbids "anywhere, under any circumstance", and it
  -- answers V10 as surely as seeding it would. Widened by the migration that implements
  -- the ruling, where the widening can be reviewed against what was ruled.
  target text not null check (target = 'none'),
  -- Nullable, unlike 0049's NOT NULL, so the seeded row names NO JURISDICTION. An adapter
  -- addressing nobody addresses no state, and writing 'MD' here to satisfy a NOT NULL
  -- would be a migration asserting a fact about scope that clause 2 has not reached yet.
  state_code text check (state_code is null or state_code ~ '^[A-Z]{2}$'),
  mode text not null default 'disabled' check (mode = 'disabled'),
  enabled boolean not null default false,
  adapter_version text,
  config jsonb not null default '{}'::jsonb,     -- NON-SECRET only; see the CHECK below
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  row_version int not null default 1,
  -- An enabled adapter in 'disabled' mode is an illegal state, so it is unrepresentable
  -- (0049's chk_evv_adapter_enabled_mode). Combined with the single-valued `mode` CHECK
  -- above, this makes `enabled = true` unrepresentable OUTRIGHT: clause 3's "nothing
  -- leaves the building" stops being a seed value one UPDATE could change and becomes a
  -- fact the constraint layer enforces. That is DN-0069b's deliberate consequence.
  constraint chk_billing_adapter_enabled_mode check (not enabled or mode <> 'disabled'),
  -- An adapter that addresses nobody addresses no jurisdiction.
  constraint chk_billing_adapter_none_has_no_state
    check (target <> 'none' or state_code is null),
  -- COPIED VERBATIM FROM 0049, comment included. Adapter credentials live in Vault
  -- (docs/09 §5). jsonb_exists_any is the function behind the `?|` operator and is
  -- immutable, so it is legal in a CHECK; the jsonb→text cast is only STABLE (the D-014
  -- finding) and could not be used here. A clearinghouse credential in a config column is
  -- UNREPRESENTABLE rather than discouraged.
  constraint chk_billing_adapter_config_non_secret check (
    not jsonb_exists_any(config,
      array['api_key','apikey','secret','client_secret','password','token','bearer']))
);
create index idx_billing_adapter_tenant on public.billing_adapter (tenant_id);
-- `nulls not distinct` (PG15+, and the form 0066 already uses at
-- uq_billing_policy_scope_version) because state_code is nullable here and the default
-- NULL-distinct behaviour would let a tenant hold two rows that are the same adapter.
create unique index uq_billing_adapter_target on public.billing_adapter
  (tenant_id, target, state_code) nulls not distinct;

-- Config is never destroyed; posture changes in place (the 0049 posture, and the reason
-- this table is not [AO]). `before delete` only — never the append-only literal.
create trigger trg_billing_adapter_nodelete before delete on public.billing_adapter
  for each row execute function app.forbid_mutation();
create trigger trg_billing_adapter_audit after insert or update on public.billing_adapter
  for each row execute function app.audit_billing_adapter();

alter table public.billing_adapter enable row level security;
alter table public.billing_adapter force row level security;

-- Adapter configuration carries no PHI (a target, a mode, a version and non-secret
-- config), so no AAL2 gate — the feature_flag (0026) / evv_adapter (0049) posture for
-- operational config. It is still permission-gated: only the billing surfaces have any
-- business reading it.
create policy billing_adapter_select_scoped on public.billing_adapter
  for select to authenticated
  using (tenant_id = app.current_tenant_id()
         and (app.has_perm('billing.amounts') or app.has_perm('billing.manage')));

grant select on public.billing_adapter to authenticated;
  -- No write grant, and no write RPC in this file either. The posture is set by migration
  -- today; the surface that changes it arrives with the ruling that gives it something to
  -- change to (header (d)). An UPDATE path to a column whose only legal value is the one
  -- it already holds would be a control surface for a decision nobody has made.

-- EXACTLY ONE ROW PER TENANT: target='none', mode='disabled', enabled=false, no state.
-- Seeding 'isas' would answer V10 from memory inside a migration (D-034 clause 2). The
-- definer-function-then-call form is 0049's [0049:265-278], so a later tenant-provisioning
-- path has one place to call rather than a copy of this INSERT.
create or replace function app.seed_billing_adapters(p_tenant uuid) returns int
language plpgsql security definer set search_path = public as $$
declare
  v_count int;
begin
  insert into public.billing_adapter
    (tenant_id, target, state_code, mode, enabled, adapter_version, config)
  values
    (p_tenant, 'none', null, 'disabled', false, null, '{}'::jsonb)
  on conflict (tenant_id, target, state_code) do nothing;
  get diagnostics v_count = row_count;
  return v_count;
end $$;
revoke all on function app.seed_billing_adapters(uuid) from public, anon, authenticated;

select app.seed_billing_adapters(t.id) from public.tenant t;

-- ══ 6 · CAREOS_CHARGE_FROZEN — the debt 0067 names and cannot pay ═══════════════════
-- 0067's header, item (d): "a charge already inside a CLOSED batch may not be superseded;
-- the correction must land in a LATER batch. public.billing_batch_line does not exist yet,
-- so this file CANNOT enforce it and does not pretend to. It is owed by the batch
-- migration, and the cheapest correct shape there is a BEFORE INSERT trigger on
-- public.billable_charge refusing a supersedes_id that already has a batch line —
-- additive, and it does not re-sign any function here (D-029)." This is that trigger,
-- built to that specification.
--
-- WHY A TRIGGER AND NOT A CHECK: a CHECK cannot subquery, and the question spans two
-- tables. WHY BEFORE INSERT AND NOT AN RPC GUARD: app.correct_charge and
-- app.reverse_charge both write this table and a third writer will eventually exist; the
-- constraint layer is where a rule survives an author who forgets it (the 0050
-- belt-and-braces posture, and 0067's own chk_billable_charge_no_self reasoning).
--
-- ── THE REDIRECT THIS MESSAGE USED TO INSTRUCT IS UNREPRESENTABLE, AND WAS ALSO WRONG ──
-- This message read: "record the correction as a new charge so it lands in a later batch",
-- and the paragraph above it called the correction "REDIRECTED: supersede nothing". A new
-- charge that supersedes nothing is a second CHAIN ROOT for the same visit and the same
-- authorisation line, and two indexes refuse it. Reproduced on the shipped schema:
--
--   redirect with a DIFFERENT segment  → uq_billable_charge_live_visit_line (DN-0067b)
--   redirect with the SAME segment     → uq_billable_charge_live — THE RATIFIED ONE,
--                                        D-034 §4.3 verbatim, still refusing after
--                                        DN-0067b is dropped entirely
--
-- So this is NOT "an extra index one lane added versus a note another lane wrote". The
-- ordinary case — a rate was wrong, nobody re-approved anything, so the segment is
-- unchanged — collides with the ratified duplicate-charge control itself, and retiring
-- DN-0067b does not make the instruction reachable. Making it reachable means deleting
-- D-034 §4.3's "Duplicate charges are refused by the database, not detected by a report",
-- which is the only structural defence in this epic against billing one visit twice.
--
-- AND THE INSTRUCTION WAS ARITHMETICALLY WRONG EVEN IF AN INDEX HAD ALLOWED IT. D-034 §4.4
-- defines what is owed as `sum(amount)` over HEAD-OF-CHAIN, non-reversal charges. Two chain
-- roots on one visit and line are two live heads, so the visit would be counted twice and
-- the agency's own "what is owed" figure would be wrong by the amount of the correction.
-- The index is not the bug. The instruction is.
--
-- WHAT A CORRECT POST-CLOSE CORRECTION NEEDS, AND WHY IT IS NOT HERE. Batch 1 asserted a
-- figure; the correction has to net against it, which is a CREDIT — a takeback against
-- something already asserted. `visit_exception.kind + billing_takeback` is listed in
-- D-034 §4.1 as RESERVED and nothing builds it. Whether a takeback against the agency's own
-- prior assertion is inside clause 1 or is the "adjustment" clause 1 forbids by concept is
-- a founder question, not an engineering one, and inventing an answer inside a trigger
-- message is how a boundary stated by concept gets crossed by accident.
--
-- AND IT IS NOT URGENT, WHICH IS WHY SAYING SO IS BETTER THAN GUESSING. Under clause 1 the
-- adapter ships target='none', mode='disabled', enabled=false and nothing transmits, so a
-- closed batch has NOT left the building and no payer has been told anything. The gap is
-- real, bounded, and becomes load-bearing the moment clause 3 opens — it must close before
-- the adapter does. The message below says exactly that, in the plain language docs/10 asks
-- for: what happened, what is safe, what cannot be done yet.
create or replace function app.guard_charge_not_frozen() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.supersedes_id is not null
     and exists (select 1
                   from public.billing_batch_line bl
                   join public.billing_batch b on b.id = bl.batch_id
                  where bl.charge_id = new.supersedes_id
                    and b.status in ('closed','released')) then
    -- The status test is belt-and-braces: chk_billing_batch_open_has_no_artifact means an
    -- open batch has no lines at all, so a line implies a closed batch today. Stated
    -- anyway, so the rule survives a future shape in which it does not.
    raise exception
      'CAREOS_CHARGE_FROZEN: charge % is in a closed batch, and a closed batch is never '
      'rewritten. This version cannot change a charge after its batch has closed — doing '
      'that needs a credit in a later batch, and that path is not built. Nothing has been '
      'sent to the payer: the billing adapter is off, so the record is wrong only inside '
      'this system. Note what the charge should have been and raise it with the billing '
      'lead before the adapter is turned on.',
      new.supersedes_id
      using errcode = 'P0001';
  end if;
  return new;
end $$;
revoke all on function app.guard_charge_not_frozen() from public;

-- Additive DDL on an append-only table: a trigger rewrites no row (invariant 12).
create trigger trg_billable_charge_not_frozen before insert on public.billable_charge
  for each row execute function app.guard_charge_not_frozen();

-- ══ 7 · app.open_billing_batch — a window, a payer and a filter ══════════════════════
-- Creates the container and NOTHING ELSE. No lines, no count, no total, no digest —
-- chk_billing_batch_open_has_no_artifact makes the alternative unrepresentable.
--
-- AAL2 although the row it writes is not PHI: 0050's app.open_payroll_period demands a
-- verified session to create a row whose SELECT policy does not [0050:973-977]. A read
-- gate follows the PHI; a money-desk write demands a verified session whatever the row
-- contains. Idempotency is a RETURN VALUE, never an error (0023 assign_visit).
create or replace function app.open_billing_batch(
  p_payer uuid, p_starts_on date, p_ends_on date
) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_tenant uuid := app.current_tenant_id();
  v_id     uuid;
  v_status text;
  v_starts date;
  v_ends   date;
begin
  if not app.is_aal2() then
    raise exception
      'CAREOS_AAL2_REQUIRED: a verified session is required to open a billing batch'
      using errcode = '42501';
  end if;
  if not app.has_perm('billing.manage') then
    raise exception 'CAREOS_FORBIDDEN: billing.manage is required' using errcode = '42501';
  end if;
  if not exists (select 1 from public.app_user u
                  where u.id = auth.uid() and u.kind = 'staff' and u.status = 'active') then
    raise exception
      'CAREOS_HUMAN_REQUIRED: a billing batch is opened by a person'
      using errcode = '42501';
  end if;
  if p_starts_on is null or p_ends_on is null or p_ends_on < p_starts_on then
    raise exception 'CAREOS_BAD_WINDOW: a batch must end on or after it starts'
      using errcode = 'P0001';
  end if;
  if not exists (select 1 from public.payer p
                  where p.id = p_payer and p.tenant_id = v_tenant) then
    raise exception 'CAREOS_NOT_FOUND: payer' using errcode = 'P0001';
  end if;

  perform pg_advisory_xact_lock(
    hashtextextended('careos_billing_batch:' || v_tenant::text || ':' || p_payer::text, 0));

  -- Idempotent by open batch (the 0023 / 0050 posture, and DN-0069a's uniqueness key
  -- restated as behaviour): asking for a second open batch for this payer returns the one
  -- that is already open rather than colliding with uq_billing_batch_open. The window is
  -- returned so a caller that asked for a different one can see what it actually got.
  select b.id, b.status, b.window_starts_on, b.window_ends_on
    into v_id, v_status, v_starts, v_ends
    from public.billing_batch b
   where b.tenant_id = v_tenant and b.payer_id = p_payer and b.status = 'open'
   for update;
  if v_id is not null then
    return jsonb_build_object('ok', true, 'unchanged', true,
                              'batch_id', v_id,
                              'payer_id', p_payer,
                              'window_starts_on', v_starts,
                              'window_ends_on', v_ends,
                              'status', v_status);
  end if;

  insert into public.billing_batch
    (tenant_id, payer_id, window_starts_on, window_ends_on, created_by)
  values
    (v_tenant, p_payer, p_starts_on, p_ends_on, auth.uid())
  returning id into v_id;

  -- Outbox (invariant 7), in the same transaction as the audit the trigger wrote. IDs,
  -- dates and enums; no money (DN-0069d) and no client, because there is not one yet.
  perform app.emit_event('billing.batch.opened', 'billing_batch', v_id,
    jsonb_build_object('payer_id', p_payer,
                       'window_starts_on', p_starts_on,
                       'window_ends_on', p_ends_on));

  return jsonb_build_object('ok', true, 'unchanged', false,
                            'batch_id', v_id,
                            'payer_id', p_payer,
                            'window_starts_on', p_starts_on,
                            'window_ends_on', p_ends_on,
                            'status', 'open');
end $$;

-- ══ 8 · app.close_billing_batch — select, freeze, canonicalise, hash, in ONE txn ═════
-- THE WHOLE POINT OF THIS FILE. Membership is decided here and nowhere else, and the
-- digest is taken over the rows that were just frozen — not over the live ledger, which
-- will move on the moment somebody records a correction.
--
-- Lane-B definer order (0023): gate → sanity → existence → advisory lock → `for update` →
-- state → ledger → projection → audit+outbox.
--
-- QUALIFICATION, and each clause is load-bearing:
--   · the batch's payer and the batch's SERVICE-DATE window, measured on
--     approved_work_segment.work_date — the date the APPROVER decided. Not
--     visit.scheduled_start and not a clock reading: a corrected visit would otherwise
--     file in the wrong window, which is invisible except on corrected visits (0050:392).
--   · HEAD OF CHAIN — "the row nothing supersedes" (0049, 0050:189). A superseded charge
--     is an assertion we replaced, and billing it would bill an amount we already
--     corrected.
--   · kind = 'charge'. A reversal asserts zero units and zero amount; it is the head of
--     its own chain, so excluding it is what makes a reversed visit fall out of the batch
--     entirely rather than appear as a $0.00 line a payer has to interpret.
--   · NOT ALREADY IN A LINE. uq_billing_batch_line_charge makes double membership
--     impossible; this clause makes it not even attempted, so a second batch over an
--     overlapping window succeeds instead of raising.
create or replace function app.close_billing_batch(p_batch uuid) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare
  v_tenant     uuid := app.current_tenant_id();
  v_payer      uuid;
  v_starts     date;
  v_ends       date;
  v_status     text;
  v_prior_sha  text;
  v_prior_cnt  int;
  v_prior_amt  numeric(12,2);
  v_canonical  text;
  v_sha        text;
  v_line_count int;
  v_total      numeric(12,2);
begin
  if not app.is_aal2() then
    raise exception
      'CAREOS_AAL2_REQUIRED: a verified session is required to close a billing batch'
      using errcode = '42501';
  end if;
  if not app.has_perm('billing.manage') then
    raise exception 'CAREOS_FORBIDDEN: billing.manage is required' using errcode = '42501';
  end if;
  if not exists (select 1 from public.app_user u
                  where u.id = auth.uid() and u.kind = 'staff' and u.status = 'active') then
    raise exception
      'CAREOS_HUMAN_REQUIRED: a billing batch is closed by a person'
      using errcode = '42501';
  end if;

  perform pg_advisory_xact_lock(hashtextextended('careos_billing_batch:' || p_batch::text, 0));
  select b.payer_id, b.window_starts_on, b.window_ends_on, b.status,
         b.content_sha256, b.line_count, b.total_amount
    into v_payer, v_starts, v_ends, v_status, v_prior_sha, v_prior_cnt, v_prior_amt
    from public.billing_batch b
   where b.id = p_batch and b.tenant_id = v_tenant
   for update;
  if v_status is null then
    raise exception 'CAREOS_NOT_FOUND: billing batch' using errcode = 'P0001';
  end if;

  -- IDEMPOTENCY AS A RETURN VALUE, NEVER AN ERROR (0023, 0050 §13). Closing a closed batch
  -- returns the artifact that already exists. It does NOT recompute: the lines are frozen,
  -- and re-deriving them from a ledger that has since moved is precisely the divergence
  -- this design exists to make unreachable. Asking "are these still the lines we froze?"
  -- is app.verify_billing_batch's job, and it is a different question.
  if v_status <> 'open' then
    return jsonb_build_object('ok', true, 'unchanged', true,
                              'batch_id', p_batch,
                              'payer_id', v_payer,
                              'status', v_status,
                              'line_count', v_prior_cnt,
                              'total_amount', v_prior_amt::text,   -- decimal string
                              'content_sha256', v_prior_sha);
  end if;

  -- ── The ledger: append the lines. One INSERT, one transaction, membership final. ──
  insert into public.billing_batch_line
    (tenant_id, batch_id, charge_id, client_id, service_date, units, amount)
  select c.tenant_id, p_batch, c.id, c.client_id, s.work_date, c.units, c.amount
    from public.billable_charge c
    join public.approved_work_segment s on s.id = c.segment_id
   where c.tenant_id = v_tenant
     and c.payer_id = v_payer
     and c.kind = 'charge'
     and s.work_date between v_starts and v_ends
     and not exists (select 1 from public.billable_charge t
                      where t.supersedes_id = c.id)
     and not exists (select 1 from public.billing_batch_line bl
                      where bl.tenant_id = v_tenant and bl.charge_id = c.id);

  -- ── The artifact: canonicalise and hash the rows THAT WERE JUST FROZEN. ──
  -- Read back from the table rather than from the INSERT, so the digest provably covers
  -- what is stored and not what was intended. One line per row, fields as `key=value` in a
  -- fixed order, rows sorted by (client, service_date, charge) — so the hash depends on
  -- what the batch ASSERTS and on nothing else: not on insertion order, not on close time,
  -- not on the order the planner happened to emit (0050:1099-1104).
  --
  -- The explicit ::numeric(p,s) casts pin the SCALE, which is what makes the text form
  -- deterministic: numeric preserves trailing zeros, so 4 units renders '4.0000' and
  -- $120 renders '120.00' on every run and every server. A float path here would make the
  -- digest depend on the platform's shortest-round-trip printer.
  select coalesce(string_agg(
             'charge=' || l.charge_id::text
          || '|client=' || l.client_id::text
          || '|service_date=' || to_char(l.service_date, 'YYYY-MM-DD')
          || '|units=' || l.units::numeric(12,4)::text
          || '|amount=' || l.amount::numeric(12,2)::text,
             E'\n' order by l.client_id, l.service_date, l.charge_id), ''),
         count(*)::int,
         coalesce(sum(l.amount), 0)::numeric(12,2)
    into v_canonical, v_line_count, v_total
    from public.billing_batch_line l
   where l.batch_id = p_batch;

  -- A batch asserting nothing is not an artifact, and closing one would tell a surveyor
  -- that a window was billed when it was not. chk_billing_batch_closed_has_artifact's
  -- `line_count > 0` refuses it at the constraint layer too; this is the legible half.
  if v_line_count = 0 then
    raise exception
      'CAREOS_BATCH_EMPTY: no approved, unbatched charges fall in this window for this '
      'payer; derive the charges first, or change the window'
      using errcode = 'P0001';
  end if;

  v_sha := encode(extensions.digest(convert_to(v_canonical, 'utf8'), 'sha256'), 'hex');

  update public.billing_batch
     set status = 'closed',
         line_count = v_line_count,
         total_amount = v_total,
         content_sha256 = v_sha,
         closed_by = auth.uid(),
         closed_at = now(),
         updated_at = now(),
         row_version = row_version + 1
   where id = p_batch;

  -- ── The projection: axis 5 advances (D-024). ──
  -- Only 'charged' rows move. A visit that is held, not_ready or already batched was never
  -- in this batch, and visit.row_version is deliberately NOT bumped: it is the scheduling
  -- surface's optimistic-concurrency token, and consuming it from a back-office projection
  -- manufactures keep-both conflicts for schedulers who changed nothing (0049, 0050:689).
  update public.visit v
     set billing_status = 'batched', updated_at = now()
   where v.tenant_id = v_tenant
     and v.billing_status = 'charged'
     and exists (select 1 from public.billing_batch_line bl
                  join public.billable_charge c on c.id = bl.charge_id
                 where bl.batch_id = p_batch and c.visit_id = v.id);

  -- ── Outbox (invariant 7), same transaction as the audit the trigger wrote. ──
  -- DN-0069d: the payer, the window, the count and the digest travel. THE TOTAL DOES NOT,
  -- and neither does any client — a subscriber entitled to the money refetches it under
  -- its own RLS (invariant 5).
  perform app.emit_event('billing.batch.closed', 'billing_batch', p_batch,
    jsonb_build_object('payer_id', v_payer,
                       'window_starts_on', v_starts,
                       'window_ends_on', v_ends,
                       'line_count', v_line_count,
                       'content_sha256', v_sha));

  return jsonb_build_object('ok', true, 'unchanged', false,
                            'batch_id', p_batch,
                            'payer_id', v_payer,
                            'window_starts_on', v_starts,
                            'window_ends_on', v_ends,
                            'status', 'closed',
                            'line_count', v_line_count,
                            'total_amount', v_total::text,   -- decimal string, never a
                                                             -- JavaScript number
                            'content_sha256', v_sha);
end $$;

-- ══ 9 · app.verify_billing_batch — "are these still the lines we froze?" ═════════════
-- The one reconciliation question that has a right answer (see the header, defect (3)).
-- It recomputes the digest over the STORED lines and compares it to the stored digest, so
-- `unchanged:true` means the frozen set is byte-for-byte what it was at close. It does NOT
-- re-select from the live ledger: a closed batch and a corrected ledger are SUPPOSED to
-- differ, and a check that reported that as a fault would be a fault-reporter operators
-- learn to ignore.
--
-- AAL2 although it returns only a digest and two integers: it reads PHI rows under definer
-- privileges, and "code that reads PHI rows runs in a verified session" is a rule worth
-- keeping simple. That the return value happens to carry no PHI today is a property of
-- this implementation, not of the gate.
create or replace function app.verify_billing_batch(p_batch uuid) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare
  v_tenant    uuid := app.current_tenant_id();
  v_status    text;
  v_stored    text;
  v_canonical text;
  v_sha       text;
  v_count     int;
begin
  if not app.is_aal2() then
    raise exception
      'CAREOS_AAL2_REQUIRED: a verified session is required to verify a billing batch'
      using errcode = '42501';
  end if;
  if not (app.has_perm('billing.amounts') or app.has_perm('billing.manage')) then
    raise exception 'CAREOS_FORBIDDEN: billing.amounts or billing.manage is required'
      using errcode = '42501';
  end if;

  select b.status, b.content_sha256 into v_status, v_stored
    from public.billing_batch b
   where b.id = p_batch and b.tenant_id = v_tenant;
  if v_status is null then
    raise exception 'CAREOS_NOT_FOUND: billing batch' using errcode = 'P0001';
  end if;
  if v_status = 'open' then
    raise exception
      'CAREOS_BAD_STATE: an open batch has no lines and no fingerprint to check'
      using errcode = 'P0001';
  end if;

  -- Byte-identical to §8's serialisation. The two must never drift, and the pgTAP file
  -- pins them together by closing a batch and asserting this function reproduces its hash.
  select coalesce(string_agg(
             'charge=' || l.charge_id::text
          || '|client=' || l.client_id::text
          || '|service_date=' || to_char(l.service_date, 'YYYY-MM-DD')
          || '|units=' || l.units::numeric(12,4)::text
          || '|amount=' || l.amount::numeric(12,2)::text,
             E'\n' order by l.client_id, l.service_date, l.charge_id), ''),
         count(*)::int
    into v_canonical, v_count
    from public.billing_batch_line l
   where l.batch_id = p_batch;

  v_sha := encode(extensions.digest(convert_to(v_canonical, 'utf8'), 'sha256'), 'hex');

  -- Read-only by construction: no INSERT, no UPDATE, no audit, no outbox. Asking whether
  -- the record is intact must not itself be an event that changes the record.
  return jsonb_build_object('ok', true,
                            'unchanged', v_sha = v_stored,
                            'batch_id', p_batch,
                            'status', v_status,
                            'line_count', v_count,
                            'content_sha256', v_sha,
                            'stored_sha256', v_stored);
end $$;

-- ══ 10 · Grants — the Lane-B catalog in, everything else out ═════════════════════════
-- Belt-and-suspenders against the default PUBLIC execute grant on new functions
-- (0001/0007), and the paired revoke/grant form every migration since 0011 uses.
-- `service_role` appears NOWHERE: none of these is a worker lane, there is no transmission
-- in this layer at all (D-034 clause 3), and invariant 6 keeps it out of every request
-- path. `anon` gets nothing, ever.
revoke all on function
  app.open_billing_batch(uuid, date, date),
  app.close_billing_batch(uuid),
  app.verify_billing_batch(uuid)
  from public, anon, authenticated;

grant execute on function
  app.open_billing_batch(uuid, date, date),
  app.close_billing_batch(uuid),
  app.verify_billing_batch(uuid)
  to authenticated;
