-- ST-263 · Migration 0065 — app.billing_readiness: the deterministic gate that decides
-- whether a visit may become money, stated as codes a machine can route rather than
-- sentences a human wrote.
--
-- WHAT THIS FILE IS, IN ONE LINE. `app.denial_risk` (0016 §8) is dropped and re-created
-- under its ratified name with a machine-readable gap vocabulary, a credential test that
-- asks about the day the work was WORKED, five checks the 0016-era gate never had, and a
-- set-returning sibling so a queue screen is one query instead of N.
--
-- ── WHY THE FUNCTION IT REPLACES WAS NEVER GOOD ENOUGH TO CALL ────────────────────────
-- `app.denial_risk` shipped in 0016, is AAL2-gated, is pgTAP-covered, and its own header
-- says "this is the pre-check, and it is rules, not judgment". It is also called from
-- nowhere in the product — no route, no component, no RPC, no seed (verified by grep
-- across db/, supabase/ and apps/web/src: the only references are the migration, its
-- pgTAP file, two seed COMMENTS and the design docs). Three defects explain why nobody
-- could build on it, and each is closed here:
--
--   1 · IT RETURNED COMPOSED ENGLISH, INTERPOLATED AT RUNTIME. The credential gap was
--       literally `'A required credential was not valid for the visit window: ' ||
--       v_blocker_names`, where the names came out of another function's jsonb. A UI
--       cannot map that to a route, a locale cannot translate it, and — the part that
--       matters — it is a free-text channel out of a PHI-gated function into whatever
--       reads it: a narration prompt, a notification body, a log line. Invariant 5 says
--       IDs travel and content is refetched under RLS. This file makes that structural:
--       every gap is `{code, params}`, `code` is a closed lowercase identifier, and
--       `params` is refused by `app.billing_gap` unless every value is a uuid or a
--       number. Not a convention — a raise.
--
--   2 · IT ASKED THE CREDENTIAL QUESTION ABOUT THE WRONG DAY, AND THE OBVIOUS FIX DOES
--       NOT WORK. The 0016 gate handed `tstzrange(scheduled_start, scheduled_end)` to
--       `app.assert_schedulable`, so a visit booked Monday and worked Wednesday was
--       cleared on a window care was not delivered in. The design's stated remedy is to
--       pass the worked window instead. THAT IS NOT SUFFICIENT, and the reason is in
--       `assert_schedulable` itself: its lateral picks the caregiver's credential with
--       the greatest `expires_on` ("a future/non-expiring one wins over an old lapsed
--       one, so a renewal never false-blocks"), which is exactly right for scheduling a
--       shift next Tuesday and exactly wrong for asking about last March. Once a lapsed
--       credential is renewed, the renewal is the row that gets tested, and no choice of
--       window makes the historical lapse visible. 0024's header already names this as
--       "the assert_schedulable most-current-pick quirk". Scheduling asks *may this
--       person work*; billing asks *was this person licensed on the day they did*. Those
--       are different questions and one lateral cannot answer both, so this file asks its
--       own point-in-time question — same applicability rule (blocking type, role match)
--       copied verbatim from 0011, different selection: a credential must have COVERED
--       the worked dates, not merely exist today. Its STATUS is read for what it is, a
--       fact about today, so the marker an administrator sets once the calendar has
--       passed does not retroactively unlicense work done under valid cover (§3.6).
--
--   3 · IT MISSED FIVE THINGS A CLAIM DEPENDS ON. Added here: an approved work segment
--       exists (no approval, no money — 0050's boundary made into a gate); a service type
--       is recorded (0060 made this settable, and without it the 0044 payer rung never
--       fires and the EVV record is short an element); the EVV record exists and is
--       complete WHERE THE SERVICE REQUIRES ONE; something on file authorises the service
--       on the date of service and still has minutes left (§3.7); and the clock pair is
--       read with corrections folded in rather than raw, so the gate and the charge agree
--       on exactly the corrected visits somebody is already disputing.
--
-- ── WHY THERE IS NO RULES TABLE, AND WHY THAT IS THE WHOLE POINT ──────────────────────
-- Two design lanes proposed a configurable rule registry with an `active` flag. It is
-- rejected, and not on taste. Every CFG table in this codebase correctly ships its rows
-- inert — `evv_adapter.enabled = false`, the AI capability rows with `config = null` —
-- because an unconfigured integration that does nothing is safe. A GATE that ships inert
-- is the opposite: its default state is "approve everything", and a fail-open money
-- control renders identically to a clean run. Nobody can tell "we checked and it was
-- fine" from "we never checked" by looking at either the screen or the row. So the gate
-- is one function; the rule set is its source; and `gate_version` is the migration id,
-- which means "why did we let this through in March" is answered by reading a file in
-- git rather than by guessing what a mutable row said at the time.
--
-- The same argument is turned on this file's own convenient temptation. One gap code in
-- the ratified vocabulary (`no_rate`) cannot be evaluated here because `billing_policy`
-- is created in 0066, one file later. The tempting move is a `to_regclass` guard that
-- skips the check when the table is absent. That is the fail-open control the paragraph
-- above rejects, wearing a different hat: a visit with no rate on file would come back
-- `ready:true` and be indistinguishable from a visit whose rate was checked and found
-- good. So the check is ABSENT, not skipped, it is named in §1, and it lands by
-- re-issuing this function under D-029 — which bumps `gate_version` and makes the
-- widening legible. (0066's own header records that it is not that migration's business
-- to re-issue another story's function, and that 0067 raises CAREOS_RATE_MISSING on the
-- zero-rate floor in the meantime, so the window is covered and named rather than open.)
--
-- ── DEPENDENCIES, STATED LOUDLY — AND ONE OF THEM POINTS FORWARDS ────────────────────
-- Every body in this file is `language plpgsql`, so NOTHING here resolves at CREATE time.
-- That is convenient and it is also how a dependency hides, so the three kinds are
-- separated by name and each is enforced where it can actually be checked:
--
--   APPLY TIME (§0 refuses this migration): `public.service_authorization` and
--     `public.service_authorization_line`, ST-261 / migration **0064**, whose columns were
--     read from that file rather than guessed. 0064 in turn does not apply without
--     `public.payer` (ST-260 / migration 0063), which is a decision entry before it is a
--     migration and is gated on Q-C. This file invents neither and routes around neither.
--
--   CALL TIME (§3.7 refuses the caller): `app.authorization_balance_internal(uuid)` is
--     created in migration **0068**, THREE FILES AFTER THIS ONE. An earlier draft of this
--     header called it "migration 0064" and was simply wrong — 0068's own header records
--     the correction ("0065's header calls this function 'migration 0064' and is now stale
--     by a number"). The forward reference itself is legitimate and deliberate: a plpgsql
--     body resolves names at EXECUTION, so 0065 applies before 0068 exists and works the
--     moment it does, which is the relationship 0044 documents with 0046 — "splitting the
--     function across two migrations to avoid the reference would have hidden the
--     dependency instead of naming it". What was NOT legitimate was leaving it to luck:
--     between 0065 and 0068 a caller got `function app.authorization_balance_internal
--     (uuid) does not exist`, an error that names a symbol and not a cause. §3.7 now tests
--     for it and raises CAREOS_MIGRATION_PRECONDITION instead. That test is a RAISE and
--     never a skip — the gate fails closed (nothing is billable) rather than returning a
--     verdict computed without the balance, which is the fail-open control this file
--     rejects two paragraphs above.
--
--   ORDERING: 0068 may never be reordered above 0064, and this file may never be reordered
--     above either. Nothing may call the gate before 0068 has applied.
--
-- ── THE RETURN CONTRACT ANOTHER FILE ALREADY DEPENDS ON ───────────────────────────────
-- `app.derive_charge` and `app.correct_charge` (0067) read four fields off this verdict:
-- `ready`, `gaps[].code`, `gate_version`, and `authorization_line_id`. The last is not
-- optional — both raise CAREOS_READINESS_CONTRACT on a `ready` verdict that does not name
-- the line, "refusing to guess which authorisation this draws down". That is a good
-- control and this file honours it rather than arguing with it: the gate returns the exact
-- line it resolved, so the line coverage was checked against and the line a charge draws
-- down are the same row by construction. Changing this return shape breaks 0067; treat it
-- as an interface.
--
-- What 0067 does NOT get is a params leak: it composes its refusal message from gap CODES
-- only, never from their params, which is what keeps an id off an error string.
--
-- ── WHAT THIS FILE IS NOT ALLOWED TO DECIDE ───────────────────────────────────────────
-- * No money. No rate, no amount, no cents, no currency, no receivable, no payment, no
--   remittance, no adjustment, no write-off, no ledger account. This gate answers "may
--   this become a charge", never "what is it worth". D-034 clause 1.
-- * No payer field name, transaction set, segment layout, procedure code, modifier, unit
--   definition or filing window appears anywhere in this file. D-034 clause 2 (V10/V17/
--   D-Q16 are open). The only payer-shaped thing read here is `service_type.evv_required`,
--   an agency-set boolean that has been in the schema since 0043.
-- * Nothing leaves the building. No transmission, no vendor, no worker, no queue, no
--   `service_role`. D-034 clause 3.
-- * No retention behaviour: this migration creates no table, therefore no retention
--   column, no purge and no default. V14 (COMAR 5-year vs Health-General 7-year) is
--   unruled and the `6-year COMAR default` comment at docs/07:1103 is NOT inherited here.
-- * No regulation is cited and no compliance claim is made (D-017; docs/02 is missing,
--   V13). "A credential was valid on the day worked" is a statement about rows in
--   `public.credential`, not about what any regulator requires.
-- * No model participates, at any tier, ever. Every verdict here is a comparison of dates
--   and integers over append-only ledgers. Strip the AI plane out and this gate is
--   unchanged; the only thing that goes missing is the sentence a biller reads next to it
--   (invariant 13).
--
-- ── AUTHORISATION POSTURE, CARRIED OVER DELIBERATELY AND NOT WIDENED ──────────────────
-- AAL2 in, same as 0016 (invariant 3). Definer, tenant-filtered, same as 0016. This file
-- deliberately does NOT add a `billing.read` permission gate, for two reasons: the key
-- does not exist in `public.permission` yet — §5.1 of the design seeds the six billing
-- keys in the migration that enforces them, which is not this one — and a gate that
-- refuses every caller because its permission row is missing is a worse failure than the
-- posture it replaces. When ST-264 seeds the keys, narrowing this function to
-- `billing.read` is a one-line change plus a pgTAP row, and it is named here so it is not
-- forgotten. Separately and worth stating rather than silently preserving: because this
-- function is `security definer` and filters on tenant alone, it is readable by any AAL2
-- principal in the tenant, which is WIDER than `public.visit`'s own RLS. That is 0016's
-- shipped posture, inherited unchanged; narrowing it is a security change with its own
-- test matrix and does not belong in a story about gap codes. It is reported, not fixed.
--
-- ── PRECEDENTS COPIED RATHER THAN REINVENTED ──────────────────────────────────────────
-- D-029 drop-and-recreate for a signature change, never `create or replace` with new args
-- (0060 restates the reasoning for `app.schedule_visit`); the header register and the
-- "what this file is not allowed to decide" block (0050); the head-of-chain "the row
-- nothing supersedes" anti-join with a `seq` tiebreak (0049, 0050); the correction-folding
-- clock CTE (0050 §7, `app.compute_visit_minutes`); the credential applicability clause,
-- verbatim (0011 `app.assert_schedulable`); IDs-and-numbers-only payloads (0027, 0050);
-- the legible-error-plus-structural-refusal pairing (0047's coordinate CHECK, 0050's
-- self-approval CHECK) — here the legible half is the gap code and the structural half is
-- `app.billing_gap` raising on a param that is not an id or a number.
-- @trace: ST-263, D-029, D-030, D-034 clause 1, invariants 1/3/5/13

-- ══ 0 · Preconditions — the interfaces this migration cannot be applied without ═══════
-- The 0067 pattern, applied to what 0065 can actually check at apply time. Every body
-- below is plpgsql, so a missing table would otherwise surface as a runtime error inside
-- a money gate rather than as a refused migration. `app.authorization_balance_internal`
-- is deliberately NOT in this list: it arrives in 0068, three files later, and demanding
-- it here would make this migration unappliable. It is checked at call time in §3.7
-- instead, which is the only place it can honestly be checked.
do $$
declare
  v_missing text[] := '{}';
  v_col     text;
begin
  if to_regclass('public.service_authorization') is null then
    v_missing := v_missing || 'table public.service_authorization (ST-261, mig 0064)'::text;
  else
    foreach v_col in array array['client_id','effective_from','effective_to','kind',
                                 'supersedes_id'] loop
      if not exists (select 1 from information_schema.columns c
                      where c.table_schema = 'public'
                        and c.table_name = 'service_authorization'
                        and c.column_name = v_col) then
        v_missing := v_missing || ('public.service_authorization.' || v_col)::text;
      end if;
    end loop;
  end if;
  if to_regclass('public.service_authorization_line') is null then
    v_missing := v_missing
      || 'table public.service_authorization_line (ST-261, mig 0064)'::text;
  else
    foreach v_col in array array['authorization_id','service_type_id','seq'] loop
      if not exists (select 1 from information_schema.columns c
                      where c.table_schema = 'public'
                        and c.table_name = 'service_authorization_line'
                        and c.column_name = v_col) then
        v_missing := v_missing || ('public.service_authorization_line.' || v_col)::text;
      end if;
    end loop;
  end if;
  -- §3.4 reads the minutes a human approved so §3.7 can ask whether the grant covers THIS
  -- visit. Without the column the gate could only ask the weaker question.
  if not exists (select 1 from information_schema.columns c
                  where c.table_schema = 'public' and c.table_name = 'approved_work_segment'
                    and c.column_name = 'approved_minutes') then
    v_missing := v_missing || 'public.approved_work_segment.approved_minutes (D-027)'::text;
  end if;
  -- §3.6 reads the append-only credential history to tell "the calendar has passed" from
  -- "nobody ever verified this" and from "somebody withdrew this". It needs BOTH columns:
  -- to_status carries the verdict, occurred_at orders the verdicts against each other.
  -- Without the ordering column the check would collapse back into an existence test,
  -- which is the fail-open §3.6 exists to prevent, so its absence is a hard stop.
  foreach v_col in array array['to_status','occurred_at'] loop
    if not exists (select 1 from information_schema.columns c
                    where c.table_schema = 'public' and c.table_name = 'credential_event'
                      and c.column_name = v_col) then
      v_missing := v_missing || ('public.credential_event.' || v_col || ' (mig 0008)')::text;
    end if;
  end loop;

  if array_length(v_missing, 1) > 0 then
    raise exception
      'CAREOS_MIGRATION_PRECONDITION: 0065 (billing_readiness) needs interfaces that are '
      'absent or differently shaped: %. 0065 states its dependencies rather than failing '
      'at the first real verdict.', array_to_string(v_missing, '; ')
      using errcode = 'P0001';
  end if;
end $$;

-- ══ 1 · The closed gap vocabulary ═════════════════════════════════════════════════════
-- Every code this gate can emit, and the surface each one routes to. The UI maps code →
-- copy (design §7.3); this file never composes a sentence.
--
--   visit_not_found                the visit is not readable in this tenant
--   visit_not_completed            the visit is not finished
--   no_caregiver                   nobody is assigned
--   clock_in_missing               no effective clock-in
--   clock_out_missing              no effective clock-out
--   note_not_final                 the visit note is not finalised
--   signature_missing              the template asks for a signature and none exists
--   credential_invalid_at_service  {credential_type_id} — one gap per failing type
--   service_type_missing           the visit does not say what service it was
--   hours_not_approved             no head-of-chain approved segment (or it is a rejection)
--   evv_incomplete                 the service requires an EVV record and there is none,
--                                  or the one there is is not complete. Asked only when
--                                  the visit says what service it was — the service is
--                                  the authority on whether a record is required at all
--   no_authorization               nothing on file granted this service on that date
--   authorization_exhausted        {authorization_line_id} — the grant has less time left
--                                  than this visit needs (not merely "none left": a line
--                                  holding one minute does not fund an eight-hour visit)
--
-- RESERVED — in the ratified vocabulary, NOT evaluable at this gate_version, and
-- deliberately absent rather than skipped (see the header):
--   no_rate                   needs public.billing_policy               (ST-268, mig 0066)
-- It lands by re-issuing this function under D-029, which bumps gate_version.
--
-- The return object is `{visit_id, ready, gaps[], authorization_line_id, gate_version,
-- checked_at, basis}`. `authorization_line_id` is an interface 0067 depends on; see the
-- header.
--
-- NOT RESERVED, AND NOT COMING — "a charge already exists for this segment". The story
-- that produced this file asked for it; it is refused on two independent grounds. First,
-- `public.billable_charge` is created in migration 0067, two files after this one (this
-- header said 0068 and was wrong; the file that numbering belongs to is 0068's balance
-- engine, and both stale numbers are corrected in the dependency register above), so a
-- 0065 that references it at apply time does not apply. Second, and the reason it should
-- not move here when 0067 lands: the design already refuses duplicates AT THE CONSTRAINT
-- LAYER with
-- `uq_billable_charge_live (segment_id, authorization_line_id) where supersedes_id is
-- null`. A unique index cannot be raced, forgotten, or read stale; a gate check can be all
-- three, and a gate that reports "no duplicate" a microsecond before a concurrent writer
-- makes one is a control that reads correct and is wrong. "Has this already been billed"
-- is a worklist filter over `visit.billing_status`, not a readiness rule.

-- ══ 2 · app.billing_gap — the structural refusal that keeps free text out of a gap ═════
-- Internal only: no grant to anon or authenticated, ever. It exists so that invariant 5
-- is enforced at the one place a future writer would breach it — reaching for a name to
-- make an error message friendlier. Values must be a uuid or a number. Anything else
-- raises, which means the gate fails CLOSED (the visit cannot be assessed and therefore
-- cannot be billed) rather than quietly emitting a client's name into a notification.
-- search_path is pinned even though this body touches no table: 001_schema_invariants
-- asserts "every function in app/audit pins search_path" as a permanent invariant, and an
-- unpinned function is a search_path-shadowing surface regardless of what it reads today.
create or replace function app.billing_gap(p_code text, p_params jsonb default '{}'::jsonb)
returns jsonb
language plpgsql immutable set search_path = public as $$
declare
  k text;
  v jsonb;
begin
  if p_code is null or p_code !~ '^[a-z][a-z0-9_]*$' then
    raise exception 'CAREOS_BAD_KIND: a gap code is a lowercase identifier'
      using errcode = 'P0001';
  end if;
  if p_params is null or jsonb_typeof(p_params) <> 'object' then
    raise exception 'CAREOS_BAD_SCOPE: gap params must be a json object'
      using errcode = 'P0001';
  end if;
  for k, v in select e.key, e.value from jsonb_each(p_params) e loop
    if not (
      jsonb_typeof(v) = 'number'
      or (jsonb_typeof(v) = 'string'
          and (v #>> '{}') ~
            '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$')
    ) then
      -- The key is named because it is a literal this file wrote; the value never is.
      raise exception
        'CAREOS_PHI_LEAK: gap param %.% must be an id or a number', p_code, k
        using errcode = 'P0001';
    end if;
  end loop;
  return jsonb_build_object('code', p_code, 'params', p_params);
end $$;

revoke all on function app.billing_gap(text, jsonb) from public, anon, authenticated;

-- ══ 3 · The gate ══════════════════════════════════════════════════════════════════════
-- D-029: a signature change is a DROP and a re-create, never `create or replace` with a
-- new argument list — that leaves an overload behind and PostgREST cannot resolve it.
-- Here the name changes too, so the old symbol goes. Nothing in the product calls it (see
-- the header); its pgTAP assertions are carried forward one-for-one into
-- tests/0065_billing_readiness.sql rather than dropped.
drop function if exists app.denial_risk(uuid);

create function app.billing_readiness(p_visit uuid)
returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  -- gate_version IS the migration id. It is a literal and not a lookup, so the answer to
  -- "which rules ran on this visit" is a filename in git, not a row somebody could edit.
  c_gate_version constant text := '0065_billing_readiness';
  -- Columns, named. The function this replaces did `select * into` a `public.visit`
  -- composite; a gate that silently acquires every column a future migration adds to the
  -- visit spine is exactly what the no-`select *` rule exists to prevent.
  v_id            uuid;
  v_caregiver     uuid;
  v_status        text;
  v_service_type  uuid;
  v_sched_start   timestamptz;
  v_sched_end     timestamptz;
  v_tenant        uuid := app.current_tenant_id();
  v_gaps          jsonb := '[]'::jsonb;
  v_clock_in      timestamptz;
  v_clock_out     timestamptz;
  v_note_final    boolean;
  v_sig_missing   boolean;
  v_seg_decision  text;
  v_seg_date      date;
  v_seg_minutes   int;
  v_evv_date      date;
  v_evv_complete  boolean;
  v_evv_found     boolean;
  v_evv_required  boolean;
  v_worked_from   date;
  v_worked_to     date;
  v_client        uuid;
  v_auth_line     uuid;
  v_auth_left     int;
  v_auth_need     int;
  r               record;
begin
  if not app.is_aal2() then
    raise exception
      'CAREOS_AAL2_REQUIRED: a verified session is required to run the billing readiness check'
      using errcode = '42501';
  end if;

  -- A visit in another tenant and a visit that never existed must be indistinguishable.
  -- This is a security property, not a convenience: the alternative discloses that a
  -- given uuid is somebody's visit somewhere. It is also why this function never calls
  -- app.compute_visit_minutes, which raises CAREOS_NOT_FOUND on the same input.
  select vi.id, vi.client_id, vi.caregiver_id, vi.status, vi.service_type_id,
         vi.scheduled_start, vi.scheduled_end
    into v_id, v_client, v_caregiver, v_status, v_service_type,
         v_sched_start, v_sched_end
    from public.visit vi
   where vi.id = p_visit and vi.tenant_id = v_tenant;
  if v_id is null then
    return jsonb_build_object(
      'visit_id',     p_visit,
      'ready',        false,
      'gaps',         jsonb_build_array(app.billing_gap('visit_not_found')),
      -- The 0067 contract field. Null here and never guessed: a visit this session
      -- cannot read has no authorisation this session may name.
      'authorization_line_id', null,
      'gate_version', c_gate_version,
      'checked_at',   now(),
      'basis',        'deterministic');
  end if;

  -- ── 3.1 The visit itself ────────────────────────────────────────────────────────────
  -- The old gate interpolated the current status into the sentence ("it is scheduled").
  -- It is dropped, not moved into params: status is on the row the caller already holds,
  -- and params carries ids and numbers only.
  if v_status <> 'completed' then
    v_gaps := v_gaps || app.billing_gap('visit_not_completed');
  end if;

  if v_caregiver is null then
    v_gaps := v_gaps || app.billing_gap('no_caregiver');
  end if;

  -- 0060 gave app.schedule_visit a service type; before it, every visit the product
  -- booked was born without one. Without it the 0044 payer rung never fires and the EVV
  -- record is short an element, so it is a gate check and not a nicety.
  if v_service_type is null then
    v_gaps := v_gaps || app.billing_gap('service_type_missing');
  end if;

  -- ── 3.2 The clock pair, with corrections folded in ──────────────────────────────────
  -- The rule is copied from app.compute_visit_minutes (0050 §7), which 0050 calls "the
  -- one that feeds money": the latest correction of an event wins, else the event; the
  -- earliest arrival and the last departure bound the work. The 0016 gate read raw
  -- max(occurred_at), which disagrees with the charge on exactly the visits somebody is
  -- already disputing. It is inlined rather than delegated because compute_visit_minutes
  -- raises on a cross-tenant visit and carries a permission gate of its own, and a
  -- readiness probe must return a verdict rather than an exception.
  with clock as (
    select e.event_type,
           coalesce(
             (select c.occurred_at
                from public.visit_event c
               where c.corrects_event_id = e.id
               order by c.occurred_at desc, c.created_at desc
               limit 1),
             e.occurred_at) as effective_at
      from public.visit_event e
     where e.visit_id = v_id and e.tenant_id = v_tenant
       and e.event_type in ('clock_in','clock_out'))
  select min(effective_at) filter (where event_type = 'clock_in'),
         max(effective_at) filter (where event_type = 'clock_out')
    into v_clock_in, v_clock_out
    from clock;

  if v_clock_in is null then
    v_gaps := v_gaps || app.billing_gap('clock_in_missing');
  end if;
  if v_clock_out is null then
    v_gaps := v_gaps || app.billing_gap('clock_out_missing');
  end if;

  -- ── 3.3 The note and the signature the template asks for ────────────────────────────
  select exists (
    select 1 from public.form_instance fi
     where fi.visit_id = v_id and fi.tenant_id = v_tenant and fi.status = 'final')
    into v_note_final;
  if not v_note_final then
    v_gaps := v_gaps || app.billing_gap('note_not_final');
  end if;

  -- A signature is only a gap where the template actually requires one (0016, unchanged).
  select exists (
    select 1
      from public.form_instance fi
      join public.form_template ft on ft.id = fi.template_id
     where fi.visit_id = v_id
       and fi.tenant_id = v_tenant
       and fi.status = 'final'
       and cardinality(ft.requires_signature_roles) > 0
       and not exists (
         select 1 from public.signature s
          where s.form_version_id = fi.current_version_id))
    into v_sig_missing;
  if v_sig_missing then
    v_gaps := v_gaps || app.billing_gap('signature_missing');
  end if;

  -- ── 3.4 A licensed human approved these hours ───────────────────────────────────────
  -- The head of the supersession chain is the segment nothing supersedes, ordered by
  -- created_at then seq — seq, not id, because a correction that supersedes and
  -- re-approves inside one transaction writes rows sharing an identical now() and a
  -- tiebreak on a random uuid is not a chain (0050's own note on the column).
  -- A rejection is a segment too (`decision='rejected'`, zero minutes, mandatory note), so
  -- one code covers both "nobody has decided" and "somebody decided no": in neither case
  -- has anyone approved these hours, and that is the whole content of the gap.
  -- approved_minutes comes back with the decision because §3.7 needs to know how much of
  -- the grant THIS visit would consume. It is read from the same head-of-chain row
  -- app.derive_charge reads (0067 §7) and never from app.compute_visit_minutes or
  -- public.verified_visit, so the gate and the charge cannot disagree about the size of
  -- the draw the charge is about to write.
  select s.decision, s.work_date, s.approved_minutes
    into v_seg_decision, v_seg_date, v_seg_minutes
    from public.approved_work_segment s
   where s.visit_id = v_id and s.tenant_id = v_tenant
     and not exists (select 1 from public.approved_work_segment t
                      where t.supersedes_id = s.id)
   order by s.created_at desc, s.seq desc
   limit 1;
  if v_seg_decision is distinct from 'approved' then
    v_gaps := v_gaps || app.billing_gap('hours_not_approved');
  end if;

  -- ── 3.5 The EVV record, where the service is one that requires one ──────────────────
  -- Whether EVV is required is a property of the service the agency recorded, not an
  -- engineering default: `service_type.evv_required` (0043) is the same authority
  -- app.build_evv_record reads, and visit.evv_status projects `not_required` from it.
  -- Holding a private-pay companion hour for a record its service does not require would
  -- be this gate inventing an obligation.
  --
  -- ASKED ONLY WHEN THE VISIT SAYS WHAT SERVICE IT WAS, for the reason §3.7 states two
  -- blocks below in the same words: a null service type is already a gap and is the ROOT
  -- CAUSE, so emitting a second code on top of it is the gate reporting one defect twice
  -- and sending the coordinator to the wrong screen — a form nobody can complete, when
  -- the fix is to record the service. An earlier version of this block coalesced a
  -- missing service to "required" and fired `evv_incomplete` alongside
  -- `service_type_missing`; §3.7 obeyed the rule and §3.5 did not, which is a gate
  -- contradicting itself inside forty lines.
  --
  -- This is not the lenient answer. `service_type_missing` is itself a blocking gap, so
  -- the verdict is `ready:false` either way and no visit reaches a charge on the strength
  -- of a skipped EVV check. What changes is only the number of holds a coordinator is
  -- asked to clear, and the order they are asked in. The `coalesce(..., true)` below
  -- stays for the OTHER miss — a service_type_id that resolves to no readable row — where
  -- there is no root-cause gap to defer to and "required" must be the answer.
  if v_service_type is not null then
    select coalesce(st.evv_required, true) into v_evv_required
      from public.service_type st
     where st.id = v_service_type and st.tenant_id = v_tenant;
    v_evv_required := coalesce(v_evv_required, true);
  else
    v_evv_required := false;
  end if;

  if v_evv_required then
    select true, r2.is_complete, r2.service_date
      into v_evv_found, v_evv_complete, v_evv_date
      from public.evv_record r2
     where r2.source_visit_id = v_id and r2.tenant_id = v_tenant
       and not exists (select 1 from public.evv_record s
                        where s.supersedes_id = r2.id)
     order by r2.created_at desc
     limit 1;
    if not coalesce(v_evv_found, false) or not coalesce(v_evv_complete, false) then
      v_gaps := v_gaps || app.billing_gap('evv_incomplete');
    end if;
  end if;

  -- ── 3.6 The credential, asked about the day the work was WORKED ─────────────────────
  -- The span the credential must cover is every date this work could be attributed to:
  -- the effective clock pair, the day the approver put it on, and the EVV service date.
  -- An overnight shift therefore requires cover on BOTH calendar days, which is the
  -- lapsed-mid-window case and the reason this is a span and not a date. The scheduled
  -- window is the last resort only — and when it is used, a clock gap is already firing,
  -- so no visit is ever cleared on the strength of a booking alone.
  --
  -- KNOWN, NAMED, AND NOT SOLVED HERE: `::date` on a timestamptz resolves in the session
  -- time zone, so a shift ending 00:20 UTC reads as the next calendar day. The span
  -- widens the check rather than narrowing it — the extra day is a day the credential
  -- must ALSO have covered — so the error direction is a false hold, never a false pass.
  -- A tenant-local answer belongs with the tenant time zone work (migration 0061, a
  -- parallel lane at the time of writing) and is a one-line change to these four
  -- expressions once that API exists. Deliberately not guessed at here.
  v_worked_from := least(v_clock_in::date, v_seg_date, v_evv_date);
  v_worked_to   := greatest(v_clock_out::date, v_seg_date, v_evv_date);
  v_worked_from := coalesce(v_worked_from, v_sched_start::date);
  v_worked_to   := coalesce(v_worked_to,   v_sched_end::date);
  v_worked_to   := greatest(v_worked_to, v_worked_from);

  if v_caregiver is not null then
    -- Applicability is 0011's rule, verbatim: a scheduling-blocking type that is either
    -- required of everyone or required of a role this caregiver holds. What differs is
    -- SELECTION. app.assert_schedulable picks the credential with the greatest
    -- expires_on so a renewal never false-blocks a future shift; that same choice makes
    -- a renewed credential hide the lapse it replaced, which is fine for scheduling and
    -- fatal for a claim. So the test here is coverage of the span, per credential row,
    -- and the gap fires when NO row of that type covered it.
    for r in
      select ct.id as credential_type_id
        from public.credential_type ct
       where ct.tenant_id = v_tenant
         and ct.blocks_scheduling = true
         and ( cardinality(ct.required_for_roles) = 0
               or exists (
                 select 1 from public.user_role ur
                 join public.role rl on rl.id = ur.role_id
                  where ur.user_id = v_caregiver
                    and ( lower(rl.key)  = any (select lower(x) from unnest(ct.required_for_roles) x)
                       or lower(rl.name) = any (select lower(x) from unnest(ct.required_for_roles) x) )))
         and not exists (
           select 1
             from public.credential c
            where c.app_user_id = v_caregiver
              and c.credential_type_id = ct.id
              and c.tenant_id = v_tenant
              -- THE STATUS IS A FACT ABOUT TODAY; THE DATES ARE THE FACT ABOUT THE DAY
              -- WORKED, and this check exists to ask about the day worked.
              -- `public.credential` is a mutable current-state row (0008) whose history
              -- lives in the append-only `public.credential_event`, so `status` answers
              -- "does the agency accept this credential NOW" and cannot answer "was this
              -- person licensed last March". Testing `status = 'verified'` alone asked the
              -- present-tense question, and it is wrong in the direction that costs the
              -- agency money: cover that ran January to June, marked 'expired' in July,
              -- made every still-unbilled June visit permanently unbillable although the
              -- work was done under valid cover — a gate refusing to bill correctly
              -- credentialed care. 0024 records that natural date expiry writes no UPDATE
              -- at all ("no UPDATE happens"), so that flip is an administrative note about
              -- the calendar, which is precisely what the two date comparisons below test.
              --
              -- So 'expired' is admitted and 'rejected' and 'pending' are not. Those two
              -- are statements about the EVIDENCE — withdrawn, or never established — and
              -- no date makes them true; a claim may not rest on either.
              --
              -- WHAT THE WIDENING ADMITS, EXACTLY. `public.credential.status` is the head
              -- of the chain and answers "today". `public.credential_event` is the
              -- append-only history, and it is a SEQUENCE, not a set. Two of its
              -- to_status values are verdicts on the evidence — 'verified' (accepted) and
              -- 'rejected' (withdrawn) — and the agency's standing position is the NEWEST
              -- verdict, not any verdict. So an 'expired' row is admitted when, and only
              -- when, both of these hold:
              --
              --   (a) somebody accepted the evidence at some point, and
              --   (b) no withdrawal stands at or after that acceptance.
              --
              -- Refused:  pending → expired          (a) fails: nothing was ever accepted
              -- Refused:  verified → rejected → expired   (b) fails: the withdrawal is
              --           newer, and an administrative close-out does not undo it
              -- Admitted: verified → expired         the calendar passed; nobody objected
              -- Admitted: rejected → verified → expired   the re-verification supersedes,
              --           which is why (b) is a comparison and not "was anything ever
              --           rejected" — that would refuse a credential the agency has since
              --           accepted, and put us back to holding good care for nothing
              --
              -- THE COMPARATOR IS `>=`, SO SIMULTANEOUS VERDICTS REFUSE. Two verdicts
              -- written in one transaction share one `occurred_at` (now() is the
              -- transaction clock) and this schema records nothing else that orders them.
              -- Unordered, the honest answer is "we cannot tell", and a money control
              -- that cannot tell says no. That is also the shape the defect took: three
              -- UPDATEs in a row is how a coordinator actually withdraws and then closes
              -- out a stale record.
              --
              -- WHAT THIS DELIBERATELY DOES NOT DO, AND WHY. It does not cut the history
              -- off at v_worked_to and read the status as of that instant, the way the
              -- rate resolution and the coverage test read a date. Two reasons, both
              -- about this schema rather than about taste:
              --   * `credential_event.occurred_at` is when the RECORD was touched, not
              --     when the cover was in force. A credential entered today with cover
              --     from last year — every migrated and every seeded row — has its entire
              --     history stamped today, so an as-of cutoff would find no verdict at all
              --     on the day worked and refuse every such credential. That is a false
              --     hold across the whole back catalogue, which is the defect this
              --     widening was written to repair, only larger.
              --   * A withdrawal is not a point-in-time fact. It says the evidence was
              --     never good, which is why it is refused however current the dates are
              --     (the 'rejected' head is refused above for exactly this reason). Read
              --     as of the date of service, a withdrawal recorded after the visit
              --     would be ignored — admitting the one case the gate most needs to
              --     catch. The date-of-service question is asked of the DATES, below;
              --     the evidence question is asked of the verdicts, and is asked of all
              --     of them.
              -- Resolving status truly as-of a past instant needs a column recording when
              -- a verdict took effect, distinct from when it was typed. That is a schema
              -- change to 0008 and a decision-log entry, not something to infer here.
              and ( c.status = 'verified'
                 or ( c.status = 'expired'
                      and exists (select 1
                                    from public.credential_event ce
                                   where ce.credential_id = c.id
                                     and ce.to_status = 'verified')
                      and not exists (
                        select 1
                          from public.credential_event rj
                         where rj.credential_id = c.id
                           and rj.to_status = 'rejected'
                           and rj.occurred_at >= (
                             select max(vf.occurred_at)
                               from public.credential_event vf
                              where vf.credential_id = c.id
                                and vf.to_status = 'verified'))))
              -- Issued on or before the first day worked. A null issue date is not
              -- evidence of a late issue, so it does not manufacture a gap.
              and coalesce(c.issued_on, '-infinity'::date) <= v_worked_from
              -- Still valid on the last day worked. Same comparator as 0011 ("lapsed"
              -- is expires_on < the day in question), so the two engines cannot disagree
              -- about what the word means.
              and (c.expires_on is null or c.expires_on >= v_worked_to))
       order by ct.key
    loop
      v_gaps := v_gaps || app.billing_gap('credential_invalid_at_service',
                            jsonb_build_object('credential_type_id', r.credential_type_id));
    end loop;
  end if;

  -- ── 3.7 The authorisation: something on file grants this service on that date ───────
  -- Only asked when the visit says what service it was. A null service type is already a
  -- gap above and is the root cause; emitting `no_authorization` on top of it would be
  -- the gate reporting one defect twice and sending the coordinator to the wrong screen.
  --
  -- THE DATE OF SERVICE IS THE DAY THE WORK BEGAN, not the span. The credential span is
  -- deliberately wider because a lapse mid-shift is a real compliance fact; an
  -- authorisation that ends on the 30th plainly covers a shift that starts at 22:00 on
  -- the 30th, and requiring cover through the 31st would hold ordinary overnight care for
  -- nothing.
  --
  -- Head of chain and non-revocation, both required. A revocation supersedes its grant, so
  -- once it is the head there is nothing on file that authorises the service and the gap
  -- is `no_authorization` — not `authorization_exhausted`, whose copy ("this
  -- authorisation does not have enough time left for this visit") would tell a
  -- coordinator to ask for more units when the truth is that the grant was withdrawn.
  --
  -- Remaining minutes come from app.authorization_balance_internal (0064) — the ungranted
  -- inner body the burn-down engine and the shortfall detector also share, so this gate
  -- and the sweep are structurally unable to disagree about a client's remaining minutes.
  -- The gate does NOT re-implement the sum, and it does not call the granted wrapper
  -- app.authorization_balance, which enforces `authorization.read`: a definer gate calling
  -- a permission-gated read would either break for callers who lack the key or launder
  -- around it.
  if v_service_type is not null then
    -- The call-time dependency, named rather than left to luck (see the header register).
    -- app.authorization_balance_internal arrives in migration 0068, three files after this
    -- one; a plpgsql body resolves names at execution, so this file applies without it and
    -- works the moment it lands. Between the two, a caller would otherwise get
    -- `function app.authorization_balance_internal(uuid) does not exist` — a message that
    -- names a symbol and not a cause. This is a RAISE and never a skip: the gate fails
    -- closed, so nothing is billable while the balance engine is missing, rather than
    -- returning a verdict computed without it.
    if to_regprocedure('app.authorization_balance_internal(uuid)') is null then
      raise exception
        'CAREOS_MIGRATION_PRECONDITION: the readiness gate needs the authorisation '
        'balance engine (migration 0068) and it has not been applied — no visit can be '
        'assessed for billing until it is'
        using errcode = 'P0001';
    end if;
    select l.id, app.authorization_balance_internal(l.id)
      into v_auth_line, v_auth_left
      from public.service_authorization a
      join public.service_authorization_line l on l.authorization_id = a.id
     where a.tenant_id = v_tenant
       and a.client_id = v_client
       and a.kind <> 'revocation'
       and v_worked_from between a.effective_from and a.effective_to
       and l.service_type_id = v_service_type
       and not exists (select 1 from public.service_authorization sup
                        where sup.supersedes_id = a.id)
     -- Deterministic and useful: the line with the most left is the one a charge would
     -- draw from, and `seq` breaks a tie the way every append-only chain in this codebase
     -- breaks one (never a random uuid). It is also the right pick for the sufficiency
     -- test below — if the fullest line cannot cover this visit, no line can.
     order by app.authorization_balance_internal(l.id) desc nulls last, l.seq
     limit 1;

    -- HOW MUCH THIS VISIT WOULD ACTUALLY CONSUME. `> 0` was not a sufficiency test: a
    -- line holding one minute cleared an eight-hour visit, app.derive_charge then wrote a
    -- draw of every approved minute against it (0067 §13), and the ledger went negative —
    -- with no constraint downstream to refuse it, because "remaining" is a sum over an
    -- append-only ledger and not a counter anything checks. The gate is the place that
    -- can still say no.
    --
    -- The number is the minutes a licensed human approved, read off the same head-of-chain
    -- segment app.derive_charge draws with, so the gate's question and the charge's
    -- arithmetic are about the same integer. Where there is no approved figure to compare
    -- — nobody has decided, or the decision was a rejection — `hours_not_approved` is
    -- already firing and the visit is already held; the test falls back to 1, which is the
    -- old "is there anything left at all" question, so no case that used to be caught
    -- stops being caught.
    --
    -- The comparison is `<`, not `<=`: at exactly remaining the grant still covers the
    -- work and there is nothing to hold — the same boundary app.detect_authorization_
    -- shortfall draws in 0068 ("strictly exceeds"), drawn the same way here so the sweep
    -- on next week's calendar and the gate on last week's visit cannot disagree.
    --
    -- This is arithmetic over an append-only ledger and nothing else: two integers, one
    -- comparison, no estimate, no threshold, no model (invariant 13).
    v_auth_need := case
                     when v_seg_decision = 'approved' and coalesce(v_seg_minutes, 0) > 0
                       then v_seg_minutes
                     else 1
                   end;

    if v_auth_line is null then
      v_gaps := v_gaps || app.billing_gap('no_authorization');
    elsif coalesce(v_auth_left, 0) < v_auth_need then
      -- The line id and NOTHING ELSE. The plain-language copy for this hold quotes minutes
      -- used against minutes authorised, and those numbers are deliberately not here: the
      -- surface refetches them through app.authorization_balance, which enforces
      -- `authorization.read`. Putting them in `params` would hand a client's remaining
      -- minutes to any AAL2 reader of this gate and quietly widen a permission another
      -- migration was careful to draw. IDs travel; content is refetched under RLS.
      v_gaps := v_gaps || app.billing_gap('authorization_exhausted',
                            jsonb_build_object('authorization_line_id', v_auth_line));
    end if;
  end if;
  -- WHY THIS GATE ASKS SUFFICIENCY EVEN THOUGH THE SHORTFALL DETECTOR ALSO DOES.
  -- An earlier version of this file deferred the question to app.detect_authorization_
  -- shortfall (0068) on the grounds that asking it twice is how two engines come to
  -- disagree. The premise was right and the conclusion was wrong: they are two different
  -- questions about two different sets of minutes. The detector looks FORWARD over
  -- scheduled visits and warns a coordinator that next week's calendar will overrun the
  -- grant; this gate looks BACKWARD at one delivered visit and decides whether a charge
  -- may be written. Care that was never on the detector's horizon — booked and worked the
  -- same day, or a visit whose approved minutes exceed what was scheduled — reaches this
  -- gate having passed no forward check at all. Deferring left the money path with no
  -- sufficiency test anywhere on it.
  --
  -- They cannot disagree, because the disagreement was never in the comparison: both read
  -- remaining minutes from app.authorization_balance_internal — one function, one sum over
  -- one append-only ledger — and both use the same strict boundary. What differs is which
  -- minutes each asks about, and that is the point of having both.
  --
  -- Not asked here, deliberately: whether this visit has ALREADY been charged. Its draw is
  -- in the ledger, so a re-run of the gate would report the grant short by exactly the
  -- minutes this visit already consumed. That is a worklist filter over
  -- `visit.billing_status`, stated in §1 and unchanged: this gate answers "may this become
  -- a charge", and a visit that already is one is not a candidate.

  -- `authorization_line_id` is part of the return CONTRACT, not a convenience.
  -- app.derive_charge and app.correct_charge (0067) both read it and raise
  -- CAREOS_READINESS_CONTRACT when a `ready` verdict does not name the line coverage was
  -- checked against — "refusing to guess which authorisation this draws down". So the
  -- gate hands forward the exact line it used, and a charge can never be drawn against a
  -- different one than the one that was checked.
  return jsonb_build_object(
    'visit_id',     v_id,
    'ready',        jsonb_array_length(v_gaps) = 0,
    'gaps',         v_gaps,
    'authorization_line_id', v_auth_line,
    'gate_version', c_gate_version,
    'checked_at',   now(),
    'basis',        'deterministic');
end $$;

revoke all on function app.billing_readiness(uuid) from public, anon;
grant execute on function app.billing_readiness(uuid) to authenticated;

-- ══ 4 · The batch variant — one query for a queue screen ══════════════════════════════
-- A worklist that calls the scalar gate per row is N round trips, and a completeness
-- review flagged exactly that about the 0016 gate on a list surface. This closes the
-- round trips and NOT the per-visit work, deliberately.
--
-- It would be faster to re-express every rule as a set-based join and evaluate the whole
-- page in one pass. It is refused: that is a SECOND implementation of the same rules, and
-- two gates that can disagree about whether a visit is billable are strictly worse than
-- one slower gate — the disagreement is invisible until someone reconciles a queue count
-- against a detail screen, which is to say months later, in front of a customer. One
-- rule set, one implementation, called in a loop. The cost is bounded by the tenant's
-- blocking credential-type count per visit and by the page bound below; if that ever
-- stops being cheap enough, the fix is an index or a materialised worklist, never a
-- second copy of the rules.
--
-- The caller selects the visits under its OWN RLS and hands over ids; this function
-- re-derives each verdict under the same tenant filter the scalar uses. IDs travel.
--
-- THE ROW IS THE VERDICT, INCLUDING `authorization_line_id`. An earlier version of this
-- function dropped that column, which the scalar's header calls an interface 0067 depends
-- on — so a worklist that wanted to know which authorisation a ready visit draws down had
-- to call the scalar again per row, which is the N round trips this function exists to
-- remove, and the two shapes were free to drift apart. It is carried. `checked_at` is
-- not, and that is not a second drift: `now()` is the transaction timestamp, so every row
-- of one batch call carries the same instant and the caller already has it.
--
-- D-029: adding an output column is a signature change, so this is a DROP and a
-- re-create. `create or replace` cannot change a return type and would leave the old
-- shape in place.
drop function if exists app.billing_readiness_batch(uuid[]);

create function app.billing_readiness_batch(p_visits uuid[])
returns table (
  visit_id              uuid,
  ready                 boolean,
  gaps                  jsonb,
  authorization_line_id uuid,
  gate_version          text,
  basis                 text
)
language plpgsql stable security definer set search_path = public as $$
declare
  v_id uuid;
  v_r  jsonb;
begin
  if not app.is_aal2() then
    raise exception
      'CAREOS_AAL2_REQUIRED: a verified session is required to run the billing readiness check'
      using errcode = '42501';
  end if;
  if p_visits is null or cardinality(p_visits) = 0 then
    return;                                   -- an empty page is a page, not an error
  end if;
  -- A page bound, not a rule. Refusing loudly beats truncating silently: a worklist that
  -- quietly returned 500 of 900 visits would under-report unbilled work, which is the one
  -- number this layer exists to keep honest. (New code — docs/08 §2 catalog delta owed,
  -- ST-257.)
  if cardinality(p_visits) > 500 then
    raise exception
      'CAREOS_BATCH_TOO_LARGE: ask for at most 500 visits at a time'
      using errcode = 'P0001';
  end if;

  foreach v_id in array p_visits loop
    v_r                   := app.billing_readiness(v_id);
    visit_id              := v_id;
    ready                 := (v_r ->> 'ready')::boolean;
    gaps                  := v_r -> 'gaps';
    authorization_line_id := (v_r ->> 'authorization_line_id')::uuid;
    gate_version          := v_r ->> 'gate_version';
    basis                 := v_r ->> 'basis';
    return next;
  end loop;
end $$;

revoke all on function app.billing_readiness_batch(uuid[]) from public, anon;
grant execute on function app.billing_readiness_batch(uuid[]) to authenticated;
