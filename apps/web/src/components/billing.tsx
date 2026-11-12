import type { ReactNode } from "react";
import Link from "next/link";
import {
  EmptyState,
  ErrorState,
  ProgressMeter,
  SectionTitle,
  StatusChip,
  TintTile,
} from "@/components/ui";
import { IconAlert, IconCheck, IconClock, IconHistory, IconLock, IconShield } from "@/components/icons";
import { describeGap, type Gap } from "@/lib/billing/gaps";
import { formatMinutes, formatMoney, formatUnits, UNKNOWN_FIGURE } from "@/lib/billing/money";
import type { Problem, Provenance } from "@/lib/billing/read";

/**
 * The pieces every billing and authorisation surface shares.
 *
 * VOICE (docs/10, invariant 14): what happened · what's saved · what to do next. These
 * surfaces are read-only, so "what's saved" is always "everything" — and saying it is not
 * padding. The reader of a failed billing screen is usually somebody who suspects money
 * has gone missing, and the first thing they need to know is that nothing has.
 *
 * FOUR WORDS ARE BANNED HERE and on every route that imports this file: Edit, Delete,
 * Void and Overwrite. Nothing in this product overwrites a record of consequence — a
 * correction appends a new row that names what it corrects, and both survive. The words
 * would describe a capability that does not exist, and `no-void-control.spec.ts` sweeps
 * the DOM of every billing route to keep it that way.
 *
 * NO COMPLIANCE CLAIM AND NO REGULATION appears in any string in this file. Not
 * "compliant", not "audit-ready", not "clean claim", not a COMAR or CFR citation, and no
 * dollar figure that a model produced — every amount rendered here comes from a
 * `numeric(12,2)` column as a decimal string and is never parsed into a number.
 *
 * @trace ST-264, D-034 §7.2 §7.3 §7.4, D-012, D-030, invariants 1, 5, 13, 14
 */

/* ══ Money ═══════════════════════════════════════════════════════════════════ */

/**
 * One amount, rendered from the decimal string the database sent.
 *
 * `<data value>` carries the canonical figure for anything that copies the DOM, and the
 * visible text is the grouped rendering. Neither is produced by arithmetic. When the
 * value cannot be read the cell shows a dash and says why on hover — never `$0.00`,
 * which would be a claim about money made out of a failed read.
 */
export function Money({ value, hint }: { value: unknown; hint?: string }) {
  const formatted = formatMoney(value);
  if (formatted === null) {
    return (
      <span className="tabular" style={{ color: "var(--text-muted)" }} title="This amount couldn't be read.">
        {UNKNOWN_FIGURE}
      </span>
    );
  }
  return (
    <data className="tabular" value={typeof value === "string" ? value : undefined} title={hint}>
      {formatted}
    </data>
  );
}

/* ══ The states ══════════════════════════════════════════════════════════════ */

/**
 * DEGRADED — a read did not land, and the page says so and renders what it knows.
 *
 * This is a designed state, not a fallback. It sits ABOVE the real content rather than
 * replacing it, because the alternative — a blank screen or a spurious "nothing to bill"
 * — is the most dangerous thing these screens could show. Three problems get three
 * different sentences because they mean three different things to the person reading:
 *
 *   `not_provisioned`  the records these screens read from are not in this database yet.
 *                      Ordinary, expected, and NOT rendered red: an operator who is
 *                      taught that red means "nothing is wrong" stops reading red.
 *   `unauthorized`     the door was closed, not the shelf empty. Never phrased as "no
 *                      results" — that sentence, on this screen, is a lie with a cost.
 *   `unavailable`      something else broke. Retry, and say what is preserved.
 */
