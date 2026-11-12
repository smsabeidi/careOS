/**
 * Every RPC this layer calls exists, and every argument name matches its signature.
 *
 * THIS TEST EXISTS BECAUSE THE BUG IT CATCHES IS INVISIBLE EVERYWHERE ELSE.
 *
 * PostgREST resolves a function call BY ARGUMENT NAME. Calling
 * `authorization_balance({ p_line })` against `app.authorization_balance(p_authorization_line uuid)`
 * is not a type error — TypeScript sees an object literal and is satisfied, the build
 * passes, the page renders, and PostgREST returns `PGRST202: function not found`. This
 * layer classifies that as `not_provisioned`, which is a DESIGNED, CALM, NON-RED state:
 * "time left not known". So a one-word typo turns the authorisation burn-down off
 * permanently, and the screen reports it as the ordinary pre-migration condition.
 *
 * That is the worst class of defect in this codebase — a failure that renders as a
 * feature that has not been switched on yet. Nothing but a cross-artifact check finds it,
 * because the two halves live in different languages in different directories and neither
 * compiler sees the other.
 *
 * It has already earned its place: it was written after exactly this defect was found in
 * `readBalances`, which called `p_line` against a function whose parameter is
 * `p_authorization_line`.
 *
 * Runs anywhere Node runs — no server, no database, no network.
 *
 * @trace ST-264, migrations 0065 and 0068, invariant 6
 */

import { readdirSync, readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { describe, expect, it } from "vitest";

const MIGRATIONS_DIR = fileURLToPath(new URL("../../../../../supabase/migrations", import.meta.url));

/** Every migration, concatenated — a signature may live in any of them. */
function allMigrations(): string {
  return readdirSync(MIGRATIONS_DIR)
    .filter((f) => f.endsWith(".sql"))
    .map((f) => readFileSync(`${MIGRATIONS_DIR}/${f}`, "utf8"))
    .join("\n");
}

/** Every `.rpc("name", { a: …, b: … })` in the read layer, with its argument names. */
function rpcCallsIn(rel: string): { name: string; args: string[] }[] {
  const src = readFileSync(fileURLToPath(new URL(rel, import.meta.url)), "utf8")
    .replace(/\/\*[\s\S]*?\*\//g, " ")
    .replace(/(^|[^:])\/\/.*$/gm, "$1");
  const out: { name: string; args: string[] }[] = [];
  for (const m of src.matchAll(/\.rpc\(\s*"([a-z_]+)"\s*,\s*\{([^}]*)\}/g)) {
    const args = [...m[2].matchAll(/([A-Za-z_][A-Za-z0-9_]*)\s*:/g)].map((a) => a[1]);
    out.push({ name: m[1], args });
  }
  return out;
}

/**
 * The declared parameter names of `app.<fn>`, from whichever migration declares it.
 *
 * Only the leading `p_…` identifier of each parameter is taken: a signature reads
 * `p_visits uuid[]`, and the type is not what PostgREST matches on.
 */
function declaredParams(sql: string, fn: string): string[] | null {
  const re = new RegExp(`create\\s+(?:or\\s+replace\\s+)?function\\s+app\\.${fn}\\s*\\(([^)]*)\\)`, "i");
  const m = sql.match(re);
  if (!m) return null;
  return m[1]
    .split(",")
    .map((p) => p.trim())
    .filter(Boolean)
    .map((p) => p.split(/\s+/)[0]);
}

describe("the read layer's RPC calls match the migrations", () => {
  const sql = allMigrations();
  const calls = rpcCallsIn("./read.ts");

  it("found RPC calls and migrations at all — the guard against a vacuous pass", () => {
    expect(calls.length, "no .rpc() calls were extracted from read.ts").toBeGreaterThanOrEqual(2);
    expect(sql.length, "no migrations were read").toBeGreaterThan(10_000);
  });

  it("calls only functions that a migration declares", () => {
    for (const call of calls) {
      expect(
        declaredParams(sql, call.name),
        `read.ts calls app.${call.name}, which no migration declares`
      ).not.toBeNull();
    }
  });

  it("passes only argument names the signature declares", () => {
    for (const call of calls) {
      const params = declaredParams(sql, call.name);
      if (!params) continue; // reported by the test above
      for (const arg of call.args) {
        expect(
          params,
          `app.${call.name} is called with "${arg}" but its signature declares ` +
            `(${params.join(", ")}). PostgREST resolves by argument name, so this does not ` +
            "raise — it returns PGRST202 and the surface degrades to a calm, permanent " +
            '"not switched on yet".'
        ).toContain(arg);
      }
    }
  });

  it("pins the two signatures this layer actually depends on", () => {
    // Named explicitly so a rename in either direction is a failing test with a sentence
    // in it, rather than a screen that quietly stops working.
    expect(declaredParams(sql, "billing_readiness_batch")).toEqual(["p_visits"]);
    expect(declaredParams(sql, "authorization_balance")).toEqual(["p_authorization_line"]);
  });

  it("asks for the balance through the granted wrapper, never the ungranted inner body", () => {
    // `app.authorization_balance_internal` is the shared body the readiness gate uses; it
    // is deliberately ungranted, because calling it from a request path would launder
    // around the `authorization.read` permission the wrapper enforces (invariant 6, 9).
    const readSource = readFileSync(fileURLToPath(new URL("./read.ts", import.meta.url)), "utf8");
    expect(readSource).not.toContain('rpc("authorization_balance_internal"');
    expect(sql).toContain("grant execute on function app.authorization_balance(uuid) to authenticated");
  });
});
