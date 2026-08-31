#!/usr/bin/env bash
# ST-254 · Harness for spec-drift-gate rules 4 (proposal citation) and 5
# (billing vocabulary). Runs the real gate against fixture migrations in a temp
# dir via MIGRATIONS_DIR, so the assertions never write to supabase/migrations
# and never depend on the state of the working tree.
#
# Rules 1-3 are not exercised here: rule 1 reads git history and rules 2-3 read
# the real migrations tree, both of which this harness deliberately leaves alone.
set -uo pipefail
cd "$(git rev-parse --show-toplevel)"

GATE="scripts/spec-drift-gate.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

pass=0
fail=0

# expect <want:pass|fail> <name> — fixture SQL arrives on stdin.
expect() {
  want="$1"; name="$2"
  rm -f "$TMP"/*.sql
  cat > "$TMP/0999_fixture.sql"
  out=$(MIGRATIONS_DIR="$TMP" bash "$GATE" HEAD 2>&1); rc=$?
  # Rules 1-3 still read the real tree; only rules 4-5 see the fixture. Judge on
  # whether a rule 4/5 line fired, not on the exit code, so a dirty tree or an
  # unrelated rule cannot make this harness lie.
  if echo "$out" | grep -qE 'cites proposal|treats a proposal as authority|creates billing table'; then
    got="fail"
  else
    got="pass"
  fi
  if [ "$got" = "$want" ]; then
    printf 'ok   %-58s (rules 4-5: %s)\n' "$name" "$got"
    pass=$((pass + 1))
  else
    printf 'FAIL %-58s want=%s got=%s rc=%s\n' "$name" "$want" "$got" "$rc"
    echo "$out" | sed 's/^/       | /'
    fail=$((fail + 1))
  fi
}

# --- Rule 4: proposals are not authority ------------------------------------
expect fail "4a @trace cites PD-2" <<'SQL'
-- @trace: ST-260, PD-2, docs/00 §3
create table public.thing (id uuid primary key);
SQL

expect fail "4b prose claims authority: 'per PD-2'" <<'SQL'
-- Built per PD-2 option (b): Selmou AI becomes the biller.
-- @trace: ST-260
create table public.thing (id uuid primary key);
SQL

expect fail "4b prose claims authority: 'implements PD-1'" <<'SQL'
-- This migration implements PD-1 entity-anchored threads.
create table public.thing (id uuid primary key);
SQL

expect fail "4b prose claims authority: 'authorized by PD-4'" <<'SQL'
-- Audio retention as authorized by PD-4.
create table public.thing (id uuid primary key);
SQL

# The HEAD precedents. Naming a proposal to record that it is UNRATIFIED is the
# discipline the gate protects; banning it would punish 0057 and 0058 for being
# correct. Verbatim from those two files.
expect pass "4 HEAD precedent 0058: 'PD-5 ... is not ratified'" <<'SQL'
-- The proposed decision that governs the surface (PD-5, docs/00 §3) is not
-- ratified; nothing here self-ratifies it.
-- @trace: W-ONB, docs/14 §6, D-018, D-019
create table public.thing (id uuid primary key);
SQL

expect pass "4 HEAD precedent 0058: 'Dark until PD-5 is ratified'" <<'SQL'
-- Dark until PD-5 is ratified and the Front Door soak clears.
create table public.thing (id uuid primary key);
SQL

expect pass "4 HEAD precedent 0057: 'PD-4/V4 posture applies'" <<'SQL'
-- Family update drafts ship dark until the soak clears; PD-4/V4 posture applies.
create table public.thing (id uuid primary key);
SQL

# --- Rule 5: billing vocabulary needs a ratified decision --------------------
expect fail "5 create table public.payment, no decision" <<'SQL'
-- @trace: ST-260
create table public.payment (id uuid primary key);
SQL

expect pass "5 create table public.payment, cites ratified D-027" <<'SQL'
-- @trace: ST-260, D-027
create table public.payment (id uuid primary key);
SQL

expect fail "5 invented D-099 does not resolve" <<'SQL'
-- @trace: ST-260, D-099
create table public.payment (id uuid primary key);
SQL

expect fail "5 'PD-027' must not smuggle a citation of D-027" <<'SQL'
-- Revenue cycle work, tracked under PD-027.
create table public.claim (id uuid primary key);
SQL

expect fail "5 forbidden name: claim_line" <<'SQL'
create table public.claim_line (id uuid primary key);
SQL

expect fail "5 forbidden name: receivable" <<'SQL'
create table public.receivable (id uuid primary key);
SQL

expect fail "5 case-insensitive CREATE TABLE" <<'SQL'
CREATE TABLE public.invoice (id uuid primary key);
SQL

expect fail "5 'create table if not exists' form" <<'SQL'
create table if not exists public.remittance (id uuid primary key);
SQL

expect fail "5 non-public schema" <<'SQL'
create table billing.write_off (id uuid primary key);
SQL

expect pass "5 non-billing table needs nothing" <<'SQL'
create table public.payroll_export (id uuid primary key);
SQL

expect pass "5 vocabulary word as a prefix only (payroll_adjustment)" <<'SQL'
create table public.payroll_adjustment (id uuid primary key);
SQL

echo
echo "drift-gate harness: $pass passed, $fail failed"
[ "$fail" -eq 0 ] || exit 1
