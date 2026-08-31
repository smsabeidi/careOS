/**
 * Money renders from the decimal string the database sent, and never from a JS number.
 *
 * This is the test that makes D-034 §4's first ratified rule enforceable rather than
 * aspirational. The rule reads: money is `numeric(12,2)`, it crosses the wire as a
 * decimal string because PostgREST returns `numeric` as a JSON string precisely to
 * preserve it, and the display layer never calls `Number()` on it, never sums, never
 * multiplies and never rounds.
 *
 * The interesting half is the LAST one. It is easy to believe the rule is pedantic —
 * a double holds fifteen significant digits and a `numeric(12,2)` has at most twelve, so
 * "it fits". Fitting is not the property that matters. `toFixed` re-rounds a binary
 * approximation with a tie-break nobody chose, and the cases below are real:
 *
 *     Number("1.005").toFixed(2)         === "1.00"          (Postgres: 1.01)
 *     Number("4.475").toFixed(2)         === "4.47"          (Postgres: 4.48)
 *     Number("999999999.995").toFixed(2) === "1000000000.00" (Postgres: 999999999.10 —
 *                                                             and the DOLLARS changed)
 *
 * Postgres `round(numeric, int)` is half away from zero; `round(double precision, int)`
 * is banker's rounding. Migration 0067's amount CHECK is written in `numeric` for exactly
 * this reason, and a display layer that re-rounds in JavaScript re-introduces the defect
 * on the last inch of the journey — on the screen a person reads back to a payer.
 *
 * Scale-4 `units` is where three- and four-decimal strings genuinely arrive, so the
 * misrounding cases are not theoretical for this layer.
 *
 * Runs anywhere Node runs — no server, no database, no network.
 *
 * @trace ST-264, ST-266, D-034 §4, docs/07 §1.2, invariant 13
 */

import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { describe, expect, it } from "vitest";
import {
  canonicalMoney,
  compareMoney,
  formatMinutes,
  formatMoney,
  formatUnits,
  isMoneyString,
  UNKNOWN_FIGURE,
} from "./money";

describe("formatMoney", () => {
  it("renders a scale-2 decimal string exactly, digit for digit", () => {
    expect(formatMoney("1284.75")).toBe("$1,284.75");
    expect(formatMoney("0.10")).toBe("$0.10");
    expect(formatMoney("0.07")).toBe("$0.07");
    expect(formatMoney("9999999999.99")).toBe("$9,999,999,999.99");
    expect(formatMoney("100.00")).toBe("$100.00");
  });

  it("pads a value Postgres emitted without a fraction, by position not by value", () => {
    // "7.5" is seven dollars fifty. Appending characters gets that right; a number does
    // not enter it.
    expect(formatMoney("7.5")).toBe("$7.50");
    expect(formatMoney("7")).toBe("$7.00");
    expect(formatMoney("0")).toBe("$0.00");
  });

  it("groups thousands without arithmetic", () => {
    expect(formatMoney("1000.00")).toBe("$1,000.00");
    expect(formatMoney("999.99")).toBe("$999.99");
    expect(formatMoney("1234567.89")).toBe("$1,234,567.89");
  });

  it("returns null rather than a guess for anything that is not a money string", () => {
    // Every one of these renders as the degraded marker and an honest sentence. None of
    // them renders as $0.00, which would be a claim about money made from a failed read.
    for (const bad of [null, undefined, 1284.75, "", "  ", "abc", "1,284.75", "$12.00", "12.345", "NaN", "1e3", {}, []]) {
      expect(formatMoney(bad)).toBeNull();
    }
  });

  it("refuses more precision than the column can hold instead of truncating it", () => {
    // A three-decimal string did not come from `numeric(12,2)`. Rendering it would mean
    // silently choosing a rounding rule on somebody else's money.
    expect(formatMoney("12.345")).toBeNull();
    expect(formatMoney("1.005")).toBeNull();
  });

  it("keeps the sign on a value it cannot represent as positive", () => {
    expect(formatMoney("-40.00")).toBe("−$40.00");
  });
});

