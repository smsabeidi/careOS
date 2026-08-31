-- ST-258 · Migration 0060 — a visit booked through the product can finally say what
-- service it is
--
-- THE DEFECT, STATED PLAINLY. `public.visit.service_type_id` has existed since 0045 and
-- three separate layers read it, but `app.schedule_visit` — the ONLY way a visit can be
-- created since 0023 revoked the direct insert grant — has no parameter for it and never
-- writes it. Every visit the product books is therefore born with a NULL service type.
-- The gap was invisible because the synthetic seed writes `service_type_id` directly as
-- postgres, so all 378 Meadowbrook visits carry one and every downstream assertion passes
-- in local and preview. The seed was masking the product.
--
-- WHAT A NULL SERVICE TYPE ACTUALLY COSTS, in the three places it lands:
--
--   1 · The payer rung never fires. `app.visit_policy_chain` (0044 §4.2) derives the
--       `payer_kind` rung's literal from the service type, and says so in its own comment:
--       "No p_service_type ⇒ no payer rung". A visit booked by a coordinator resolves
--       against client → tenant only, so an agency that authored one grace period for
--       Medicaid work and another for private-pay work has the Medicaid one silently
--       ignored on every visit the product itself created. This is Engine 1 giving the
--       wrong deterministic answer, which is worse than giving none.
--
--   2 · `service_type.billable` and `service_type.evv_required` are unevaluable. 0049 step
--       7 reads both off the service type and coalesces the miss to `evv_required=false`,
--       `payer_kind='other'` — so a Medicaid PCA hour that legally carries an EVV
--       obligation is filed as an hour that carries none, and `visit.evv_status` projects
--       to `not_required`. The record is not wrong-looking; it is confidently wrong.
--
--   3 · The EVV record is short an element. `element_completeness->>'service_type'` is one
--       of the six §1.1 elements, so `is_complete` is false, `app.submit_evv` refuses with
--       CAREOS_EVV_INCOMPLETE, and the visit cannot be transmitted to a payer at all —
--       the failure the other two hide behind.
--
-- The contract mismatch was already noticed, from the other end. 0057's front-door action
-- allowlist declares `p_service_type` in the JSON schema for `app.schedule_visit`, and
-- apps/web/src/lib/ai/schedule-command.ts carries a "KNOWN CONTRACT MISMATCH" note saying
-- the registry names a parameter the RPC does not have and that reconciling the two
-- belongs in a decision-log entry rather than in that file. This migration closes the half
-- of that mismatch that is a defect. It does NOT touch the other half (the same schema
-- omits `p_caregiver`), because editing a ratified registry row is not a migration's
-- business — see WHAT THIS FILE IS NOT ALLOWED TO DECIDE.
--
-- ── WHY THE RE-SIGNATURE IS A DROP, NOT A `create or replace` (D-029) ─────────────────
-- `create or replace function` with a different argument list does not replace anything —
-- it creates a second, OVERLOADED function, and PostgREST's named-argument resolution
-- then cannot choose between them. D-016 established that failure mode; D-029 established
-- the remedy when `app.clock_visit` gained six defaulted parameters. So: drop first,
-- re-create with the new parameter defaulted and LAST, re-issue the grants the drop took
-- with it. `p_service_type` last is not cosmetic — it is what makes every existing
-- positional caller (the 0011 pgTAP file calls the first three positionally) and every
-- named caller (apps/web/src/app/inbox/execute.ts passes p_client/p_start/p_end/
-- p_caregiver by name) resolve to the new function completely unchanged.
--
-- Everything else about `app.schedule_visit` is carried over verbatim: the
-- `app.assert_scheduler()` gate, CAREOS_BAD_WINDOW, the client-tenancy check, the active-
-- staff caregiver gate, the per-caregiver advisory lock taken BEFORE `assert_schedulable`
-- in the same key and order as the 0024 credential sweep, and CAREOS_NOT_SCHEDULABLE.
-- This is an additive parameter, not a rewrite; a reader diffing the two bodies should see
-- one validation block and one column added and nothing else moved.
--
-- ── WHY `app.set_visit_service_type` IS AN UPDATE, AND WHY THAT IS NOT AN INVARIANT-1
--    VIOLATION ──────────────────────────────────────────────────────────────────────────
-- The question this file has to answer honestly is whether correcting a visit's service
-- type may write the column in place. It may, and the reason is the distinction D-024 drew
-- and 0011 built: `public.visit` is the mutable operational spine, not a record of
-- consequence. `app.guard_visit` pins the only two genuinely immutable fields (a visit is
-- rescheduled or cancelled, never re-pointed at a different client); everything else on
-- the row — status, caregiver, window, and the four D-024 status axes — is a PROJECTION
-- whose authority lives in an append-only ledger somewhere else.
--
-- The precedent followed here is `app.assign_visit` (0023), and it is an exact structural
-- match. Putting a different caregiver on a visit writes `visit.caregiver_id` in place AND
-- appends a `schedule_exception` row of kind 'reassignment' carrying the reason, so the
-- current answer is one cheap read and the history of how it got there is immutable.
-- Service type is the same kind of field as caregiver: a scheduling attribute chosen at
-- booking, correctable afterwards, whose changes matter. So it gets the same treatment —
-- ledger row first, projection second, and the ledger is the fact.
--
-- The append-only records that DEPEND on the service type are untouched by this, which is
-- the part worth being explicit about. `evv_record` snapshots `service_type_id` into a
-- row whose content hash covers it and whose corrections append with `supersedes_id`
-- (0049). So a visit whose service type is corrected does not rewrite the EVV assertion
-- that was made under the old one — a rebuild appends a NEW record superseding it, and
-- both survive for a surveyor to read side by side. The plan is mutable; the assertion
-- about what was delivered is not. That is the line invariant 1 actually draws.
--
-- `schedule_exception` gains a 'service_change' kind by the expand-phase CHECK widening
-- this table has taken three times already (0023 'callout', 0024 'credential_lapse',
-- 0032 'separation'): drop the constraint, re-add it with the value appended. Widening a
-- CHECK can never fail against existing rows, so no data migration is implied. The
-- alternative — filing the correction under the existing 'other' — was rejected because
-- the ledger a surveyor reads should name what happened, and because `note` is the only
-- lawful home for the coordinator's free-text reason (0011 keeps `note` OUT of the audit
-- payload precisely so it has a column to live in instead).
--
-- `row_version` IS bumped here, unlike the 0049/0050 back-office projections which
-- deliberately leave it alone. The distinction is who the token belongs to: `row_version`
-- is the scheduling surface's optimistic-concurrency token, so an EVV rebuild or a payroll
-- approval consuming it would manufacture keep-both conflicts out of nothing — but a
-- service-type correction IS a scheduling-surface edit, and a coordinator holding a stale
-- visit row SHOULD get the keep-both merge flow rather than silently overwriting it
-- (invariant 11). Same posture as `assign_visit`, `cancel_visit` and `record_callout`.
--
-- ── LOCK ORDER ────────────────────────────────────────────────────────────────────────
-- The correction takes `careos_evv:<visit>` — the 0049 per-visit EVV key — before it takes
-- the visit row lock, which is the same key and the SAME ORDER `app.build_evv_record` and
-- `app.submit_evv` take them in. It is deliberately not the per-caregiver
-- `careos_sched:<caregiver>` key: this act changes nobody's eligibility, so that lock would
-- be noise. It IS the EVV key because a service-type correction changes exactly one of the
-- six elements a rebuild canonicalises and hashes, so a correction interleaving with a
-- rebuild is the one race that could publish a torn record. Taking it in 0049's order is
-- what keeps that a wait rather than a deadlock.
--
-- ── AUDIT AND OUTBOX (invariant 7) ────────────────────────────────────────────────────
-- Both are emitted from the body of `set_visit_service_type` because, uniquely for this
-- field, nothing else emits them: `app.audit_visit` (0011) branches only on status and
-- caregiver, and `app.visit_domain_events` (0027) only on insert, caregiver and status. So
-- the RPC emits `visit.service_type_change` to the audit chain and `visit.service_type_changed`
-- to the outbox, in the same transaction as the write, following the 0006 form RPCs which
-- emit directly for exactly the same reason. Both payloads carry catalog IDs and nothing
-- else — no name, no code, no reason text (invariant 5); a consumer refetches under its own
-- RLS. This is not double-emission: 0023's "RPC bodies do not double-emit" rule forbids
-- re-emitting what a trigger already emits, and no trigger emits this.
--
-- `app.schedule_visit` needs no such addition. Its outbox event already rides
-- `trg_visit_domain_events`, which fires `visit.scheduled` / `visit.opened` on insert, and
-- its audit event already rides `trg_visit_audit`. Adding an emission here would be
-- double-emission of the kind 0023 forbids.
--
-- ── WHAT THIS FILE IS NOT ALLOWED TO DECIDE ───────────────────────────────────────────
-- It does not backfill anything. Every visit currently on disk locally has a service type
-- (the seed wrote it); a production backfill of visits booked through the RPC would be a
-- data migration touching existing rows, which is an escalation, not a migration comment.
-- It does not rebuild EVV records — correcting a service type leaves the prior assertion
-- standing until somebody calls `app.build_evv_record` again, which is the correct order
-- of operations and a human's decision. It does not make `visit.service_type_id` NOT NULL:
-- that is a contraction against existing rows and needs its own decision-log entry
-- (invariant 12). It does not edit 0057's registry row, add a permission, or reconcile the
-- front-door action schema's missing `p_caregiver`. And it does not resolve one consequence
-- it is creating and would rather name than hide: apps/web/src/app/clinical/clinical-actions.ts
-- counts EVERY `schedule_exception` row in its `schedule_exception_count` / exception_spike
-- clinical finding without filtering on kind, so service-type corrections will now be
-- counted there. That is a consumer-side judgement about what belongs in a clinical signal,
-- not a schema question, and it is flagged rather than decided here.
-- @trace: ST-258, D-014, D-024, D-029, docs/08 §2.1, docs/17 §3.4, §4.2, §1.1

