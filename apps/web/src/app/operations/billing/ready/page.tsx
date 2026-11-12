import Link from "next/link";
import { AppShell } from "@/components/shell";
import { EmptyState, PageHeader, SectionTitle, StatusChip, Tabs } from "@/components/ui";
import { IconCheck, IconClock, IconInbox } from "@/components/icons";
import {
  BillingError,
  DegradedNote,
  HoldReason,
  VerifySessionStop,
  daysSince,
  fmtStamp,
} from "@/components/billing";
import { requirePerm } from "@/lib/profile";
import {
  nameOf,
  readAuthorizationLines,
  readBalances,
  readClientNames,
  readReadiness,
  readWorklist,
  sessionIsVerified,
  worstProblem,
  WORKLIST_LIMIT,
} from "@/lib/billing/read";
import { describeGap, primaryGap, tallyByPrimaryGap } from "@/lib/billing/gaps";

export const metadata = { title: "Ready to bill" };
export const dynamic = "force-dynamic";

const TABS = [
  { key: "held", label: "Held" },
  { key: "ready", label: "Ready" },
  { key: "unchecked", label: "Not checked yet" },
] as const;
type TabKey = (typeof TABS)[number]["key"];

const STATUSES: Record<TabKey, string[]> = {
  held: ["held"],
  ready: ["ready"],
  unchecked: ["not_ready"],
};

/**
 * Ready to bill — the work that is clear, and the work that is held with the one thing
 * that would unblock it.
 *
 * THE WHOLE DESIGN OF THIS SCREEN IS THAT IT IS NOT A WORK QUEUE FOR A BILLER. Every hold
 * is named in the language of the person who can clear it and links to the surface that
 * person already works in. There is no control here that duplicates one somewhere else:
 * a missing signature is not signed from a billing screen, and a clock correction is not
 * made from a billing screen. Two controls that write the same record are how two records
 * come to disagree.
 *
 * That has an unusual consequence worth stating out loud, because it looks like a bug:
 * **this screen is allowed to be empty, and empty is the success case.** A Maryland agency
 * of this size may have no dedicated biller at all — the role is the owner on a Sunday, or
 * a service that logs in twice a month. If everything was fixed by the people who caused
 * it before anyone opened this page, the page has done its job.
 *
 * WHERE THE VERDICTS COME FROM. `app.billing_readiness_batch` — the same rules as the
 * single-visit gate, called in a loop rather than re-expressed as a set-based query.
 * A faster second implementation would be two gates that can disagree about whether a
 * visit is billable, and that disagreement is invisible until somebody reconciles a queue
 * count against a detail screen months later, in front of a customer.
 *
 * WHAT NEVER APPEARS. The gate returns `{code, params}` and the params are ids and numbers
 * only — the database refuses anything else. All the English is in this bundle, keyed by
 * code. So no client name, no credential name, no authorisation reference and no note
 * ever travels inside a verdict; the names on this screen are refetched under RLS from
 * ids, and read "(restricted)" when RLS hides them.
 *
 * @trace ST-264, D-034 §7.2 §7.3, migration 0065, invariants 3, 5, 14
 */
