"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { supabaseBrowser } from "@/lib/supabase/client";
import { elevateDemoSession } from "@/lib/demo-totp";
import { IconAlert, IconShield, IconCheck, IconClipboardCheck } from "@/components/icons";
import { BrandLogo } from "@/components/logo";
import { useT } from "@/lib/i18n/client";

const DEMO_MODE = process.env.NEXT_PUBLIC_CAREOS_DEMO_MODE === "true";

/**
 * Two failure modes, two messages.
 *
 * Every failure used to collapse into "Email and password didn't match" — so a Supabase
 * outage or a dead connection told the caregiver their password was wrong. They would
 * retype a correct password until they gave up. Supabase answers bad credentials with
 * HTTP 400 (`invalid_credentials`); transport failures arrive with no status at all.
 * Splitting on that is the difference between "you got it wrong" and "we can't reach us
 * right now" — and per docs/10 the second must also say what is preserved.
 */
/* Both sentences live in the corpus (`auth.signInError`, `auth.signInUnreachable`)
   rather than here, because sign-in is the FIRST screen and a caregiver who reads
   Spanish, French or Arabic should not have to get past an English one to reach
   their language. The distinction the two draw is unchanged. */

export default function LoginPage() {
  const t = useT();
  const router = useRouter();
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  async function onSubmit(e: React.FormEvent) {
    e.preventDefault();
    setBusy(true);
    setError(null);
    const supabase = supabaseBrowser();

    try {
      const { error } = await supabase.auth.signInWithPassword({ email, password });
      if (error) {
        const status = (error as { status?: number }).status;
        const rejected = status === 400 || status === 422;
        setError(rejected ? t("auth.signInError") : t("auth.signInUnreachable"));
        setBusy(false);
        return;
      }
    } catch {
      // Thrown (not returned) — the request never completed: offline, DNS, CORS, TLS.
      setError(t("auth.signInUnreachable"));
      setBusy(false);
      return;
    }

    // Demo mode: auto-complete the persona's real MFA step-up so PHI surfaces open
    // exactly as a verified session. Production takes the genuine /mfa path below.
    if (DEMO_MODE && (await elevateDemoSession(supabase))) {
      router.push("/");
      router.refresh();
      return;
    }
    router.push("/mfa");
    router.refresh();
  }

  return (
    <main className="grid min-h-dvh lg:grid-cols-[1.05fr_1fr]">
      {/* ── Art panel ──────────────────────────────────────────────────────────
          Decorative on small screens (the form is the task), so it collapses to a
          short banner rather than pushing the fields below the fold.

          `dir="ltr"` IS NOT A TYPO ON AN RTL PAGE. This panel's copy is fixed
          English marketing text with no entry in the i18n corpus, and one of its
          chips says "Verified EVV" — a phrase D-030 bans from that corpus outright,
          so it cannot simply be translated into it. Left to inherit `rtl`, the bidi
          algorithm moves each sentence's trailing period to the visual left
          (".hours every week"), which reads as a rendering bug to everyone. Declaring
          the true direction of the content is the fix; the panel still SITS on the
          right under `ar`, because that is the parent grid's decision, not this
          element's. When this copy is translated, this attribute comes off. */}
      <section
        dir="ltr"
        className="auth-art hidden flex-col gap-7 p-7 lg:flex xl:gap-8 xl:p-9"
      >
        {/* Brand sits on the panel, not on the photograph — a white mark vanishes against
            a bright interior wall, and scrimming the top to fix that would re-dirty the
            image this layout exists to keep clean. */}
        <div className="auth-art-body flex shrink-0 items-center gap-2.5">
          <BrandLogo size={30} />
          <span className="text-[16px] font-semibold tracking-[-0.01em]">Selmou AI</span>
        </div>

        <div className="auth-photo-card flex flex-col justify-end p-8 xl:p-10">
          <div className="auth-art-body max-w-[30rem]">
            <h2
              className="title-lg text-[clamp(1.75rem,2.5vw,2.5rem)] leading-[1.1] tracking-[-0.025em]"
              style={{ textWrap: "balance" } as React.CSSProperties}
            >
              Save hundreds of hours every week.
            </h2>
            <p className="auth-art-muted mt-4 text-[15px] leading-relaxed">
              Selmou AI handles scheduling, paperwork, compliance and billing across your
              agency. Your team gets more time with clients. You get more room to grow.
            </p>

            <ul
              className="mt-6 flex flex-wrap gap-2"
              aria-label="Compliance and platform coverage"
            >
              <li className="auth-chip">
                <IconShield width={13} height={13} aria-hidden />
                HIPAA compliant
              </li>
              <li className="auth-chip">
                <IconClipboardCheck width={13} height={13} aria-hidden />
                COMAR 10.07.05
              </li>
              <li className="auth-chip">
                <IconCheck width={13} height={13} aria-hidden />
                Verified EVV
              </li>
            </ul>
          </div>
        </div>
      </section>

      {/* ── Form panel ─────────────────────────────────────────────────────── */}
      <section
        className="flex items-center justify-center px-5 py-12 sm:px-10"
        style={{ background: "var(--panel)" }}
      >
        <div className="rise w-full max-w-[25rem]">
          {/* Brand shows here only when the art panel is hidden, so it never doubles. */}
          <div className="mb-9 flex flex-col gap-5 lg:mb-10">
            <span className="lg:hidden">
              <BrandLogo size={52} />
            </span>
            <div className="flex flex-col gap-2">
              <h1 className="title-lg text-[clamp(1.75rem,4vw,2.125rem)] tracking-[-0.02em]">
                {t("auth.signIn")}
              </h1>
              <p className="text-[15px]" style={{ color: "var(--text-secondary)" }}>
                {t("auth.tagline")}
              </p>
            </div>
          </div>

          <form onSubmit={onSubmit} className="flex flex-col gap-5" noValidate>
            <div>
              <label className="label" htmlFor="email">{t("auth.workEmail")}</label>
              <input
                id="email"
                type="email"
                autoComplete="email"
                autoFocus
                required
                aria-invalid={error ? true : undefined}
                aria-describedby={error ? "signin-error" : undefined}
                className="input h-12"
                value={email}
                onChange={(e) => setEmail(e.target.value)}
                placeholder={t("auth.emailPlaceholder")}
              />
            </div>
            <div>
              <label className="label" htmlFor="password">{t("auth.password")}</label>
              <input
                id="password"
                type="password"
                autoComplete="current-password"
                required
                aria-invalid={error ? true : undefined}
                aria-describedby={error ? "signin-error" : undefined}
                className="input h-12"
                value={password}
                onChange={(e) => setPassword(e.target.value)}
                placeholder="••••••••••"
              />
            </div>

            {error && (
              <p
                id="signin-error"
                role="alert"
                className="flex items-start gap-2 rounded-[var(--radius-md)] px-3.5 py-2.5 text-[13px] leading-snug"
                style={{ background: "var(--color-danger-50)", color: "var(--color-danger-700)" }}
              >
                <IconAlert width={16} height={16} className="mt-0.5 shrink-0" aria-hidden />
                <span>{error}</span>
              </p>
            )}

            <button className="btn btn-primary btn-lg btn-block mt-1" disabled={busy} type="submit">
              {busy ? t("auth.signingIn") : t("auth.continue")}
            </button>

            <p
              className="text-[13px] leading-snug"
              style={{ color: "var(--text-secondary)" }}
            >
              {t("auth.mfaNext")}
            </p>
          </form>
        </div>
      </section>
    </main>
  );
}
