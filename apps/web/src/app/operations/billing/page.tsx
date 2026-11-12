import Link from "next/link";
import { AppShell } from "@/components/shell";
import { MetricTile, PageHeader, SectionTitle, StatusChip } from "@/components/ui";
import { IconAlert, IconCheck, IconClock, IconInbox, IconShield } from "@/components/icons";
import {
  BillingError,
  DegradedNote,
  Money,
  ProvenanceTrail,
  VerifySessionStop,
  daysSince,
  fmtStamp,
} from "@/components/billing";
import { requirePerm } from "@/lib/profile";
import { supabaseServer } from "@/lib/supabase/server";
import {
  RESTRICTED_NAME,
  nameOf,
  readBuckets,
  readClientNames,
  readPayerNames,
  readProvenance,
  readRecentCharges,
  sessionIsVerified,
  worstProblem,
} from "@/lib/billing/read";

export const metadata = { title: "Billing" };
export const dynamic = "force-dynamic";

/**
 * Billing — what the agency has delivered, and how much of it has turned into money owed.
 *
 * WHAT THIS SCREEN IS. Three buckets and their ages. It is the answer to the only
 * question an owner actually asks on a Sunday: *we did the work — where is it?*
 *
 *   A · Delivered, hours not approved   ← the leak nobody was watching
 *   B · Approved and held               ← the queue, with the reason for each hold
 *   C · Ready, not yet billed           ← the backlog
 *
 * BUCKET A IS THE POINT OF THE SCREEN AND IT IS FIRST FOR A REASON. Every earlier version
 * of this metric defined "unbilled" as work that was already approved, which by
 * construction cannot see a visit whose hours nobody ever approved — and unapproved
 * delivered care is the largest real revenue leak in home care. The measurement designed
 * to find the leak was blind to exactly it. That is why bucket A is rendered in the
 * loudest state on the page and why its age is printed next to it.
 *
 * WHAT THIS SCREEN DELIBERATELY DOES NOT SHOW, AND WHY IT SAYS SO.
 *
 *  · **No dollar total.** Not an oversight and not a placeholder. Summing money in a
 *    render pass produces a figure nobody can reproduce from the rows and nobody can read
 *    back to a payer, so `money.ts` exports no `sum` at all. A total is a Postgres
 *    aggregate or it is nothing, and no such aggregate exists in this layer yet. The
 *    screen reports counts, which are true, instead of a total, which would look better.
 *
 *  · **No days-sales-outstanding, no denial rate, no collection rate.** All four require
 *    knowing what a payer did with a claim, and this product records no payment, no
 *    remittance and no receivable — by concept, which is the boundary that keeps it from
 *    becoming an accounting book of record. A dashboard showing them would be inventing
 *    numbers. The screen says this in its own words rather than leaving a reader to
 *    wonder why the usual figures are missing.
 *
 * WHAT IT MEASURES INSTEAD, honestly: did bucket A shrink, and how old is the oldest
 * thing in it. Both are ours and both are computable on day one.
 *
 * PERMISSIONS AND PHI. `billing.read` opens the page; `billing.amounts` is asked
 * separately, and a reader without it sees every count, every hold and every age with the
 * money columns absent and a sentence saying so — not a broken screen and not a silent
 * one. All of it is AAL2, because a hold names a client.
 *
 * @trace ST-264, D-034 §7.1 §7.2 §9.1 §9.2, invariants 3, 5, 13, 14
 */