export function DegradedNote({
  problem,
  subject,
  retryHref,
}: {
  problem: Problem;
  subject: string;
  retryHref?: string;
}) {
  const tone =
    problem === "unavailable" ? "warning" : problem === "unauthorized" ? "accent" : "neutral";
  const icon =
    problem === "unavailable" ? <IconAlert /> : problem === "unauthorized" ? <IconLock /> : <IconClock />;

  const title =
    problem === "not_provisioned"
      ? `${subject} isn't switched on here yet`
      : problem === "unauthorized"
        ? `You're seeing part of ${subject}`
        : `Part of ${subject} couldn't be read`;

  const body =
    problem === "not_provisioned"
      ? "The records this part of the page reads from haven't been added to this database yet. Nothing is missing and nothing is late — everything already recorded is exactly where it was."
      : problem === "unauthorized"
        ? "Your account doesn't open every part of this page, so some of it isn't shown. What you can see is complete; the rest isn't empty, it's closed. Ask an administrator if you need it."
        : "Everything shown is complete — what couldn't be read is named rather than guessed at. Nothing was changed by the attempt, and nothing needs redoing.";

  return (
    <div
      className="card mb-5 flex items-start gap-3.5 px-5 py-4"
      role="status"
      data-degraded={problem}
    >
      <TintTile icon={icon} size={36} tone={tone as "warning" | "accent" | "neutral"} />
      <div className="min-w-0 flex-1">
        <p className="text-[14px] font-semibold tracking-[-0.01em]">{title}</p>
        <p className="mt-1 text-[13.5px] leading-relaxed" style={{ color: "var(--text-muted)" }}>
          {body}
        </p>
      </div>
      {retryHref && problem === "unavailable" && (
        <Link href={retryHref} className="btn btn-secondary btn-sm shrink-0">
          Try again
        </Link>
      )}
    </div>
  );
}

/**
 * The whole-page stop for a session this product has not seen verified.
 *
 * Every billing and authorisation surface names a client, so every one of them is gated
 * on a verified (MFA) session in the database itself. Without this the RLS filter simply
 * returns nothing and the screen would read "nothing to bill" — an empty board that is
 * really a closed door, and the single most dangerous false statement available here.
 * One action, and a sentence saying the work carried on regardless.
 *
 * `certain` IS THE DIFFERENCE BETWEEN TWO TRUE SENTENCES. When the assurance check
 * answers, we know the reader has not verified and can say so. When it cannot be answered
 * the surface still stops — this layer fails closed, because the alternative renders a
 * board of zeroes to somebody asking whether the agency has been paid — but "you have not
 * verified" would then be a claim we cannot make. So the copy says what actually happened
 * instead, and offers the refresh that resolves it.
 */
export function VerifySessionStop({ what, certain = true }: { what: string; certain?: boolean }) {
  if (!certain) {
    return (
      <EmptyState
        icon={<IconLock />}
        title="Couldn't check your session"
        body={`${what} names the people it is about, so it opens only on a verified session — and that check didn't come back just now. Nothing is shown rather than part of it, because a short list here would read like a complete one. Nothing has stopped while this was checked: every visit, approval and record is exactly where it was. Refresh to try again, or verify your session if you have not yet.`}
        action={
          <Link href="/mfa" className="btn btn-primary btn-sm">
            Verify session
          </Link>
        }
      />
    );
  }
  return (
    <EmptyState
      icon={<IconLock />}
      title="Verify your session to see this"
      body={`${what} names the people it is about, so it opens only on a verified session. Nothing has stopped while you verify — every visit, approval and record is exactly where it was.`}
      action={
        <Link href="/mfa" className="btn btn-primary btn-sm">
          Verify session
        </Link>
      }
    />
  );
}

/** The error state, in this layer's voice: what happened, what survived, what to do. */
export function BillingError({ subject, retryHref }: { subject: string; retryHref: string }) {
  return (
    <ErrorState
      title={`Couldn't load ${subject}`}
      body="Nothing was changed. Every visit, approval, authorisation and charge already recorded is exactly where it was — this screen just couldn't read them. Refresh to try again."
      retry={
        <Link href={retryHref} className="btn btn-primary btn-sm">
          Try again
        </Link>
      }
    />
  );
}

/* ══ Holds ═══════════════════════════════════════════════════════════════════ */

/**
 * One hold, in the words of the person who can clear it.
 *
 * Every hold routes to whoever caused it, never to the biller, and the link goes to the
 * surface that person already works in — there is deliberately no duplicate control here.
 * A missing signature is fixed where signatures are fixed.
 */
export function HoldReason({
  gap,
  balance,
  compact = false,
}: {
  gap: Gap;
  balance?: { usedHours: string; authorizedHours: string } | null;
  compact?: boolean;
}) {
  const copy = describeGap(gap, balance);
  return (
    <div className={compact ? "" : "card px-5 py-4"} data-gap-code={copy.code}>
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div className="min-w-0 flex-1">
          <p className="text-[14px] font-medium">{copy.what}</p>
          <p className="mt-1 text-[13.5px] leading-relaxed" style={{ color: "var(--text-muted)" }}>
            {copy.fix}
          </p>
          <p className="mt-1.5 text-[12.5px]" style={{ color: "var(--text-muted)" }}>
            Cleared by: {copy.owner}
          </p>
        </div>
        {copy.href && copy.hrefLabel && (
          <Link href={copy.href} className="btn btn-secondary btn-sm shrink-0">
            {copy.hrefLabel}
          </Link>
        )}
      </div>
    </div>
  );
}

