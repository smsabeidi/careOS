/**
 * JOURNEY — no billing surface offers to edit, delete, void or overwrite anything.
 *
 * ⚠ THE SWEEPS OVER REAL SURFACES ARE NOT YET EXECUTED. They are specified and wired
 * against the real page source; they skip, naming what is missing. See
 * apps/web/e2e/README.md. THE DETECTOR ITSELF IS EXECUTED — see the last block, which
 * needs a browser and nothing else, and which exists because this sweep once could not
 * see a button.
 *
 * WHY THIS IS THE CHEAPEST HIGH-VALUE SPEC IN THE BILLING SET. It guards the invariant
 * most likely to erode under delivery pressure. Invariant 1 says records of consequence
 * are never updated and never deleted: a correction appends a new row that names what it
 * corrects, and both survive. That is enforced in Postgres by `app.forbid_mutation()`
 * triggers on every append-only table, so the database cannot be talked into it.
 *
 * The database is not where this erodes. It erodes in a button. Somebody ships a control
 * labelled "Edit charge" that quietly means "supersede", or "Void" that means "reverse",
 * and now the interface promises a capability the product deliberately does not have —
 * and a user who believes a charge can be voided will one day tell a payer, or a surveyor,
 * that one was. The word is the defect, even when the wiring underneath is correct.
 *
 * THE CLOSEST CONTROL THIS PRODUCT HAS IS `Correct`, and its confirmation always names
 * what survives. That is asserted here too, so the rule cannot be satisfied by shipping
 * no controls at all.
 *
 * WHAT IT SWEEPS: every control and every heading on every billing and authorisation
 * route, in both tabs of the queue, BY ROLE AND ACCESSIBLE NAME — see `support/controls.ts`
 * for why the name is Playwright's to compute and never this file's. Not the whole page
 * text: a sentence explaining that nothing is ever deleted is exactly the copy this
 * product should carry, and a naive full-text sweep would ban the explanation along with
 * the button.
 *
 * PHI: offenders are reported as a role and the forbidden word, never as a control's text.
 * On the billing board a charge row is a `<summary>` whose accessible name is a client's
 * name, and a Playwright report is a file on disk and a line in CI.
 *
 * @trace ST-264, ST-266, invariants 1 and 5, docs/17 §12
 */

import { expect, test, type Page } from "@playwright/test";
import { skipReason, unavailable } from "../../support/env";
import { signIn, gotoVerified } from "../../support/session";
import {
  FORBIDDEN_CONTROL,
  actionableTotal,
  countControls,
  describeOffenders,
  forbiddenControls,
} from "../../support/controls";

const REQUIREMENT = { personas: ["payroll" as const, "coordinator" as const] };

/**
 * Surfaces the sweep walks, with the persona that can open each.
 *
 * `/office/clients/[id]/authorizations` is reached by navigation rather than by a literal
 * path: it needs a real client id, and the harness seeds no client-id constant. The
 * authorisations board links to it from every card, so the sweep clicks through — which
 * also proves the link exists and resolves.
 */
const DIRECT = [
  { path: "/operations/billing", heading: "Billing", persona: "payroll" as const },
  { path: "/operations/billing/ready", heading: "Ready to bill", persona: "payroll" as const },
  {
    path: "/operations/billing/ready?tab=ready",
    heading: "Ready to bill",
    persona: "payroll" as const,
  },
  {
    path: "/operations/billing/ready?tab=unchecked",
    heading: "Ready to bill",
    persona: "payroll" as const,
  },
  {
    path: "/operations/authorizations",
    heading: "Authorisations",
    persona: "coordinator" as const,
  },
];

async function sweep(page: Page, heading: string) {
  await expect(page.getByRole("heading", { name: heading, level: 1 })).toBeVisible();
  await page.waitForLoadState("networkidle");

  const counts = await countControls(page);

  // THE GUARD AGAINST A VACUOUS PASS. A page that rendered nothing — a redirect, a crash,
  // an empty shell — has no controls and would sail through the assertion below. Counted
  // on the ACTIONABLE roles rather than on everything, because a page consisting only of
  // headings is exactly the shell case this is meant to catch.
  expect(
    actionableTotal(counts),
    `found no operable control at all on this surface (${JSON.stringify(counts)}), so this ` +
      "sweep proved nothing about what it offers"
  ).toBeGreaterThan(0);

  const offenders = await forbiddenControls(page);
  expect(
    offenders,
    `A billing surface offered one of the four forbidden actions. Nothing in this product ` +
      `overwrites a record of consequence — a correction appends a row that names what it ` +
      `corrects, and both survive. The closest legitimate control is "Correct". Offenders: ` +
      describeOffenders(offenders)
  ).toEqual([]);
}

test.describe("Billing · no surface offers to edit, delete, void or overwrite", () => {
  test.skip(unavailable(REQUIREMENT), skipReason(REQUIREMENT));

  for (const surface of DIRECT) {
    test(`${surface.path} offers no forbidden control`, async ({ page }) => {
      await signIn(page, surface.persona);
      await gotoVerified(page, surface.path);
      await sweep(page, surface.heading);
    });
  }

  test("one client's authorisations offers no forbidden control", async ({ page }) => {
    await signIn(page, "coordinator");
    await gotoVerified(page, "/operations/authorizations");
    await expect(page.getByRole("heading", { name: "Authorisations", level: 1 })).toBeVisible();

    const chartLink = page.locator('a[href^="/office/clients/"][href$="/authorizations"]').first();
    test.skip(
      (await chartLink.count()) === 0,
      "No authorisation is on file in the seeded tenant, so there is no client tab to reach. " +
        "That is a fixture gap, not a passing sweep."
    );
    await chartLink.click();
    await sweep(page, "Authorisations");
  });

  test("the correction control, where one exists, says what survives", async ({ page }) => {
    // The rule above must not be satisfiable by shipping no controls at all. Wherever this
    // product does offer to change a charge, the word is "Correct" and the confirmation
    // names what is kept — never "Edit", and never a promise that anything is replaced.
    await signIn(page, "payroll");
    await gotoVerified(page, "/operations/billing");
    await expect(page.getByRole("heading", { name: "Billing", level: 1 })).toBeVisible();
    await page.waitForLoadState("networkidle");

    const correct = page.getByRole("button", { name: /correct/i });
    const count = await correct.count();
    if (count === 0) return; // Deriving and correcting charges is a later story.

    await correct.first().click();
    const dialog = page.getByRole("dialog");
    await expect(dialog).toBeVisible();
    await expect(dialog).toContainText(/kept|survives|stays on the record/i);
    await expect(dialog).not.toContainText(FORBIDDEN_CONTROL);
  });
});