export default async function ReadyToBillPage({
  searchParams,
}: {
  searchParams: Promise<{ tab?: string }>;
}) {
  await requirePerm("billing.read");
  const { tab: rawTab } = await searchParams;
  const tab: TabKey = TABS.some((t) => t.key === rawTab) ? (rawTab as TabKey) : "held";

  const verified = await sessionIsVerified();
  if (!verified.verified) {
    return (
      <Shell tab={tab} counts={null}>
        <VerifySessionStop what="Work waiting to be billed" certain={verified.certain} />
      </Shell>
    );
  }

  const worklist = await readWorklist(STATUSES[tab]);

  if (worklist.problem === "unavailable") {
    return (
      <Shell tab={tab} counts={null}>
        <BillingError subject="the billing queue" retryHref={href(tab)} />
      </Shell>
    );
  }

  const visits = worklist.data;
  const readiness = await readReadiness(visits.map((v) => v.id));
  const clientNames = await readClientNames(visits.map((v) => v.client_id ?? ""));
  const pageProblem = worstProblem(worklist.problem, readiness.problem, clientNames.problem);

  const verdicts = [...readiness.data.values()];
  const tally = tallyByPrimaryGap(verdicts);

  /**
   * The second sentence of an `authorization_exhausted` hold, refetched rather than read
   * out of the gap's params — see `readAuthorizationLines`. Two queries for the whole
   * page, and only when some hold actually needs them.
   */
  const exhaustedLineIds = verdicts.flatMap((v) =>
    v.gaps
      .filter((g) => g.code === "authorization_exhausted")
      .map((g) => String(g.params?.authorization_line_id ?? ""))
      .filter(Boolean)
  );
  const [lines, lineBalances] = await Promise.all([
    readAuthorizationLines(exhaustedLineIds),
    readBalances(exhaustedLineIds),
  ]);

  /**
   * Minutes → hours, to one decimal place, by integer arithmetic.
   *
   * Not money — `authorized_minutes` and the draw ledger are `int` columns, so dividing
   * them is exact and legitimate. It is done in tenths (`minutes / 6`) and assembled from
   * string parts anyway, so that nothing in this layer reaches for `toFixed` on a
   * division result. That habit is the one that quietly misrounds a rate three files away.
   */
  function hoursOf(minutes: number): string {
    const tenths = Math.round(minutes / 6);
    const whole = Math.floor(tenths / 10);
    const rest = tenths % 10;
    return rest === 0 ? String(whole) : `${whole}.${rest}`;
  }

  /** `null` whenever any half is unknown — the copy then renders its first sentence alone. */
  function balanceFor(gap: { code: string; params?: Record<string, string | number> | null }) {
    if (gap.code !== "authorization_exhausted") return null;
    const lineId = String(gap.params?.authorization_line_id ?? "");
    const line = lines.data.get(lineId);
    const remaining = lineBalances.data.get(lineId);
    if (!line || typeof remaining !== "number") return null;
    const used = line.authorized_minutes - remaining;
    if (used < 0) return null;
    return { usedHours: hoursOf(used), authorizedHours: hoursOf(line.authorized_minutes) };
  }

  return (
    <Shell tab={tab} counts={{ shown: visits.length }}>
      {pageProblem && (
        <DegradedNote problem={pageProblem} subject="the billing queue" retryHref={href(tab)} />
      )}

      {/* The summary that turns a queue into a decision: which single hold is costing the
          most, so somebody can go and clear a category rather than a row. */}
      {tally.length > 0 && (
        <>
          <SectionTitle icon={<IconClock />}>What is holding work up</SectionTitle>
          <div className="mb-6 grid grid-cols-1 gap-3 sm:grid-cols-2 lg:grid-cols-3">
            {tally.slice(0, 6).map(({ code, count }) => {
              const copy = describeGap({ code });
              return (
                <div key={code} className="card px-5 py-4" data-gap-code={code}>
                  <div className="flex items-baseline justify-between gap-3">
                    <p className="text-[14px] font-medium">{copy.what}</p>
                    <span className="tabular text-[20px] font-semibold leading-none">{count}</span>
                  </div>
                  <p className="mt-1.5 text-[13px] leading-relaxed" style={{ color: "var(--text-muted)" }}>
                    Cleared by: {copy.owner}
                  </p>
                  {copy.href && copy.hrefLabel && (
                    <Link
                      href={copy.href}
                      className="mt-2 inline-block text-[13px] underline underline-offset-2"
                      style={{ color: "var(--accent-text)" }}
                    >
                      {copy.hrefLabel}
                    </Link>
                  )}
                </div>
              );
            })}
          </div>
        </>
      )}

      <SectionTitle icon={<IconInbox />}>
        {tab === "ready" ? "Ready to bill" : tab === "unchecked" ? "Not checked yet" : "Held"}
      </SectionTitle>

      {visits.length === 0 ? (
        <EmptyState
          icon={<IconCheck />}
          title={emptyTitle(tab, Boolean(pageProblem))}
          body={emptyBody(tab, Boolean(pageProblem))}
          action={
            <Link href="/operations/billing" className="btn btn-secondary btn-sm">
              Back to billing
            </Link>
          }
        />
      ) : (
        <div className="space-y-2">
          {visits.map((visit) => {
            const verdict = readiness.data.get(visit.id) ?? null;
            const lead = verdict ? primaryGap(verdict.gaps) : null;
            const others = verdict && lead ? verdict.gaps.filter((g) => g.code !== lead.code) : [];
            const waiting = daysSince(visit.scheduled_end);
            return (
              <div key={visit.id} className="card px-5 py-4">
                <div className="flex flex-wrap items-center gap-3">
                  <StatusChip status={`billing_${visit.billing_status}`} />
                  <span className="text-[14px] font-medium">
                    {nameOf(clientNames.data, visit.client_id)}
                  </span>
                  <span className="text-[13px]" style={{ color: "var(--text-muted)" }}>
                    {fmtStamp(visit.scheduled_start)}
                  </span>
                  {waiting !== null && (
                    <span className="text-[13px]" style={{ color: "var(--text-muted)" }}>
                      Waiting {waiting} {waiting === 1 ? "day" : "days"}
                    </span>
                  )}
                  <Link
                    href={`/operations/exceptions?visit=${visit.id}`}
                    className="ms-auto text-[13px] underline underline-offset-2"
                    style={{ color: "var(--accent-text)" }}
                  >
                    Open the visit
                  </Link>
                </div>

                {/* The one action that would unblock it, and nothing competing with it. */}
                {lead && (
                  <div className="mt-3 border-t pt-3 hairline">
                    <HoldReason gap={lead} balance={balanceFor(lead)} compact />
                    {others.length > 0 && (
                      <details className="mt-2">
                        <summary
                          className="cursor-pointer text-[13px]"
                          style={{ color: "var(--text-muted)" }}
                        >
                          {others.length} more {others.length === 1 ? "thing" : "things"} to sort
                          out after this one
                        </summary>
                        <div className="mt-2 space-y-3">
                          {others.map((gap, i) => (
                            <HoldReason
                              key={`${gap.code}-${i}`}
                              gap={gap}
                              balance={balanceFor(gap)}
                              compact
                            />
                          ))}
                        </div>
                      </details>
                    )}
                  </div>
                )}

                {verdict?.ready && (
                  <p className="mt-3 border-t pt-3 text-[13.5px] leading-relaxed hairline" style={{ color: "var(--text-muted)" }}>
                    Every check passed, against the authorisation on file for this service
                    and date. A person bills this when they are ready — nothing here does it
                    on its own.
                  </p>
                )}

                {!verdict && (
                  <p className="mt-3 border-t pt-3 text-[13.5px] leading-relaxed hairline" style={{ color: "var(--text-muted)" }}>
                    The checks could not be read for this visit, so no reason is shown. The
                    visit and everything on it are unchanged.
                  </p>
                )}
              </div>
            );
          })}
          {visits.length >= WORKLIST_LIMIT && (
            <p className="px-1 pt-2 text-[13px]" style={{ color: "var(--text-muted)" }}>
              Showing the {WORKLIST_LIMIT} oldest. Clear some and the next ones appear —
              this is a working queue, not a report.
            </p>
          )}
        </div>
      )}
    </Shell>
  );
}

