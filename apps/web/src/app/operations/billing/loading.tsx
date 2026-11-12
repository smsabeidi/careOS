import { AppShell } from "@/components/shell";
import { PageHeader } from "@/components/ui";

/**
 * Layout-mirroring skeleton (docs/10 §8): four tiles, the two explanatory paragraphs, the
 * action row and the charge list land where the real ones will, so nothing jumps.
 *
 * NO COUNT, NO EMPTY STATE AND NO CLAIM ABOUT MONEY until the figures are actually known.
 * An empty state is a fact, not a loading frame — and on this screen a premature "nothing
 * to bill" is the most expensive sentence in the product.
 */
export default function Loading() {
  return (
    <AppShell active="/operations" skeleton>
      <div aria-busy="true" aria-label="Loading billing">
        <div className="skeleton mb-4 h-3 w-40" />
        <PageHeader title="Billing" sub="What has been delivered, and how much of it is waiting" />

        <div className="mb-3 grid grid-cols-2 gap-3 lg:grid-cols-4">
          {Array.from({ length: 4 }).map((_, i) => (
            <div key={i} className="card px-5 py-4">
              <div className="flex items-start justify-between gap-3">
                <div className="skeleton h-3.5 w-32" />
                <div className="skeleton size-8 rounded-[10px]" />
              </div>
              <div className="skeleton mt-2.5 h-7 w-12" />
              <div className="skeleton mt-2 h-3 w-28" />
            </div>
          ))}
        </div>

        <div className="mb-6 space-y-1.5">
          <div className="skeleton h-3 w-full max-w-3xl" />
          <div className="skeleton h-3 w-5/6 max-w-2xl" />
          <div className="skeleton h-3 w-2/3 max-w-xl" />
        </div>

        <div className="mb-4 flex gap-2">
          <div className="skeleton h-8 w-44 rounded-full" />
          <div className="skeleton h-8 w-32 rounded-full" />
        </div>

        <div className="skeleton mb-3 h-4 w-36" />
        <div className="space-y-2">
          {Array.from({ length: 4 }).map((_, i) => (
            <div key={i} className="card flex items-center gap-4 px-5 py-4">
              <div className="skeleton h-6 w-20 shrink-0 rounded-full" />
              <div className="skeleton h-3.5 w-36 shrink-0" />
              <div className="skeleton hidden h-3.5 w-28 shrink-0 sm:block" />
              <div className="skeleton ms-auto h-3.5 w-24 shrink-0" />
            </div>
          ))}
        </div>
      </div>
    </AppShell>
  );
}
