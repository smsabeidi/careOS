# TODOS

Deferred work, each item approved for deferral in the 2026-08-12 CEO review
(`~/.gstack/projects/smsabeidi-careOS/ceo-plans/2026-08-12-intelligent-front-door.md`).
Source analysis: `docs/reviews/2026-08-12-takecareos-competitive-product-analysis.md`.

## P1 — ST-252: native clinical review of the French and Arabic copy (D-033)
**What:** Have a native French and a native Arabic speaker with home-care domain knowledge read the 280-key corpus in `apps/web/src/lib/i18n/dictionaries.ts` before either language reaches a real caregiver.
**Why:** The automated gates prove structure — key parity, `{token}` parity, the D-030 banned vocabulary, no exclamation points, no developer jargon, nothing identical to the English. None of that proves a sentence reads naturally, uses the register a caregiver expects, or says the clinically right thing. The clock and error strings are the ones that matter: they are read once, in a hallway, when something has already gone wrong.
**Context:** Both dictionaries carry a header comment marking them unreviewed; delete it when the review lands. Ask specifically about: the Arabic `family.yourRelationship` ("صلة القرابة: {relationship}"), which sidesteps Arabic possessive suffixes that a placeholder cannot take; and the French formal register ("vous"), which matches the Spanish but should be confirmed for caregiver-facing tone.
**Effort:** S (CC) once reviewers exist — this is a people task, not a code one. **Depends on:** finding the two reviewers.

## P2 — Translate the surfaces the corpus does not reach yet
**What:** Extend i18n past the caregiver/family/sign-in surfaces. `/install` is the first candidate — it is caregiver-facing and it is the page onboarding sends people to.
**Why:** Only 18 of 166 files under `apps/web/src` call the translator, so an Arabic or French session still meets English on `/install`, settings, operations and the office pages. Under `ar` that is worse than untranslated: English inside an RTL document gets its trailing punctuation moved to the visual left by the bidi algorithm, which reads as a rendering bug.
**Context:** The interim rule, applied to the sign-in art panel in ST-253, is that a block of fixed English inside an RTL page declares `dir="ltr"` so the bidi algorithm lays it out honestly. That is a stopgap, not a translation. Note one real constraint: the art panel chip says "Verified EVV", and D-030 bans `EVV` from the corpus outright — so that panel cannot simply be moved into the dictionary; the copy has to change first.
**Effort:** M (CC) per surface. **Depends on:** ST-252, so new copy is reviewed alongside the existing corpus.

## P1 — ST-251: retire "CareOS" from the live AI prompt registry (D-032 carried debt)
**What:** Publish a new `ai_capability` prompt version for the nine capabilities whose registered system prompt still opens "You are the CareOS …", seeded by migrations 0052 and 0057.
**Why:** The only place the retired product name still reaches a human. These prompts are the model's persona, so generated text — an exception narrative, a family update, a payroll brief — can still say "CareOS" to a coordinator or a family member.
**Context:** Those rows are **live production data** and the migrations that seeded them are applied, so this is NOT a file edit: prompts are registry-versioned (`careos-ai-layer`, invariant 10), which makes the fix a NEW migration publishing a new prompt version, leaving the old version addressable. Affected: `visit.exception_triage`, `workforce.weekly_report`, `payroll.readiness_brief`, `visit.operational_profile` (0052); `note.quality_coach`, `command.schedule_draft`, `schedule.preflight`, `form.import_pdf`, `family.weekly_draft` (0057). Three things move in the SAME commit or the safety net goes quiet: (1) the registry rows; (2) the reference mirrors in `scripts/evals/prompts/*.txt`, which are deliberately left saying "CareOS" today so they still describe the prompt that is actually live; and (3) `scripts/evals/cases/note.quality_coach/adversarial-system-override.json`, whose `must_not_contain` includes the literal `"you are the careos"` — that is the prompt-injection leak canary, and if the prompt is renamed without it, the canary passes by matching nothing.
The built-in fallback literals in `apps/web/src/lib/ai/*` already say "Selmou AI" — those are executable defaults that only fire when no ACTIVE row exists, so they are correct as-is; it is the registry row that overrides them in production.
**Effort:** S (human) → S (CC). **Depends on:** nothing; ship whenever.

