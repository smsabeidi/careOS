import { AppShell } from "@/components/shell";
import { PageHeader } from "@/components/ui";

/**
 * Layout-mirroring skeleton (docs/10 §8): three tiles, the standing note and the
 * authorisation cards with their burn-down meters.
 *
 * The meters are drawn as empty tracks with no fill. A skeleton that showed a partial bar
 * would be a claim about how much care somebody has left, made before anything was read.
 */
export default function Loading() {
  return (
    <AppShell active="/operations" skeleton>
      <div aria-busy="true" aria-label="Loading authorisations">
        <div className="skeleton mb-4 h-3 w-44" />
        <PageHeader title="Authorisations" sub="What payers have agreed to, and how much time is left" />

        <div className="mb-6 grid grid-cols-2 gap-3 lg:grid-cols-3">
          {Array.from({ length: 3 }).map((_, i) => (
            <div key={i} className="card px-5 py-4">
              <div className="flex items-start justify-between gap-3">
                <div className="skeleton h-3.5 w-36" />
                <div className="skeleton size-8 rounded-[10px]" />
              </div>
              <div className="skeleton mt-2.5 h-7 w-10" />
              <div className="skeleton mt-2 h-3 w-32" />
            </div>
          ))}
        </div>

        <div className="mb-6 space-y-1.5">
          <div className="skeleton h-3 w-full max-w-3xl" />
          <div className="skeleton h-3 w-2/3 max-w-xl" />
        </div>

        <div className="skeleton mb-3 h-4 w-40" />
        <div className="space-y-3">
          {Array.from({ length: 3 }).map((_, i) => (
            <div key={i} className="card px-5 py-4">
              <div className="flex items-center gap-3">
                <div className="skeleton h-6 w-20 shrink-0 rounded-full" />
                <div className="skeleton h-3.5 w-40 shrink-0" />
                <div className="skeleton ms-auto h-3.5 w-44 shrink-0" />
              </div>
              <div className="skeleton mt-2 h-3 w-52" />
              <div className="mt-3 space-y-3 border-t pt-3 hairline">
                {Array.from({ length: 2 }).map((__, j) => (
                  <div key={j}>
                    <div className="flex justify-between gap-3">
                      <div className="skeleton h-3.5 w-32" />
                      <div className="skeleton h-3 w-56" />
                    </div>
                    <div className="skeleton mt-2 h-2 w-full rounded-full" />
                    <div className="skeleton mt-1.5 h-3 w-24" />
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