export default async function BillingPage() {
  await requirePerm("billing.read");
  const supabase = await supabaseServer();

  const [verified, buckets, canSeeAmounts] = await Promise.all([
    sessionIsVerified(),
    readBuckets(),
    supabase.schema("app").rpc("has_perm", { p: "billing.amounts" }),
  ]);

  // An unverified session is filtered to nothing by RLS, so this must be asked BEFORE any
  // conclusion is drawn from an empty result. "Nothing to bill" from a closed door is the
  // most expensive false statement this screen could make.
  if (!verified.verified) {
    return (
      <Shell>
        <VerifySessionStop what="Billing" certain={verified.certain} />
      </Shell>
    );
  }

  if (buckets.problem === "unavailable" && buckets.data.deliveredUnapproved === null) {
    return (
      <Shell>
        <BillingError subject="billing" retryHref="/operations/billing" />
      </Shell>
    );
  }

  /**
   * `billable_charge` refuses the WHOLE TABLE to a reader without `billing.amounts`:
   * RLS gates rows and not columns, and every column of that table either is money or
   * points at money, so 0067 declines to half-build a column split. That has a
   * consequence this screen must handle deliberately rather than discover — a reader with
   * `billing.read` alone gets ZERO charge rows, and an empty list rendered as "nothing has
   * been billed yet" would be the empty-board-that-is-really-a-closed-door defect, on the
   * one screen where it costs the most. So the list is not even fetched, and the reason is
   * said out loud. Counts still come from `public.visit`, which this reader may read.
   */
  const showMoney = canSeeAmounts.data === true;
  const charges = showMoney
    ? await readRecentCharges(8)
    : { data: [] as Awaited<ReturnType<typeof readRecentCharges>>["data"], problem: null };
  const b = buckets.data;
  const oldestDays = daysSince(b.oldestUnapproved);
  const pageProblem = worstProblem(buckets.problem, charges.problem);

  const clientIds = charges.data.map((c) => c.client_id);
  const payerIds = charges.data.map((c) => c.payer_id);
  const [clientNames, payerNames] = await Promise.all([
    readClientNames(clientIds),
    readPayerNames(payerIds),
  ]);

  return (
    <Shell>
      {pageProblem && (
        <DegradedNote problem={pageProblem} subject="billing" retryHref="/operations/billing" />
      )}

      {!showMoney && (
        <div className="card mb-5 px-5 py-4" role="status">
          <p className="text-[14px] font-semibold tracking-[-0.01em]">
            Amounts and individual charges are closed to your account
          </p>
          <p className="mt-1 text-[13.5px] leading-relaxed" style={{ color: "var(--text-muted)" }}>
            You can see every count, every hold, and how long work has been waiting — which is
            everything needed to clear a hold. Rates and the charges built from them need a
            separate permission, so they are not shown at all rather than shown as blanks.
            Ask an administrator if you need them.
          </p>
        </div>
      )}

      <div className="mb-3 grid grid-cols-2 gap-3 lg:grid-cols-4">
        <MetricTile
          label="Delivered, hours not approved"
          value={b.deliveredUnapproved ?? "—"}
          icon={<IconAlert />}
          tone="danger"
          hint={
            oldestDays === null
              ? "Nobody has approved these hours yet"
              : `Oldest waiting ${oldestDays} ${oldestDays === 1 ? "day" : "days"}`
          }
        />
        <MetricTile
          label="Approved, on hold"
          value={b.held ?? "—"}
          icon={<IconClock />}
          tone="warning"
          hint="Each one has a reason and an owner"
        />
        <MetricTile
          label="Ready to bill"
          value={b.ready ?? "—"}
          icon={<IconCheck />}
          tone="success"
          hint="Checked and clear"
        />
        <MetricTile
          label="Billed"
          value={b.charged ?? "—"}
          icon={<IconShield />}
          tone="accent"
          hint="Work that reached a charge"
        />
      </div>

      <div className="mb-6 space-y-2 text-[13.5px] leading-relaxed" style={{ color: "var(--text-muted)" }}>
        <p>
          The first tile is the one that matters. Work nobody has approved cannot be billed
          and does not appear in any queue, so it is easy to have and hard to notice —
          {b.notChecked !== null && b.notChecked > 0 ? (
            <>
              {" "}
              and a further {b.notChecked} approved{" "}
              {b.notChecked === 1 ? "visit has" : "visits have"} not been checked yet.
            </>
          ) : (
            " and it is counted here first for that reason."
          )}{" "}
          <Link
            href="/operations/timesheets"
            className="underline underline-offset-2"
            style={{ color: "var(--accent-text)" }}
          >
            Approve hours
          </Link>{" "}
          clears it.
        </p>
        <p>
          These are counts, not totals. This product records what care was authorised, what
          was verified and approved, and what is owed for it — it records no payment and no
          remittance, so it cannot tell you what has been collected, how long invoices have
          been outstanding, or what a payer decided. Those live with whoever books the money.
          What is measured here is ours: how much delivered work is still waiting, and how long
          it has been waiting.
        </p>
      </div>

      <div className="mb-4 flex flex-wrap gap-2">
        <Link href="/operations/billing/ready" className="btn btn-primary btn-sm">
          <IconInbox width={15} height={15} />
          Work ready and held
        </Link>
        <Link href="/operations/authorizations" className="btn btn-secondary btn-sm">
          Authorisations
        </Link>
      </div>

      <SectionTitle icon={<IconShield />}>Recently billed</SectionTitle>
      {!showMoney ? (
        <div className="card px-5 py-8 text-center">
          <p className="text-[14px] font-medium">Charges aren&rsquo;t shown for your account</p>
          <p className="mx-auto mt-1.5 max-w-md text-[13.5px] leading-relaxed" style={{ color: "var(--text-muted)" }}>
            This isn&rsquo;t an empty list — it&rsquo;s a closed one. The count above is the
            number of visits that reached a charge, and it is accurate.
          </p>
        </div>
      ) : charges.data.length === 0 ? (
        <div className="card px-5 py-8 text-center">
          <p className="text-[14px] font-medium">Nothing has been billed yet</p>
          <p className="mx-auto mt-1.5 max-w-md text-[13.5px] leading-relaxed" style={{ color: "var(--text-muted)" }}>
            {charges.problem
              ? "Charges could not be read just now, so this list is not a statement that none exist."
              : "When approved work passes its checks and a person bills it, each charge appears here with the whole trail behind it — the approval, and the clock it started from."}
          </p>
        </div>
      ) : (
        <div className="space-y-2">
          {charges.data.map((charge) => (
            <details key={charge.id} className="card px-5 py-4">
              <summary className="flex cursor-pointer flex-wrap items-center gap-3 text-[14px]">
                <StatusChip status={charge.kind === "reversal" ? "charge_reversal" : "charge_charge"} />
                <span className="font-medium">{nameOf(clientNames.data, charge.client_id)}</span>
                <span style={{ color: "var(--text-muted)" }}>
                  {nameOf(payerNames.data, charge.payer_id)}
                </span>
                <span className="ms-auto flex items-center gap-4">
                  {showMoney ? (
                    <Money value={charge.amount} />
                  ) : (
                    <span className="text-[13px]" style={{ color: "var(--text-muted)" }}>
                      Amount hidden
                    </span>
                  )}
                  <span className="text-[13px]" style={{ color: "var(--text-muted)" }}>
                    {fmtStamp(charge.created_at)}
                  </span>
                </span>
              </summary>
              <div className="mt-4 border-t pt-4 hairline">
                {/* The drill-down. Opened per row rather than fetched for the whole list:
                    a trail is three more reads, and nobody opens eight of them at once. */}
                <ChargeTrail
                  chargeId={charge.id}
                  clientName={nameOf(clientNames.data, charge.client_id)}
                  payerName={nameOf(payerNames.data, charge.payer_id)}
                />
              </div>
            </details>
          ))}
        </div>
      )}
    </Shell>
  );
}

