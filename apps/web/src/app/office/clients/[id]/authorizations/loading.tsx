import { AppShell } from "@/components/shell";
import { PageHeader } from "@/components/ui";

/**
 * Layout-mirroring skeleton (docs/10 §8) for one client's authorisations.
 *
 * The client's name is not rendered here even though the route knows the id: a name is
 * refetched under RLS, and a loading frame is not the place to find out whether this
 * reader may see it. The heading is the stable half.
 */
export default function Loading() {
  return (
    <AppShell active="/office/clients" skeleton>
      <div aria-busy="true" aria-label="Loading authorisations">
        <div className="skeleton mb-4 h-3 w-52" />
        <PageHeader title="Authorisations" sub="What payers have agreed to" />

        <div className="skeleton mb-3 h-4 w-44" />
        <div className="space-y-3">
          {Array.from({ length: 2 }).map((_, i) => (
            <div key={i} className="card px-5 py-4">
              <div className="flex items-center gap-3">
                <div className="skeleton h-6 w-20 shrink-0 rounded-full" />
                <div className="skeleton h-3.5 w-32 shrink-0" />
                <div className="skeleton ms-auto h-3.5 w-44 shrink-0" />
              </div>
              <div className="skeleton mt-2 h-3 w-48" />
              <div className="mt-3 space-y-3 border-t pt-3 hairline">
                {Array.from({ length: 2 }).map((__, j) => (
                  <div key={j}>
                    <div className="flex justify-between gap-3">
                      <div className="skeleton h-3.5 w-28" />
                      <div className="skeleton h-3 w-52" />
                    </div>
                    <div className="skeleton mt-2 h-2 w-full rounded-full" />
                    <div className="skeleton mt-1.5 h-3 w-20" />
                  </div>
                ))}
              </div>
            </div>
          ))}
        </div>
      </div>
    </AppShell>
  );
}