-- ── schedule_exception gains the 'service_change' kind (expand-phase CHECK widening) ──
-- The 0023 / 0024 / 0032 idiom, carrying every existing value over verbatim. A correction
-- to what service a visit is delivering is a change to the schedule of record, so it
-- belongs on the same ledger as a reassignment and a call-out.
alter table public.schedule_exception drop constraint schedule_exception_kind_check;
alter table public.schedule_exception add constraint schedule_exception_kind_check
  check (kind in ('reschedule','cancellation','no_show','late_start','early_end',
                  'reassignment','callout','credential_lapse','separation',
                  'service_change','other'));

-- ── Shared validator: the service type must be ours, and it must still be offered ─────
-- Internal plumbing with no grant at all (the 0044 `visit_policy_chain` posture) — its two
-- callers are definer functions owned by postgres, so they reach it as the owner. Keeping
-- it in one place is what makes the two RPCs refuse identically; the 0023 `assert_scheduler`
-- precedent, applied to a subject instead of a caller.
--
-- The two refusals are deliberately different codes. A service type belonging to another
-- tenant is indistinguishable from one that does not exist, and must stay that way — the
-- corpus-wide CAREOS_NOT_FOUND (docs/08 §2.1) is what stops the RPC from being a
-- cross-tenant catalog oracle. A service type that IS ours but has been retired is a
-- different fact the coordinator can act on, so it gets the layer-local CAREOS_BAD_* form
-- the validation family already uses (CAREOS_BAD_KIND, CAREOS_BAD_PAY_CODE,
-- CAREOS_BAD_SEVERITY). Neither detail half names a person, a client or a code — entity
-- kinds only (invariant 5).
create or replace function app.assert_service_type(p_service_type uuid, p_tenant uuid)
returns void
language plpgsql stable security definer set search_path = public as $$
declare
  v_active boolean;
