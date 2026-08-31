# Selmou AI · Revenue Cycle

## The plan, and the decision that has to precede it

**Prepared for the founder and the build team · 2026-08-27 · Engagement lead**
**Status: NOT RATIFIED SCOPE. This document exists to make PD-2 decidable.**

---

## 0. Read this paragraph first

**Billing is blocked.** `PD-2 · Revenue cycle` sits in `docs/00 §3` under a preamble that reads, verbatim and verified: *"These four are **proposals**, not decisions. None carries a D-number until the founder ratifies it; nothing below may be cited as ratified."* PD-2's own first clause is *"(blocks any billing build)."* No migration in this document may be written, no flag seeded, no route added, no story started, until PD-2 carries a real D-number.

**This document's first job is to make that decision possible, not to route around it.** Six senior designs and their adversarial reviews went into it. What comes back is one plan: a sharpened PD-2 the founder can sign or reject this week, one schema (not three), one boundary defined by concept rather than by table name, a sequenced build behind it, and an honest register of the eleven questions that gate the parts nobody here can answer.

**Evidence discipline, applied without exception.** `[v]` = read in this repository at the cited `file:line` during the preparation of this plan. `[lane]` = cited by a design lane at a file:line I did not personally re-open. `[proposed]` = a design decision made here. `[requires verification by X]` = a real open question with a named owner and a gate number. **No COMAR provision, no CFR citation, no payer rule, no filing window, no procedure code, no unit definition and no X12 semantic appears anywhere in this document as fact.** `docs/02` is missing (V13), and `docs/01`–`docs/05` are absent from the repository entirely `[v: ls docs/ returns 00, 06–17, HARNESS_README, designs/, marketing/, reviews/]` — which means PD-2's stated reason for recommending option (a), doc 01's *"never the accounting book of record"* non-goal, rests on a document nobody in this repository can open. That is the first thing §1 fixes.

**And the spine of everything below, said as plainly as `db/migrations/0050_payroll_boundary.sql` says it about a paid minute** `[v: 0050:12-18]`:

> Every number in this layer is arithmetic over an append-only ledger. Units are integer division of minutes a licensed human approved. A rate is a policy constant a human authored, on a row the charge names. An amount is one multiplication, taken in `numeric`, checked by a constraint that makes a wrong amount unrepresentable. **No model participates and none ever may.** A payer audit is answered with a multiplication a biller can reproduce on paper, not with a probability — and a figure nobody can reproduce is not evidence. Invariant 13 is not a preference about model quality. It is the reason the caregiver can check her own pay, the reason the agency can answer a surveyor, and the reason this product is worth more than the incumbent it replaces.

---

## 1. PD-2, sharpened

### 1.1 Why PD-2 has sat unratified for fifteen days

Because it bundles three questions with three unrelated dependency graphs into one signature.

| # | Question | Blocked on | Answerable this week? |
|---|---|---|---|
| **Q1 · Posture** | Where does the record of *what care was authorised, what was verified, and what is owed for it* live — in Selmou AI, or in a vendor system fed by an export? | Nothing external | **Yes** |
| **Q2 · Maryland path** | Does a Maryland Medicaid personal-care claim for an RSA originate in ISAS, or does the agency file against an ISAS-verified visit? | V10 / V17 / D-Q16; the ISAS/LTSSMaryland onboarding contact | **No** — longest external lead time in the project `[v: docs/00 §4, V10]` |
| **Q3 · Vendor & money** | Which vendor receives what, under what BAA, and does Selmou AI ever take a card? | V12 (counsel), vendor diligence, a PCI scope determination that has no owner | **No** |

Q1 gates the entire architecture. Q2 and Q3 gate **one adapter column's value and one register row**. Forcing them into one signature is why nothing has moved.

### 1.2 Three findings that change the shape of the decision

**Finding 1 — option (a) is offered as the conservative choice on the strength of a property it does not inherit.** PD-2 recommends (a) because it copies "the D-027 `payroll_export` pattern." That pattern's safety is stated in its own migration, in capitals `[v: 0050:1092-1097]`:

> THE EXPORT CONTAINS caregiver_id, work_date, minutes, pay_code. NOTHING ELSE. No client name, no client id, no address, no service type, no diagnosis, no note, no coordinate. … a payroll run is therefore NOT a PHI disclosure — which is only true because this function keeps it that way.

**A claim or an invoice names the client by construction.** Option (a) inherits the *shape* — a canonical serialisation with a content hash on it — and not the *property*. Whoever receives a claim artifact is a Business Associate. The existing `docs/09 §6` register row — `| QuickBooks | Financial (no clinical PHI) | Standard terms; PHI-free mapping enforced | Phase 2 |` `[v: docs/09:112]` — becomes **false**, not merely stale, the moment client-identified content flows. This single correction is the most important thing in this document and it belongs in PD-2's text before anyone signs it.

**Finding 2 — the corpus already answers PD-2 in the direction PD-2 does not recommend, in three places, with nothing behind them.** Verified: `docs/08:242` is headed, verbatim, *"### 6.4 QuickBooks Online (GL) — Selmou AI bills, QBO books"*; `docs/08:215` lists `| /api/v1/exports/quickbooks | POST | Build claim/invoice export batch |`; `docs/07:1123` names `payer`, `authorization`, `billable_visit`, `claim_export` as the Phase-2+ "Billing prep" row. Under `docs/00 §1`, a **ratified** decision outranks a document body. PD-2 is not ratified, so §6.4 is not overridden — it is contradicted. A future engineer reading `docs/08` finds settled-looking v1.0 design that answers the question the founder is being asked. **The ratification must strike or amend all three in the same commit.**

**Finding 3 — nothing in CI would stop a billing migration landing today.** `scripts/spec-drift-gate.sh` Rule 1 requires any `ST-[0-9]+` or `D-[0-9]{3}` in the commit message; Rule 2 resolves cited `D-[0-9]{3}` against the decision log `[v: scripts/spec-drift-gate.sh:18-44]`. The string `PD-2` matches neither pattern, so a migration citing it is neither rejected nor checked. **The block on billing today is entirely human review.** That is worth naming rather than relying on.

### 1.3 The recommendation — a proposed amendment to PD-2

PD-2's binary was the wrong frame, and the reason is structural: **its two options are two answers to three separate questions — where the record lives, who transmits, and who holds the money — and nothing forces those three answers to match.** D-026 already made exactly this move for EVV, reducing V17 from "blocks EVV design" to "decides `evv_adapter.mode`" `[v: docs/00 §4, V17: "No longer blocks design (D-026) — decides evv_adapter.mode; still blocks any live submission"]`. Applied to money, the same move splits PD-2 into three clauses, of which **only the first is signed now**.

What follows is drafted in the exact shape of a `docs/00 §3` decision-log entry, ready to ratify or reject.

---

> ### D-0nn — The revenue-cycle boundary: the record is ours, money movement is not
>
> **Date:** 2026-08-__ · **Status:** _(founder to ratify)_ · **Supersedes:** PD-2 · **Narrows:** D-027
>
> **Decision.**
>
> **Clause 1 — signed now.** The record of *what care a payer authorised, what care was verified and approved, and what is owed for it* lives in Selmou AI. Concretely, in scope: a payer dimension; client coverage; service authorisations and their minute-level draw-down; a bill-rate ladder; an append-only charge derived deterministically from approved hours; a deterministic readiness gate that refuses to charge for work it cannot prove; and a content-hashed, append-only batch artifact.
>
> **Money movement is not in scope and no schema for it may exist.** Specifically and by concept, not merely by table name: Selmou AI records **no cash receipt, no payment, no remittance, no receivable balance or aging, no adjustment against a receivable, no write-off, no general ledger account, no trial balance, and no card or bank credential.** There is no `payment`, `remittance`, `adjustment`, `write_off`, `billing_posting` or `payment_method` table, and no column, enum value or account name that expresses one. *(This is stated by concept because the concept is the boundary: an enum value named `cash` on a ledger table satisfies a table-name refusal and defeats its purpose.)*
>
> **This narrows D-027.** D-027's boundary, as recorded at `docs/15 §8` `[v]`, reads *"no accounting book of record, no QuickBooks integration, **no pay rates, no money**."* This clause admits **bill rates and charge amounts on the client-billing axis only.** Pay rates, the payroll ledger, and every payroll provider remain exactly where D-027 put them, untouched. The narrowing is named here rather than absorbed, on the D-022-narrows-D-003 pattern.
>
> **Clause 2 — held open, gated on V10 / V17 / D-Q16.** Whether a Maryland Medicaid claim originates in ISAS or is filed by the agency against an ISAS-verified visit decides the value of `billing_adapter.(target, mode)` and the required field set of one artifact — and nothing else about the architecture. The adapter ships as one row, `target='none'`, `mode='disabled'`, `enabled=false`. **No Maryland field name, transaction set, segment layout, procedure code, modifier or filing window enters the schema, a migration, a seed, a fixture or a UI string under any circumstance.**
>
> **Clause 3 — held open, gated on V12, V23 and a `docs/09 §6` register row.** No artifact that names a client leaves the building until its recipient has a register row with an executed BAA (D-025), and until the artifact's exact PHI field set is decided by counsel and asserted by a canary. Card and ACH acceptance is **scoped OUT** pending V23; widening it is a separate proposal.
>
> **Rationale.**
>
> Four things forced this shape.
>
> *(i) Authorisation tracking is a care-operations act, not an accounting one, and deferring it makes the rest decorative.* A coordinator scheduling a visit past the last authorised hour has made an operational error at the moment of scheduling: care is delivered, a caregiver is paid, and sixty days later the agency learns it was never going to be reimbursed. That check belongs beside `app.assert_schedulable`, which already refuses a caregiver whose credential lapsed. It is the client-side twin of a credential check. This is D-027's own argument — *"an unapprovable timesheet makes the whole layer decorative"* `[v: docs/15 §8]` — run again: a verified visit nobody can tell you was billable is a beautifully evidenced record of unpaid work.
>
> *(ii) Option (a) was recommended on a safety property it does not have.* See §1.2 Finding 1. A claim names the client; `payroll_export` does not. Under **either** original option the artifact is PHI, the recipient is a Business Associate, and the existing QuickBooks register row is false. Clause 3 makes that obligation explicit rather than inherited.
>
> *(iii) The refusal that keeps doc 01's non-goal intact is single, structural and checkable.* An accounting book of record is the system where cash, receivables, revenue recognition and the trial balance live `[proposed — this is a working definition, not a citation; doc 01 is absent from the repository, see Condition 1]`. Clause 1 records what is *owed* and never what was *paid*. With no payments it cannot age a receivable, cannot reconcile to cash, and cannot produce a trial balance. It is a source system feeding a book of record, the way a point of sale is not a general ledger. Delete that one refusal and clause 1 becomes option (b) within a sprint, which is why it is named by concept and enforced by a CI rule rather than by good intentions.
>
> *(iv) The boundary is genuinely cheap to cross, and the corpus has already proven the mechanism twice.* `evv_adapter` carries `(target, state_code, mode, enabled)` and Maryland ships disabled `[lane: 0049:90-116, :276-281]`; D-026's ratified rationale says building the state's format into the database *"is what would have made the answer load-bearing."* And `app.export_payroll_period` already canonicalises, SHA-256s, and returns `unchanged:true` on replay rather than raising `[lane: 0050:1109-1246]`. Crossing to transmission later is an adapter value, a register row and a worker — not a rework of anything in clause 1. D-027 claimed its boundary would be cheap to cross; this is the first opportunity to test that claim, and it holds.
>
> **Conditions.** _(all seven land in the same commit as this entry)_
>
> 1. **Doc 01's non-goal is restated in `docs/00` in the founder's own words.** It cannot remain a citation to a file nobody can open, and this decision's entire justification depends on it.
> 2. **V13 is widened from "docs/02 located or reconstructed" to "docs/01–05 located or reconstructed."** Three of the four authorities governing this decision are missing, not one.
> 3. **FR-AI-070 — the EVV-verified-only billing gate — is re-ratified as a D-numbered entry** in the founder's own words. It is the product's central billing fraud control and its text lives in doc 05, which is absent. It may not be cited in a migration header as a paraphrase.
> 4. **`docs/08 §6.4`, `docs/08:215`, `docs/07:1123` and `docs/09:112` are struck or amended** `[v, all four]`, per `docs/00 §1` clause (4): *"Conflicts anyone spots get logged here and resolved explicitly — never silently."*
> 5. **`docs/10 §2`'s assignment of "Claim-readiness & export" to the `/office` row is amended to `/operations`** `[lane: docs/10:28]`, or this plan's routing changes. An engineer may not pick the newer paragraph.
> 6. **`scripts/spec-drift-gate.sh` gains two rules** (§9.4): any `PD-[0-9]+` cited in a migration is an unconditional FAIL, and any `create table` matching the billing vocabulary — including the forbidden names — fails unless this decision's D-number is cited.
> 7. **No retention behaviour on any table in this decision until V14 and V21 rule.** Every table ships with retention unimplemented and the gate named. The `-- 6-year COMAR default` comment at `docs/07:1103` `[v]` and the `within 6-yr retention` line at `docs/14:50` `[v]` are **not** inherited; V14 records the underlying conflict as unruled `[v: docs/00 §4, V14]`.
>
> **Consequences.**
>
> A new epic **E17** is created; `docs/15 §2` has no billing epic and places "billing/QBO" in Phase 2+, so the phase move is itself part of this trade. Nine new `CAREOS_*` error codes enter `docs/08 §2` (D-032 keeps the namespace frozen; these are not `SELMOU_*` `[v: docs/00 §3, D-032]`). Ten new tables enter `matrix.yaml` with pgTAP files. Three surfaces enter `/operations`. **Four one-way doors are opened and are listed by name in §12.** And one capability is deliberately not built: under clause 1 Selmou AI never learns whether a claim was paid, so denial rate, first-pass clean-claim rate, DSO and collection rate are **not computable in this product** — §9.2 says so plainly rather than shipping a dashboard that invents them.