/* ══ The drill-down ══════════════════════════════════════════════════════════ */

/**
 * Where this number came from — a charge, the human decision under it, and the clock.
 *
 * THIS IS THE PRODUCT'S ARGUMENT, MADE VISIBLE. A charge cannot exist without an approved
 * work segment: `billable_charge.segment_id` is NOT NULL against a table that has no
 * INSERT grant to ordinary users, refuses self-approval by constraint, and is append-only.
 * So the trail is not a report generated about the money — it is the money's own
 * foreign keys, walked. Billing for work nobody approved would require forging a row on a
 * table nobody can write to.
 *
 * THREE RULES IT OBEYS.
 *  1. Facts ABOUT records, never their content. It says a note was finished; it does not
 *     show the note. A dollar is never a back door into a chart.
 *  2. No coordinate, no accuracy, no distance in metres — not rendered and not even
 *     fetched (D-030). The read layer's `CLOCK_COLUMNS` omits them and the canary asserts
 *     the omission, so a future editor cannot quietly widen the select.
 *  3. It never recomputes. Units, rate and amount are printed next to each other so a
 *     person can check the multiplication on paper, and this component performs none of
 *     it — the database's answer is the one on the row, and the constraint
 *     `chk_billable_charge_amount_is_the_product` is what makes any other value
 *     unrepresentable.
 *
 * NOT BUILT HERE, AND SAID SO ON THE SCREEN: the evidence rung and the audit-chain
 * verification rung. Claiming a chain is verified without running the verification would
 * be inventing exactly the kind of assurance this product exists to refuse.
 */
