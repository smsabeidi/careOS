import { AppShell } from "@/components/shell";
import { PageHeader } from "@/components/ui";

/**
 * Layout-mirroring skeleton (docs/10 §8): the tab rail, the hold summary cards and the
 * queue rows land where the real ones will.
 *
 * Nothing here says the queue is empty. This screen is legitimately empty most of the
 * time — that is the success case — which is exactly why a loading frame that looks like
 * an empty state would be read as one.
 */
export default function Loading() {
  return (
    <AppShell active="/operations" skeleton>
      <div aria-busy="true" aria-label="Loading work waiting to be billed">
        <div className="skeleton mb-4 h-3 w-56" />
        <PageHeader title="Ready to bill" sub="Work that is clear, and work that is waiting on somebody" />

        <div className="mb-5">
          <div className="skeleton h-9 w-80 rounded-[var(--radius-md)]" />
        </div>

        <div className="skeleton mb-3 h-4 w-48" />
        <div className="mb-6 grid grid-cols-1 gap-3 sm:grid-cols-2 lg:grid-cols-3">
          {Array.from({ length: 3 }).map((_, i) => (
            <div key={i} className="card px-5 py-4">
              <div className="flex items-baseline justify-between gap-3">
                <div className="skeleton h-3.5 w-40" />
                <div className="skeleton h-5 w-6" />
              </div>
              <div className="skeleton mt-2 h-3 w-32" />
              <div className="skeleton mt-2 h-3 w-24" />
            </div>
          ))}
        </div>

        <div className="skeleton mb-3 h-4 w-20" />
        <div className="space-y-2">
          {Array.from({ length: 5 }).map((_, i) => (
            <div key={i} className="card px-5 py-4">
              <div className="flex items-center gap-3">
                <div className="skeleton h-6 w-16 shrink-0 rounded-full" />
                <div className="skeleton h-3.5 w-36 shrink-0" />
                <div className="skeleton hidden h-3.5 w-40 shrink-0 sm:block" />
                <div className="skeleton ms-auto h-3.5 w-24 shrink-0" />
              </div>
              <div className="mt-3 border-t pt-3 hairline">
                <div className="skeleton h-3.5 w-2/3 max-w-md" />
                <div className="skeleton mt-2 h-3 w-1/2 max-w-sm" />
              </div>
            </div>
          ))}
        </div>
      </div>
    </AppShell>
  );
}