function emptyTitle(tab: TabKey, degraded: boolean): string {
  if (degraded) return "Nothing could be listed";
  if (tab === "ready") return "Nothing is waiting to be billed";
  if (tab === "unchecked") return "Everything approved has been checked";
  return "Nothing is held";
}

function emptyBody(tab: TabKey, degraded: boolean): string {
  if (degraded) {
    return "This list could not be read, so it is not a statement that there is nothing here. Everything already recorded is exactly where it was.";
  }
  if (tab === "ready") {
    return "Work that passes every check lands here. An empty list usually means it has already been billed, not that nothing was done.";
  }
  if (tab === "unchecked") {
    return "Every approved visit has been through the checks. New ones appear here as hours are approved.";
  }
  return "Nothing is being held back. When a visit is missing something it needs — a signature, an approval, an authorisation — it appears here with the reason and the person who can sort it out.";
}

function href(tab: TabKey): string {
  return tab === "held" ? "/operations/billing/ready" : `/operations/billing/ready?tab=${tab}`;
}

function Shell({
  tab,
  counts,
  children,
}: {
  tab: TabKey;
  counts: { shown: number } | null;
  children: React.ReactNode;
}) {
  return (
    <AppShell active="/operations">
      <div className="rise">
        <nav className="mb-4 text-[13px]" aria-label="Breadcrumb" style={{ color: "var(--text-muted)" }}>
          <Link href="/operations" className="hover:underline">
            Operations
          </Link>
          <span className="mx-1.5">/</span>
          <Link href="/operations/billing" className="hover:underline">
            Billing
          </Link>
          <span className="mx-1.5">/</span>
          <span style={{ color: "var(--text-secondary)" }}>Ready to bill</span>
        </nav>
        <PageHeader
          title="Ready to bill"
          sub={
            counts
              ? `${counts.shown} ${counts.shown === 1 ? "visit" : "visits"} on this list`
              : "Work that is clear, and work that is waiting on somebody"
          }
        />
        <div className="mb-5">
          <Tabs
            items={TABS.map((t) => ({ href: href(t.key), label: t.label }))}
            active={href(tab)}
            label="Billing queue"
          />
        </div>
        {children}
      </div>
    </AppShell>
  );
}