begin
  select st.active into v_active
    from public.service_type st
   where st.id = p_service_type and st.tenant_id = p_tenant;
  if v_active is null then
    raise exception 'CAREOS_NOT_FOUND: service type' using errcode = 'P0001';
  end if;
  if not v_active then
    raise exception
      'CAREOS_BAD_SERVICE_TYPE: that service type is retired and cannot be put on a visit'
      using errcode = 'P0001';
  end if;
end $$;
revoke all on function app.assert_service_type(uuid, uuid)
  from public, anon, authenticated;

-- ── app.schedule_visit — re-signed by drop-and-create (D-029) ─────────────────────────
-- Carried over from 0023 unchanged except for the new defaulted parameter, its validation
-- block, and the column in the INSERT. The Lane-B ordering is untouched: gate → window
-- sanity → subject existence → advisory lock → eligibility → write.
drop function app.schedule_visit(uuid, timestamptz, timestamptz, uuid, uuid, text);

create function app.schedule_visit(
  p_client uuid, p_start timestamptz, p_end timestamptz,
  p_caregiver uuid default null, p_shift uuid default null, p_note text default null,
  p_service_type uuid default null
) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  v_tenant uuid := app.current_tenant_id();
  v_guard jsonb;
  v_id uuid;
begin
  perform app.assert_scheduler();
  if p_end <= p_start then
    raise exception 'CAREOS_BAD_WINDOW: the visit must end after it starts' using errcode = 'P0001';
  end if;
  if not exists (select 1 from public.client c where c.id = p_client and c.tenant_id = v_tenant) then
    raise exception 'CAREOS_NOT_FOUND: client' using errcode = 'P0001';
  end if;
  -- The service type is optional at booking — an omitted one is the pre-0060 behaviour and
  -- stays legal, because a coordinator opening a slot before the authorisation lands is a
  -- real workflow. A NAMED one is validated: it must be ours and it must still be offered,
  -- checked here (cheap, before any lock) alongside the other subject-existence gates.
  if p_service_type is not null then
    perform app.assert_service_type(p_service_type, v_tenant);
  end if;
  if p_caregiver is not null then
    -- The caregiver principal must be OUR active staff — assert_schedulable derives its
    -- credential context from the caregiver's own tenant, so without this gate a
    -- cross-tenant (or separated) principal could pass eligibility and be scheduled.
    if not exists (select 1 from public.app_user u
                   where u.id = p_caregiver and u.tenant_id = v_tenant
                     and u.kind = 'staff' and u.status = 'active') then
      raise exception 'CAREOS_NOT_FOUND: active staff caregiver' using errcode = 'P0001';
    end if;
    perform pg_advisory_xact_lock(hashtextextended('careos_sched:' || p_caregiver::text, 0));
    v_guard := app.assert_schedulable(p_caregiver, p_client, tstzrange(p_start, p_end));
    if not (v_guard ->> 'schedulable')::boolean then
      raise exception 'CAREOS_NOT_SCHEDULABLE: %', (v_guard -> 'blockers')::text using errcode = 'P0001';
    end if;
  end if;
  insert into public.visit (tenant_id, client_id, caregiver_id, shift_id,
                            scheduled_start, scheduled_end, note, service_type_id)
  values (v_tenant, p_client, p_caregiver, p_shift, p_start, p_end, p_note, p_service_type)
  returning id into v_id;
  return v_id;
