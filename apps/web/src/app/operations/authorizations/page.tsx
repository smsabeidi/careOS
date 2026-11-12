import Link from "next/link";
import { AppShell } from "@/components/shell";
import { EmptyState, MetricTile, PageHeader, SectionTitle } from "@/components/ui";
import { IconAlert, IconCheck, IconClipboard, IconClock } from "@/components/icons";
import {
  AuthorizationCard,
  BillingError,
  DegradedNote,
  VerifySessionStop,
} from "@/components/billing";
import { requirePerm } from "@/lib/profile";
import {
  nameOf,
  readAuthorizations,
  readBalances,
  readClientNames,
  readPayerNames,
  readServiceTypeNames,
  sessionIsVerified,
  worstProblem,
} from "@/lib/billing/read";

export const metadata = { title: "Authorisations" };
export const dynamic = "force-dynamic";

/**
 * Authorisations — what payers have agreed to across every client, and how much is left.
 *
 * WHAT AN AUTHORISATION IS HERE. A human read a payer's document and typed what it said:
 * the payer's own reference, the window, the service, the payer's own word for the unit,
 * how many minutes are in one of those units, and how a part unit folds. That last one has
 * no default anywhere in the schema, deliberately — whether a seven-minute visit against a
 * fifteen-minute unit consumes one unit, none, or a fraction is a payer's rule, and a
 * default would quietly make an engineer's guess into this product's eligibility decision
 * on every authorisation nobody thought about.
 *
 * EVERYTHING IS STORED IN MINUTES and converted once, at the moment a person records it,
 * where they can see the conversion and correct it. Subtracting approved *minutes* from
 * authorised *units* is dimensionally meaningless, and the bug that produces is precisely
 * why the unit shape is carried as data on the row instead of assumed.
 *
 * REMAINING IS A SUM OVER A LEDGER, NEVER A COUNTER. Consumption is negative minutes,
 * a release is positive, and every entry names the approved work segment it is about —
 * so time cannot be consumed for work nobody approved without forging a row on a table
 * that has no write permission at all. This screen does not do that sum: it asks
 * `app.authorization_balance`, which shares its body with the readiness gate, so the two
 * cannot disagree about a client's remaining minutes. When that answer is unavailable the
 * card says so and still shows what was authorised, rather than drawing a bar that is a
 * guess about somebody's care.
 *
 * @trace ST-264, D-034 §4 §7.1, migrations 0063–0065, invariants 3, 5, 13, 14
 */
export default async function AuthorizationsPage() {
  await requirePerm("authorization.read");

  const verified = await sessionIsVerified();
  if (!verified.verified) {
    return (
      <Shell>
        <VerifySessionStop what="Authorisations" certain={verified.certain} />
      </Shell>
    );
  }

  const authorizations = await readAuthorizations({ limit: 100 });

  if (authorizations.problem === "unavailable") {
    return (
      <Shell>
        <BillingError subject="authorisations" retryHref="/operations/authorizations" />
      </Shell>
    );
  }

  const records = authorizations.data;
  const lineIds = records.flatMap((a) => a.lines.map((l) => l.id));

  const [balances, clientNames, payerNames, serviceNames] = await Promise.all([
    readBalances(lineIds),
    readClientNames(records.map((a) => a.client_id)),
    readPayerNames(records.map((a) => a.payer_id)),
    readServiceTypeNames(records.flatMap((a) => a.lines.map((l) => l.service_type_id))),
  ]);

  const balanceKnown = balances.problem === null;
  const pageProblem = worstProblem(
    authorizations.problem,
    balances.problem,
    clientNames.problem,
    payerNames.problem,
    serviceNames.problem
  );

  // Counts only. Deliberately not a total of authorised hours across clients: adding up
  // what different payers granted different people produces a number that means nothing
  // and that nobody could act on.
  const exhausted = countExhausted(records, balances.data, balanceKnown);
  const endingSoon = records.filter((a) => endsWithin(a.effective_to, 14)).length;

  return (
    <Shell>
      {pageProblem && (
        <DegradedNote
          problem={pageProblem}
          subject="authorisations"
          retryHref="/operations/authorizations"
        />
      )}

      <div className="mb-6 grid grid-cols-2 gap-3 lg:grid-cols-3">
        <MetricTile
          label="Authorisations on file"
          value={records.length}
          icon={<IconClipboard />}
          hint="Current versions, revocations excluded"
        />
        <MetricTile
          label="Ending within 14 days"
          value={endingSoon}
          icon={<IconClock />}
          tone="warning"
          hint="Renew before the last covered day"
        />
        <MetricTile
          label="Out of time"
          value={balanceKnown ? exhausted : "—"}
          icon={balanceKnown && exhausted > 0 ? <IconAlert /> : <IconCheck />}
          tone={balanceKnown && exhausted > 0 ? "danger" : "success"}
          hint={balanceKnown ? "Visits on these will be held" : "Time left couldn't be worked out"}
        />
      </div>

      <p className="mb-6 max-w-3xl text-[13.5px] leading-relaxed" style={{ color: "var(--text-muted)" }}>
        Each card shows what a payer authorised and how much of it has been used. Time is
        used when somebody approves hours for a visit — never when a visit is booked, and
        never on its own. Care that was already given stays on the record whatever an
        authorisation says.
      </p>

      <SectionTitle icon={<IconClipboard />}>All authorisations</SectionTitle>

      {records.length === 0 ? (
        <EmptyState
          icon={<IconClipboard />}
          title={pageProblem ? "Authorisations couldn't be listed" : "No authorisations on file"}
          body={
            pageProblem
              ? "This list could not be read, so it is not a statement that there are none. Nothing has been changed."
              : "When somebody records what a payer has agreed to for a client, it appears here with the time left on it. Visits for a service with nothing on file are held rather than billed."
          }
          action={
            <Link href="/operations/billing" className="btn btn-secondary btn-sm">
              Back to billing
            </Link>
          }
        />
      ) : (
        <div className="space-y-3">
          {records.map((a) => (
            <AuthorizationCard
              key={a.id}
              clientName={nameOf(clientNames.data, a.client_id)}
              clientHref={`/office/clients/${a.client_id}/authorizations`}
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
        </div>
      )}
    </Shell>
  );
}

function countExhausted(
  records: { lines: { id: string }[] }[],
  balances: Map<string, number>,
  known: boolean
): number {
  if (!known) return 0;
  return records.filter((a) =>
    a.lines.some((l) => {
      const left = balances.get(l.id);
      return typeof left === "number" && left <= 0;
    })
  ).length;
}

function endsWithin(to: string, days: number): boolean {
  const end = new Date(`${to.slice(0, 10)}T23:59:59`);
  if (Number.isNaN(end.getTime())) return false;
  const ms = end.getTime() - Date.now();
  return ms >= 0 && ms <= days * 86_400_000;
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
          <span style={{ color: "var(--text-secondary)" }}>Authorisations</span>
        </nav>
        <PageHeader
          title="Authorisations"
          sub="What payers have agreed to, and how much time is left"
        />
        {children}
      </div>
    </AppShell>
  );
}
