# Runbook — deploying E17 (revenue cycle) to the hosted project

**Story:** ST-254 · **Decision:** D-034 · **Written:** 2026-08-31
**Status:** §3 executed — the history divergence is fixed and the remote is in sync through
`0059` with zero orphaned rows. **§4 (`db push`) has NOT run**: the ten E17 migrations are
still pending, and applying DDL to the hosted database needs a permission this session does
not hold. Nothing about the remote schema has changed. Resume at §4.

docs/13 §9 keeps runbooks in `ops/runbooks/`. This is the first one written for a schema
deploy rather than an incident, because the hosted project's migration history has diverged
from the repository and a naive `supabase db push` would fail.

---

## 1. What is actually wrong, and what is not

`supabase migration list` reports two histories that forked at **0021**:

* local `0022`–`0069` — 48 migrations — show **no remote counterpart**
* the remote carries **37 timestamp-named migrations** (`20260804225244` … `20260816182329`)
  that have **no local counterpart**

That looks like the remote is 48 migrations behind. **It is not.** Diffing the actual schemas
settles it — remote `public` carries 74 base tables, local carries 84, and the difference is
*exactly* the ten E17 tables:

```
IN LOCAL, MISSING FROM REMOTE
  authorization_draw, billable_charge, billing_adapter, billing_batch,
  billing_batch_line, billing_policy, client_coverage, payer,
  service_authorization, service_authorization_line

IN REMOTE, MISSING FROM LOCAL
  (none)
```

Nothing exists remotely that does not exist locally. So the 37 timestamped migrations carry
the same content as local `0022`–`0059`, applied under a different naming convention. **The
remote schema is current through 0059. This is a bookkeeping problem, not a schema gap.**

The consequence matters: `supabase db push` would try to re-apply `0022`–`0059` against a
database that already has those objects, fail on the first `create table`, and leave the
history half-written. Do not run it before step 3.

## 2. Pre-flight

Run these against the branch, not from memory. All five passed at `1718479`:

```bash
pnpm db:test                        # 53 files, 2655 tests, PASS
bash scripts/check-matrix.sh        # 86 tables covered
bash scripts/spec-drift-gate.sh
bash scripts/fresh-apply-check.sh   # all 69 apply cleanly into a clean database
CAREOS_PSQL="docker exec -i supabase_db_careOS psql -U postgres -d postgres" \
  bash scripts/gen-policies.sh --check   # 116 policies, no drift
```

`fresh-apply-check.sh` is the one that matters here: `supabase test db` runs against an
already-migrated database and is **structurally blind to migration ordering**. It passed 2623
assertions while `0067` held a foreign key naming a table its own file creates 170 lines
later — which would have failed exactly this deploy.

Take a PITR bookmark first (docs/13 §3). Everything below is additive DDL, but the repair in
step 3 writes migration history.

## 3. Reconcile the history — DONE 2026-08-31

Both halves have been executed against the hosted project. Recorded here as what ran, not as
what to run again.

**3a.** Tell the CLI the local versions the remote already has, under other names:

```bash
npx supabase migration repair --status applied $(seq -w 22 59 | sed 's/^/00/' | tr '\n' ' ')
```

**3b.** Clear the 38 orphaned timestamped rows:

```bash
npx supabase migration repair --status reverted 20260804225244 20260804225355 … 20260816182329
```

> **Correction — this step originally said the opposite.** The first draft of this runbook
> said the timestamped rows should stay, on the grounds that they record what actually ran.
> That is wrong in practice: `db push` refuses to run at all while any remote version has no
> local counterpart, with `LegacyDbPushMissingLocalError`. Marking them `reverted` is a write
> to `supabase_migrations.schema_migrations` and **touches no schema whatsoever** — nothing is
> rolled back. And the history is not lost: the same changes are now recorded under `0022`–
> `0059`, which are the repository's own names for them. The word "reverted" is the CLI's
> vocabulary for "no longer tracked here", not a claim that anything was undone.

Confirm before going further — this is the actual output after 3a and 3b:

```
in sync (local == remote): 59 migrations, 0001 .. 0059
pending (need db push)  : ['0060','0061','0062','0063','0064','0065','0066','0067','0068','0069']
orphaned remote rows    : 0
```

**Stop if anything other than `0060`–`0069` is pending.**

## 4. Push

```bash
npx supabase db push
```

This applies `0060`–`0069` and nothing else.

**This exact operation is rehearsed.** The local database sat at 0059 with the demo universe
loaded, and `0060`–`0069` were applied forward onto it — no reset — during the E17 build. The
migrations are additive: three column adds, ten new tables, and `create or replace` on
functions that already exist.

One ordering fact that bit us locally and will bite here: `0062` re-creates
`app.approve_visit_hours` at the same signature as `0061` and applies second, so its body is
the superset. If a future migration recreates that function again it inherits the same
obligation.

## 5. Verify

```sql
-- the ten tables exist
select count(*) from information_schema.tables
 where table_schema='public'
   and table_name in ('payer','client_coverage','service_authorization',
     'service_authorization_line','authorization_draw','billing_policy',
     'billable_charge','billing_batch','billing_batch_line','billing_adapter');  -- 10

-- the adapter shipped closed (D-034 clause 2)
select target, mode, enabled from public.billing_adapter;   -- none | disabled | false

-- no forbidden concept leaked in (D-034 clause 1)
select table_name from information_schema.tables
 where table_schema='public'
   and (table_name ~ '(payment|remittance|write_off|receivable|posting|trial_balance)'
        or table_name = 'adjustment');                       -- zero rows

-- RLS is forced on every new table
select relname from pg_class
 where relname in ('payer','client_coverage','service_authorization',
   'service_authorization_line','authorization_draw','billing_policy',
   'billable_charge','billing_batch','billing_batch_line','billing_adapter')
   and not (relrowsecurity and relforcerowsecurity);          -- zero rows
```

Then re-run `npx supabase migration list` — local and remote should agree through `0069`.

## 6. Rollback

The migrations are additive, so the fastest rollback is **not** to drop anything: the ten
tables are unreachable without the `billing.*` permission keys, and no existing surface reads
them. Revoke the keys and the layer is inert while the schema stays intact.

Dropping is a last resort and is destructive DDL, which under invariant 12 needs its own
decision-log entry. If it is genuinely required, drop in reverse dependency order —
`billing_batch_line`, `billing_batch`, `billable_charge`, `billing_policy`,
`authorization_draw`, `service_authorization_line`, `service_authorization`,
`client_coverage`, `payer`, `billing_adapter` — then `migration repair --status reverted` for
`0063`–`0069`. `0060`–`0062` are spine repairs that should stay under any circumstance.

## 7. What this deploy does NOT unlock

The hosted project is the **synthetic Meadowbrook demo**. DEPLOY.md is explicit: *"Real PHI
still requires the signed BAAs (Supabase + Vercel + OpenAI) per docs/09 §6 — this demo does
not change that."*

Still open on the docs/00 §4 checklist and unaffected by anything here: **V1** and **V2**
(Supabase and Vercel BAAs), **V4** (OpenAI BAA — the AI plane runs synthetic-only until it is
green), **V11** (HIPAA risk analysis), **V12** (counsel review), **V13** (docs/01–05 absent),
**V14** (the retention conflict, which is why E17 ships with retention unimplemented).

D-034's own conditions **1** and **3** are also outstanding and are the founder's to write:
doc 01's "never the accounting book of record" non-goal, and `FR-AI-070`, the
EVV-verified-only billing gate. Both live in the absent docs.

**No real client data may reach this environment on the strength of this deploy.**
