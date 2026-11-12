# Completeness critique — what the six lanes missed

**Evidence labels:** `[verified]` = I read it in this repo this session, cited to file:line · `[cross-lane]` = a contradiction I found by reading two lanes against each other · `[assessment]` = my judgement.

---

## 0. The one thing to fix before anything else

Three lanes designed the same objects three incompatible ways, and no lane read another lane's DDL. `[cross-lane]`

| | DB lane | API lane | PM lane |
|---|---|---|---|
| The charge | `public.charge` [AO] | `billing_record` [AO] → `billing_line` (**mutable**, `no_delete`) | `billable_charge` [AO] |
| Money type | `bigint` minor units + `currency char(3)` | `numeric(12,2)` | `numeric(12,2)` |
| Posting/AR | `billing_posting` double-entry, 5-account chart | none; `remittance_line` with a generated variance | **explicitly forbidden by name** |
| Auth consumption | `authorization_draw` [AO] signed-delta ledger | derived sum over `billing_line` | derived from `approved_work_segment` minutes |
| Auth units | `int` + `unit_grain` on a **line** table | `numeric(12,2)` + `unit_basis` on the header | `int` + `unit_grain` on the header |
| Batch/artifact | `billing_artifact` (OPS header) + `_line` (PHI) | `billing_batch` + `billing_export` | `claim_batch` / `invoice_batch` (both PHI) |

This is not a naming exercise a synthesizer can smooth over. **The money type is a one-way door** — re-typing a column on an append-only ledger means rewriting immutable rows, which changes every content hash that was ever taken. Only the DB lane discussed it, correctly noting it amends the binding `docs/07 §1.2` convention, and its own story map has no story for that decision. The plan must pick one model and one money type in the ratification entry, before story ST-whatever exists.

**And the two boundaries directly contradict.** PM clause 1's refusal is grep-checkable *on table names*: *"no `payment`, `remittance`, `adjustment` or `write_off` table may exist."* The DB lane's `billing_posting.reason` CHECK includes `'payment'`, `'refund'`, `'write_off'` and `'contractual_adjustment'` as **enum values on one table** — which satisfies the letter of the refusal and defeats its purpose. Whoever writes the plan must decide whether clause 1 forbids tables or forbids *concepts* (cash, AR aging, payments). Saying "no payment table" while shipping a `cash` account is the kind of thing that reads as bad faith in a review six months from now.

---

## 1. Seams — where a hand-off has no owner

**`app.denial_risk` is claimed by three lanes with three futures.** PM ST-266/273 extends it. API §3.1 keeps it as a "visit-level probe" and builds a **separate** versioned `billing_rule` engine beside it. AI §6.2 says "extend it — do not write a new one." If two gates ship, two readiness answers can disagree, which is strictly worse than either alone. Pick one. `[cross-lane]`

**Three surfaces depend on a fix that lives only inside an adversarial review.** The UX copy map (§3.6), the AI capability allowlists, and the API `billing_rule.detail_template` all assume `app.denial_risk` returns `{code, params}` gap objects. It returns composed English with runtime interpolation. Only the PM lane's review caught it and specified the fix. **If that fix is dropped in synthesis, three lanes' designs become unimplementable simultaneously.** `[cross-lane]`

**The payer vocabulary has four candidate answers and no owner.** PM Q-C defers to founder+eng. DB §1.1 proposes adopting the service-side set and demoting `client.payer_type` to a display label — a change to an applied table with no story. API §1.5 invents a **third**, merged superset that silently drops `medicare` (which V16 has not resolved). Vendor lane defers. `[cross-lane]`

**Nobody owns the doc deltas.** All six lanes found the same conflicts — `docs/08 §6.4` ("Selmou AI bills, QBO books"), `docs/08:215`, `docs/07:1123`, `docs/09:112`, the broken `X-Selmou AI-Signature` header, the `spec-drift-gate.sh` regex, the register's missing owner column. Every lane says "someone must write these." PM's ST-260/261 are *founder* acts. **There is no engineering story for the doc-delta work, and it is a real half-day with a real risk of being skipped.**

**The AI lane and the PM lane disagree about the single most consequential sequencing fact in the AI plane.** AI §5 argues four capabilities carry no PHI and therefore ship **before** V4. PM ST-282 puts every AI capability behind V4. Both are defensible; nobody resolved it, and the AI lane's conclusion paragraph ("V4 gates one revenue-cycle AI capability. It does not gate the lane.") will be quoted without its own self-review caveat. `[cross-lane]`

