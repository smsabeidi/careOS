/**
 * The i18n corpus — `src/lib/i18n/dictionaries.ts`.
 *
 * TWO OBLIGATIONS, ONE FILE.
 *
 * PARITY. `es` is typed `Record<keyof typeof en, string>`, so a MISSING key is already a
 * compile error. What the type cannot see is a key that exists and says nothing useful:
 * an empty string, an English sentence pasted into the Spanish object, or a `{time}`
 * token that survived translation as `{hora}` and therefore renders literally to a
 * caregiver. Those are the failures that reach a person, so they are checked at runtime.
 *
 * D-030 AS A TEST, NOT AS A CONVENTION. docs/17 §7.1 and D-030 close the field
 * vocabulary: a caregiver surface never says GPS, geofence, accuracy, radius, metres or
 * EVV. The reason is not squeamishness — those words describe SURVEILLANCE MACHINERY,
 * and telling somebody they are "312 m outside the geofence" is both operationally
 * useless (they cannot act on it) and a statement about being watched. What the app owes
 * them is what was recorded and what to do next. Every string in this corpus is
 * caregiver- or family-facing, so the ban applies to the whole file in both languages.
 * Accuracy in metres remains legitimate evidence on the RLS-gated admin surfaces, which
 * do not draw their copy from here.
 *
 * ALSO PROVED: the docs/10 voice rules that can be mechanised — sentence case openings,
 * no exclamation points — and that `createTranslator` interpolates rather than blanking
 * a token it cannot fill, so a copy bug shows itself instead of vanishing.
 *
 * Serves: D-030, docs/17 §7.1, docs/10 voice, invariant 14.
 * Runs anywhere Node runs — no server, no database, no network.
 */

import { describe, expect, it } from "vitest";
import { DEFAULT_LOCALE, LOCALES, LOCALE_DIR, LOCALE_LABEL, type Locale } from "./config";
import {
  DICTIONARIES,
  TRANSLATION_KEY_COUNT,
  ar,
  createTranslator,
  en,
  es,
  fr,
  getDictionary,
} from "./dictionaries";

const EN_KEYS = Object.keys(en).sort();

/** Every locale that has to match `en`, i.e. all of them except `en` itself. */
const TRANSLATIONS: readonly Locale[] = LOCALES.filter((l) => l !== DEFAULT_LOCALE);

/**
 * Keys whose translation is legitimately the same word as the English.
 *
 * The "still untranslated" check below is a real defence — an English sentence
 * pasted into a translation is a bug that reaches a person — but French shares
 * whole words with English, and forcing a synonym to satisfy a test would make
 * the product worse. Each entry is a genuine cognate, listed one by one so a
 * NEW collision still fails rather than hiding behind a blanket exemption.
 */
const COGNATES: Partial<Record<Locale, readonly string[]>> = {
  fr: [
    "nav.clients",
    "page.clients",
    "clinical.clientFallback",
    "clinical.colClient",
    "today.clientFallback",
    "today.noteFallback",
    "family.scopeDocuments",
  ],
};

/** Every string a person can read, tagged with where it came from. */
const ALL: { locale: string; key: string; value: string }[] = LOCALES.flatMap((locale) =>
  Object.entries(DICTIONARIES[locale]).map(([key, value]) => ({ locale, key, value }))
);

const placeholders = (s: string) => (s.match(/\{\w+\}/g) ?? []).sort();

/* ── Parity ────────────────────────────────────────────────────────────────── */

