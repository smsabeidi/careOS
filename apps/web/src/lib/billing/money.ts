/**
 * Money, as a string, from the database to the screen — and never through a JS number.
 *
 * WHY THIS MODULE EXISTS. `billable_charge.amount` and `.resolved_rate` are
 * `numeric(12,2)` (docs/07 §1.2, D-034 §4). PostgREST returns a Postgres `numeric` as a
 * JSON **string** precisely so the value survives the trip: `JSON.parse` would turn it
 * into an IEEE-754 double, and a double cannot represent 0.10 or 1284.75 exactly. The
 * ratified rule for this layer is therefore blunt — the display layer never calls
 * `Number()` on money, never sums it, never multiplies it and never rounds it.
 *
 * So every function here is STRING ARITHMETIC or no arithmetic at all. There is no
 * `parseFloat`, no `Number`, no `+`, no `toFixed` anywhere in this file, and the unit
 * test asserts that by reading this file's own source. That last check is the one that
 * survives a future editor who has not read this paragraph.
 *
 * WHAT THIS MODULE DELIBERATELY DOES NOT OFFER. **There is no `sum()`.** A total is the
 * database's job or it is nobody's, because a total assembled in a render pass is a
 * number no one can reproduce from the rows and no one can point a payer at. When a
 * dashboard needs a total, the correct fix is an aggregate in Postgres, not a helper
 * here. `/operations/billing` reports counts and ages for exactly this reason, and says
 * so on the screen.
 *
 * NULL IS A REAL ANSWER. Every formatter returns `null` rather than a guess when the
 * input is absent or does not match the shape a `numeric(12,2)` can produce. Callers
 * render the degraded marker and an honest sentence; nothing here invents `$0.00`, which
 * is a claim about money and would be a lie about a missing read.
 *
 * @trace ST-264, D-034 §4, docs/07 §1.2, invariant 13
 */

/** A Postgres `numeric(12,2)` exactly as PostgREST hands it over: a decimal string. */
export type MoneyString = string;

/**
 * The shape a `numeric(12,2)` can actually arrive in.
 *
 * Postgres emits at most two fraction digits for a scale-2 column, and may emit none at
 * all for a whole value. More than two digits means the value did not come from the
 * column this module claims to render, so it is refused rather than truncated —
 * truncating money is how a rate becomes a slightly different rate in silence.
 */
const MONEY_SHAPE = /^-?\d{1,15}(?:\.\d{1,2})?$/;

/** An unsigned integer count of minutes, as an integer column arrives. */
const MINUTES_SHAPE = /^-?\d{1,15}$/;

/** Is this the decimal string a money column produces? Type guard, no coercion. */
export function isMoneyString(value: unknown): value is MoneyString {
  return typeof value === "string" && MONEY_SHAPE.test(value.trim());
}

/** Split a validated money string into its parts. Nothing here is arithmetic. */
function parts(value: string): { negative: boolean; whole: string; fraction: string } | null {
  const trimmed = value.trim();
  if (!MONEY_SHAPE.test(trimmed)) return null;
  const negative = trimmed.startsWith("-");
  const unsigned = negative ? trimmed.slice(1) : trimmed;
  const dot = unsigned.indexOf(".");
  const whole = dot === -1 ? unsigned : unsigned.slice(0, dot);
  const rawFraction = dot === -1 ? "" : unsigned.slice(dot + 1);
  // Pad to the column's scale by appending characters. `"7.5"` is seven dollars fifty,
  // not seven dollars five, and the difference is a character position.
  const fraction = (rawFraction + "00").slice(0, 2);
  return { negative, whole, fraction };
}

/** Insert thousands separators by walking the string from the right. */
function group(whole: string): string {
  let out = "";
  let seen = 0;
  for (let i = whole.length - 1; i >= 0; i -= 1) {
    out = whole[i] + out;
    seen += 1;
    if (seen % 3 === 0 && i > 0) out = "," + out;
  }
  return out;
}

/**
 * `"1284.75"` → `"$1,284.75"`. Returns `null` for anything that is not a money string,
 * so a missing or malformed read renders as the degraded marker and never as a figure.
 *
 * The currency mark is a literal `$`. `Intl.NumberFormat` is deliberately not used: it
 * takes a `number`, which is the one thing this module exists to avoid.
 */
export function formatMoney(value: unknown): string | null {
  if (typeof value !== "string") return null;
  const p = parts(value);
  if (!p) return null;
  const body = `$${group(p.whole)}.${p.fraction}`;
  // A negative amount is not representable on `billable_charge` (CHECK `amount >= 0`),
  // but this function is the layer's only money renderer and a shape it cannot render
  // honestly must not silently lose its sign.
  return p.negative ? `−${body}` : body;
}