**Family MFA is a load-bearing assumption nobody priced.** UX flags AAL2 on `/family/*` as a founder decision with a real cost. The vendor lane's D1 notification design and PM's ST-285 both assume the family portal works. If families won't enrol in MFA, ST-285 dies and PM §3.5's "genuinely differentiated" claim goes with it. `[cross-lane]`

---

## 2. Missing lanes entirely

### 2.1 Data migration of existing AR — **nobody, and the corpus put it out of scope**

`[verified]` `docs/14_CareOS_Data_Migration_and_Cutover_Plan.md:22` classifies the sources as *"…admin/financial (retention-only, mostly out of structured scope)."* So the corpus's only migration plan has already declared financial data out of structured scope, and **no lane noticed.**

Concrete consequences nobody designed:
- On go-live the agency has an open AR balance somewhere else. If Selmou AI carries no opening balance, the aging report is wrong from day one and PM's headline "unbilled approved visits" counts nothing pre-cutover. If it does carry one, that is an import of unverifiable financial assertions as row 1 of an append-only ledger — the hardest thing in this architecture to undo.
- `[verified]` `docs/14:48` M2 is a **two-week parallel run** where "new work happens in Selmou AI only." Nobody said what bills during it, or which system owns a claim that spans the boundary.
- Half-billed periods, in-flight claims, and authorisations already partly consumed elsewhere all need an opening position. Nobody specified one.

**This is a missing lane, not a missing story.**

### 2.2 A client dying mid-cycle — **nobody, and it is the sharpest gap in the dossier**

`[verified]` `db/migrations/0004_clients.sql:17` — `status` CHECK is `('inquiry','pending_admission','active','on_hold','discharged')`. There is no `deceased` value. `grep -rn "deceased\|death\|died"` across `db/migrations/*.sql` and `apps/web/src` returns **nothing**.

In elderly home care this is routine, not an edge case, and it breaks four things at once:
- Visits already delivered stay billable; the authorisation terminates at the date of death; a visit after it does not. Nothing terminates an authorisation on that event.
- The private-pay payer becomes an estate. POA authority **terminates at death**; a personal representative's authority is a different instrument. The responsible-party entity doesn't exist at all in any lane's shipped design.
- **The auto-pay design (UX §4.6) would keep charging a stored card after the account holder's death.** That is precisely the elder-financial-harm case two lanes worried about in the abstract and neither guarded in the concrete.
- Retention clocks key on discharge (`docs/00 §4` V14; `0019_comar_fidelity.sql:45`). Death is a discharge reason nobody modelled, and the family portal's consent posture after death is unspecified — which is the one moment a grieving family will open it.

Minimum fix: widen the `client.status` CHECK (expand-only), a hard auto-pay stop on that state, an authorisation terminate-on-date rule, and a counsel question about estate billing authority.

### 2.3 The other absent disciplines

