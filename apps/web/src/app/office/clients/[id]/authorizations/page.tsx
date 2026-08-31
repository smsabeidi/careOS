import Link from "next/link";
import { notFound } from "next/navigation";
import { AppShell } from "@/components/shell";
import { EmptyState, PageHeader, SectionTitle } from "@/components/ui";
import { IconClipboard } from "@/components/icons";
import {
  AuthorizationCard,
  BillingError,
  DegradedNote,
  VerifySessionStop,
} from "@/components/billing";
import { requirePerm } from "@/lib/profile";
import { supabaseServer } from "@/lib/supabase/server";
import {
  nameOf,
  readAuthorizations,
  readBalances,
  readPayerNames,
  readServiceTypeNames,
  sessionIsVerified,
  worstProblem,
} from "@/lib/billing/read";

export const metadata = { title: "Authorisations" };
export const dynamic = "force-dynamic";

/**
 * One client's authorisations — the chart tab.
 *
 * SAME DATA, DIFFERENT QUESTION. `/operations/authorizations` answers "where are we across
 * the agency"; this answers "what is this person covered for, and for how much longer",
 * which is the question a coordinator has open while they are booking care for them.
 *
 * WHY IT IS ITS OWN ROUTE RATHER THAN A PANEL ON THE CHART. The chart is read by people
 * with clinical access; this is read by people with `authorization.read`, and those are
 * not the same set. Keeping the surface separate keeps the permission honest — a panel
 * would either widen who sees a payer's reference number or render as a hole in somebody's
 * chart, and both are worse than a tab that some readers do not have.
 *
 * WHAT IS NOT HERE. No diagnosis, no note, no assessment — nothing clinical at all. This
 * screen is about what a payer agreed to and how much of it is left. A dollar, and an
 * authorisation, must never be a back door into a chart.
 *
 * @trace ST-264, D-034 §7.1, migrations 0063–0064, invariants 3, 5, 14
 */
export default async function ClientAuthorizationsPage({
  params,
}: {
  params: Promise<{ id: string }>;
}) {
  await requirePerm("authorization.read");
  const { id } = await params;

  const supabase = await supabaseServer();
  const { data: client } = await supabase
    .from("client")
    .select("id, first_name, last_name")
    .eq("id", id)
    .maybeSingle();

  // A client this reader cannot see and a client that does not exist must look the same.
  if (!client) notFound();
  const name = `${(client as { first_name: string }).first_name} ${
    (client as { last_name: string }).last_name
  }`.trim();

  const verified = await sessionIsVerified();
  if (!verified.verified) {
    return (
      <Shell clientId={id} name={name}>
        <VerifySessionStop what="Authorisations" certain={verified.certain} />
      </Shell>
    );
  }

  const authorizations = await readAuthorizations({ clientId: id });

  if (authorizations.problem === "unavailable") {
    return (
      <Shell clientId={id} name={name}>
        <BillingError
          subject="this client's authorisations"
          retryHref={`/office/clients/${id}/authorizations`}
        />
      </Shell>
    );
  }

  const records = authorizations.data;
  const [balances, payerNames, serviceNames] = await Promise.all([
    readBalances(records.flatMap((a) => a.lines.map((l) => l.id))),
    readPayerNames(records.map((a) => a.payer_id)),
    readServiceTypeNames(records.flatMap((a) => a.lines.map((l) => l.service_type_id))),
  ]);

  const balanceKnown = balances.problem === null;
  const pageProblem = worstProblem(
    authorizations.problem,
    balances.problem,
    payerNames.problem,
    serviceNames.problem
  );

  return (
    <Shell clientId={id} name={name}>
      {pageProblem && (
        <DegradedNote
          problem={pageProblem}
          subject="this client's authorisations"
          retryHref={`/office/clients/${id}/authorizations`}
        />
      )}

      <SectionTitle icon={<IconClipboard />}>On file for {name}</SectionTitle>

      {records.length === 0 ? (
        <EmptyState
          icon={<IconClipboard />}
          title={
            pageProblem
              ? "Authorisations couldn't be listed"
              : "Nothing is on file for this client"
          }
          body={
            pageProblem
              ? "This list could not be read, so it is not a statement that there are none. Nothing has been changed."
              : "Visits for a service with no authorisation on file are held rather than billed. Recording what the payer agreed to clears that, and does not change anything already recorded."
          }
          action={
            <Link href={`/office/clients/${id}`} className="btn btn-secondary btn-sm">
              Back to the chart
            </Link>
          }
        />
      ) : (
        <div className="space-y-3">
          {records.map((a) => (
            <AuthorizationCard
              key={a.id}
              payerName={nameOf(payerNames.data, a.payer_id)}
              authorizationRef={a.authorization_ref}
              effectiveFrom={a.effective_from}
              effectiveTo={a.effective_to}
              lines={a.lines}
              serviceNames={serviceNames.data}
              balances={balances.data}
              balanceKnown={balanceKnown}
            />
          ))}
          <p className="px-1 pt-2 text-[13.5px] leading-relaxed" style={{ color: "var(--text-muted)" }}>
            Time is used when somebody approves hours for a visit. Every use names the
            approved work it came from, and a correction adds an entry rather than changing
            one — so the history always adds up to what is shown.
          </p>
        </div>
      )}
    </Shell>
  );
}

function Shell({
  clientId,
  name,
  children,
}: {
  clientId: string;
  name: string;
  children: React.ReactNode;
}) {
  return (
    <AppShell active="/office/clients">
      <div className="rise">
        <nav className="mb-4 text-[13px]" aria-label="Breadcrumb" style={{ color: "var(--text-muted)" }}>
          <Link href="/office/clients" className="hover:underline">
            Clients
          </Link>
          <span className="mx-1.5">/</span>
          <Link href={`/office/clients/${clientId}`} className="hover:underline">
            {name}
          </Link>
          <span className="mx-1.5">/</span>
          <span style={{ color: "var(--text-secondary)" }}>Authorisations</span>
        </nav>
        <PageHeader title="Authorisations" sub={`What payers have agreed to for ${name}`} />
        {children}
      </div>
    </AppShell>
  );
}