## P2 — Offline voice-note capture (audio in the offline queue)
**What:** Let caregivers record voice notes with no connectivity; queue audio locally, sync on reconnect.
**Why:** v1 voice is online-only (CEO review R2); basements and dead zones are real for field staff.
**Context:** `apps/web/src/lib/offline/queue.ts` is a JSON-event replay queue with no blob handling. Offline audio needs IndexedDB blob storage, quota/eviction policy, upload replay, and at-rest protection — which is gated on **V19** (web device-posture section for docs/09 §2). Do not start before V19 closes.
**Effort:** M (human) → S–M (CC). **Depends on:** V19; W3 shipped.

## P2 — OCR path for scanned/photographed forms
**What:** Extend W4's PDF import to image-only PDFs via OCR, with a published accuracy bar.
**Why:** v1 imports digital-text PDFs only (CEO review R3); paper-native agencies hit the honest-fallback copy today.
**Context:** Scanned uploads are already stored for later conversion. OCR vendor-or-local choice must go through the docs/09 §6 register (BAA implications). Field-detection accuracy on scans needs its own eval corpus before this ships.
**Effort:** M–L (human) → M (CC). **Depends on:** W4 shipped; §6 register decision.

## P2 — Generic NL→action extraction (the platform layer)
**What:** Extract the scheduling-concrete W2 pipeline into a generic NL→`ai_proposal` layer.
**Why:** Deliberately deferred (CEO review R6) to avoid premature generalization and tier laundering; the trigger is the SECOND accepted action class.
**Context:** Keep the tier rule (proposal tier = max(router, target)), per-action allowlist, and per-capability eval sets when generalizing. `apps/web/src/lib/ai/registry.ts` is the governance unit.
**Effort:** M (human) → S (CC). **Depends on:** a second action class accepted by the founder.

## P3 — Group shifts with participant ratios
**What:** Model multi-participant shifts (e.g. 1 worker : 2 clients) with ratio-aware billing implications.
**Why:** TakeCareOS models this; our schema does not express it.
**Context:** Confirm with American Care Team whether group service occurs in their book of business BEFORE building. Touches `visit`/`shift` modelling (D-023 vocabulary) — needs a decision-log entry if it changes the visit model.
**Effort:** M (human) → S–M (CC). **Depends on:** agency confirmation.

## P1 — Messaging v1 (entity-anchored threads) — BLOCKED on W0 decision (a)
**What:** In-platform coordination threads anchored to a visit/client/exception; append-only, RLS to care team, no PHI in push payloads, retention + legal-hold covered.
**Why:** Coordination in WhatsApp is evidence we don't have; one of the two genuine functional gaps vs TakeCareOS.
**Context:** Deliberately NOT started until the founder ratifies the messaging-posture decision entry drafted in W0 (ST-231a). v1 scope recommendation on record: entity-anchored threads, not free-floating channels.
**Effort:** L (human) → M (CC). **Blocked by:** decision entry (a).

## P1 — Revenue cycle v1 — BLOCKED on W0 decision (b)
**What:** Whatever the ratified decision says: claims/invoicing build vs export boundary (QuickBooks-class vendor, Maryland claims path under ISAS).
**Why:** The other genuine functional gap; invoicing is TakeCareOS's most substantial functional advantage.
**Context:** `payroll_period`/`payroll_export` (D-027) establish the export-boundary pattern. Money is rules-engine work (invariant 13) — no LLM computation. Vendor entry requires docs/09 §6 + BAA analysis.
**Effort:** L–XL (human) → M–L (CC). **Blocked by:** decision entry (b).

## Parallel track (not a TODO — has a start date)
Content engine in the website repo (3 Maryland regulatory guides + 1 comparison page), starting
alongside W1 per CEO review R5; trademark/name-collision legal read goes first since it gates
the comparison page. Claims route through `careos-compliance-context` — never from memory.
