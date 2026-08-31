/**
 * JOURNEY — a narrowed or broken read never renders as "nothing to bill".
 *
 * ⚠ NEVER EXECUTED. Specified and wired against the real page source; not proven.
 * See apps/web/e2e/README.md.
 *
 * THE FAILURE THIS EXISTS TO CATCH IS A SENTENCE, NOT A CRASH. Every billing and
 * authorisation surface is gated in Postgres on a verified (MFA) session, because every
 * one of them names a client. RLS does not raise for an unverified reader — it filters to
 * zero rows. So the natural, and wrong, implementation renders a clean empty state that
 * says the agency has nothing waiting to be billed.
 *
 * That is not a cosmetic defect. The reader of this screen is deciding whether the agency
 * has been paid for the work it did. An empty board that is really a closed door tells
 * them the answer is yes, when nobody has looked. It is the single most expensive false
 * statement available anywhere in this product, and it is invisible: it renders green, it
 * renders fast, and it renders exactly like the success case.
 *
 * WHAT IS ASSERTED
 *   1. An unverified session gets a whole-page stop with one action, not an empty list.
 *   2. The stop is honest about what is still happening — nothing has been missed while
 *      the reader verifies.
 *   3. Where a read genuinely fails or the tables are not present, the page still renders
 *      its heading and chrome and says which part it could not read. A degraded billing
 *      screen is never a blank one.
 *   4. The unbilled-work tile is never blank-but-reassuring: if the count could not be
 *      read it shows the unknown marker, and never a zero. A zero is a claim.
 *
 * PHI: this spec reads headings, roles and the presence of states. It never reads a row.
 */

import { expect, test, type Page } from "@playwright/test";
import { skipReason, unavailable } from "../../support/env";
import { signIn, gotoVerified } from "../../support/session";

const REQUIREMENT = { personas: ["payroll" as const, "coordinator" as const] };

const BILLING_SURFACES = [
  { path: "/operations/billing", heading: "Billing", persona: "payroll" as const },
  { path: "/operations/billing/ready", heading: "Ready to bill", persona: "payroll" as const },
  {
    path: "/operations/authorizations",
    heading: "Authorisations",
    persona: "coordinator" as const,
  },
];

/** Navigate WITHOUT elevating to AAL2 — the whole point of the first block. */
async function gotoUnverified(page: Page, path: string) {
  await page.goto(path);
  await page.waitForLoadState("networkidle");
}

test.describe("Billing · an unverified session is never shown an empty board", () => {
  test.skip(unavailable(REQUIREMENT), skipReason(REQUIREMENT));

  for (const surface of BILLING_SURFACES) {
    test(`${surface.path} stops rather than reporting nothing`, async ({ page }) => {
      await signIn(page, surface.persona);
      await gotoUnverified(page, surface.path);

      // The reader may be redirected by `requirePerm` before AAL2 is even asked; that is a
      // different (also correct) refusal, and it is not what this test is about.
      const landed = await page
        .getByRole("heading", { name: surface.heading, level: 1 })
        .isVisible()
        .catch(() => false);
      test.skip(
        !landed,
        `Did not land on ${surface.path} — the persona is missing the permission gate, ` +
          "so the AAL2 behaviour could not be observed. That is a seeding gap, not a pass."
      );

      const body = await page.locator("main, body").first().innerText();

      // Whatever else it does, it must not say there is nothing here.
      expect(
        body,
        "An unverified session was told the queue is empty. RLS filtered it to zero rows; " +
          "nobody looked. This is the empty-board-that-is-really-a-closed-door defect."
      ).not.toMatch(/nothing is held|nothing is waiting to be billed|no authorisations on file/i);

      // It must offer the one action that resolves it.
      const verify = page.getByRole("link", { name: /verify session/i });
      await expect(
        verify,
        "The stop must offer exactly one way forward: verify the session."
      ).toBeVisible();
      await expect(verify).toHaveAttribute("href", "/mfa");

      // And it must say the work carried on regardless.
      expect(body).toMatch(/nothing has stopped|exactly where it was/i);
    });
  }
});

test.describe("Billing · a failed read degrades, and says which part failed", () => {
  test.skip(unavailable(REQUIREMENT), skipReason(REQUIREMENT));

  test("the billing board renders its chrome even when a read did not land", async ({ page }) => {
    await signIn(page, "payroll");
    await gotoVerified(page, "/operations/billing");

    const landed = await page
      .getByRole("heading", { name: "Billing", level: 1 })
      .isVisible()
      .catch(() => false);
    test.skip(!landed, "billing.read is not seeded for this persona — see e2e/support/routes.ts.");

    // Whether or not anything failed, the page is never blank: the heading and the tiles
    // are always present. A billing screen that renders nothing is indistinguishable from
    // a billing screen that has nothing to say.
    await expect(page.getByRole("heading", { name: "Billing", level: 1 })).toBeVisible();
    await expect(page.getByText("Delivered, hours not approved")).toBeVisible();

    const degraded = page.locator("[data-degraded]");
    if ((await degraded.count()) > 0) {
      const note = degraded.first();
      // A degraded note is a status, not an alert: `not_provisioned` in particular is the
      // ordinary state before the migrations land, and rendering it red teaches an
      // operator that red means nothing.
      await expect(note).toHaveAttribute("role", "status");
      const kind = await note.getAttribute("data-degraded");
      expect(["not_provisioned", "unauthorized", "unavailable"]).toContain(kind);
      // It must name what it could not read, and promise nothing about the rest.
      await expect(note).toContainText(/couldn't be read|isn't switched on|seeing part of/i);
    }
  });

  test("a count that could not be read shows the unknown marker, never a zero", async ({ page }) => {
    await signIn(page, "payroll");
    await gotoVerified(page, "/operations/billing");
    const landed = await page
      .getByRole("heading", { name: "Billing", level: 1 })
      .isVisible()
      .catch(() => false);
    test.skip(!landed, "billing.read is not seeded for this persona — see e2e/support/routes.ts.");

    const degraded = page.locator("[data-degraded][data-degraded='not_provisioned']");
    test.skip(
      (await degraded.count()) === 0,
      "Billing tables are present in this environment, so there is no unread count to check."
    );

    // With the tables absent every count is unknown. The tile must say so with the dash,
    // because "0 visits waiting to be billed" is a claim, and it is the reassuring one.
    const tile = page.locator(".card", { hasText: "Delivered, hours not approved" }).first();
    await expect(tile).toContainText("—");
    await expect(tile).not.toContainText(/\b0\b/);
  });
});

test.describe("Billing · the queue is allowed to be empty, and says why", () => {
  test.skip(unavailable(REQUIREMENT), skipReason(REQUIREMENT));

  test("an empty held queue reads as success, not as an idle screen", async ({ page }) => {
    await signIn(page, "payroll");
    await gotoVerified(page, "/operations/billing/ready");
    const landed = await page
      .getByRole("heading", { name: "Ready to bill", level: 1 })
      .isVisible()
      .catch(() => false);
    test.skip(!landed, "billing.read is not seeded for this persona — see e2e/support/routes.ts.");

    const empty = page.getByText("Nothing is held");
    test.skip((await empty.count()) === 0, "The seeded tenant has held work, so the empty state is not on screen.");

    // The empty state explains what would appear here and who fixes it — it never implies
    // the reader has nothing to do because the product has nothing to say.
    await expect(page.getByText(/appears here with the reason and the person/i)).toBeVisible();
  });
});