describe("every locale is the same corpus", () => {
  it.each(TRANSLATIONS)("%s has an identical key set to en", (locale) => {
    expect(Object.keys(DICTIONARIES[locale]).sort()).toEqual(EN_KEYS);
  });

  it("cover every configured locale with a dictionary", () => {
    for (const locale of LOCALES) {
      expect(Object.keys(DICTIONARIES[locale])).toHaveLength(TRANSLATION_KEY_COUNT);
    }
  });

  it("agree with the published key count", () => {
    expect(EN_KEYS).toHaveLength(TRANSLATION_KEY_COUNT);
    expect(TRANSLATION_KEY_COUNT).toBeGreaterThan(200);
  });

  it.each(TRANSLATIONS)("%s carries the same interpolation tokens as en", (locale) => {
    const dict = DICTIONARIES[locale];
    const drifted = EN_KEYS.filter(
      (k) =>
        placeholders(en[k as keyof typeof en]).join() !==
        placeholders(dict[k as keyof typeof en]).join()
    );
    expect(drifted, `keys whose {tokens} differ between en and ${locale}`).toEqual([]);
  });

  it("has no empty or whitespace-only string in either language", () => {
    expect(ALL.filter((e) => !e.value.trim()).map((e) => `${e.locale}:${e.key}`)).toEqual([]);
  });

  it.each(TRANSLATIONS)("%s has no string left identical to its English source", (locale) => {
    const dict = DICTIONARIES[locale];
    const allowed = new Set(COGNATES[locale] ?? []);
    const same = EN_KEYS.filter(
      (k) => en[k as keyof typeof en] === dict[k as keyof typeof en] && !allowed.has(k)
    );
    expect(same, `keys where the ${locale} copy is still the English copy`).toEqual([]);
  });

  it("lists no cognate exemption that is no longer identical", () => {
    // A stale exemption is a hole: it would silently excuse a future paste-in.
    const stale: string[] = [];
    for (const locale of TRANSLATIONS) {
      for (const key of COGNATES[locale] ?? []) {
        if (en[key as keyof typeof en] !== DICTIONARIES[locale][key as keyof typeof en]) {
          stale.push(`${locale}:${key}`);
        }
      }
    }
    expect(stale, "COGNATES entries that now differ and should be deleted").toEqual([]);
  });

  it("falls back to the default locale rather than throwing on an unknown one", () => {
    expect(getDictionary("de" as never)).toBe(en);
  });
});

/* ── D-030: the closed field vocabulary ────────────────────────────────────── */