end $$;

-- ── app.set_visit_service_type — correct the service on a visit already booked ────────
-- Lane-B order (0023): gate → sanity → existence → advisory lock → for update → state →
-- ledger → projection → audit + outbox. Idempotency is a RETURN VALUE, never an error —
-- the `assign_visit` rule, for the same reason: a client retrying a correction that has
-- already landed has not done anything wrong.
--
-- Permission is `schedule.write` via the shared `app.assert_scheduler()` gate, and not a
-- new permission key. The act is a scheduling correction made by whoever books visits;
-- inventing `service_type.correct` would grant nobody anything they do not already have
-- and would leave a key in the catalog that no role holds (the ST-238 finding).
--
-- No status gate. A correction is by nature something you discover late — during EVV
-- review, on a completed visit, which is exactly when the wrong payer becomes visible —
-- so refusing on `completed` would close the door this RPC exists to open. There is no
-- payroll consequence to guard against either: `approved_work_segment` and
-- `payroll_export` carry minutes and a pay code and never read the service type, so
-- correcting one cannot move money that has already been approved or exported.
create or replace function app.set_visit_service_type(
  p_visit uuid, p_service_type uuid, p_reason text
) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_tenant  uuid := app.current_tenant_id();
  v_client  uuid;
  v_prior   uuid;