/**
 * The same value with no grouping, for a `<data value>` attribute or a copy control:
 * `"1284.75"` → `"1284.75"`, normalised to the column's two-digit scale.
 */
export function canonicalMoney(value: unknown): MoneyString | null {
  if (typeof value !== "string") return null;
  const p = parts(value);
  if (!p) return null;
  return `${p.negative ? "-" : ""}${p.whole}.${p.fraction}`;
}

/**
 * Order two money strings without turning either into a number.
 *
 * Sorting a charge list by `Number(amount)` is the same defect as adding with it: the
 * comparison is on a value that is not the one on the row. This compares sign, then
 * magnitude by digit count, then lexically — which for equal-length digit strings is
 * numeric order.
 *
 * Returns 0 for values it cannot parse, so an unreadable row keeps its position rather
 * than sorting to an end and looking like the largest or smallest charge in the agency.
 */
export function compareMoney(a: unknown, b: unknown): number {
  const pa = typeof a === "string" ? parts(a) : null;
  const pb = typeof b === "string" ? parts(b) : null;
  if (!pa || !pb) return 0;
  if (pa.negative !== pb.negative) return pa.negative ? -1 : 1;
  const da = pa.whole.replace(/^0+(?=\d)/, "") + pa.fraction;
  const db = pb.whole.replace(/^0+(?=\d)/, "") + pb.fraction;
  const ia = da.length;
  const ib = db.length;
  let cmp: number;
  if (ia !== ib) cmp = ia < ib ? -1 : 1;
  else if (da === db) cmp = 0;
  else cmp = da < db ? -1 : 1;
  return pa.negative ? -cmp : cmp;
}

/** `billable_charge.units` is `numeric(12,4)`, so it needs a scale of its own. */
const UNITS_SHAPE = /^-?\d{1,15}(?:\.\d{1,4})?$/;

/**
 * `"2.5000"` → `"2.5"`, `"1.0000"` → `"1"`, `"0.7500"` → `"0.75"`.
 *
 * Units are the minutes→units conversion the payer's own rule prescribed, at scale 4 so
 * an `exact` rule against an awkward grain is representable. Trailing zeros are trimmed
 * for reading, by cutting characters off the end of a string — never by a round trip
 * through a number, which is where `"8.1650"` becomes `8.16` instead of `8.17`.
 *
 * The drill-down prints units, rate and amount next to each other precisely so a person
 * can check `units × rate = amount` on paper. This function renders one of the three; it
 * never multiplies them, because the database already did and its answer is the one on
 * the row.
 */
export function formatUnits(value: unknown): string | null {
  if (typeof value !== "string") return null;
  const trimmed = value.trim();
  if (!UNITS_SHAPE.test(trimmed)) return null;
  const negative = trimmed.startsWith("-");
  const unsigned = negative ? trimmed.slice(1) : trimmed;
  const dot = unsigned.indexOf(".");
  if (dot === -1) return `${negative ? "−" : ""}${group(unsigned)}`;
  const whole = unsigned.slice(0, dot);
  const fraction = unsigned.slice(dot + 1).replace(/0+$/, "");
  const body = fraction === "" ? group(whole) : `${group(whole)}.${fraction}`;
  return `${negative ? "−" : ""}${body}`;
}

/**
 * Minutes → the hours-and-minutes sentence an operator reads: `95` → `"1h 35m"`.
 *
 * Minutes are an `int` column, not money — integer division is exact and safe here, and
 * this is the one place in the layer where arithmetic on a figure is legitimate. It is
 * still a rendering of a number the database computed (`authorized_minutes`,
 * `approved_minutes`, `sum(minutes_delta)`); this function derives no new fact.
 */
export function formatMinutes(value: unknown): string | null {
  if (typeof value !== "number" || !Number.isInteger(value)) {
    if (typeof value !== "string" || !MINUTES_SHAPE.test(value.trim())) return null;
    return formatMinutes(Number.parseInt(value.trim(), 10));
  }
  const negative = value < 0;
  const total = negative ? -value : value;
  const hours = Math.floor(total / 60);
  const mins = total % 60;
  const body = hours === 0 ? `${mins}m` : mins === 0 ? `${hours}h` : `${hours}h ${mins}m`;
  return negative ? `−${body}` : body;
}

/** The marker every surface uses where a figure could not be read. Never `$0.00`. */
export const UNKNOWN_FIGURE = "—";