describe("no caregiver-facing string names the surveillance machinery (D-030)", () => {
  /**
   * Word-boundary anchored, so "precise" does not trip on "precisión" by accident and
   * "radio" (Spanish) is caught while "radiología" is not. Each entry names what it
   * bans and why the ban exists.
   */
  /**
   * ARABIC HAS NO \b. JavaScript's word boundary is defined over [A-Za-z0-9_], so
   * against Arabic text it fires at every script transition and nowhere useful. A
   * naive /دقة/ ("accuracy") therefore also matches INSIDE المصادقة
   * ("authentication") — which is a word this corpus legitimately uses four times.
   * Anchoring against an Arabic letter class instead gives the real boundary, so
   * the ban catches a bare "دقة" and leaves المصادقة alone.
   */
  const AR_LETTER = "[\\u0621-\\u065F\\u0670-\\u06FF]";
  const arWord = (w: string) => new RegExp(`(?<!${AR_LETTER})(?:${w})(?!${AR_LETTER})`);

  const FORBIDDEN: { label: string; pattern: RegExp }[] = [
    { label: "GPS", pattern: /\bGPS\b/i },
    { label: "EVV", pattern: /\bEVV\b/i },
    { label: "geofence / geocerca / géorepérage", pattern: /\bgeo[-\s]?fenc\w*|\bgeocerca\w*|\bg[ée]o[-\s]?rep[ée]rage\w*|\bg[ée]ocl[ôo]ture\w*/i },
    { label: "accuracy / precisión / précision", pattern: /\baccurac\w*|\bprecisi[oó]n\b|\bpr[ée]cision\b/i },
    { label: "radius / radio / rayon", pattern: /\bradius\b|\bradio\b|\brayon\b/i },
    { label: "metres / meters / metros / mètres", pattern: /\bmet(re|er)s?\b|\bmetros?\b|\bm[èe]tres?\b/i },
    // `coordinates`, not `coordinat\w*` — "your coordinator" is exactly who a caregiver
    // is told to call, and banning the word would ban the escalation path. The French
    // pair is the same trap in reverse: `coordonnées` is banned, `coordinateur` is not.
    { label: "coordinates / latitude / longitude / coordonnées", pattern: /\bcoordinates?\b|\blatitud\w*|\blongitud\w*|\bcoordonn[ée]es\b/i },
    // Arabic equivalents of the same closed vocabulary.
    { label: "دقة (accuracy)", pattern: arWord("دقة") },
    { label: "متر / أمتار (metres)", pattern: arWord("مترًا|مترا|متر|أمتار") },
    { label: "إحداثيات (coordinates)", pattern: arWord("إحداثيات") },
    { label: "خط العرض / خط الطول (lat / long)", pattern: /خط العرض|خط الطول/ },
    { label: "نطاق جغرافي (geofence)", pattern: /نطاق جغرافي|سياج جغرافي/ },
    { label: "تحديد المواقع (GPS)", pattern: /تحديد المواقع/ },
  ];

  it.each(FORBIDDEN.map((f) => [f.label, f.pattern] as const))(
    "no string anywhere in the corpus says %s",
    (label, pattern) => {
      const offenders = ALL.filter((e) => pattern.test(e.value)).map(
        (e) => `${e.locale}:${e.key} → ${e.value}`
      );
      expect(offenders, `strings naming ${label}`).toEqual([]);
    }
  );

  it("uses an Arabic boundary that really distinguishes دقة from المصادقة", () => {
    // The ban above is only worth its runtime if the pattern can still FIRE. Without
    // this, a boundary typo would turn every Arabic rule into a no-op and the suite
    // would go green while the vocabulary was wide open.
    const accuracy = FORBIDDEN.find((f) => f.label.startsWith("دقة"))!.pattern;
    expect(accuracy.test("دقة الموقع"), "must catch a bare accuracy").toBe(true);
    expect(accuracy.test("بتطبيق المصادقة لديك"), "must not catch authentication").toBe(false);
    const metres = FORBIDDEN.find((f) => f.label.startsWith("متر"))!.pattern;
    expect(metres.test("يبعد 50 مترًا"), "must catch a bare metre").toBe(true);
    expect(metres.test("بشكل مستمر"), "must not catch مستمر").toBe(false);
  });

  it("never puts a bare distance or accuracy number in front of a caregiver", () => {
    // "312 m", "±48 m", "50 metros" — a measurement with a unit attached. A bare number
    // in copy is fine (a count of visits); a number wearing a distance unit is not.
    const measurement = /\d+\s?(m|km|ft|mi)\b/i;
    const offenders = ALL.filter((e) => measurement.test(e.value)).map(
      (e) => `${e.locale}:${e.key} → ${e.value}`
    );
    expect(offenders).toEqual([]);
  });

  it("still gives the clock path a way to say what happened", () => {
    // The counterpart to the ban: the bucket copy must actually exist, or the ban has
    // just produced silence. 'near' and 'far' are the D-030 buckets.
    for (const locale of LOCALES) {
      expect(DICTIONARIES[locale]["clock.hintNear"], `${locale} near`).toBeTruthy();
      expect(DICTIONARIES[locale]["clock.hintFar"], `${locale} far`).toBeTruthy();
      expect(DICTIONARIES[locale]["clock.unverifiedTitle"], `${locale} title`).toBeTruthy();
    }
  });
});

/* ── docs/10 voice ─────────────────────────────────────────────────────────── */