describe("the property that motivates the whole module", () => {
  /**
   * Not a demonstration that doubles are imprecise — a demonstration that the naive
   * implementation produces a DIFFERENT ANSWER from the database on values this layer
   * actually carries, and that ours does not.
   */
  const MISROUNDED = [
    { input: "1.005", viaDouble: "1.00" },
    { input: "4.475", viaDouble: "4.47" },
    { input: "8.165", viaDouble: "8.16" },
    { input: "1234.565", viaDouble: "1234.57" },
    { input: "999999999.995", viaDouble: "1000000000.00" },
  ] as const;

  it("confirms the naive path really is wrong on these inputs", () => {
    for (const { input, viaDouble } of MISROUNDED) {
      // eslint-disable-next-line no-restricted-globals
      expect(Number(input).toFixed(2)).toBe(viaDouble);
    }
  });

  it("never produces the naive answer, because it never rounds at all", () => {
    for (const { input } of MISROUNDED) {
      // As money: refused outright — three decimals cannot come from `numeric(12,2)`.
      expect(formatMoney(input)).toBeNull();
      // As units (`numeric(12,4)`), where such strings legitimately arrive: every digit
      // survives. Note "999999999.995" keeps its dollars, which the double path loses.
      expect(formatUnits(input)).toBe(
        input.replace(/^(\d+)/, (w) => w.replace(/\B(?=(\d{3})+(?!\d))/g, ","))
      );
    }
  });

  it("holds a value at the top of numeric(12,2) without drift", () => {
    expect(formatMoney("9999999999.99")).toBe("$9,999,999,999.99");
    expect(canonicalMoney("9999999999.99")).toBe("9999999999.99");
  });
});

