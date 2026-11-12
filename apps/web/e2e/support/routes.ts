/**
 * The surfaces this layer added, who can open each one, and on what permission.
 *
 * docs/17 §12 owes an axe pass on *every new screen*. A hand-maintained list inside each
 * spec would drift the first time somebody adds a route, so the list lives here once and
 * both a11y specs walk it.
 *
 * `heading` is the surface's own `<h1>`. The sweep waits for it, so a permission redirect
 * can never be mistaken for a clean scan: `requirePerm` sends an unauthorised reader to
 * their own home page, and axe would happily report that page as accessible while the
 * screen under test went unexamined.
 *
 * `permission` is recorded next to each route for exactly that failure. When the heading
 * never arrives, the message names the permission the persona is missing rather than
 * leaving somebody to guess.
 */

import type { Persona } from "./env";

export type Surface = {
  path: string;
  /** The page's h1 — the anchor that proves we landed on the surface itself. */
  heading: string;
  persona: Persona;
  /** The `requirePerm` gate the persona must hold, or null for an ungated surface. */
  permission: string | null;
  /** Why this surface is in the sweep, in one line, for whoever reads a failure. */
  note: string;
};

export const NEW_SURFACES: Surface[] = [
  {
    path: "/welcome",
    /* The h1 is `onboarding.title`, which interpolates the reader's own first name, so the
     * anchor is the stable half of it. `getByRole` matches an accessible name by substring,
     * which is what makes that work — do not tighten it to an exact match.
     *
     * LANDING DEPENDS ON A FLAG. /welcome redirects to `/` unless `onboarding.welcome` is
     * enabled for the tenant, and 0058 seeds it disabled (dark until PD-5). The sweep can
     * only reach this surface once the E2E tenant has the flag on; until then a failure
     * here is the flag, not the screen. */
    heading: "Welcome",
    persona: "caregiver",
    permission: null,
    note: "First-run welcome — the first screen a new person sees, ahead of any role home.",
  },
  {
    path: "/today",
    heading: "Today",
    persona: "caregiver",
    permission: null,
    note: "The caregiver's whole day and the clock control (docs/17 §7.1).",
  },
  {
    path: "/operations",
    heading: "Operations",
    persona: "coordinator",
    permission: "visit.verify.read",
    note: "Today's board — the live state of every visit (docs/17 §7.2).",
  },
  {
    path: "/operations/exceptions",
    heading: "Findings",
    persona: "coordinator",
    permission: "visit.verify.read",
    note: "The exception inbox, open tab (docs/17 §7.2, §11).",
  },
  {
    path: "/operations/exceptions?tab=decided",
    heading: "Findings",
    persona: "coordinator",
    permission: "visit.verify.read",
    note: "The exception inbox, decided tab — a different set of four states.",
  },
  {
    path: "/operations/attendance",
    heading: "Attendance",
    persona: "coordinator",
    permission: "visit.verify.read",
    note: "Who worked, measured from the clock ledger (docs/17 §7.2).",
  },
  {
    path: "/operations/evv",
    heading: "EVV records",
    /* `evv.read` is held by admin and owner only — no coordinator role in the seeded
     * tenant carries it, so sweeping this surface as a coordinator only ever measured the
     * redirect to /office/clients. The surface is real; the reader was wrong. */
    persona: "admin",
    permission: "evv.read",
    note: "The canonical six elements and their submissions (docs/17 §4.6).",
  },
  {
    path: "/operations/workforce",
    heading: "Workforce",
    persona: "coordinator",
    permission: "workforce.read",
    note: "Deterministic workforce features (docs/17 §9).",
  },
  {
    path: "/operations/timesheets",
    heading: "Timesheets",
    persona: "payroll",
    permission: "payroll.read",
    note: "The approval surface and the payroll boundary (docs/17 §4.7).",
  },
  {
    path: "/operations/timesheets?tab=approved",
    heading: "Timesheets",
    persona: "payroll",
    permission: "payroll.read",
    note: "Approved hours — the append-only decision chain read at its head.",
  },
  {
    path: "/operations/locations",
    heading: "Places of care",
    persona: "admin",
    permission: "location.manage",
    note: "Places of care and the human attestation behind each pin (D-025).",
  },
  {
    path: "/settings/visit-policy",
    heading: "Visit policy",
    persona: "admin",
    permission: "policy.manage",
    note: "The policy editor, which only ever appends a version (docs/17 §3.4).",
  },

  /* ── Billing and authorisations (ST-264, D-034 clause 1) ───────────────────────────
   * All four are AAL2 surfaces: every one of them names a client, so `gotoVerified` is
   * doing real work here and an unverified sweep lands on the verify-session stop rather
   * than on the screen. That stop is a legitimate render with its own heading, which is
   * why each entry's heading is the page's own h1 and not a string only the happy path
   * produces.
   *
   * ⚠ TWO LANDING DEPENDENCIES, RECORDED SO A FAILURE HERE NAMES ITSELF.
   *
   * 1. `billing.read` IS SEEDED BY NO MIGRATION. 0067's header assigns `billing.read` to
   *    "the migration that enforces it", and the surfaces are that consumer — but this is
   *    a web-only story with no migration lane, and 0063–0067 seed `authorization.read`,
   *    `authorization.manage`, `billing.amounts` and `billing.manage` and not this one.
   *    Until a migration seeds `billing.read` and wires it to a role, `requirePerm`
   *    redirects every reader and the two /operations/billing rows below fail on landing.
   *    That failure is the missing permission, not the screen.
   *
   * 2. Migrations 0063–0067 must be applied. Until they are, the pages render their
   *    designed `not_provisioned` state — which still carries the h1, the chrome and every
   *    chip, so the axe pass and the colour-alone pass are both meaningful on the day
   *    these land, ahead of the data.
   */
  {
    path: "/operations/billing",
    heading: "Billing",
    persona: "payroll",
    permission: "billing.read",
    note: "Money at a glance: the three buckets, their ages, and the drill-down into a charge.",
  },
  {
    path: "/operations/billing/ready",
    heading: "Ready to bill",
    persona: "payroll",
    permission: "billing.read",
    note: "The held queue — each hold in the words of whoever can clear it (D-034 §7.3).",
  },
  {
    path: "/operations/billing/ready?tab=ready",
    heading: "Ready to bill",
    persona: "payroll",
    permission: "billing.read",
    note: "The ready tab — a different set of four states from the held tab.",
  },
  {
    path: "/operations/authorizations",
    heading: "Authorisations",
    persona: "coordinator",
    permission: "authorization.read",
    note: "Authorisation burn-down across clients; remaining minutes come from the ledger.",
  },

  /* ⚠ A SURFACE THIS REGISTRY CANNOT REACH, RECORDED RATHER THAN LEFT SILENT.
   *
   * `/office/clients/[id]/authorizations` — one client's authorisations tab — is a real
   * AAL2 PHI surface and it is NOT swept by either a11y spec. Every entry here is a
   * LITERAL path, and that route needs a client id: the harness seeds no client-id
   * constant, and `env.ts` exposes none. Inventing one in a spec would be a fixture
   * obligation dressed up as a route.
   *
   * What partially covers it today: `specs/operations/no-void-control.spec.ts` reaches it
   * by clicking the first client link on the board, so the forbidden-control sweep does
   * walk it when the seeded tenant has an authorisation on file (and skips, saying so,
   * when it does not). The AXE PASS AND THE COLOUR-ALONE PASS DO NOT.
   *
   * Closing it needs a seeded client id in the E2E environment — a harness change, and one
   * that belongs with whoever owns the fixture rather than being improvised here. Until
   * then this comment is the honest statement of what is not covered. */
];

/** Grouped by persona so a sweep signs in once per role rather than once per route. */
export function surfacesByPersona(): Map<Persona, Surface[]> {
  const grouped = new Map<Persona, Surface[]>();
  for (const surface of NEW_SURFACES) {
    const list = grouped.get(surface.persona) ?? [];
    list.push(surface);
    grouped.set(surface.persona, list);
  }
  return grouped;
}

/** Every persona the sweep needs — fed straight to the skip predicate. */
export const SWEEP_PERSONAS: Persona[] = [...surfacesByPersona().keys()];

/** The sentence a failed landing prints, so nobody has to go digging for the gate. */
export function landingHint(surface: Surface): string {
  return (
    `Did not land on ${surface.path} (expected the heading "${surface.heading}"). ` +
    (surface.permission
      ? `requirePerm("${surface.permission}") redirects a reader who lacks it, so the ` +
        `${surface.persona} persona probably does not hold that permission in the seeded tenant.`
      : `The ${surface.persona} persona may not have a verified session.`)
  );
}