export function ProvenanceTrail({
  provenance,
  clientName,
  payerName,
  approverName,
}: {
  provenance: Provenance;
  clientName: string;
  payerName: string;
  approverName: string;
}) {
  const { charge, segment, clock } = provenance;
  if (!charge) {
    return (
      <p className="text-[13.5px]" style={{ color: "var(--text-muted)" }}>
        This charge couldn&rsquo;t be read. Nothing about it has changed.
      </p>
    );
  }

  const rung = typeof charge.basis?.rung === "string" ? charge.basis.rung : null;
  const gateVersion =
    typeof charge.basis?.gate_version === "string" ? charge.basis.gate_version : null;
  const clockIn = clock.find((c) => c.event_type === "clock_in") ?? null;
  const clockOut = clock.find((c) => c.event_type === "clock_out") ?? null;
  const corrected = clock.some((c) => c.corrects_event_id !== null);

  return (
    <div className="space-y-4">
      <SectionTitle icon={<IconShield />}>Where this number came from</SectionTitle>

      {/* Rung 1 — the charge and its place in the correction chain */}
      <TrailRung
        icon={<IconCheck />}
        title="The charge"
        chip={<StatusChip status={charge.kind === "reversal" ? "charge_reversal" : "charge_charge"} />}
      >
        <Facts
          rows={[
            ["Amount", <Money key="a" value={charge.amount} />],
            ["Rate", <Money key="r" value={charge.resolved_rate} />],
            ["Units", formatUnits(charge.units) ?? UNKNOWN_FIGURE],
            ["Client", clientName],
            ["Payer", payerName],
            ["Recorded", fmtStamp(charge.created_at)],
          ]}
        />
        <p className="mt-2 text-[13px] leading-relaxed" style={{ color: "var(--text-muted)" }}>
          {charge.supersedes_id
            ? "This charge corrects an earlier one. Both are kept — the earlier charge was not changed and was not removed."
            : "Nothing has corrected this charge. If it is ever corrected, a new charge is added that names this one, and both are kept."}
        </p>
      </TrailRung>

      {/* Rung 2 — the rate, and which rung of the ladder matched */}
      <TrailRung icon={<IconHistory />} title="How the amount was worked out">
        {/* The six figures are listed in the order the arithmetic ran, and nothing here
            multiplies them. The reader checks `units × rate = amount` on paper; the
            screen only shows the three numbers. */}
        <Facts
          rows={[
            ["Approved minutes", formatMinutes(charge.approved_minutes) ?? UNKNOWN_FIGURE],
            ["The payer counts in", `${charge.unit_grain} (${charge.minutes_per_unit} minutes each)`],
            ["Part units", partUnitWords(charge.unit_rounding)],
            ["Units", formatUnits(charge.units) ?? UNKNOWN_FIGURE],
            ["Rate for each unit", <Money key="rr" value={charge.resolved_rate} />],
            ["Amount", <Money key="am" value={charge.amount} />],
          ]}
        />
        <p className="mt-2 text-[13px] leading-relaxed" style={{ color: "var(--text-muted)" }}>
          {rung
            ? `The rate came from the ${rungWords(rung)} rule, version ${charge.policy_version_no}. `
            : `The rate came from rules version ${charge.policy_version_no}. `}
          These are the exact figures the amount was worked out from, kept with the charge,
          so the same answer comes out again even after the rules change.
          {gateVersion ? ` Checks run: ${gateVersion}.` : ""}
        </p>
      </TrailRung>

      {/* Rung 3 — the human decision the charge stands on */}
      <TrailRung icon={<IconCheck />} title="Who approved these hours">
        {segment ? (
          <>
            <Facts
              rows={[
                ["Approved by", approverName],
                ["Decision", segment.decision === "approved" ? "Approved" : "Sent back"],
                ["Day worked", fmtDate(segment.work_date)],
                ["Measured", formatMinutes(segment.verified_minutes) ?? UNKNOWN_FIGURE],
                ["Approved", formatMinutes(segment.approved_minutes) ?? UNKNOWN_FIGURE],
                ["Rounding applied", roundingWords(segment.rounding_applied)],
                ["Decided", fmtStamp(segment.created_at)],
              ]}
            />
            <p className="mt-2 text-[13px] leading-relaxed" style={{ color: "var(--text-muted)" }}>
              A charge cannot exist without this decision. Nobody can approve their own
              hours, and this record cannot be changed — a different decision is added
              alongside it and both are kept.
            </p>
          </>
        ) : (
          <p className="text-[13.5px]" style={{ color: "var(--text-muted)" }}>
            The approval behind this charge couldn&rsquo;t be read just now. The charge and the
            approval are both still on file — this is a reading problem, not a missing record.
          </p>
        )}
      </TrailRung>

      {/* Rung 4 — the clock, which is where the whole chain starts */}
      <TrailRung icon={<IconClock />} title="The clock this all started from">
        {clock.length === 0 ? (
          <p className="text-[13.5px]" style={{ color: "var(--text-muted)" }}>
            No clock records could be read for this visit.
          </p>
        ) : (
          <>
            <Facts
              rows={[
                ["Clocked in", clockIn ? fmtStamp(clockIn.occurred_at) : UNKNOWN_FIGURE],
                ["Clocked out", clockOut ? fmtStamp(clockOut.occurred_at) : UNKNOWN_FIGURE],
                ["How it was recorded", clockIn ? methodWords(clockIn.method) : UNKNOWN_FIGURE],
              ]}
            />
            <p className="mt-2 text-[13px] leading-relaxed" style={{ color: "var(--text-muted)" }}>
              {corrected
                ? "A time on this visit was corrected by hand. The original is kept alongside the correction, and the hours above were worked out with the correction applied."
                : "These times are as they were recorded. They have not been corrected."}{" "}
              Every one of these records was written once and is kept in the running record
              of what happened, which is linked entry to entry so a later change to an
              earlier entry would show.
            </p>
          </>
        )}
      </TrailRung>

      <p className="text-[12.5px] leading-relaxed" style={{ color: "var(--text-muted)" }}>
        Two further steps are not on this screen yet: the check that the running record has
        not been altered, and the evidence gathered about the visit itself. Neither is shown
        rather than shown as passing, because a check nobody ran is not a result.
      </p>
    </div>
  );
}

function TrailRung({
  icon,
  title,
  chip,
  children,
}: {
  icon: ReactNode;
  title: string;
  chip?: ReactNode;
  children: ReactNode;
}) {
  return (
    <div className="card px-5 py-4">
      <div className="mb-2.5 flex items-center gap-2.5">
        <TintTile icon={icon} size={28} />
        <h3 className="text-[14px] font-semibold tracking-[-0.01em]">{title}</h3>
        {chip}
      </div>
      {children}
    </div>
  );
}

/** A definition list, because these are facts about a record and read as pairs. */
function Facts({ rows }: { rows: [string, ReactNode][] }) {
  return (
    <dl className="grid grid-cols-1 gap-x-6 gap-y-1.5 sm:grid-cols-2">
      {rows.map(([label, value]) => (
        <div key={label} className="flex items-baseline justify-between gap-3">
          <dt className="text-[13px]" style={{ color: "var(--text-muted)" }}>
            {label}
          </dt>
          <dd className="text-[13.5px] font-medium">{value}</dd>
        </div>
      ))}
    </dl>
  );
}