- **Testing at the right layer.** `[verified]` `docs/12 §2`: the API/contract layer is **"Not provisioned"** — and it is exactly where "recorded-fixture contract tests per integration (ISAS payloads, Twilio, Checkr, QBO, DocuSign)" lives. E2E web is **"Authored, never executed."** Load (k6) is **"Not provisioned"**, and that same row already names *"end-of-month billing"* as a 3×-peak target. Every lane cites these individually; **nobody costed standing the layers up.** The DB lane's 5 pgTAP files will run; the UX lane's 12 E2E specs will not. They must not appear on the same evidence line.
- **Cost modelling.** `[verified]` `docs/16:22` and `:258` give a worked unit-economics model for the AI plane ($130–300/mo; under $1/client/mo; 3–10% of revenue). No lane produced the equivalent for revenue cycle. The vendor lane correctly refuses to invent vendor numbers, but nobody converted that refusal into "here are the five quotes to obtain, by whom, by when."
- **Support and dispute handling.** No dispute record, no hold-while-disputed state, no SLA, no path from a phone call to a ledger row. UX has `billing.question.body` ("call the office") plus an unratified policy commitment. For private-pay elderly care this is weekly, not exceptional.
- **Bad debt / collections posture.** The DB lane has a `bad_debt` account with no policy behind it. Does the agency use collections? At what age? Does anyone pursue an estate? That founder/values answer decides dunning cadence, statement tone, whether the 90+ aging bucket even renders, and whether `bad_debt` is a real lane or dead schema.
- **Refunds.** `reason='refund'` exists on the posting ledger; the *flow* does not — who authorises, what the maker-checker is, what happens when the processor token has expired or the payer has died.
- **Statements vs invoices.** PM ST-285 and UX S19 conflate them. An invoice demands a charge set; a statement summarises an account including prior balance and payments. Different postures, different copy. The UX screen renders one number and calls it both.
- **Sliding scale / hardship.** A reduced rate is either a `client`-rung rate policy or a contractual adjustment — two different records for the same act. Nobody chose.
- **Coordination of benefits.** The DB lane has `client_coverage.cob_order` and `CAREOS_COVERAGE_AMBIGUOUS`, and no COB *rules*. Auto-billing a secondary after the primary adjudicates requires remittance ingest, which PM clause 1 forbids. **Under the recommended boundary `cob_order` is a column that can never do anything.** Cut it or say the boundary can't support it.
- **Retro-authorisations.** A payer issues an authorisation backdated over visits already held. The append-only record handles it; **nothing re-evaluates the held visits.** They stay held until a human notices. That sweep is unspecified.
- **Payer contract / rate changes mid-period.** The charge snapshots its rate (after the DB review's fix). The *operational* act — a rate effective Jan 1 with unbilled December visits and exported January ones — has no design: what re-prices, what doesn't, who is told.
- **The second agency.** Every design is for American Care Team. `payer`, `rate_policy`, `billing_rule`, `billing_adapter` are all tenant-scoped (right), but there is no payer-setup, rate-entry, or adapter-posture onboarding surface in any lane. A billing product without tenant onboarding for its own config is a single-customer deployment.
- **The as-is process.** No lane asked how American Care Team bills *today*. PM Q-B asks it as a blocker, not as the baseline against which every "hours saved" claim is measured. There is no current-state process map anywhere in the dossier.

---

## 3. The unbilled-visit problem — measured, not solved

It has partial owners (PM §6.1 headline metric; AI §6.7 `app.sweep_unbilled_visits`; UX S1 tile 1; DB's `idx_visit_billing_pending`). The loop is open in three places, and the first one is the important one:

1. **Nothing detects a visit whose hours were never approved.** The whole chain is gated on `approved_work_segment`. PM's headline metric is defined as `approval_status='approved' AND billing_status IN ('not_ready','held')` — **by construction it cannot see a visit that never got approved.** That is the single largest real-world leak in home care, and the metric designed to measure it is blind to it.
2. **Nothing detects care delivered off-schedule.** A shift covered by phone with no `visit` row produces no signal at all. The exception engine finds anomalies *in visits that exist*.
3. **Nothing closes the loop after a sweep fires.** AI §6.7 raises a hold. No disposition, no SLA, no escalation, no filing-deadline clock on the hold itself. The corpus already has an obligation engine with live-uniqueness (`0009_cadence.sql`, `uq_obligation_live_client`) that nobody proposed reusing for exactly this.

**Say this plainly in the plan.** The detection is designed for a pipeline that started and stalled, and undesigned for the two cases where the pipeline never started.

---

## 4. One-way doors nobody named

The vendor lane named four (merchant of record, becoming the book of record, storing a member identifier, trading-partner enrolment) — good, and the only lane that did. Unnamed:

1. **The money type.** See §0. The hardest door in the design.
2. **The chart of accounts.** A closed five-account CHECK is trivially widened and impossible to narrow once postings exist.
3. **The billing unit (visit vs shared shift).** PM Q-D and DB both name it as a *question*; neither names it as a **door**. `billable_charge` keyed on `visit_id` on an [AO] table cannot be re-grained without a new table plus a live-ledger migration. The API review found the adjacent bug — two shifts to the same client on the same day collide on `service_line_key` — which is the same door already ajar.
4. **The artifact's canonical field order.** Once a hash is taken over an order, changing it invalidates every historical hash. ST-264's timezone finding is the first instance of this biting; it will not be the last.
5. **Publishing the readiness promise.** "We will not let you bill for a visit we cannot prove" is very hard to walk back to "except that the scrubber ships with zero active rules."
6. **Family MFA.** If it drives 40% drop-off you cannot un-require it without a PHI decision.

---

## 5. Grading against the founder's own words

**Seamless — C.** The design *is* seams: four hand-offs, each with a human gate, plus a deliberate refusal to transmit. That is right for safety and it is not what the word means. Genuinely seamless: derivation from approved hours, idempotent replay. Not: the biller leaves the product to clear every hold; under option (a) they re-key into a second system; nothing recovers a visit whose hours were never approved. Tell the founder "seamless *within* the boundary, deliberately manual *across* it" instead of using their word back at them.

**Automated — B−.** AI §6 (the no-model backbone) is the strongest single section in the dossier. But the two biggest manual costs — chasing what never got approved, and working denials — are respectively undesigned and out of scope under the recommended boundary.

**Safe — A−.** The best part of all six designs. `segment_id NOT NULL`, `chk_charge_no_self`, `trg_proposal_human_disposer`, the closed template map, `config = null` on every AI capability — structural, grep-checkable controls, not conventions. Deductions: the fail-open scrubber; the AI-extracted-authorisation CHECK hole (`source='document'` bypasses the human attester); the deceased-client auto-pay path; and a 2am containment step that requires a superuser psql session on the one row governing PHI egress.

**Highly secure — B+.** RLS/AAL2 discipline is right where specified. Two real holes nobody closed: **PCI has no owner** (named by three lanes, resolved by none — and the vendor lane's architecture is *designed to* an SAQ-A determination that hasn't been made), and the Vault column-crypto migration that `client.medicaid_id` depends on has never been written and is priced by nobody as the security story it is.

**Easy for clients to get paid — D.** This is where the combined design is weakest against the actual ask. **Under the recommended boundary the product does not get anyone paid — it produces a file.** Private-pay collection is the one lane blocked on nothing external, and it is the *last* wave in the story map, behind consent work, responsible-party work, and an unmade family-MFA decision. If the founder's sentence means what it says, **the wave ordering is backwards**, and PM Q-A (payer mix) should be answered this week because it is the question that decides it.

**Highly scalable — C+.** Per-tenant scale is fine. Gaps: no load work at the layer `docs/12 §2` already names as the peak; `app.denial_risk` runs `assert_schedulable` per visit on a list surface; and no second-tenant onboarding path for payers, rates, rules or adapters.

**Compliant — B, with an asterisk.** The refusal to cite from memory is genuinely excellent and rare. But "compliant" cannot be claimed while V13 (docs/01–05 missing), V14 (retention unruled), V12, V18 and V11 are open, and while the product's central billing fraud control (FR-AI-070) exists only as a paraphrase of a document that isn't in the repository. The founder deliverable is a **gate list with owners and dates**, not a compliance claim.

**Over-built:** a five-account double-entry subledger before a single charge exists; nine permission keys for an agency that may have one bookkeeper; four independent uniqueness/hash layers; a five-value adapter mode enum where four values are unreachable; 21 new status chips; `cob_order` (unusable under clause 1); `billing.code_suggest` (its own lane recommends cutting it — take the advice); `claim.denial_explainer` and `claim.appeal_draft` (the PM review already told you to delete them).

**Under-built:** the fix-it paths (UX Case B's button cannot work until Lane 1's prerequisite lands), upstream leak detection, death, disputes, and the opening-balance migration.

---

## 6. Fabricated confidence still standing in the dossier

1. **`11.8% first-pass denial rate` / `$25–181 rework per denial`.** `[verified]` present at `docs/16` §2.7 B1, attributed to "Experian State of Claims 2025; aptarro.com" and "vertexsystems.com". **The citation is in the corpus; the corpus is not a source.** Nobody here has checked those figures against the named publications and they were never promoted through `app.publish_authority`. The PM lane proposes them as the founder's business case. Label them or check them.
2. **X12 semantics as settled fact** — "999 accept ⇒ the far side has the file", "277CA accept ⇒ adjudication-eligible", the 837P/837I split, and **`CO-45` and `"The window for this payer is 90 days"` written into shipped UI copy**, three lines from a correct statement that no filing default may be seeded. That `90 days` string is the most dangerous line in the dossier — it is exactly the shape of thing that gets copied into a seed.
3. **"Duplicate claims are a False Claims Act exposure"** — a legal conclusion from memory, written into a proposed migration header (API lane) and repeated in AI §6.2.
4. **"Agency NPI/TIN"** on the vendor lane's claim allowlist — assumes the agency holds an NPI.
5. **"Diagnosis is ✗ on a personal-care claim"** — flagged as requiring verification, then entered in the field matrix anyway. A field-level allowlist is a thing people build from.
6. **The 6-year retention figure, asserted in three places.** `[verified]` `docs/14:50` ("within 6-yr retention"), `docs/07:1103` (`-- 6-year COMAR default`), and the compliance skill — all against V14, which records the conflict as **unruled**, and against `db/migrations/0019_comar_fidelity.sql:45`, which says so in code. Every lane correctly refused to inherit it; **nobody proposed fixing the three places that assert it.** That is a doc delta with an owner.
7. **SAQ-A** — correctly labelled `[assessment]` by the vendor lane, and then designed to. If the determination differs, the architecture is wrong, not just the label.
8. **"General processors have historically not offered a BAA"** — correctly labelled, load-bearing for the option-(b) cost estimate, must not survive unlabelled into a plan.
9. **"These four capabilities carry no PHI"** — an engineering judgement the AI lane's self-review labels honestly and its conclusion paragraph does not.
10. **Effort estimates** — "6–8 migrations", "fourteen tables, actually", "days not weeks". No one here has shipped a billing layer in this codebase. These are guesses wearing story IDs.

---

## 7. Honest risk register

| # | Risk | Likelihood | Cost if it lands |
|---|---|---|---|
| 1 | The plan carries three incompatible schemas and one gets built | Near-certain without a forcing decision | Rewrite of an append-only financial ledger — the most expensive migration class in this codebase |
| 2 | `billable_charge` keyed on `visit_id`; the agency runs shared shifts | Unknown — which *is* the problem; one phone call resolves it | New table + live-ledger migration + every screen's row shape |
| 3 | A visit whose hours were never approved is never billed, and the headline metric can't see it | High — it is the design's default behaviour | The exact leak the product exists to stop, invisible to its own dashboard |
| 4 | The scrubber ships with zero active rules and passes everything | Medium-high (rules ship `active=false`; the floor check exists only inside a review) | The product's central promise is false on day one, silently |
| 5 | A deceased client's stored card is auto-charged | Low probability | Catastrophic — ends credibility with the agency, plausible regulatory complaint. Currently unguarded and unnamed by all six lanes |
| 6 | A migration lands citing "PD-2" and CI passes | Medium (`spec-drift-gate.sh` resolves only `D-[0-9]{3}`) | Low if caught; but the plan's "machine-enforced" claim is false until the regex changes |
| 7 | The evidence sheet reads green on E2E specs that never ran | Medium | An acceptance tranche signed on a plan — explicitly what `docs/12 §2` forbids |
| 8 | Vault column-crypto discovered in sprint 1 rather than priced | High — four lanes name it, no story map schedules it | A security story's cost, absorbed as a billing sprint's slip |
| 9 | The founder ratifies one boundary and an engineer builds the other, because `docs/08 §6.4` still says the opposite | Medium-high | Cheap to prevent (one commit), expensive to discover |
| 10 | An opening AR balance is imported with no decision behind it | Medium — `docs/14` put financial data out of scope and nobody re-opened it | The ledger's integrity claim is compromised at row 1, permanently |

---

## 8. What the plan must do that no lane did

1. **Force one schema, one money type, one boundary definition** in the ratification entry — before any story. Name whether clause 1 forbids tables or forbids concepts.
2. **Add the missing disciplines as named work, not as questions:** opening-balance migration (with `docs/14 §2`'s "out of structured scope" line quoted and overridden), death, disputes, refunds, statements-vs-invoices, retro-auth re-evaluation, tenant onboarding for billing config.
3. **Fix the unbilled-visit metric so it can see upstream of approval** — otherwise the headline number is decorative.
4. **Put the one-way doors in the decision entry with the word "irreversible" next to them** — money type, chart of accounts, billing grain, canonical field order.
5. **Convert the fabricated-confidence list into a verification worklist with named owners**, and strip `CO-45`, `90 days`, the FCA sentence, and the NPI assumption out of every artifact before anyone copies them.
6. **Answer Q-A (payer mix), Q-D (shared shifts) and Q-E (one bookkeeper?) this week.** All three are founder phone calls with zero external lead time, and all three change schema on an append-only ledger. Sequencing past them is the most expensive thing this plan could do.
7. **Say out loud that four of six lanes independently converged on the same reframe** — that PD-2's posture, the Maryland claims path, and V17 all reduce to one adapter column's value. That convergence is the strongest signal in the dossier and it is the sentence that makes PD-2 decidable this week.