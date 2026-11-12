/* ─────────────────────────────────────────────────────────────────────────────
   i18n — locale configuration
   ───────────────────────────────────────────────────────────────────────────
   English, Spanish, French and Arabic (D-033, extending D-031's EN/ES).

   English is the DEFAULT and the source of truth: `DEFAULT_LOCALE` is what an
   unknown, stale or missing preference resolves to, and there is deliberately
   no Accept-Language sniffing anywhere — the language changes when a person
   chooses it in the language menu, never because of the device they picked up.

   Spanish is a product requirement, not decoration: `client.primary_language`
   carries 'es' in the schema and docs/16 F2 calls for Spanish family
   communication. Maryland home care is bilingual work. French and Arabic follow
   the same reasoning for the agency's wider caregiver pool.

   ARABIC IS RIGHT-TO-LEFT, which is a layout fact and not a translation one, so
   it needs `LOCALE_DIR` below, `dir` on <html>, an Arabic-capable face (Inter
   has no Arabic glyphs), and logical CSS properties rather than physical ones.

   This module is environment-agnostic on purpose — it holds no `next/headers`
   and no React, so both the server helpers and the client provider can import it.
──────────────────────────────────────────────────────────────────────────── */

export const LOCALES = ["en", "es", "fr", "ar"] as const;

export type Locale = (typeof LOCALES)[number];

export const DEFAULT_LOCALE: Locale = "en";

/** Endonyms — a language picker names each language in that language. */
export const LOCALE_LABEL: Record<Locale, string> = {
  en: "English",
  es: "Español",
  fr: "Français",
  ar: "العربية",
};

/** BCP 47 tags for <html lang> and Intl formatters. */
export const LOCALE_HTML_LANG: Record<Locale, string> = {
  en: "en",
  es: "es",
  fr: "fr",
  ar: "ar",
};

/**
 * Writing direction for <html dir>.
 *
 * This is the whole RTL switch. Everything downstream — logical margins and
 * padding, `text-start`/`text-end`, `inset-inline-start` — resolves against the
 * inherited direction, so no component needs to know which language is active.
 */
export const LOCALE_DIR: Record<Locale, "ltr" | "rtl"> = {
  en: "ltr",
  es: "ltr",
  fr: "ltr",
  ar: "rtl",
};

/** Preference cookie. Carries a two-letter locale and nothing else — never PHI. */
export const LOCALE_COOKIE = "careos_locale";

/** One year; a language preference should outlive a session. */
export const LOCALE_COOKIE_MAX_AGE = 60 * 60 * 24 * 365;

/** Narrowing guard — every cookie/header/query read must pass through this. */
export function isLocale(value: unknown): value is Locale {
  return typeof value === "string" && (LOCALES as readonly string[]).includes(value);
}

/** Guard + fallback in one, for the common "read an untrusted value" path. */
export function resolveLocale(value: unknown): Locale {
  return isLocale(value) ? value : DEFAULT_LOCALE;
}

/** Direction for a locale, guarding an untrusted value on the way through. */
export function localeDir(value: unknown): "ltr" | "rtl" {
  return LOCALE_DIR[resolveLocale(value)];
}