---

### 1.4 What each option actually costs, honestly

| | (a) Export boundary as written | (b) Selmou AI becomes the biller | **(c) The clause-1 boundary — recommended** |
|---|---|---|---|
| Authorisation record & draw-down | Vendor | Ours | **Ours** |
| Rate resolution, charge, amount | Vendor | Ours | **Ours** |
| Deterministic readiness gate | Nothing to gate against | Ours | **Ours** |
| Content-hashed artifact | Ours | Ours | **Ours** |
| Transmission | Vendor | **Ours** | Adapter seam, ships disabled |
| Remittance ingest, payment, AR, write-off, GL | Vendor | **Ours** | **Never under clause 1** |
| Card / ACH (PCI) | Vendor | **Ours — imports PCI with no owner** | Scoped out (V23) |
| Needs V10/V17 to **start** | For the artifact's content, yes | Yes | **No** |
| Needs a BAA before the first line of code | If the artifact leaves the building | Yes | **No** — wave 2 produces no artifact |
| Doc 01 non-goal | Preserved | Broken | Preserved; D-027 narrowed, named |
| Prevents a denial before it happens | No | Yes | **Yes** |
| Reversal cost | Low–medium (vendor's authorisation history is the expensive part to re-derive) | Very high and asymmetric | **Low in both directions** |

**The honest risk of choosing (c) and being wrong** is twofold and I will not soften either. **Boundary creep:** *"we already have charges, let's just post the payments"* is a five-minute conversation that ends the non-goal — which is why the refusal is stated by concept and enforced by a CI rule rather than by a paragraph. **Half a product:** if the agency's real bottleneck is *collections* rather than *claim correctness*, clause 1 builds the wrong half. **That is answered by Q-A in §11, not by anyone in this room, and it should be answered before wave 3 starts.**

### 1.5 The disagreement I am surfacing rather than burying

The database lane argued for a **double-entry AR subledger** — a closed five-account chart (`ar`, `cash`, `revenue`, `contractual`, `bad_debt`), both legs on one row, every financial verb expressible as an append. Its argument is genuinely strong: double entry is natively append-only, it makes the balance identity a free integrity check, and it collapses six tables into one. The product lane forbade payments by name.

**Ruling: both are right about different clauses, and the disagreement is real.** Under clause 1 there are no payments, so there is no verb that needs a posting ledger — a charge and a superseding reversal charge express everything in scope, and "what is owed" is `sum()` over head-of-chain charges. A chart of accounts containing `cash` and `bad_debt` under clause 1 would satisfy the letter of the refusal and defeat its purpose. **So the posting ledger is not built.** But it is the correct shape if and when clause 3 opens, and the decision entry records that explicitly so it is not reinvented from scratch or, worse, replaced by a `charge.status` column that moves — which is an invariant-1 violation with better marketing.

---

## 2. What we are building, and what we are deliberately not

Written in the D-027 four-part shape that `docs/15 §8` names as *"the shape every future trade should take — a named decision, a stated boundary, and a reason the boundary is cheap to cross later"* `[v]`.

### 2.1 What comes forward, and why deferring it is worthless

**Service authorisation, minute-level draw-down, and the deterministic readiness gate.**

Because knowing whether a payer will pay for a visit is a fact you need **before you schedule it**, not after you deliver it. Authorisation burn-down is a scheduling feature that happens to prevent denials. It is the client-side twin of the credential check `app.assert_schedulable` already performs, it needs no payer connection, no vendor, no BAA and no answer from Maryland, and it is the single highest-value object in the entire revenue cycle. `app.denial_risk` — the deterministic pre-check whose own header already says *"this is the pre-check, and it is rules, not judgment"* `[lane: 0016:749-853]` — already exists, is AAL2-gated, is pgTAP-covered, and **is called from nowhere in the product** `[lane-verified]`. Putting a surface on a function that already works is the cheapest high-value move available.

**And the charge itself, in the same trade,** because a readiness gate with nothing behind it is a report, and the whole claim of this layer is that the artifact and the evidence are one chain.

### 2.2 What stays out

Transmission of any kind — no 837 generator, no clearinghouse, no portal automation, no new queue. Remittance ingest. Payment posting, receivables, aging, adjustments, write-offs, general ledger. Card and ACH acceptance. Eligibility round-trips (270/271) and prior-authorisation submission. Any procedure code, modifier, unit definition, fee schedule or filing window. **Pay rates** — D-027's payroll boundary stands exactly as ratified.

### 2.3 Why the boundary is cheap to cross

Three structural reasons, each with a shipped precedent. The adapter seam is one column's value, not an architecture (`evv_adapter`, D-026). The event stream a downstream consumer needs already exists and carries IDs only (`domain_event` + `q_events`, 0027). And the artifact is the handoff, on a solved pattern that already returns `unchanged:true` on replay rather than raising `[lane: 0050:1189-1206]`.

### 2.4 Which non-goal is preserved, and which boundary is narrowed

Doc 01's *"never the accounting book of record"* is preserved by one refusal: **Selmou AI records no payment.** D-027's *"no money"* clause is narrowed on the client-billing axis only, named in the decision entry as its own sentence, with pay rates untouched.

---

## 3. The architecture, in one page

### 3.1 The money spine

```mermaid
flowchart TD
    subgraph spine["The visit spine — shipped, unchanged"]
        A[schedule_visit] --> B[clock ledger<br/>visit_event AO]
        B --> C[verified_visit<br/>+ trust assessment]
        C --> D[approve_visit_hours<br/>approved_work_segment AO<br/>self-approval structurally impossible]
    end

    subgraph auth["Authorisation — wave 2, no dollars"]
        E[service_authorization AO<br/>+ _line AO<br/>human-attested minutes] --> F[authorization_draw AO<br/>signed minute deltas]
    end

    D -->|outbox visit.hours.approved| G
    G{{"app.billing_readiness(visit)<br/>DETERMINISTIC GATE<br/>returns code+params gaps"}}
    E -.coverage.-> G
    G -->|"ready"| H[app.derive_charge<br/>SQL arithmetic only]
    G -->|"held"| X["visit_exception<br/>kind=billing_hold<br/>IDs + enums only"]
    X -.->|human fixes it upstream| G

    I[billing_policy<br/>0044 five-rung ladder] --> H
    H --> J[billable_charge AO PHI<br/>snapshots policy_id, rate,<br/>units, minutes, basis]
    H --> F

    J --> K[billing_batch<br/>no_delete · open→closed→released]
    K -->|"close: lines FROZEN,<br/>canonicalise, SHA-256,<br/>in one transaction"| L[billing_batch_line AO PHI<br/>+ content_sha256 on the header]

    L --> M{billing_adapter<br/>target='none'<br/>mode='disabled'<br/>enabled=false}
    M -->|"clause 1 · today"| N["download by a human<br/>+ handoff recorded"]
    M -.->|"clause 2 · gated V10/V17"| O["transmit — NOT BUILT"]
    M -.->|"clause 3 · gated V12/V23"| P["remittance, payment, AR<br/>NOT BUILT, NO TABLES"]

    style G fill:#1f6feb,color:#fff
    style H fill:#1f6feb,color:#fff
    style O stroke-dasharray: 6 4
    style P stroke-dasharray: 6 4
```

### 3.2 The five things a senior engineer needs to hold in their head

**The canonical record is the charge, and it exists because a licensed human approved hours.** `billable_charge.segment_id` is `not null references public.approved_work_segment(id)`. That table has **no INSERT grant to `authenticated` at all**, refuses self-approval by CHECK, and is append-only `[lane: 0050 §3, :190-196]`. Therefore billing for work nobody approved requires forging a row on a table with no write grant, a total no-self constraint, and an immutability trigger. That is the strongest anti-fraud claim in the product and it costs one foreign key.

**The gate is one function, not a rules engine.** `app.billing_readiness(p_visit)` is `app.denial_risk` drop-and-recreated under D-029 (never overloaded), returning `{ready, gaps:[{code, params}], gate_version, basis:'deterministic'}` where `params` carries IDs and integers only. **A configurable rule registry was designed by two lanes and is rejected here** for one reason: a rule set that ships `active=false` — as every CFG table in this codebase correctly does — is a money gate whose default state is "approve everything," and a fail-open control that renders identically to a clean run is worse than no control. There are no rows to be inactive. `gate_version` is the migration id, so "why did we let this through in March" is answerable against a migration, not against a mutable row.

**The batch's membership is computed at close, never accumulated.** An open batch is a window, a payer and a filter — it has no lines. `app.close_billing_batch` selects the qualifying head-of-chain charges, appends `billing_batch_line` rows, canonicalises them, and takes the SHA-256, **all in one transaction**. This is not a stylistic choice; it eliminates three defects the reviews found in the accumulate-then-hash designs at once: no mutable membership on an append-only table, no stale frozen-hash-versus-head-of-chain divergence, and no reconciliation check that pages forever after the first correct post-close void.

**The adapter is the whole of PD-2 clauses 2 and 3, as one row.** `billing_adapter (target, state_code, mode, enabled, adapter_version, config)`, with `chk_billing_adapter_config_non_secret` copied verbatim from `evv_adapter` so a clearinghouse credential in a config column is *unrepresentable* rather than discouraged. Maryland seeds `target='none'`, not `target='isas'` — choosing `'isas'` would be answering V10 from memory inside a migration.

**The worker plane is not involved in clause 1.** There is no transmission, so there is no worker, no new queue, and no `service_role` anywhere in this layer. `app.queue_read` hard-codes `('q_events','q_ai_jobs','q_notify')` and raises `CAREOS_BAD_QUEUE` `[lane: 0034:147]`; when clause 2 opens, billing rides `q_events` via the outbox for the same reason `docs/13 §5` records that a dedicated `q_evv` *"would have bought nothing the outbox does not already guarantee"* `[lane]`.

---

## 4. The data model

### 4.1 The inventory — ten tables, one column, one CHECK widening

| Table | Class | AAL2 | Wave | Why this class |
|---|---|---|---|---|
| `public.payer` | CFG | No | 2 | A business relationship of the agency. Names no client. `evv_adapter`/`service_type` posture — renaming a payer must be an UPDATE, not a data migration |
| `public.client_coverage` | **[AO] PHI** | **Yes** | 2 | "This named person is on Medicaid" is health-plan enrolment about an identified individual |
| `public.service_authorization` | **[AO] PHI** | **Yes** | 2 | An amendment is the payer changing what it will pay for; a claim filed last month was filed against the old grant. Both survive |
| `public.service_authorization_line` | **[AO] PHI** | **Yes** | 2 | One authorisation grants several services at different grains. A jsonb column would make minutes unqueryable and un-CHECKable |
| `public.authorization_draw` | **[AO] PHI** | **Yes** | 2 | Signed minute deltas. "Remaining" is a `sum()`, never a stored counter that can disagree with its own history |
| `public.billing_policy` | **[AO] CFG** | No | 3 | The 0044 five-rung ladder, verbatim. A rate is a rule an agency set at a moment, that a specific piece of work was measured against |
| `public.billable_charge` | **[AO] PHI** | **Yes** | 3 | A monetary assertion about a named person's care |
| `public.billing_batch` | OPS, `no_delete` | No¹ | 3 | The `payroll_period` posture verbatim: a container whose only mutable field is a three-state status moving in place |
| `public.billing_batch_line` | **[AO] PHI** | **Yes** | 3 | Frozen at close. Names the client — this is the half that is PHI, and it is why the header/line split exists |
| `public.billing_adapter` | CFG | No | 3 | Config. Not append-only, deliberately: the whole claim is that posture is a single-column update |
| `visit.billing_status` | column | — | 3 | A **fifth** independent axis per D-024, projecting `billable_charge`. Never a widening of `payroll_status`, whose terminal `'exported'` already means something else |
| `visit_exception.kind` | CHECK widen | — | 2 | `+ billing_hold`, `+ authorization_shortfall`, `+ billing_takeback` (reserved). Expand-only drop-and-add |

¹ The batch **header** carries a window, a payer, counts, a total and a digest — it names no client, exactly as `payroll_period` and `payroll_export` do, and `legal_authority` states the reasoning in words: *"Deliberately no `app.is_aal2()` — this row class contains no PHI"* `[lane: 0018:88]`. The **lines** are PHI and are AAL2-gated. **This split is the design's most consequential single decision and it is what §1.2 Finding 1 forces.** AAL2 is not a general hardening dial; attaching it where there is no PHI trains people to treat it as noise.

**Standing acceptance criteria — every table-creating story in E17 carries this block verbatim, or the story is not done:**

> RLS enabled **and** forced; zero direct table grants to `authenticated` beyond `select`; a policy per operation using `app.has_perm` / `app.on_care_team`, with **no `select *`**; `app.is_aal2()` in every policy on a PHI-classified table; an `app.forbid_mutation()` trigger written on **one line** for every `[AO]` table (the `scripts/check-matrix.sh` rule-4 grep); a `matrix.yaml` row declaring `scope`, `append_only`/`no_delete` and `aal2`; and a pgTAP file in the same commit asserting the trigger fires in **both** directions.

**And every mutating story in E17 carries this one:**

> The RPC calls `app.emit_audit(<action>, <entity>, <entity_id>, <ID-only payload>)` and, where the act has side effects, inserts the matching `domain_event` row **in the same transaction** (invariant 7). Event vocabulary, ratified alongside the decision: `authorization.recorded`, `authorization.superseded`, `authorization.revoked`, `coverage.recorded`, `charge.created`, `charge.superseded`, `billing.status_changed`, `billing.batch.opened`, `billing.batch.closed`, `billing.batch.released`, `billing.adapter.changed`. pgTAP asserts both rows exist after a successful call and **neither exists after a raised exception**.

### 4.2 The four modelling decisions that resolve lane disagreements

**Money is `numeric(12,2)`, and it never becomes a JavaScript number.** `docs/07 §1.2` ratifies `numeric(12,2)` `[lane]`; one lane argued for `bigint` minor units on the grounds that `1234.56` is not exactly representable in IEEE-754 and every amount crosses PostgREST into TypeScript. **The argument is correct about the risk and wrong about the fix.** PostgREST returns `numeric` as a JSON *string* precisely to preserve it, which delivers the same safety without amending a binding convention. So: storage stays `numeric(12,2)`; **money crosses the wire as a decimal string and the display layer never calls `Number()` on it, never sums, never multiplies, never rounds.** The only arithmetic permitted on a billing screen is a subtraction of two figures printed immediately either side of it. This is a **one-way door** (§12) and it is ratified explicitly rather than defaulted into.

Rounding is stated in the migration header the way `app.round_minutes` states its floor discipline `[lane: 0050:360-374, on `round(double precision)` being banker's rounding in Postgres]`: **`amount = round(units * rate, 2)`, half away from zero, and a constraint makes any other value unrepresentable** — `chk_billable_charge_amount_is_the_product`. A charge whose amount does not equal its own multiplication cannot be written by any future writer, importer or fixture.

**Authorisations are stored in minutes; the payer's unit grain is carried, not computed against.** Three lanes stored `authorized_units int` alongside a separate `unit_grain`, and then subtracted approved **minutes** from it. That is dimensionally invalid arithmetic in the one function the whole critical path depends on, and whether a 7-minute visit against a 15-minute grain consumes one unit, zero, or a fraction is a **payer rule, not an engineering default** — whichever an engineer picks silently becomes the product's eligibility decision, wrong in one direction (phantom exhaustion, care held for nothing) or the other (over-scheduling that denies in sixty days).

The fix: `service_authorization_line` carries `authorized_minutes int not null` **derived at record time** from a human-attested triple on the row itself — `unit_grain text not null`, `minutes_per_unit int not null`, `partial_unit_rule text not null check (partial_unit_rule in ('floor','ceil','exact'))` **with no default**, forcing the transcribing human to choose. `authorization_draw.minutes_delta` is signed minutes. `app.authorization_balance` consumes and returns exactly one dimension. The conversion is data on a row, auditable and correctable by supersession, never a constant in a function. **The mapping from a payer's stated unit to that triple is `[requires verification by Salim + the founder, via the ISAS/LTSSMaryland onboarding contact]` and is gate V10 pointed at money.**

**Every charge snapshots what it was computed from.** `billing_policy` is versioned but resolvable-live; `payer` is mutable CFG. An append-only charge storing only `payer_id` and an amount cannot be re-derived after anyone edits a rate — which happens at minimum annually — and "arithmetic a caregiver could reproduce on paper" becomes unreproducible on its first birthday. So `billable_charge` carries `policy_id`, `policy_version_no`, `resolved_rate`, `units`, `unit_grain`, `unit_rounding`, `approved_minutes`, `payer_id`, and a `basis jsonb` naming which ladder rung fired — **all NOT NULL**. pgTAP asserts a charge re-derives identically after the policy row changes. This is D-014's binding idiom and `evv_submission.adapter_version` is the shipped precedent.

**The charge reads the human's decision, not the clock.** `approved_minutes` comes off the head-of-chain `approved_work_segment`. It is **not** recomputed from `app.compute_visit_minutes` at charge time, because a correction landing after approval would then silently bypass the approver. And it must never read `public.verified_visit.verified_minutes`, which **deliberately does not fold corrections in** while `app.compute_visit_minutes` does — and 0050 says outright that the latter *"is the one that feeds money"* `[lane: 0050:392-397; 0045:240-247]`. **This is the easiest way for a billing build to be silently and expensively wrong, and it is invisible except on corrected visits.** It gets a comment at every call site and a pgTAP case: approve 90 minutes on a visit whose clock ledger says 95; assert the charge says 90 and that it differs from the view.

### 4.3 Corrections, reversals and the head of chain

There is no `void`. There is no `status` that moves on a record of consequence. Every correction is an **append**.

| Act | What is written |
|---|---|
| **Bill approved work** | `billable_charge` with `kind='charge'`, `supersedes_id` null |
| **Correct an amount** (rate wrong, minutes corrected) | A new `billable_charge`, `kind='charge'`, `supersedes_id` → the live head, mandatory `change_reason`; `authorization_draw` gets a `release` (positive minutes) on the old line and a `draw` (negative) on the new |
| **Should never have been billed** | A new `billable_charge`, `kind='reversal'`, `amount = 0`, `supersedes_id` → the live head, mandatory reason; a `release` draw. *(Mirrors `approved_work_segment.decision='rejected'` with zero minutes and a mandatory note.)* |
| **Rebill to a different payer** | Reversal of the old chain; a fresh charge with the new `payer_id` and `authorization_line_id`; release + draw |
| **A charge already in a closed batch** | `CAREOS_CHARGE_FROZEN`. The correction is a new charge that lands in a **later** batch. A closed batch is a record of what left the building and is never rewritten |

**The head-of-chain read, canonical and non-negotiable:**

```sql
select c.id, c.amount, c.units, c.kind
  from public.billable_charge c
 where c.segment_id = p_segment and c.tenant_id = v_tenant
   and not exists (select 1 from public.billable_charge t where t.supersedes_id = c.id)
 order by c.created_at desc, c.seq desc      -- seq, NOT id
 limit 1;
```

`seq bigint generated always as identity` is mandatory and not decorative: `now()` is the transaction timestamp, so a correction that supersedes and re-asserts inside one transaction writes rows with identical `created_at`, and a tiebreak on `gen_random_uuid()` is not a chain `[lane: 0050:189]`.

**Duplicate charges are refused by the database, not detected by a report.** `create unique index uq_billable_charge_live on public.billable_charge (segment_id, authorization_line_id) where supersedes_id is null` — one live charge per approved segment per authorisation line. Because a segment is per visit, **two shifts to the same client on the same day are two segments and never collide** — which is the split-shift defect a review found in the service-line-key designs, and which would have made ordinary Maryland RSA work unbillable. A charge lands in at most one batch, ever: `create unique index uq_billing_batch_line_charge on public.billing_batch_line (tenant_id, charge_id)`.

**Concurrency.** Every writing RPC takes a namespaced advisory lock (`careos_billing:<segment>`, `careos_auth:<client>`, `careos_billing_batch:<batch>`, hashed with `hashtextextended`), reads the head `for update`, and follows the 0023 Lane-B order: gate → sanity → existence → self-dealing refusal → advisory lock → for update → state → arithmetic → idempotency → append → projection → audit+outbox. **Idempotency is a return value, never an error** (`docs/08 §2`). Two coordinators correcting the same authorisation cannot both supersede the same antecedent: a partial unique index enforces one live head per `(tenant_id, client_id, service_type_id, payer_id, effective_from)`, and a loser surfaces `CAREOS_CONFLICT_KEEP_BOTH` with both antecedents persisted and linked (invariant 11).

**The `billing_status` projection must not bump `visit.row_version`** — it is the scheduling surface's optimistic-concurrency token, and a back-office projection consuming it manufactures keep-both conflicts for schedulers who changed nothing `[lane: 0050:689]`. pgTAP asserts `row_version` is unchanged across a charge creation.

### 4.4 Balance as a query

**There is no stored balance and no cached total anywhere in clause 1.**

- *Authorised minutes remaining* = `authorized_minutes + sum(authorization_draw.minutes_delta)` over the line. Deltas are signed; draws are negative; releases positive. The ledger cannot disagree with itself.
- *What is owed* = `sum(amount)` over head-of-chain, non-reversal charges. There is no receivable, because there are no payments — see clause 1.
- *Unbilled exposure* = the three-bucket query in §9.1, which is the headline metric and which — unlike every lane's version — can see upstream of approval.

A projection column (`visit.billing_status`) exists for the scheduling and queue surfaces, and it is legal for exactly one reason: **it is falsifiable.** `app.rebuild_billing_status(p_tenant)` recomputes it from the ledger, and pgTAP asserts the two are equal for every fixture. If the projection and the ledger ever disagree, the ledger wins. If that assertion is weakened, the projection stops being legal.

---

## 5. Security, separation of duties, and the PHI boundary

### 5.1 Permissions

Six keys, seeded **in the migration that enforces them** with per-tenant role grants alongside, so none ever ships orphaned. (ST-238 already found seven permissions in this codebase granted to nobody `[v: git log, commit 5304a42]`.)

| Key | What it opens | Ships granted to |
|---|---|---|
| `authorization.read` | Authorisations and remaining minutes | Coordinator, RN, Biller, Owner |
| `authorization.manage` | Record, confirm and correct authorisations | Coordinator, Owner |
| `billing.read` | Readiness, holds, charges, batches — **and not rates or amounts** | Biller, Coordinator, Owner |
| `billing.amounts` | Rates and dollar figures | Biller, Owner |
| `billing.manage` | Derive and correct charges; open and close batches | Biller, Owner |
| `billing.submit` | Release a batch outward | **Nobody. Deliberately.** |

**`billing.read` is split from `billing.amounts`** because a coordinator who needs to clear a hold reason should not thereby see the agency's negotiated payer rates. **`billing.submit` exists and is granted to no role**, which is how "we do not transmit" becomes a fact about the database rather than a promise in a document. **`payroll.manage` is not reused**: the payroll desk and the billing desk are different jobs even when they are the same chair.

`[requires verification by the founder — Q-E]` **Whether the agency has enough back-office staff to separate charge creation from batch release.** If it is one bookkeeper, the second signature must be the Owner, and that has to be in the first migration — retrofitting separation of duties after roles are assigned is a migration plus a retraining exercise.

### 5.2 Structural controls, not procedural ones

A convention is not a control. Four controls sit at the constraint layer, where they hold when a future writer forgets the discipline.

1. **`chk_billable_charge_no_self`** — `created_by <> caregiver_id`, and **total**, because `caregiver_id` is `not null` (the trick `approved_work_segment` uses at `[lane: 0050:156-159]`, whose comment says a nullable caregiver *"would make the self-approval CHECK below only partly total"*). You cannot bill your own work.
2. **`segment_id not null`** — you cannot bill work nobody approved, because there is no write path to the table that says they did.
3. **`chk_billable_charge_amount_is_the_product`** — an amount that is not its own multiplication is unrepresentable.
4. **Maker–checker on batch release** — enforced as an **RPC guard**, not a CHECK, because a CHECK cannot subquery and a batch spans many visits approved by many principals. `app.release_billing_batch` raises `CAREOS_SEPARATION_OF_DUTIES` when `auth.uid()` appears in the batch's set of `approved_work_segment.approved_by`, **and** a deferrable constraint trigger re-checks the set at commit. Two layers, the 0050 belt-and-braces posture.

**Plus one existing asymmetry that billing would multiply and which should be fixed before it, not with it.** `app.approve_visit_hours` requires a mandatory reason on *rejection* and requires none for a manual upward override of approved minutes `[lane: 0050:576-579, :203-204]`. Refusing to pay is documented; inflating pay is not. Today that inflates minutes; under clause 1 it inflates minutes × rate. **ST-256, one CHECK, lands in wave 1.**

### 5.3 The field-level egress table

**This is the table that makes the boundary concrete, and it is asserted by a canary, not by review.** Every ✗ is a value the ST-266 canary plants in the synthetic universe and proves absent.

| Field | Batch artifact (clause 3 only) | Outbox / queue | Audit payload | Notification | Telemetry / logs | AI prompt | Family statement (wave 4) |
|---|---|---|---|---|---|---|---|
| `client_id` (our uuid) | ✓ | ✓ | ✓ | ✓ | ✗ | ✓ (per-request handle) | ✓ |
| Client name | ✓ | ✗ | ✗ | ✗ | ✗ | ✗ | ✓ (first name only) |
| Client DOB | ✓¹ | ✗ | ✗ | ✗ | ✗ | ✗ | ✗ |
| Member identifier | ✓¹ | ✗ | ✗ | ✗ | ✗ | ✗ | ✗ |
| Service address / coordinates / distance | ✗ | ✗ | ✗ | ✗ | ✗ | ✗ | ✗ |
| Dates of service | ✓ | ✗ | ✗ | ✗ | ✗ | ✗ | ✓ |
| Service / procedure code | ✓¹ | ✗ | ✗ | ✗ | ✗ | ✓ (code only) | ✗ |
| Diagnosis, note text, any free text | ✗ | ✗ | ✗ | ✗ | ✗ | ✗ | ✗ |
| Minutes / units | ✓ | ✓ (counts) | ✓ (counts) | ✗ | ✓ (aggregate) | ✓ | ✓ |
| **Amount** | ✓ | **✗** | **✗** | **✗** | ✗ (aggregate only) | ✓ (integer cents, no identity) | ✓ |
| Authorisation reference | ✓¹ | ✗ | ✗ | ✗ | ✗ | ✗ | ✗ |
| Caregiver id / name | ✓¹ / ✗ | ✓ / ✗ | ✓ / ✗ | ✗ | ✗ | ✓ (handle) / ✗ | ✗ (default off — Q-G) |
| Trust score or band | ✗ | ✗ | ✗ | ✗ | ✗ | ✗ | ✗ |
| Content hash / opaque reference | ✓ | ✓ | ✓ | ✓ | ✓ | ✗ | ✓ |

¹ Present only if the artifact's field set, decided under clause 3 by counsel (V22), requires it. **`client.medicaid_id` does not exist as a column** — `db/migrations/0004_clients.sql:7-8` defers it to the `docs/09 §4` Vault column-crypto migration with the words *"it must never exist as a plaintext column, so it does not exist yet at all"* `[lane]`, and that migration has never been written. **Consequence, stated plainly: no artifact carrying a member identifier can be produced today at any fidelity, for a structural reason and not a scheduling one, and the Vault column-crypto work is a *security* story with its own accessor RPC, revoked column privileges and pgTAP matrix. It must be priced into the PD-2 decision, not discovered in sprint one.**

**Two rules that do not transfer from EVV and must be designed rather than inherited.** `evv_submission.response_message` is bounded at 500 characters by CHECK so *"a vendor echoing a client name back at us must not be able to turn an OPS row into an unbounded PHI sink"* `[lane: 0049:226-232]`. That bound does not scale to a remittance — inbound PHI by construction — which is one more reason remittance ingest sits behind clause 3 and, when it comes, lands as a `document` row under storage RLS with only typed ID-and-number fields projected into columns. And **an amount tied to a named client is never emitted in an outbox payload**: a deliberate tightening relative to 0050's `visit.hours.approved`, because it is the one number whose disclosure has independent value and which no subscriber needs — IDs travel, content is refetched under RLS.

**Notifications are a closed template map.** Adding `billing.authorization_low`, `billing.hold_raised` and `billing.batch_ready` means adding literals to the `v_title` CASE in `app.queue_notification`, which raises `CAREOS_BAD_TEMPLATE` on an unregistered key `[lane: 0047:1199-1252]`. *"Claim denied for Evelyn M."* is **structurally unreachable**, not merely discouraged.

### 5.4 PCI — scoped out, with the reason named

**`PCI` appears nowhere in `docs/09`** — not in §4, not in the §6 vendor register, not in the §9 control mapping `[lane, exhaustive grep]`. Accepting a card imports a second compliance regime into a product whose entire apparatus is HIPAA + COMAR, with no owner, no control mapping and no gate. **Clause 3 scopes card and ACH acceptance OUT.** "Out for now" is a complete and cheap answer; silence is not, because silence means PCI arrives the first time a well-meaning engineer adds a card field. Reopening it is a separate proposal with a register row, a BAA determination and an SAQ determination by a named person — new gate **V23**.

---

## 6. Automation: deterministic, AI, and forbidden

### 6.1 The forbidden list — this paragraph goes at the top of the E17 migrations

```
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
-- reorder; explain a gap it did not find. That is all. Every capability in this layer
-- carries `config = null`, which means no billing capability may draft an executable action
-- at all — the 0057 structural-exclusion posture, applied to money. Strip every model out
-- of this epic and the money still moves; only the sentences go missing. That is the test.
--
-- Enforced, not asserted: ai_capability_tier_human (0014) makes T2 imply requires_human;
-- trg_proposal_human_disposer (0035) refuses any disposition whose actor is not a staff row;
-- inventsNumber() and a new mutatesMoney() drop any sentence carrying a figure the injected
-- facts did not contain; and these capabilities refuse to run when their registry row is
-- absent — this layer does not degrade open.
```

### 6.2 What is deterministic (the actual backbone, and the reason this plan works)

Every item here has no model in it and would still be the right build if the AI plane were deleted.

**Charge derivation from approved hours** (`app.derive_charge`), reading head-of-chain approved segments, folding through the resolved rate, idempotent as a return value. **The readiness gate** (`app.billing_readiness`), an extension of `app.denial_risk` covering: visit completed; caregiver assigned; clock-in and clock-out present; note finalised; required signature present where `cardinality(ft.requires_signature_roles) > 0`; **credential valid across the *worked* window, not the scheduled one** (a visit scheduled Monday and worked Wednesday currently passes a check on a window care was not delivered in — the shipped function evaluates `tstzrange(scheduled_start, scheduled_end)` `[lane: 0016:838-841]`, and a billing surface asserting credential validity for a day it never checked is a compliance claim the code does not support); service type present; EVV record complete; authorisation coverage; authorisation minutes remaining; rate resolvable. **Authorisation burn-down and shortfall detection** (`app.authorization_balance`, `app.detect_authorization_shortfall` on the 0047 injectable-clock, dedupe-keyed detector pattern). **The three-bucket unbilled sweep** (§9.1). **The retro-authorisation re-evaluation sweep** — when an authorisation is backdated over visits already held, something must re-run the gate on them, or they sit held until a human happens to notice. **Batch close, canonical serialisation, hashing and idempotent replay.** **The scheduling advisory** on `/schedule` when a window exceeds remaining authorised minutes — **advisory, never blocking**, mirroring the ratified posture that geofence exceptions record and flag but never block care. A product that refuses to schedule care because a unit count ran out is a product that hurts a client to protect an invoice.

### 6.3 What AI may do — two capabilities, both T1, both shipping dark

| Key | Tier | Disposer | Input allowlist | Why it survived |
|---|---|---|---|---|
| `billing.readiness_brief` | **T1** | none — there is no act to dispose | `app.billing_features(from, to)` **only**: counts by state, counts by gap code (closed enum), aggregate minutes, aggregate cents, per-request handles. No identity, no dates of service, no free text | Direct analogue of the shipped `payroll.readiness_brief`, whose migration says outright *"the model never computes either"* `[lane: 0052:85-114]` |
| `billing.worklist_triage` | **T1** | none | Per item: handle, state enum, gap code, age in days, cents exposure, rank position | Rank is arithmetic in SQL; the model writes the per-item *why* and **may not reorder** — the parser drops any output whose order differs from the input |

**The Agency Brain gains a tool, not a capability row:** `get_billing_status` in `BRAIN_TOOLS` plus `ai_prompt_template` v2 for `brain.answer`, per DN-0052a — *"a duplicate would fork the kill switch and the budget of a live capability and leave two rows to disable in an incident."* Invariant 9 holds structurally: Brain tools already execute under the requester's Supabase client, so there is no privileged retrieval path to add.

**Four capabilities the lanes proposed are cut here, with reasons:**

- **`claim.denial_explainer`** and **`claim.appeal_draft`** — both require knowing a claim was denied. Under clause 1 the product never learns that. They would ship dead, or an engineer would add an attested-outcome row to feed them, quietly crossing a boundary the same decision deferred. Cut. If clause 3 opens, they return with the data that makes them real.
- **`billing.code_suggest`** — blocked on V18 (redistribution posture for payer documents; LOINC/SNOMED/CPT identified separately) and on a human-verified fee-schedule catalog that does not exist. Its own lane recommended cutting it, on the grounds that a home-care agency's service mix is narrow and stable and a lookup table beats a model — and the lookup table is a prerequisite for the model anyway. **Take the advice.**
- **`authorization.extract`** — reading authorisation fields off a scanned document. Genuinely high value, and the *only* revenue-cycle capability that must put PHI in a prompt. **Deferred to wave 4 at the earliest, hard-gated on V4.** When it comes it lands as `extraction_field` drafts with per-field confidence that a human confirms one at a time; extracted values may never enter an arithmetic path unconfirmed. `docs/09 §10` names prompt injection via faxes as a threat, and an authorisation PDF is exactly that vector.

**The V4 question, resolved.** The AI lane argued that handle+enum+cents prompts carry no PHI and therefore are not gated on the OpenAI BAA; the product lane put everything behind V4. **Both are partly right and the lane's own self-review says the determination belongs to counsel, not to engineering.** Ruling: the two capabilities are **built and evaluated against the synthetic Meadowbrook universe now**, and the **production flip is gated on a counsel determination — new gate V20 — rather than on V4.** V20 is a cheaper and shorter gate than V4. If counsel says no, they wait for V4 with everything else. Nothing about the build sequence changes either way. Note honestly that **dates are Safe Harbor identifiers**, which is why every allowlist above excludes them.

**Eval discipline, and a defect to fix first.** `scripts/evals/run.mjs` discovers capabilities from the `cases/` **directory listing**; `thresholds.json` lists nine capabilities and `cases/` contains five directories, so four — **including `payroll.readiness_brief`, the closest existing analogue to what we are building** — have thresholds and zero cases and are silently never run `[lane]`. **No plan may claim the narration pattern is eval-covered.** ST-255 makes the runner iterate `Object.keys(thresholds)` and fail a capability with a threshold and no cases. One line, worth doing regardless of PD-2.

---

## 7. The surfaces

### 7.1 Routes

| Route | `<h1>` | Permission | AAL | Flag | Wave |
|---|---|---|---|---|---|
| `/operations/billing` | Billing | `billing.read` | **AAL2** | `billing.readiness` | 2 |
| `/operations/billing/ready` | Ready to bill | `billing.read` (act: `billing.manage`) | **AAL2** | `billing.readiness` | 2 |
| `/operations/authorizations` | Authorisations | `authorization.read` | **AAL2** | `billing.authorizations` | 2 |
| `/office/clients/[id]/authorizations` | Authorisations (chart tab) | `authorization.read` | **AAL2** | `billing.authorizations` | 2 |
| `/operations/billing/batches` + `/[id]` | Batches · Batch | `billing.read` (close: `billing.manage`; handoff: `billing.submit`) | **AAL2** | `billing.artifacts` | 3 |
| `/settings/billing` | Billing rules | `billing.amounts` | **AAL2** | `billing.artifacts` | 3 |
| `/family/billing` + `/[id]` | Statements · Statement | family link + `financial_responsibility` consent | **AAL2** | `billing.statements` | 4 |

**AAL2 on all of them, because every one names a client.** `payroll_period` and `payroll_export` are permission-gated without AAL2 precisely because they hold no PHI; that reasoning does not transfer here and assuming it does is the single most likely serious mistake available in this build.

**No rail change.** `/operations/timesheets` is not on any rail either; billing sits under the `/operations` board as its sibling. Seven remains a ceiling and nothing has to leave it. Family gains a second rail item in wave 4.

**Every route is registered in `apps/web/e2e/support/routes.ts` in the same PR as the page**, so the executed a11y sweep walks it the day it lands.

### 7.2 The four states, and the three kinds of degraded

Every route ships `loading.tsx` mirroring its own real layout, with `aria-busy` — and never an empty state during load, because *"an empty state is a fact, not a loading frame."*

**Degraded is three different states here, and specifying only one is how this gets hand-waved:**

- **D1 · narration absent** (kill switch, budget stop, missing key, malformed completion). The sentence disappears, an honest note takes its place, **every deterministic figure still renders in full**. Until V20/V4 are green this is the *permanent* production state, so the surfaces are designed for it as the default: *"The written summary isn't available right now — every figure on this page is complete."*
- **D2 · the far side is off.** The adapter is `enabled=false`, which is the ratified ship posture. Charges still derive, batches still close, hashes still compute. **This is a state, not an error** — a skip is a return value, and rendering it red teaches operators to ignore red. *"Nothing is being sent yet. 143 charges are assembled and fingerprinted and waiting here. Nothing is lost and nothing is late on our side."*
- **D3 · the reader's session narrows the view.** Probe before claiming emptiness — an AAL1 session filtered to zero rows must never render as *"nothing to bill."* An AAL1 reader gets a whole-page stop with one action (`Verify session`); a reader missing `billing.amounts` sees counts and hold reasons with the money columns absent and a sentence saying so.

### 7.3 Copy — the closed hold-reason map

Every string here is a plain-language rendering of a deterministic gap code. **The gate returns `{code, params}` objects, and the UI maps codes to these strings** — a change forced by a review finding: the shipped `app.denial_risk` returns *composed English with runtime interpolation* (`'A required credential was not valid for the visit window: ' || v_blocker_names`) `[lane: 0016:783-847]`, which is both unmappable and the exact vector by which a client name or an authorisation number would reach a narration prompt, a notification and a log.

| Gap code | Copy | Routes to |
|---|---|---|
| `visit_not_completed` | The visit isn't finished yet. | Operations |
| `no_caregiver` | Nobody is assigned to this visit. | Scheduling |
| `clock_in_missing` / `clock_out_missing` | The clock-in is missing. / The clock-out is missing. | Exception queue |
| `note_not_final` | The visit note isn't finished. | The RN or caregiver on the visit |
| `signature_missing` | A signature the form asks for is still missing. | The signer |
| `credential_invalid_at_service` | A credential this visit needed wasn't valid on the day it was worked. | Credentials |
| `service_type_missing` | This visit doesn't say what service it was, so we can't tell what it would bill as. | Scheduling |
| `hours_not_approved` | Nobody has approved these hours yet. | Timesheets |
| `evv_incomplete` | The visit record isn't complete enough to bill from. | EVV board |
| `no_authorization` | Nothing on file authorises this service on that date. | Authorisations |
| `authorization_exhausted` | This authorisation has no time left. {used} of {authorized} hours have been used. | The coordinator |
| `no_rate` | There's no rate on file for this service and payer. | Billing rules |

**Every hold routes to the person who caused it, not to the biller.** A missing signature is an RN's task in RN language on the RN's own surface; the word "claim" never appears on a clinical screen. **The billing surface is allowed to be empty because somebody else already fixed everything, and that is the success case.** This matters because the persona is real: a Maryland RSA this size may have no dedicated biller at all — the role is the owner on a Sunday, or a service that logs in twice a month.

**Banned on every billing surface:** "compliant", "audit-ready", "guaranteed", "clean claim", any COMAR or CFR citation, any dollar figure a model produced, the word "automatically", and — enforced by an E2E DOM sweep, `no-void-control.spec.ts` — the words **Edit, Delete, Void and Overwrite** on any money control. The closest control is `Correct`, and its confirmation always names what survives.

### 7.4 The drill-down — the differentiator, made visible

One component, `<ProvenanceTrail>`, opening from any money row and printable at `/operations/billing/provenance/[kind]/[id]`. Header: **Where this number came from.** Seven rungs: the charge and its correction chain → the rate and **which ladder rung matched** → the authorisation and its balance at the moment the charge was built → the approved minutes, who approved them and when, and the rounding policy → the visit's clocked times **read from `app.compute_visit_minutes`, never the view** → the evidence, rendered as words through the existing `TrustEvidence` component with its closed vocabulary, **never a distance in metres** (D-030) → the audit chain, verified, and the day's anchor.

Three rules the trail obeys: it reads `compute_visit_minutes` (a trail reading the view disagrees with the bill on exactly the visits where somebody is already disputing something); it renders location as words and no metre value has a route into the component's props; and **it renders facts *about* clinical records, never their content** — it may say the note was finalised and signed on the 12th, and it links to the note only for a reader with clinical access. **A dollar must never be a back door into a chart.**

At batch level the trail answers the question that matters: *"Producing this batch again from the same records reproduces the same fingerprint. If it doesn't, something changed, and what changed is on the record."* A `Check this again` button re-runs the hash and reports `Unchanged` or names the difference. That is the sales demo, the surveyor answer and the reconciliation tool, and it costs one RPC.

---

## 8. Vendors and BAAs

**No vendor is required for clause 1.** Wave 2 produces no artifact; wave 3 produces an artifact a human downloads from an authenticated AAL2 session, which never leaves the building on its own. **That is a real property, and it is the reason waves 2 and 3 have no external lead time.**

The moment anything is handed to a third party, D-025's admission order binds: **a `docs/09 §6` register row with a BAA executed first, then the seam, then data. No schema seam substitutes for the register entry.**

Rows that must exist before any data flows, none of which is created by this plan:

| Vendor | Role in the PHI path | Instrument | Gate | Owner |
|---|---|---|---|---|
| **QuickBooks / Intuit** — existing row `[v: docs/09:112]` | Currently reads *"Financial (no clinical PHI); PHI-free mapping enforced."* **That becomes false the moment client-identified content flows.** Either the artifact it receives is aggregated to (payer, period) with no client at all — and then the claim is true and a canary enforces it — or it is client-identified and a BAA is launch-blocking | Rewrite required either way | Clause 3 | Salim + counsel |
| Clearinghouse or trading partner | Outbound claim content, inbound adjudication — PHI in both directions | BAA executed before any byte moves | Clause 2 + V10/V17 | Salim |
| Payment processor | Card/ACH. **Card credentials never reach Selmou AI** | BAA + a business-associate determination + an SAQ determination | **V23 — scoped out** | Founder + counsel |
| **ISAS / LTSSMaryland** — existing row `[lane: docs/09:116]` | Currently silent on money. Amend once V10/D-Q16 answer whether the same channel carries claims | State agreement | Clause 2 | Salim |

**Two register defects this work surfaces, neither of which is ours to fix silently.** `docs/09 §5` asserts *"every secret has an owner + rotation date in the vendor register"*, and the §6 register has **no owner column and no rotation column** — the rule is unsatisfiable against the table as it exists `[lane]`. And `docs/08:30` specifies an HTTP header named `X-Selmou AI-Signature`, which contains a space and is not a valid field name — a D-032 rebrand artifact `[lane]`. Both go in the ST-257 doc-delta story.

---

## 9. Testing, metrics, and what "done" means

### 9.1 The headline metric, and the blindness every lane shipped

Every lane defined "unbilled" as `approval_status='approved' AND billing_status IN ('not_ready','held')`. **By construction that cannot see a visit whose hours were never approved — which is the single largest real-world revenue leak in home care.** The metric designed to measure the leak is blind to it.

**The corrected metric is three buckets, and the first one is the important one:**

```
Work delivered and not yet billable, by age:
  A. completed visits with NO head-of-chain approved segment      ← the leak nobody was watching
  B. approved, held — by gap code                                 ← the queue
  C. ready, not yet in a closed batch                             ← the backlog
```

Bucket A is `app.sweep_unbilled_visits`, raising a `billing_hold` exception with an SLA and an escalation, on the 0047 detector pattern with an injectable clock and dedupe-key idempotency. It is the difference between a dashboard and a control.

**Still uncovered and named as such:** care delivered entirely off-schedule, with no `visit` row, produces no signal at all. The exception engine finds anomalies *in visits that exist*. That is a real gap, it is not closed by this plan, and it should not be claimed as closed.

### 9.2 What this product cannot measure, said plainly

**Days sales outstanding, denial rate, first-pass clean-claim rate, write-off rate and collection rate all require knowing what a payer did. Clause 1 ingests no remittance. Therefore Selmou AI cannot compute any of them, and any dashboard claiming to would be inventing numbers.** The vendor of record measures those; Selmou AI reports its own half — readiness rate, hold-reason distribution, time from visit end to a billable charge, time to a closed batch, export reproducibility — and says so on the screen.

**The measurement to hold the team to** is not DSO. It is: *did bucket A shrink, and did the median time from visit end to a billable charge fall?* Both are ours, both are honest, both are computable on the first day of wave 2.

### 9.3 The evidence bar

| Layer | Status today | What E17 owes |
|---|---|---|
| pgTAP | Runs green in CI | One file per migration (the 0043–0051 cadence: each shipped exactly one) |
| Vitest | Runs | A `billing.phi.test.ts` on the `visit-intelligence.phi.test.ts` model — real read paths, salted rows, asserting the prompt payload's **key set is exactly the allowlist at every level** |
| E2E web | **Authored, never executed** `[lane: apps/web/e2e/README.md]` | Twelve journeys authored. **No claim that the export boundary is proven end to end.** `payroll-close-export.spec.ts` — the only end-to-end proof that re-running an export reproduces its hash — has never run |
| a11y sweep | **Runs, and has caught real defects** | Every route in `routes.ts`; every one of the ~14 new status chips gets a `CHIP_STYLES` entry **with an icon** or the executed `status-not-colour-alone.spec.ts` fails |
| API / contract | **Not provisioned** `[lane: docs/12 §2]` | Nothing under clause 1 (no vendor). Named as a prerequisite for clause 2 |
| Load (k6) | **Not provisioned**, and already names *"end-of-month billing"* as a 3× peak target `[lane]` | Named. `app.billing_readiness` runs `assert_schedulable` per visit; a list surface needs a set-returning batch variant, specified in ST-263 |

**`docs/12 §9` is unambiguous and this plan honours it: a suite counts as coverage only once it has run green in CI; the honest line on an evidence sheet is "not run", never a blank that reads as a pass.** Either the tranche budgets standing up a live Supabase and running the existing journeys, or the evidence sheet says "not run". It may not say both.

### 9.4 The gates that must be green

Per-story: `pnpm typecheck && pnpm lint && pnpm test` · `pnpm db:test` for any schema or policy touch · the a11y sweep for any new route · `scripts/check-matrix.sh` (which verifies `append_only` against the trigger **in both directions**) · `scripts/gen-policies.sh` regenerating `db/policies.md`.

**Plus two new drift-gate rules (ST-254), because "the block is machine-enforced" is currently false:**

```bash
# Rule 4: a proposal carries no authority (docs/00 §3 preamble).
if grep -rqE 'PD-[0-9]+' supabase/migrations/ 2>/dev/null; then
  echo "DRIFT-GATE FAIL: a migration cites a PROPOSAL. Cite the ratified D-number."; fail=1
fi
# Rule 5: the billing vocabulary — including the forbidden names — requires the D-number.
```

Rule 4 must be written as an **unconditional fail on the PD namespace**, not as an existence check. A review caught the trap: PD-2 *is* present in `docs/00`, so an existence check would resolve it and pass — the exact inverse of the intent.

### 9.5 The twelve E2E journeys

`readiness-refusal` (a visit missing a service / an approval / an authorisation is held with the right gap code, and is refused if forced) · `authorization-burndown` (recording an authorisation moves a held visit to ready; exhausting one moves it back) · `provenance-drilldown` (rung 5 matches the timesheets figure on a **corrected** visit; no metre value anywhere) · `batch-close-reproducible` (close → fingerprint → **re-run reproduces it and says "unchanged" rather than erroring**) · `scrubber-fix-it` (fix in the owning surface; no duplicate control on the billing screen) · `charge-correction` (a correction appends and both rows survive; the frozen batch refuses) · `maker-checker-release` (the closer cannot release; a second principal can) · `no-void-control` (a DOM sweep for four forbidden words across every billing route — the cheapest high-value spec in the list, because it guards the invariant most likely to erode under delivery pressure) · `aal1-not-empty` (an AAL1 session never renders as "nothing to bill") · `permission-split` (`billing.read` without `billing.amounts` sees holds and no money) · `deceased-client-halt` (§10 wave 4) · `family-statement-consent` (wave 4).

---

## 10. The sequenced plan

**Epic E17 · Revenue cycle: authorisation, readiness and the export boundary.** Highest story in use is ST-253 `[v: git log, commit d8bd19a]`; this block starts at **ST-254**.

### Wave 0 — Ratification and corpus hygiene · no product code

| ST | Goal | Exit evidence | Owner |
|---|---|---|---|
| **ST-254** | The drift gate resolves `PD-[0-9]+` as an unconditional fail and fails a `create table` matching the billing vocabulary without the D-number | A test commit citing `PD-9` fails; `DRIFT-GATE PASS` on HEAD | Eng |
| **ST-255** | The eval runner iterates `thresholds.json`, not the `cases/` directory, and fails a capability with a threshold and no cases | Four currently-invisible capabilities become visibly uncovered | Eng |
| **ST-257** | The doc-delta pack: `docs/08 §6.4`, `docs/08:215`, `docs/08:30`, `docs/07:1123`, `docs/09:112`, `docs/09 §6` header (owner column), `docs/10 §2` routing, `docs/15 §2` (E17), `docs/07:1103`'s six-year comment, `docs/14:50`'s six-year line | Every conflict in §1.2 and §8 resolved in one commit | Eng, alongside the founder's entry |
| **(founder)** | The decision entry of §1.3 with all seven conditions | A D-number exists | Founder |

**Entry gate:** none. ST-254/255/257 are cheap and correct regardless of PD-2's outcome.
**Exit gate for everything below:** the D-number exists.

### Wave 1 — Spine repairs · **filed under E08/E14, not E17** · safe under every option

These are defects in shipped layers that billing merely exposes. They should ship on their own justification whether or not PD-2 is ever ratified.

| ST | Goal | Migration |
|---|---|---|
| **ST-258** | `app.schedule_visit` gains `p_service_type uuid default null` by **drop-and-recreate per D-029** (never an overload — `create or replace` with a new signature *overloads* and breaks PostgREST named-argument resolution). Plus `app.set_visit_service_type` for correction. **AC asserts on `app.build_evv_record`: `element_completeness->>'service_type' = 'true'` and `is_complete = true`** for a visit scheduled with a service type, and additionally exercises `CAREOS_EVV_INCOMPLETE` against a fixture adapter with `enabled=true` — because the disabled-adapter early return masks the raise today, so a naïve AC would pass before the story is written | 0060 |
| **ST-259** | `public.tenant.timezone` + `timezone_effective_from date`. `work_date` reads UTC for segments created before the effective date and agency time after, so **no already-locked or already-exported payroll period re-derives its hash**. AC: `app.export_payroll_period` on a pre-effective locked period returns the identical `content_sha256` before and after the migration | 0061 |
| **ST-256** | An upward manual override of approved minutes requires a reason: `chk_approved_work_segment_manual_reason` added `not valid` then validated, plus `CAREOS_REASON_REQUIRED` raised in the RPC first so a human never meets the constraint | 0062 |

**Verified today:** `app.schedule_visit(p_client, p_start, p_end, p_caregiver, p_shift, p_note)` neither accepts nor inserts `service_type_id` `[v: db/migrations/0023_scheduling_lane_b.sql:42-45]`. Consequently the 0044 `payer_kind` rung never fires in production, `service_type.billable` is unevaluable, and every real EVV record is incomplete. **No revenue-cycle story may start before ST-258.**

### Wave 2 — Authorisation and readiness · **the scope trade** · no dollars anywhere

| ST | Goal | Migration |
|---|---|---|
| **ST-260** | `payer` + `client_coverage`, and the ratified answer to which of `client.payer_type` `[v: 0004:22 — `('private','medicaid','ltc_insurance','va','other')`]` and `service_type.payer_kind` `[v: 0043:260 — `('medicaid','medicare','private','waiver','other')`]` is authoritative. These are two closed sets that **are not mutually mappable**, and a third merged superset invented in a migration is not an answer. The corpus's own position — payer is a property of the *service*, because one client can have a Medicaid PCA hour and a private-pay companion hour on the same day — should hold, and `client.payer_type` becomes a display label. **Decision entry, not an implementation detail. Gated on Q-C** | 0063 |
| **ST-261** | `service_authorization` + `_line` + `authorization_draw`, with the human-attestation CHECK: **every source except an adapter-backed feed requires `attested_by` and `attested_at`.** An agent has no `app_user` row (D-020/0035), which is what makes "no AI-confirmed authorisation" structural rather than a prompt instruction. `partial_unit_rule` has **no default** | 0064 |
| **ST-262** | `app.authorization_balance` (minutes in, minutes out) and `app.detect_authorization_shortfall`, registered in the existing exception sweep. pgTAP asserts a corrected visit consumes the corrected duration | 0064 |
| **ST-263** | `app.billing_readiness` — `app.denial_risk` drop-and-recreated, returning `{code, params}` gaps with the closed vocabulary of §7.3, `params` carrying **IDs and integers only**, credential evaluated over the **worked** window, plus a set-returning batch variant for list surfaces. Existing 0016 pgTAP assertions stay green | 0065 |
| **ST-264** | `/operations/billing`, `/operations/billing/ready`, `/operations/authorizations`, `/office/clients/[id]/authorizations` — four states each, the §7.3 copy map, routes registered, chips with icons | — |
| **ST-265** | The scheduling advisory (never a blocker) + the `billing_hold` / `authorization_shortfall` exception kinds + the three closed notification template keys | 0065 |
| **ST-266** | The billing canary: a planted authorisation reference and a planted amount appear in **none** of `audit.audit_event.payload`, `domain_event.payload`, notification payloads, queue messages, exception `evidence`, telemetry, or any AI prompt — and the canary **first asserts the value really is in the source row**, so it cannot pass by accident | — |

**Entry gate:** the D-number, ST-258, Q-C.
**Exit evidence:** pgTAP green including the access matrix (AAL1 sees zero; a nurse on the care team sees authorisations and **zero** charges; a separated principal sees zero; tenant B sees zero); the a11y sweep green on four routes; the canary green; a demoable authorisation burn-down against Meadowbrook with **no dollar sign anywhere on any screen.**

**That last clause is the demonstration, not a limitation.** Wave 2 renders hours, visits and authorised minutes and no money, which is what makes the boundary visible in the product rather than only in a document.

### Wave 3 — Rates, charges and the artifact

| ST | Goal | Migration |
|---|---|---|
| **ST-267** | The Vault column-crypto migration for sensitive columns (`docs/09 §4`): envelope encryption, column privileges revoked, audited accessor RPC. **This is a security story and should be priced as one.** Bill rates follow the `docs/07 §11` sensitive-column posture that pay rates already do | 0066 |
| **ST-268** | `billing_policy` — the 0044 ladder copied field by field, including `unique nulls not distinct` and the mandatory tenant floor raising `CAREOS_RATE_MISSING`. Seeds a **zero-rate floor per active service type**, so the error fires loudly at first use rather than an invented number quietly working | 0067 |
| **ST-269** | `billable_charge` + `visit.billing_status` + `app.derive_charge` / `app.correct_charge` / `app.reverse_charge`. **Every amount is SQL; no amount is computed in TypeScript** | 0068 |
| **ST-270** | `billing_batch` + `billing_batch_line` + `billing_adapter` + `app.open/close/release_billing_batch`. Lines frozen at close; canonical serialisation pinned by a hash-stability pgTAP test; `unchanged:true` as a **return value**; `CAREOS_ADAPTER_DISABLED` on every release attempt because every adapter is disabled by seed | 0069 |
| **ST-271** | `/operations/billing/batches` + `/[id]` + `/settings/billing` + `<ProvenanceTrail>` | — |
| **ST-272** | `app.billing_features` + the two AI capability rows + prompts, all `enabled=false`, `config = null`, with populated eval case directories | 0070 |

**Entry gate:** wave 2 exit + **Q-A, Q-D and Q-E answered** — all three are founder phone calls with zero external lead time, and all three change schema on an append-only ledger.
**Exit evidence:** pgTAP including the rounding-boundary probes, the correction-folding assertion, and the artifact field-set assertion (the artifact carries **exactly** the declared fields and nothing beyond); the batch-reproducibility E2E; the canary extended to a planted amount.

### Wave 4 — Private pay, and the cases nobody designed

**Order is conditional on Q-A.** If the agency's book is substantially private pay, this wave moves ahead of wave 3's claim half — an invoice artifact needs no Maryland answer, no clearinghouse and no BAA beyond what exists.

| ST | Goal |
|---|---|
| **ST-273** | `consent.kind` widened (expand-only) to add `financial_responsibility`. Verified today: the CHECK is a **single value**, `check (kind in ('family_portal'))` `[v: 0012:70]`. `consent.scope` gains `'billing'` |
| **ST-274** | A responsible-party / payer-of-record entity distinct from the client, with an append-only, revocable authority record and `authority_kind`. **No third party may be named on a statement without one.** There is no POA or guardian entity anywhere in the schema today; billing a third party for an elderly client's care without a durable audited authority record is an elder-financial-abuse exposure the product would be *creating*. Gated on **V24** |
| **ST-275** | **Client status widened to include `deceased`** — verified today: `status` is `('inquiry','pending_admission','active','on_hold','discharged')` `[v: 0004:17]`, and `deceased`/`death`/`died` appear **nowhere** in the migrations or in `apps/web/src` `[lane, grep]`. In elderly home care this is routine, not an edge case, and it breaks four things at once: authorisations must terminate at the date; visits after it are not billable; POA authority terminates at death and a personal representative's is a different instrument; and any future stored payment method must **hard-stop**. `[requires verification by compliance counsel — V25]` on estate billing authority |
| **ST-276** | The statement artifact (production only, no collection) + `/family/billing` in all four locales with RTL-correct layout and `<bdi>`-isolated amounts. **The i18n scope is real: D-033 fixes the corpus at 280 keys covering caregiver- and family-facing surfaces plus sign-in — the admin app is English in every locale** `[v: docs/00 §3, D-033]`, so §7.3's admin copy is hardcoded English and this wave's family copy is fully translated |
| **ST-277** | The dispute record: a hold-while-disputed state, an SLA, and a path from a phone call to a ledger row. For private-pay elderly care this is weekly, not exceptional, and no lane designed it |

**Not scheduled, and not costed:** transmission, remittance, payment, AR, collections, dunning, refunds, sliding-scale policy, coordination of benefits. Those are clause 2 and clause 3, and they return with their own trade.

### Wave 5 — Cutover, which `docs/14` put out of scope and nobody noticed

`docs/14:19` classifies the migration sources and ends: *"admin/financial (retention-only, mostly out of structured scope)"* `[v]`. And `docs/14:48` M2 is a **two-week parallel run** where *"New work happens **in Selmou AI only**"* `[v]`.

**Neither of those was written with a billing layer in mind, and together they leave three unanswered questions.** On go-live the agency has an open receivable position somewhere else — clause 1 records no receivable, so there is nothing to import, which is a *feature*, but it means the unbilled metric counts nothing before cutover and somebody must know that. During the parallel run, what bills, and which system owns a claim spanning the boundary? And authorisations already partly consumed elsewhere need an opening draw. **ST-278 is a named story: the billing cutover position — what it is, who states it, and what it explicitly does not import.** Importing an opening balance would be admitting unverifiable financial assertions as row 1 of an append-only ledger, which is the hardest thing in this architecture to undo.

### Critical path

```
D-number → ST-258 (service type) → ST-260 (payer) → ST-261 (authorisation)
                                                   → ST-262 (balance) → ST-263 (readiness gate)
                                                                       → ST-264/265 (surfaces)
```

**Everything on that path is buildable with zero external answers.** ST-258 is the only hard technical prerequisite and it is a shipped-layer defect that should land regardless.

### What ships dark, behind which flag

`billing.readiness` · `billing.authorizations` (wave 2) · `billing.artifacts` (wave 3) · `billing.statements` (wave 4). All seeded disabled with a stated reason on the 0057 idiom. Gating is **server-side**: a dark surface renders nothing — not a teaser, not a disabled button, not an onboarding mention. There is no "Billing (coming soon)" anywhere.

---

## 11. The gate register

| Gate | Question | Owner | Blocks | How it closes |
|---|---|---|---|---|
| **PD-2 → D-0nn** | The §1.3 entry | **Founder** | All of E17 | Ratify or reject, with all seven conditions |
| **V4** | OpenAI BAA + Safety-Retention `[v: docs/00 §4]` | Salim | `authorization.extract` only (deferred) | Executed and registered |
| **V10 / D-Q16** | ISAS onboarding contact; integration modality | Salim + founder | Clause 2. **Not waves 1–3** | The onboarding contact answers |
| **V11** | HIPAA risk analysis v1 | Compliance advisor | Pilot | Filed |
| **V12** | Counsel review: BAA set, consent templates | Founder + counsel | Clause 3, ST-274 | Reviewed |
| **V13 → widened** | **docs/01–05** located or reconstructed, not just docs/02 | Founder + compliance advisor | Any regulatory framing; the honesty of PD-2's own rationale; FR-AI-070's citability | Condition 2 of the entry |
| **V14** | Retention conflict unruled | Compliance counsel | Any retention behaviour on any E17 table. **All ship with retention unimplemented** | Counsel rules |
| **V16** | Any licence beyond the RSA | Founder | Whether the dormant `service_type.payer_kind='medicare'` is dead scope or a lane | Founder answers |
| **V17** | Maryland ISAS open vs closed | Salim + founder | Clause 2 live submission | Already does not block design (D-026) |
| **V18** | Copyright / redistribution posture for payer documents; LOINC/SNOMED/CPT identified separately `[v: docs/00 §4]` | Counsel | **Any code catalog, fee schedule, modifier list or filing window** | Counsel rules |
| **V20 · new** | Does a prompt payload of per-request handles, gap-code enums and integer cents constitute PHI? | **Compliance counsel** | The production flip of the two T1 capabilities. Cheaper and shorter than V4 | Determination recorded as a decision entry |
| **V21 · new** | Do financial and claims records carry a retention clock distinct from the clinical record? Is one fixed contractually by the provider agreement independent of V14? | **Compliance counsel** | Marking any billing feature compliance-complete | Counsel rules |
| **V22 · new** | Are billing records part of the HIPAA designated record set, and what accounting-of-disclosures obligations attach? | **Compliance counsel** | What a client access request and a discharge packet must contain, and the artifact's field set. **Answer before the artifact shape freezes — retrofitting a record-set boundary into an append-only ledger is expensive** | Counsel rules |
| **V23 · new** | Is card / ACH acceptance in scope? Who owns PCI? | **Founder + counsel** | Any collection feature. **Currently scoped OUT** | Founder scopes it explicitly |
| **V24 · new** | What authority record is required before billing a third party for an elderly client's care (POA, guardian, responsible party)? | **Counsel** | ST-274, and therefore any statement naming a third party | Counsel specifies |
| **V25 · new** | Estate billing authority and consent posture after a client's death | **Counsel** | ST-275's completeness | Counsel specifies |

### Founder questions with zero external lead time — answer these this week

| # | Question | Decides |
|---|---|---|
| **Q-A** | Is the book substantially private-pay, Medicaid FFS, MCO, LTC insurance, VA, or mixed — roughly in what proportions? | **Whether wave 4 precedes wave 3.** These are different products |
| **Q-B** | Does the agency bill Medicaid directly today, through a service, or through the incumbent? Where does the claim originate? | Clause 2's shape. Under "ISAS originates" there is no claim table to build at all, and the product is authorisation + reconciliation + denial triage |
| **Q-C** | Which payer vocabulary is authoritative for a charge, and what maps `ltc_insurance`/`va` and `medicare`/`waiver`? | ST-260, and therefore the critical path |
| **Q-D** | Does the book include **shared or group shifts** — one caregiver, two clients, billing derived from a ratio? | **The billing unit itself.** `public.visit` is one caregiver to one client (D-023). If group shifts occur, `billable_charge` keyed on a per-visit segment is wrong at the grain, and it is an append-only table |
| **Q-E** | One bookkeeper, or two? | ST-270's maker–checker. If one, the second signature is the Owner and that is in the first migration |
| **Q-F** | How does the agency bill **today**, step by step? | Nobody asked. It is the baseline against which every "hours saved" claim is measured, and there is no current-state process map anywhere |
| **Q-G** | Does a caregiver's name appear on a family statement? | Workforce PII travelling to a third party. **Default off** |

**Q-A, Q-D and Q-E are phone calls, and all three change schema on an append-only ledger. Sequencing past them is the most expensive thing this plan could do.**

---

## 12. Risks, one-way doors, and the honest failure modes

### 12.1 One-way doors, named because a door you named is a door you can choose

1. **The money representation.** `numeric(12,2)` plus a decimal-string wire contract. Re-typing a money column on an append-only ledger means rewriting immutable rows, which changes every content hash ever taken. **Ratify it explicitly (§4.2); do not default into it.**
2. **The billing grain — a per-visit approved segment.** If shared shifts exist (Q-D), the correction is a new table plus a live-ledger migration. **Cheap to ask now; expensive to discover in wave 4.**
3. **The artifact's canonical field order.** Once a hash is taken over an order, changing it invalidates every historical hash. ST-259's timezone finding is the first instance of this biting and will not be the last.
4. **Publishing the readiness promise.** *"We will not let you bill for a visit we cannot prove"* is very hard to walk back. It is also why §3.2 rejects a rule registry that could ship with zero active rules.
5. **A chart of accounts** — deferred, and if clause 3 ever opens, a closed account CHECK is trivially widened and impossible to narrow once postings exist.
6. **Storing a member identifier.** Once the Vault column exists and holds real values it is in every backup, every PITR window and every restore rehearsal forever.
7. **Family MFA** (wave 4). If it drives significant drop-off you cannot un-require it without a PHI decision.
8. **Merchant of record and trading-partner enrolment** — both out of scope under clause 1, both genuinely hard to reverse, both correctly identified by the vendor lane.

### 12.2 The risk register

| # | Risk | Likelihood | Cost if it lands |
|---|---|---|---|
| 1 | Three incompatible schemas from three lanes, one gets built | **Eliminated by §4** — but only if the plan is followed rather than the lane documents | Rewriting an append-only financial ledger |
| 2 | Shared shifts exist and the grain is wrong | Unknown, which *is* the problem | New table + live-ledger migration + every screen's row shape |
| 3 | Bucket A — work never approved — stays invisible | **Was near-certain; fixed in §9.1** | The exact leak the product exists to stop, invisible to its own dashboard |
| 4 | A migration lands citing "PD-2" and CI passes | **Was medium; fixed by ST-254** | Low if caught; but the "machine-enforced" claim was false until the regex changed |
| 5 | An evidence sheet reads green on E2E specs that never ran | Medium | An acceptance tranche signed on a plan — explicitly what `docs/12 §9` forbids |
| 6 | Vault column-crypto discovered in sprint 1 rather than priced | High — four lanes named it, no lane scheduled it | A security story's cost absorbed as a billing sprint's slip. **ST-267 schedules it** |
| 7 | The founder ratifies one boundary; an engineer builds the other, because `docs/08 §6.4` still says the opposite | Medium-high | Cheap to prevent (one commit — Condition 4); expensive to discover |
| 8 | Boundary creep — "we already have charges, let's post the payments" | Medium, and it is a five-minute conversation | The non-goal ends. Mitigated structurally by the concept-level refusal and drift-gate Rule 5 |
| 9 | A deceased client's record keeps consuming authorisation, or a future stored card is charged | Low probability, catastrophic | **Was unguarded and unnamed by all six lanes. ST-275 guards it** |
| 10 | The agency's real bottleneck is collections and clause 1 built the wrong half | Unknown until Q-A | Two waves spent on the less valuable half. **Answer Q-A this week** |

### 12.3 Effort honesty

Ten tables, eleven migrations (0060–0070), seven surfaces, twelve E2E journeys, one security story, one AI tranche. **Nobody on this team has shipped a billing layer in this codebase.** Story counts are real; durations are guesses and should be treated as such. The one estimate worth stating: **wave 2 is buildable with zero external answers and it contains the whole scope trade.**

### 12.4 Statements the plan deliberately does not make

The following were asserted somewhere in the input designs, are not sourced, and appear nowhere in this plan as fact: an 11.8% first-pass denial rate and a $25–181 rework cost (present in `docs/16` with an attribution, but never promoted through `app.publish_authority`, and nobody here has checked them against the named publications — **check or label before they become a founder's business case**); any X12 transaction semantic; any adjustment reason code as an example in shipped copy; any filing window in days; that duplicate claims are a False Claims Act exposure; that the agency holds an NPI; whether a diagnosis is a required element on the applicable Maryland transaction; whether any named clearinghouse or processor executes a BAA; whether any card posture is SAQ-A; and the six-year retention figure asserted in three places in the corpus against a gate that records the question as unruled.

**Each of those is a line in a verification worklist with a named owner, not a sentence in a plan.**

---

## 13. How this wins

### 13.1 The claim we can defend

> **Every number on a Selmou AI bill opens, in one click, into the arithmetic and the evidence that produced it — down to the clock-in a caregiver tapped on a porch, and the fingerprint of the hash-chained audit ledger that has held it since.**

That is provable today, from data that already exists, against a shipped append-only clock ledger, a shipped hash-chained audit chain with daily anchors, a shipped deterministic trust assessment, and a shipped content-hash export pattern. No named incumbent — AlayaCare, WellSky, AxisCare, Axxess, HHAeXchange — makes that claim, because none of them has an append-only spine to make it from.

And its operational form, which is the sentence the founder should use:

> **Selmou AI will not produce a bill for a visit it cannot prove. When it refuses, it names which of the six things is missing — the clock, the note, the signature, the credential, the authorisation, or the approval — and routes it to the person who can fix it.**

### 13.2 Claims we are explicitly not making

**We do not claim we reduce denials.** Denials are dominated by authorisation, eligibility and coding; we have no eligibility check and no code set, and under clause 1 we never learn a claim was denied. **We do not claim we get anyone paid** — clause 1 produces an artifact, and saying otherwise would be selling the thing we deliberately did not build. **We do not claim compliance with anything**, because V11, V12, V13, V14, V18 and five new gates are open and the product's own central billing guardrail, FR-AI-070, exists in this repository only as a paraphrase of an absent document. **We do not claim any suite is coverage until it has run green in CI.** **And we do not claim a hours-saved number**, because nobody has yet asked how the agency bills today (Q-F).

### 13.3 The one thing worth saying out loud to the founder

Four of six independent designs converged, without coordination, on the same reframe: **PD-2's posture question, the Maryland claims path, and the open-vs-closed EVV model all reduce to the value of one adapter column and one register row.** That convergence is the strongest signal in the whole exercise, and it is why a decision that has sat for fifteen days can be made this week.

**The founder is not being asked to choose an architecture. They are being asked one question: does the record of what care was authorised, verified, and is owed for live in Selmou AI?**

If the answer is yes, wave 2 starts on Monday, needs nothing from Maryland, nothing from a vendor, nothing from counsel and nothing from OpenAI — and delivers the one thing this product is uniquely positioned to deliver: an agency that finds out a visit will not be paid for *before it schedules it*, instead of sixty days after it delivered it.