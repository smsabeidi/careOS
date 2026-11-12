/**
 * Reading the controls a page actually offers — by role and accessible name, not by tag.
 *
 * WHY THIS IS A MODULE AND NOT FOUR LINES INSIDE A SPEC. The sweep in
 * `specs/operations/no-void-control.spec.ts` guards invariant 1 where it is most likely to
 * erode: in a button. It is only worth anything if it can see a button — and the first
 * version could not. It walked `document.querySelectorAll` and read each element as
 *
 *     el.getAttribute("aria-label") ?? el.value ?? el.innerText ?? ""
 *
 * `HTMLButtonElement.value` is a real IDL property that DEFAULTS TO THE EMPTY STRING. `??`
 * only falls through on `null` and `undefined`, so every `<button>Void charge</button>` in
 * the product resolved to `""`, was dropped as unnamed, and was never examined. The same
 * held for `<input type="submit">`. Only a button carrying an explicit `aria-label`
 * survived. The sweep read links and headings, reported "0 offenders", and passed —
 * including on a page whose only control was labelled "Void charge". Proved in a real
 * browser: `no-void-control.spec.ts`'s detector fixture is that proof, kept executable.
 *
 * SO THE NAME IS NEVER COMPUTED HERE. `getByRole(role, { name })` is Playwright's own
 * accessible-name computation — the same one a screen reader uses, which folds in
 * `aria-label`, `aria-labelledby`, a `<label>`'s text, an `<input>`'s value attribute and
 * the element's own text content. Handing that job to the framework is the entire fix:
 * there is no local naming rule left to get wrong.
 *
 * PHI: A FAILURE MESSAGE NAMES A ROLE AND A WORD, NEVER A CONTROL'S TEXT. On the billing
 * board every charge row is a `<summary>`, and its accessible name is a client's name.
 * Printing offender names into a Playwright report would put a client's name into
 * `e2e/.artifacts/` and into CI logs, which invariant 5 closes. The word is the defect and
 * the word is enough to act on, so the report says `<button> matched "void"` and stops
 * there.
 *
 * @trace ST-264, ST-266, invariants 1 and 5, docs/17 §12
 */

import type { Page } from "@playwright/test";

/**
 * The four forbidden actions, with the inflections a real button label uses.
 *
 * One list, and the regex is BUILT from it, so the pattern and the per-word breakdown can
 * never drift apart. Whole words only: `Overwritten` counts, `Editor` does not.
 */
export const FORBIDDEN_WORDS = [
  "edit",
  "edited",
  "editing",
  "delete",
  "deleted",
  "deleting",
  "void",
  "voided",
  "voiding",
  "overwrite",
  "overwritten",
  "overwriting",
] as const;

export const FORBIDDEN_CONTROL = new RegExp(`\\b(${FORBIDDEN_WORDS.join("|")})\\b`, "i");

/**
 * The roles a forbidden action could wear.
 *
 * `button` covers `<button>`, `<input type=submit|button>` and anything with
 * `role="button"`. `link` covers an `<a href>` styled as a button, which is how most of
 * this product's actions are actually built. `heading` is swept because a section titled
 * "Delete a charge" promises the capability just as loudly as a button does. Ordinary
 * paragraph text is deliberately NOT swept: a sentence explaining that nothing here is
 * ever deleted is exactly the copy this product should carry, and a full-text sweep would
 * ban the explanation along with the button.
 *
 * `<summary>` IS NOT IN THIS LIST AND CANNOT BE — see `SUMMARY` below.
 */
export const SWEPT_ROLES = [
  "button",
  "link",
  "tab",
  "menuitem",
  "menuitemcheckbox",
  "checkbox",
  "switch",
  "radio",
  "combobox",
  "textbox",
  "heading",
] as const;

export type SweptRole = (typeof SWEPT_ROLES)[number];

/** The interactive subset — what "this page offered something to click" means. */
export const ACTIONABLE_ROLES: readonly SweptRole[] = [
  "button",
  "link",
  "tab",
  "menuitem",
  "menuitemcheckbox",
  "checkbox",
  "switch",
  "radio",
  "combobox",
  "textbox",
];

/**
 * `<summary>` — swept separately, because a role sweep cannot see it AT ALL.
 *
 * Chromium exposes `<details>` as role `group` and folds the `<summary>`'s text in as the
 * group's CONTENT, not as its accessible name:
 *
 *     - group: Overwrite these hours          ← closed
 *     - group:                                ← open
 *       - text: Overwrite these hours
 *
 * So `getByRole("group", { name: /overwrite/ })` matches nothing, and neither does any
 * other role query. This is not a corner case here: on `/operations/billing` EVERY charge
 * row is a `<details><summary>`, so the disclosure control on the product's money screen
 * would be the one control the sweep could not read. Verified in a real browser rather
 * than assumed — the fixture in `no-void-control.spec.ts` pins it.
 *
 * Its text is therefore read directly. That text names a client, so it stays inside the
 * test process: only the role word `summary` and the matched forbidden word are ever
 * reported.
 */
const SUMMARY = "summary" as const;

/** One offending control: what it is, which forbidden word it used, how many of them. */
export type Offender = { role: SweptRole | typeof SUMMARY; word: string; count: number };

export type ControlCounts = Record<SweptRole | typeof SUMMARY, number>;

/** How many controls of each swept role the page rendered. The anti-vacuity measure. */
export async function countControls(page: Page): Promise<ControlCounts> {
  const out = {} as ControlCounts;
  for (const role of SWEPT_ROLES) out[role] = await page.getByRole(role).count();
  out[SUMMARY] = await page.locator(SUMMARY).count();
  return out;
}

/** Total controls a person could actually operate — a disclosure row included. */
export function actionableTotal(counts: ControlCounts): number {
  return [...ACTIONABLE_ROLES, SUMMARY].reduce((n, role) => n + (counts[role] ?? 0), 0);
}

/**
 * Every control on the page whose accessible name offers a forbidden action.
 *
 * Two passes on purpose: one combined match per role to find out whether there is
 * anything to report at all, and a per-word breakdown only for the roles that hit. The
 * common case is eleven cheap `count()` calls and no breakdown.
 */
export async function forbiddenControls(page: Page): Promise<Offender[]> {
  const out: Offender[] = [];
  for (const role of SWEPT_ROLES) {
    if ((await page.getByRole(role, { name: FORBIDDEN_CONTROL }).count()) === 0) continue;
    for (const word of FORBIDDEN_WORDS) {
      const count = await page
        .getByRole(role, { name: new RegExp(`\\b${word}\\b`, "i") })
        .count();
      if (count > 0) out.push({ role, word, count });
    }
  }

  // The disclosure rows, which no role query reaches. Only the first line of a summary is
  // considered its label: an open `<details>` on the billing board carries the whole
  // provenance trail inside, and that is body copy, not a control's name.
  const summaries = (await page.locator(SUMMARY).allInnerTexts()).map(
    (t) => t.split("\n")[0] ?? ""
  );
  for (const word of FORBIDDEN_WORDS) {
    const re = new RegExp(`\\b${word}\\b`, "i");
    const count = summaries.filter((t) => re.test(t)).length;
    if (count > 0) out.push({ role: SUMMARY, word, count });
  }
  return out;
}

/** The offenders as one line, PHI-free: role and word only, never a control's text. */
export function describeOffenders(offenders: Offender[]): string {
  return offenders.map((o) => `<${o.role}> ×${o.count} matched "${o.word}"`).join(", ");
}