begin
  -- 1 · Gate (AAL2 + schedule.write).
  perform app.assert_scheduler();

  -- 2 · Sanity. A correction states a reason, like every other exception-trail write in
  --     this lane (cancel_visit, record_callout), and it must NAME a service type: there
  --     is no path that clears one, because clearing would remove an EVV element and
  --     un-fire the payer rung — that is a regression, never a correction.
  if p_reason is null or btrim(p_reason) = '' then
    raise exception 'CAREOS_REASON_REQUIRED: a service-type correction needs a reason'
      using errcode = 'P0001';
  end if;
  if p_service_type is null then
    raise exception
      'CAREOS_BAD_SERVICE_TYPE: a correction must name a service type; there is no path that clears one'
      using errcode = 'P0001';
  end if;

  -- 3 · Existence, inside the caller's tenant, for both subjects.
  if not exists (select 1 from public.visit v
                  where v.id = p_visit and v.tenant_id = v_tenant) then
    raise exception 'CAREOS_NOT_FOUND: visit' using errcode = 'P0001';
  end if;
  perform app.assert_service_type(p_service_type, v_tenant);

  -- 4 · Serialize against the EVV lane on its own key, in its own order (0049).
  perform pg_advisory_xact_lock(hashtextextended('careos_evv:' || p_visit::text, 0));

  select v.client_id, v.service_type_id
    into v_client, v_prior
    from public.visit v
   where v.id = p_visit and v.tenant_id = v_tenant
   for update;

  -- 5 · Already correct ⇒ a return value, not an error (0023 assign_visit).
  if v_prior = p_service_type then
    return jsonb_build_object('ok', true, 'visit_id', p_visit,
                              'service_type_id', p_service_type, 'unchanged', true);
  end if;

  -- 6 · Ledger first. The reason's lawful home is this column — it is staff free text and
  --     never enters an audit or outbox payload (0011).
  insert into public.schedule_exception (tenant_id, visit_id, kind, note, created_by)
  values (v_tenant, p_visit, 'service_change', p_reason, auth.uid());

  -- 7 · Projection. row_version moves because this is a scheduling-surface edit and a
  --     coordinator holding a stale row should get the keep-both flow (invariant 11).
  update public.visit
     set service_type_id = p_service_type,
         updated_at      = now(),
         row_version     = row_version + 1
   where id = p_visit;

  -- 8 · Audit + outbox, same transaction (invariant 7). Catalog IDs only — no name, no
  --     code, no reason text; consumers refetch under their own RLS (invariant 5).
  perform app.emit_audit('visit.service_type_change', 'visit', p_visit,
    jsonb_build_object('client_id', v_client,
                       'from_service_type', v_prior,
                       'to_service_type', p_service_type));
  perform app.emit_event('visit.service_type_changed', 'visit', p_visit,
    jsonb_build_object('client_id', v_client,
                       'from_service_type', v_prior,
                       'to_service_type', p_service_type));

  return jsonb_build_object('ok', true, 'visit_id', p_visit,
                            'service_type_id', p_service_type, 'unchanged', false);
end $$;

-- ── Grants ────────────────────────────────────────────────────────────────────────────
-- The DROP above took app.schedule_visit's ACL with it, so 0023's grant is re-issued here
-- verbatim for the new signature. service_role is named in neither line and therefore
-- holds nothing: these are request-path RPCs, and service_role never runs in a request
-- path (invariant 6).
revoke all on function
  app.schedule_visit(uuid, timestamptz, timestamptz, uuid, uuid, text, uuid),
  app.set_visit_service_type(uuid, uuid, text)
from public, anon;
grant execute on function
  app.schedule_visit(uuid, timestamptz, timestamptz, uuid, uuid, text, uuid),
  app.set_visit_service_type(uuid, uuid, text)
to authenticated;