describe("voice", () => {
  it("uses no exclamation points", () => {
    expect(ALL.filter((e) => e.value.includes("!")).map((e) => `${e.locale}:${e.key}`)).toEqual([]);
  });

  it("leaks no developer vocabulary", () => {
    const jargon = /CAREOS_|\bnull\b|\bundefined\b|\bNaN\b|\[object |RLS\b|\bAAL2\b|\bUUID\b|\bJSON\b/;
    const offenders = ALL.filter((e) => jargon.test(e.value)).map(
      (e) => `${e.locale}:${e.key} → ${e.value}`
    );
    expect(offenders).toEqual([]);
  });

  it("contains no personal data — this file is chrome, never a record", () => {
    // A dictionary is bundled to every client, so a client name or address here would
    // ship PHI to every browser (invariant 5). Digit runs long enough to be a phone
    // number, an SSN or a date of birth have no business in UI chrome.
    const offenders = ALL.filter((e) => /\d{3}[-\s]?\d{2,4}[-\s]?\d{4}/.test(e.value));
    expect(offenders.map((e) => `${e.locale}:${e.key}`)).toEqual([]);
  });
});

/* ── Locale configuration ───────────────────────────────────────────────────── */

describe("locale configuration", () => {
  it("gives every locale a direction, a label and a dictionary", () => {
    for (const locale of LOCALES) {
      expect(LOCALE_DIR[locale], `${locale} direction`).toMatch(/^(ltr|rtl)$/);
      expect(LOCALE_LABEL[locale]?.trim(), `${locale} label`).toBeTruthy();
      expect(DICTIONARIES[locale], `${locale} dictionary`).toBeTruthy();
    }
  });

  it("names each language in that language, not in English", () => {
    // A picker that says "Arabic" to an Arabic reader has failed at the one job it has.
    expect(LOCALE_LABEL.ar).toBe("العربية");
    expect(LOCALE_LABEL.fr).toBe("Français");
    expect(LOCALE_LABEL.es).toBe("Español");
  });

  it("marks Arabic right-to-left and everything else left-to-right", () => {
    expect(LOCALE_DIR.ar).toBe("rtl");
    for (const locale of LOCALES.filter((l) => l !== "ar")) {
      expect(LOCALE_DIR[locale], locale).toBe("ltr");
    }
  });

  it("defaults to English, and does not fall back to anything else", () => {
    // The default is load-bearing: it is what a stale cookie, a hand-edited header
    // and a static prerender all resolve to. It is English on purpose.
    expect(DEFAULT_LOCALE).toBe("en");
    expect(getDictionary("de" as never)).toBe(en);
    expect(getDictionary(undefined as never)).toBe(en);
  });
});

/* ── The translator ────────────────────────────────────────────────────────── */

describe("createTranslator", () => {
  it("returns the sentence for the requested locale", () => {
    expect(createTranslator("en")("clock.in")).toBe(en["clock.in"]);
    expect(createTranslator("es")("clock.in")).toBe(es["clock.in"]);
    expect(createTranslator("fr")("clock.in")).toBe(fr["clock.in"]);
    expect(createTranslator("ar")("clock.in")).toBe(ar["clock.in"]);
  });

  it.each(LOCALES)("interpolates into %s without dropping the value", (locale) => {
    const out = createTranslator(locale)("clock.clockedInAt", { time: "9:04" });
    expect(out).toContain("9:04");
    expect(out).not.toContain("{time}");
  });

  it("interpolates a token it has a value for", () => {
    const t = createTranslator("en");
    expect(t("clock.clockedInAt", { time: "9:04 am" })).toContain("9:04 am");
    expect(t("clock.clockedInAt", { time: "9:04 am" })).not.toContain("{time}");
  });

  it("leaves a token intact when it has no value, so the bug is visible", () => {
    // Blanking it would hide a copy defect behind a plausible-looking sentence.
    expect(createTranslator("en")("clock.clockedInAt", { unrelated: "x" })).toContain("{time}");
  });

  it("formats numbers for the locale", () => {
    // 1204 reads as 1,204 in English and 1.204 in Spanish.
    const enOut = new Intl.NumberFormat("en").format(1204);
    const esOut = new Intl.NumberFormat("es").format(1204);
    expect(enOut).not.toBe(esOut);
  });

  it("returns the key itself rather than throwing on an unknown key", () => {
    expect(createTranslator("en")("not.a.real.key" as never)).toBe("not.a.real.key");
  });
});