/** The trail for one charge, read on demand. */
async function ChargeTrail({
  chargeId,
  clientName,
  payerName,
}: {
  chargeId: string;
  clientName: string;
  payerName: string;
}) {
  const provenance = await readProvenance(chargeId);
  const approverId = provenance.data.segment?.approved_by ?? null;

  // The approver's name is refetched under RLS from the id on the segment — it never
  // travelled in a payload to get here. A name RLS hides reads as "(restricted)" rather
  // than as a blank, so a narrowed view is visible as a narrowed view.
  let approverName = RESTRICTED_NAME;
  if (approverId) {
    const supabase = await supabaseServer();
    const { data } = await supabase
      .from("app_user")
      .select("full_name")
      .eq("id", approverId)
      .maybeSingle();
    approverName = (data as { full_name: string } | null)?.full_name ?? RESTRICTED_NAME;
  }
  return (
    <ProvenanceTrail
      provenance={provenance.data}
      clientName={clientName}
      payerName={payerName}
      approverName={approverName}
    />
  );
}

function Shell({ children }: { children: React.ReactNode }) {
  return (
    <AppShell active="/operations">
      <div className="rise">
        <nav className="mb-4 text-[13px]" aria-label="Breadcrumb" style={{ color: "var(--text-muted)" }}>
          <Link href="/operations" className="hover:underline">
            Operations
          </Link>
          <span className="mx-1.5">/</span>
          <span style={{ color: "var(--text-secondary)" }}>Billing</span>
        </nav>
        <PageHeader title="Billing" sub="What has been delivered, and how much of it is waiting" />
        {children}
      </div>
    </AppShell>
  );
}