describe("the module contains no numeric coercion at all", () => {
  /**
   * The check that outlives everyone who read the header. A future editor reaching for
   * `parseFloat` to "just add a total" fails here, with the reason in the message.
   *
   * `Number.parseInt` is deliberately still allowed and is not matched by the `Number(`
   * pattern: minutes are an integer column, integer division on them is exact, and
   * `formatMinutes` is the one function here that legitimately does arithmetic.
   */
  const source = readFileSync(fileURLToPath(new URL("./money.ts", import.meta.url)), "utf8");

  /**
   * The scan is about CODE. The header of `money.ts` names `Number()` and
   * `Intl.NumberFormat` in order to explain why neither is used, and a check that cannot
   * tell an explanation from a call would force the file to stop explaining itself.
   */
  const code = source
    .replace(/\/\*[\s\S]*?\*\//g, " ") // block and JSDoc comments
    .replace(/(^|[^:])\/\/.*$/gm, "$1"); // line comments, sparing `https://`

  it("strips comments without stripping the code it is meant to examine", () => {
    // Without this, a stripper that ate the whole file would make every check below pass
    // for the worst possible reason.
    expect(code).toContain("export function formatMoney");
    expect(code).toContain("export function compareMoney");
    expect(code).not.toContain("never calls");
  });

  it.each([
    ["parseFloat(", /parseFloat\s*\(/],
    ["Number( as a cast", /(?<![.\w])Number\s*\(/],
    [".toFixed(", /\.toFixed\s*\(/],
    ["Intl.NumberFormat", /Intl\.NumberFormat/],
  ])("has no %s in its code", (_label, pattern) => {
    expect(code).not.toMatch(pattern);
  });

  it("exports no sum, because a total is the database's job or nobody's", async () => {
    const mod = await import("./money");
    expect(Object.keys(mod)).not.toContain("sumMoney");
    expect(Object.keys(mod)).not.toContain("total");
    expect(source).not.toMatch(/export function sum/);
  });
});

describe("compareMoney", () => {
  it("orders by value, not by string length or by double", () => {
    expect(compareMoney("9.99", "100.00")).toBeLessThan(0);
    expect(compareMoney("100.00", "9.99")).toBeGreaterThan(0);
    expect(compareMoney("100.00", "100.00")).toBe(0);
    expect(compareMoney("0.10", "0.09")).toBeGreaterThan(0);
  });

  it("sorts a charge list the way a reader expects", () => {
    const sorted = ["9.99", "1284.75", "100.00", "0.05"].sort((a, b) => compareMoney(b, a));
    expect(sorted).toEqual(["1284.75", "100.00", "9.99", "0.05"]);
  });

  it("ignores leading zeros Postgres would not emit but a fixture might", () => {
    expect(compareMoney("0100.00", "100.00")).toBe(0);
  });

  it("leaves an unreadable value where it was rather than sorting it to an end", () => {
    // A row that failed to read must not masquerade as the largest or smallest charge.
    expect(compareMoney("abc", "100.00")).toBe(0);
    expect(compareMoney(null, "100.00")).toBe(0);
  });

  it("orders negatives below positives", () => {
    expect(compareMoney("-1.00", "0.00")).toBeLessThan(0);
    expect(compareMoney("-1.00", "-2.00")).toBeGreaterThan(0);
  });
});

describe("formatUnits", () => {
  it("trims trailing zeros by cutting characters, not by re-parsing", () => {
    expect(formatUnits("2.5000")).toBe("2.5");
    expect(formatUnits("1.0000")).toBe("1");
    expect(formatUnits("0.7500")).toBe("0.75");
    expect(formatUnits("0.0001")).toBe("0.0001");
    expect(formatUnits("12")).toBe("12");
  });

  it("groups a large unit count and refuses a scale it cannot be", () => {
    expect(formatUnits("1234.5000")).toBe("1,234.5");
    expect(formatUnits("1.00001")).toBeNull();
    expect(formatUnits(2.5)).toBeNull();
  });
});

describe("formatMinutes", () => {
  it("renders the hours-and-minutes sentence an operator reads", () => {
    expect(formatMinutes(95)).toBe("1h 35m");
    expect(formatMinutes(60)).toBe("1h");
    expect(formatMinutes(45)).toBe("45m");
    expect(formatMinutes(0)).toBe("0m");
    expect(formatMinutes(1440)).toBe("24h");
  });

  it("accepts the integer string an int column may arrive as", () => {
    expect(formatMinutes("95")).toBe("1h 35m");
  });

  it("keeps the sign, because a draw ledger carries signed minutes", () => {
    expect(formatMinutes(-30)).toBe("−30m");
  });

  it("returns null for a non-integer rather than rounding somebody's hours", () => {
    expect(formatMinutes(95.5)).toBeNull();
    expect(formatMinutes(null)).toBeNull();
    expect(formatMinutes("abc")).toBeNull();
  });
});

describe("isMoneyString / canonicalMoney", () => {
  it("recognises exactly what a numeric(12,2) produces", () => {
    expect(isMoneyString("0.00")).toBe(true);
    expect(isMoneyString("12")).toBe(true);
    expect(isMoneyString("12.5")).toBe(true);
    expect(isMoneyString("12.345")).toBe(false);
    expect(isMoneyString(12.5)).toBe(false);
  });

  it("normalises to the column's scale for a data attribute", () => {
    expect(canonicalMoney("7.5")).toBe("7.50");
    expect(canonicalMoney("7")).toBe("7.00");
    expect(canonicalMoney("abc")).toBeNull();
  });
});

describe("the degraded marker", () => {
  it("is a dash and is never a zero amount", () => {
    expect(UNKNOWN_FIGURE).toBe("—");
    expect(UNKNOWN_FIGURE).not.toContain("0");
    expect(UNKNOWN_FIGURE).not.toContain("$");
  });
});