/* ══ Words for enum values — never the raw token on a screen ═════════════════ */

function partUnitWords(rule: string): string {
  if (rule === "floor") return "Only whole units count";
  if (rule === "ceil") return "A part unit counts as a whole one";
  if (rule === "exact") return "Part units count exactly";
  return rule;
}

function rungWords(rung: string): string {
  const words: Record<string, string> = {
    tenant: "agency-wide",
    payer: "payer",
    service_type: "service",
    client: "client",
    client_service: "client-and-service",
  };
  return words[rung] ?? rung;
}

function roundingWords(rule: string): string {
  const words: Record<string, string> = {
    none: "None",
    nearest_1: "To the nearest minute",
    nearest_5: "To the nearest 5 minutes",
    nearest_6: "To the nearest 6 minutes",
    nearest_15: "To the nearest 15 minutes",
    manual: "Set by hand",
  };
  return words[rule] ?? rule;
}

function methodWords(method: string): string {
  if (method === "web") return "Recorded in the app";
  if (method === "manual") return "Added by hand, with a reason";
  return method;
}

/* ══ Dates ═══════════════════════════════════════════════════════════════════ */

const AGENCY_TZ = "America/New_York";

export function fmtStamp(iso: string | null): string {
  if (!iso) return UNKNOWN_FIGURE;
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return UNKNOWN_FIGURE;
  return d.toLocaleString("en-US", {
    timeZone: AGENCY_TZ,
    month: "short",
    day: "numeric",
    year: "numeric",
    hour: "numeric",
    minute: "2-digit",
  });
}

export function fmtDate(value: string | null): string {
  if (!value) return UNKNOWN_FIGURE;
  const d = new Date(`${value.slice(0, 10)}T00:00:00`);
  if (Number.isNaN(d.getTime())) return UNKNOWN_FIGURE;
  return d.toLocaleDateString("en-US", { month: "short", day: "numeric", year: "numeric" });
}

/** Whole days between a date and today, for the age lines. Never money, never rounded. */
export function daysSince(value: string | null): number | null {
  if (!value) return null;
  const then = new Date(value);
  if (Number.isNaN(then.getTime())) return null;
  const ms = Date.now() - then.getTime();
  if (ms < 0) return 0;
  return Math.floor(ms / 86_400_000);
}

/* ══ Authorisations ══════════════════════════════════════════════════════════ */

/**
 * One authorisation and its burn-down.
 *
 * REMAINING IS NOT A COLUMN AND IS NOT COMPUTED HERE. It is `authorized_minutes +
 * sum(minutes_delta)` over the append-only draw ledger, answered by
 * `app.authorization_balance` — the granted wrapper over the same inner body the
 * readiness gate reads. That is what makes it structurally impossible for this screen and
 * that gate to disagree about a client's remaining minutes. A stored counter, or a second
 * sum written here, could disagree with the history it claims to summarise, and on a
 * screen about somebody's authorised care that is not a rounding error.
 *
 * WHEN THE BALANCE IS UNKNOWN the meter is not drawn and the line says so. It does not
 * render a full bar, an empty bar, or a zero — each of those is a claim about how much
 * care a person has left, made out of a failed read.
 */