/* ══════════════════════════════════════════════════════════════════════════════
 * THE DETECTOR, PROVED — runs on a browser and nothing else
 * ═══════════════════════════════════════════════════════════════════════════ */

/**
 * A sweep that reads nothing passes on an empty page, and that is not hypothetical here:
 * the first version of this file dropped EVERY plain `<button>` in the product, because
 * `HTMLButtonElement.value` is `""` rather than `undefined` and the `??` chain stopped
 * there. It reported zero offenders on a page whose only control said "Void charge".
 *
 * This block is the standing proof that the detector can see. It needs no Supabase, no
 * personas and no application server — `setContent` and a real Chromium — so unlike the
 * sweeps above it RUNS, on every machine, every time. If the detector ever goes blind
 * again, this fails on its own.
 */
const FIXTURE = `
  <h1>Billing</h1>
  <button>Void charge</button>
  <button aria-label="Delete this record"><span aria-hidden="true">×</span></button>
  <a href="/x">Edit authorisation</a>
  <details><summary>Overwrite these hours</summary><p>detail</p></details>
  <div role="tab">Deleted items</div>
  <input type="submit" value="Void it">
  <label for="c">Delete me</label><input id="c" type="checkbox">
  <h2>Editing history</h2>
  <button>Correct</button>
  <a href="/y">Back to billing</a>
  <p>Nothing here is ever deleted or overwritten — a correction adds a new record.</p>
`;

test.describe("the sweep's detector actually reads controls", () => {
  test("sees a plain text button, which the first version of this sweep did not", async ({
    page,
  }) => {
    await page.setContent(FIXTURE);
    const counts = await countControls(page);
    // Four buttons: the text button, the aria-labelled one, `<input type=submit>` (which
    // ARIA maps to button), and "Correct". The <summary> is NOT among them — Chromium
    // gives `<details>` role `group` and hands it no accessible name at all, which is why
    // `controls.ts` sweeps summaries by text instead of by role.
    expect(counts.button, "no button was seen at all — the detector is blind again").toBe(4);
    expect(counts.summary, "the disclosure row was not counted").toBe(1);
    expect(
      await page.getByRole("button", { name: /^Void charge$/ }).count(),
      "a <button> whose name is its own text content was not read"
    ).toBe(1);
    expect(
      await page.getByRole("group", { name: /overwrite/i }).count(),
      "if a role query ever starts naming a <summary>, controls.ts can stop special-casing it"
    ).toBe(0);
  });

  test("flags every forbidden control on the fixture, and reports no text", async ({ page }) => {
    await page.setContent(FIXTURE);
    const offenders = await forbiddenControls(page);

    const words = new Set(offenders.map((o) => o.word));
    // One per forbidden shape: a text button, an aria-labelled button, a submit input, a
    // link, a disclosure summary, a tab, a labelled checkbox, and a heading.
    expect(words).toEqual(new Set(["void", "delete", "edit", "overwrite", "deleted", "editing"]));
    for (const role of ["button", "link", "tab", "checkbox", "heading", "summary"]) {
      expect(
        offenders.map((o) => o.role),
        `nothing was flagged on a ${role}, so that shape of control is unswept`
      ).toContain(role);
    }
    // The text button specifically — the case the first version of this sweep dropped.
    expect(offenders).toContainEqual({ role: "button", word: "void", count: 2 });

    // PHI: the report carries a role and a word. Nothing that could be a person's name.
    const report = describeOffenders(offenders);
    expect(report).not.toContain("Void charge");
    expect(report).not.toContain("Delete this record");
    expect(report).toContain('<button> ×2 matched "void"');
    expect(report).toContain('<summary> ×1 matched "overwrite"');
  });

  test("does not fire on the page's own explanation of the rule", async ({ page }) => {
    // The required copy — "nothing here is ever deleted" — is a paragraph, not a control.
    // A sweep that forced that sentence off the screen would make the product less
    // truthful, so prose is out of scope by construction and this pins it.
    await page.setContent(`
      <h1>Billing</h1>
      <a href="/y">Back to billing</a>
      <p>Nothing here is ever deleted or overwritten — a correction adds a new record,
         and both the old figure and the new one stay on the record.</p>
    `);
    expect(await forbiddenControls(page)).toEqual([]);
    expect(actionableTotal(await countControls(page))).toBeGreaterThan(0);
  });

  test("an empty shell fails the vacuity guard rather than passing clean", async ({ page }) => {
    // The exact false green this sweep must never produce: a page that rendered nothing
    // has no forbidden control either.
    await page.setContent(`<h1>Billing</h1>`);
    expect(await forbiddenControls(page)).toEqual([]);
    expect(
      actionableTotal(await countControls(page)),
      "a page with no operable control must not read as a clean sweep"
    ).toBe(0);
  });
});