export function AuthorizationCard({
  payerName,
  authorizationRef,
  effectiveFrom,
  effectiveTo,
  lines,
  serviceNames,
  balances,
  balanceKnown,
  clientName,
  clientHref,
}: {
  payerName: string;
  authorizationRef: string;
  effectiveFrom: string;
  effectiveTo: string;
  lines: {
    id: string;
    service_type_id: string;
    unit_grain: string;
    minutes_per_unit: number;
    authorized_units: number;
    authorized_minutes: number;
  }[];
  serviceNames: Map<string, string>;
  balances: Map<string, number>;
  balanceKnown: boolean;
  clientName?: string;
  clientHref?: string;
}) {
  const status = windowStatus(effectiveFrom, effectiveTo);
  return (
    <div className="card px-5 py-4">
      <div className="flex flex-wrap items-center gap-3">
        <StatusChip status={status} />
        {clientName &&
          (clientHref ? (
            <Link href={clientHref} className="text-[14px] font-medium hover:underline">
              {clientName}
            </Link>
          ) : (
            <span className="text-[14px] font-medium">{clientName}</span>
          ))}
        <span className="text-[13.5px]" style={{ color: "var(--text-secondary)" }}>
          {payerName}
        </span>
        <span className="ms-auto text-[13px]" style={{ color: "var(--text-muted)" }}>
          {fmtDate(effectiveFrom)} – {fmtDate(effectiveTo)}
        </span>
      </div>

      {/* The payer's own reference for the grant — the string somebody reads back down a
          phone line. It lives on this AAL2, permission-gated screen and nowhere else: it
          never enters an audit payload, an outbox message, a notification or a prompt. */}
      <p className="mt-1.5 text-[13px]" style={{ color: "var(--text-muted)" }}>
        Payer reference {authorizationRef}
      </p>

      <div className="mt-3 space-y-3 border-t pt-3 hairline">
        {lines.length === 0 && (
          <p className="text-[13.5px]" style={{ color: "var(--text-muted)" }}>
            No services are listed on this authorisation.
          </p>
        )}
        {lines.map((line) => {
          const remaining = balances.get(line.id);
          const known = balanceKnown && typeof remaining === "number";
          const used = known ? line.authorized_minutes - (remaining as number) : null;
          const exhausted = known && (remaining as number) <= 0;
          return (
            <div key={line.id}>
              <div className="flex flex-wrap items-baseline justify-between gap-2">
                <p className="text-[13.5px] font-medium">
                  {serviceNames.get(line.service_type_id) ?? "(restricted)"}
                </p>
                <p className="text-[13px]" style={{ color: "var(--text-muted)" }}>
                  {line.authorized_units} {line.unit_grain} authorised
                  {" · "}
                  {formatMinutes(line.authorized_minutes) ?? UNKNOWN_FIGURE} in total
                  {" · "}
                  {line.minutes_per_unit} minutes to a {singular(line.unit_grain)}
                </p>
              </div>
              {known ? (
                <div className="mt-1.5">
                  <ProgressMeter
                    value={Math.max(0, used ?? 0)}
                    max={Math.max(1, line.authorized_minutes)}
                    tone={exhausted ? "danger" : nearlyGone(used, line.authorized_minutes) ? "warning" : "accent"}
                    ariaLabel={`Time used on ${serviceNames.get(line.service_type_id) ?? "this service"}`}
                    valueLabel={`${formatMinutes(used) ?? UNKNOWN_FIGURE} used of ${
                      formatMinutes(line.authorized_minutes) ?? UNKNOWN_FIGURE
                    }`}
                  />
                  <p className="mt-1 text-[13px]" style={{ color: "var(--text-muted)" }}>
                    {exhausted ? (
                      <>
                        No time left on this service. Care already given stays on the record;
                        more time needs a new authorisation from the payer.
                      </>
                    ) : (
                      <>{formatMinutes(remaining as number) ?? UNKNOWN_FIGURE} left</>
                    )}
                  </p>
                </div>
              ) : (
                <p className="mt-1.5 flex items-center gap-2 text-[13px]" style={{ color: "var(--text-muted)" }}>
                  <StatusChip status="auth_unknown" />
                  How much time is left couldn&rsquo;t be worked out just now. What the payer
                  authorised is shown above and is correct.
                </p>
              )}
            </div>
          );
        })}
      </div>
    </div>
  );
}

/** Active, ending soon, or ended — from the window alone. Never a claim about money. */
function windowStatus(from: string, to: string): string {
  const today = new Date();
  const start = new Date(`${from.slice(0, 10)}T00:00:00`);
  const end = new Date(`${to.slice(0, 10)}T23:59:59`);
  if (Number.isNaN(start.getTime()) || Number.isNaN(end.getTime())) return "auth_unknown";
  if (today > end) return "auth_expired";
  if (today < start) return "auth_active";
  const daysLeft = Math.floor((end.getTime() - today.getTime()) / 86_400_000);
  return daysLeft <= 14 ? "auth_expiring" : "auth_active";
}

function nearlyGone(used: number | null, authorized: number): boolean {
  if (used === null || authorized <= 0) return false;
  return used / authorized >= 0.8;
}

/** "hours" → "hour", so the per-unit sentence reads naturally in the payer's own word. */
function singular(grain: string): string {
  const g = grain.trim();
  if (g.toLowerCase().endsWith("ies")) return `${g.slice(0, -3)}y`;
  if (g.toLowerCase().endsWith("s")) return g.slice(0, -1);
  return g;
}
