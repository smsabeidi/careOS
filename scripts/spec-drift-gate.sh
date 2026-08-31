#!/usr/bin/env bash
# ST-103 (E4) · Spec-corpus drift gate — D-010 · rules 4-5 added by ST-254
# 1. Any commit touching db/ or supabase/migrations must cite a story (ST-nnn) or
#    decision (D-nnn) in its message.
# 2. Every decision ID cited inside a migration file must exist in the decision
#    log (docs/00 §3).
# 3. Every table created in a migration has a pgTAP matrix entry.
# 4. No migration cites an unratified proposal (PD-n) as authority.
# 5. No migration creates a billing-vocabulary table without a ratified decision.
# Runs in CI over the pushed range; locally over HEAD.
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"

RANGE="${1:-HEAD~1..HEAD}"
if ! git rev-parse "${RANGE%%..*}" >/dev/null 2>&1; then
  RANGE="HEAD"  # shallow clone / first commit
fi

fail=0

# --- Rule 1: story/decision citation on migration-touching commits -----------
for c in $(git rev-list "$RANGE" 2>/dev/null || git rev-list -1 HEAD); do
  files=$(git diff-tree --no-commit-id --name-only -r "$c")
  if echo "$files" | grep -qE '^(db/|supabase/migrations/)'; then
    msg=$(git log -1 --format=%B "$c")
    if ! echo "$msg" | grep -qE '(ST-[0-9]+|D-[0-9]{3})'; then
      echo "DRIFT-GATE FAIL: commit $c touches migrations without citing a story (ST-nnn) or decision (D-nnn)."
      fail=1
    fi
  fi
done

# --- Rule 2: decision IDs cited in migrations must exist in docs/00 ----------
DECISION_LOG="docs/00_CareOS_Master_Index_and_Decision_Log.md"
if [ -f "$DECISION_LOG" ]; then
  cited=$(grep -rhoE 'D-[0-9]{3}' supabase/migrations/ 2>/dev/null | sort -u || true)
  for d in $cited; do
    if ! grep -q "$d" "$DECISION_LOG"; then
      echo "DRIFT-GATE FAIL: migration cites $d but $d is not in the decision log ($DECISION_LOG)."
      fail=1
    fi
  done
else
  echo "DRIFT-GATE WARN: $DECISION_LOG not found; decision-ID check skipped."
fi

# --- Rule 3: every table appears in the pgTAP matrix manifest ----------------
MATRIX="supabase/tests/database/matrix.yaml"
if [ -f "$MATRIX" ]; then
  tables=$(grep -hoE 'create table (public|audit)\.[a-z_]+' supabase/migrations/*.sql \
           | sed 's/create table //' | sort -u)
  for t in $tables; do
    if ! grep -q "$t:" "$MATRIX"; then
      echo "DRIFT-GATE FAIL: table $t has no entry in $MATRIX (pgTAP matrix coverage is mandatory)."
      fail=1
    fi
  done
fi

# --- Rules 4-5 read migration files directly --------------------------------
# MIGRATIONS_DIR exists so the gate's own harness (scripts/test-drift-gate.sh)
# can point rules 4-5 at fixtures. Unset, it is the tree rules 2-3 already read.
MIGRATIONS_DIR="${MIGRATIONS_DIR:-supabase/migrations}"

# --- Rule 4: a migration may not cite an unratified proposal ----------------
# docs/00 §3, verbatim: "None carries a D-number until the founder ratifies it;
# nothing below may be cited as ratified." A proposal is not authority. The hole
# this closes is literal: "PD-2" matches neither rule 1's commit-message pattern
# nor rule 2's D-nnn extractor, so a migration built on PD-2 — the proposal that
# blocks the entire billing build — passes both of them untouched.
#
# Naming a proposal is not citing one. Three migrations on HEAD name PD-4/PD-5
# precisely to record that they are NOT ratified and that the surface stays dark
# until they are (0058: "is not ratified; nothing here self-ratifies it"). That
# is the discipline this gate protects, so it stays legal. What fails is a
# proposal in the @trace citation slot, or a proposal dressed as authority.
for f in "$MIGRATIONS_DIR"/*.sql; do
  [ -f "$f" ] || continue

  # 4a. @trace is the formal citation slot; a proposal may never sit in it.
  if grep -hE '^[[:space:]]*--[[:space:]]*@trace:' "$f" 2>/dev/null | grep -qE 'PD-[0-9]+'; then
    pd=$(grep -hE '^[[:space:]]*--[[:space:]]*@trace:' "$f" | grep -oE 'PD-[0-9]+' | sort -u | tr '\n' ' ' || true)
    echo "DRIFT-GATE FAIL: $f cites proposal ${pd}in its @trace line. A proposal carries no authority — docs/00 §3: \"None carries a D-number until the founder ratifies it; nothing below may be cited as ratified.\" Cite a ratified D-nnn, or wait for ratification."
    fail=1
  fi

  # 4b. a proposal dressed as authority anywhere in the file.
  claimed=$(grep -hoiE '(per|implements?|implementing|under|pursuant to|authori[sz]ed by|in accordance with|as (decided|ratified) (by|in)) +PD-[0-9]+' "$f" 2>/dev/null | sort -u | tr '\n' ';' || true)
  if [ -n "$claimed" ]; then
    echo "DRIFT-GATE FAIL: $f treats a proposal as authority (\"${claimed%;}\"). docs/00 §3: \"None carries a D-number until the founder ratifies it; nothing below may be cited as ratified.\" Naming a proposal to record that it is unratified is fine; building on one is not."
    fail=1
  fi
done

# --- Rule 5: billing tables require a ratified decision ---------------------
# The revenue cycle is PD-2 — a proposal — and the choice it holds open decides
# which of these tables may exist at all: under option (a) Selmou AI produces
# export artifacts and an accounting vendor of record bills, under option (b)
# Selmou AI becomes the biller. So the vocabulary lists both the tables the
# revenue-cycle plan proposes AND the ones it forbids, because the forbidden
# names are the boundary being protected — a table called `claim` or `payment`
# appearing with nothing ratified behind it IS the drift. "Never the accounting
# book of record" is a doc 01 non-goal and money is rules-engine work
# (invariant 13); neither question is a migration's to answer unilaterally.
#
# Resolution matches rule 2 — the cited id must appear in the decision log, so
# an invented D-099 fails too. Extraction differs in one way on purpose: it
# requires a word boundary, because rule 2's bare pattern reads "PD-027" as a
# citation of D-027, which would hand this rule the exact bypass it exists to
# close.
BILLING_VOCAB='payer|client_coverage|service_authorization|service_authorization_line'
BILLING_VOCAB="$BILLING_VOCAB|authorization_draw|billing_policy|billable_charge"
BILLING_VOCAB="$BILLING_VOCAB|billing_batch|billing_batch_line|billing_adapter"
BILLING_VOCAB="$BILLING_VOCAB|payment|remittance|adjustment|write_off|billing_posting"
BILLING_VOCAB="$BILLING_VOCAB|payment_method|claim|claim_line|invoice|invoice_line|receivable"

if [ -f "$DECISION_LOG" ]; then
  for f in "$MIGRATIONS_DIR"/*.sql; do
    [ -f "$f" ] || continue
    hits=$(grep -hoiE "create table( if not exists)? +[a-z_]+\.($BILLING_VOCAB)([^a-z_]|\$)" "$f" 2>/dev/null \
           | tr 'A-Z' 'a-z' | sed -E 's/.*\.([a-z_]+)[^a-z_]*$/\1/' | sort -u || true)
    [ -n "$hits" ] || continue

    ratified=""
    for d in $(grep -hoE '(^|[^A-Za-z0-9])D-[0-9]{3}' "$f" | grep -oE 'D-[0-9]{3}' | sort -u || true); do
      if grep -q "$d" "$DECISION_LOG"; then ratified="$d"; break; fi
    done

    if [ -z "$ratified" ]; then
      for t in $hits; do
        echo "DRIFT-GATE FAIL: $f creates billing table \`$t\` with no ratified decision behind it. Whether Selmou AI bills at all is PD-2 — a proposal, not a decision. Cite a ratified D-nnn from $DECISION_LOG, or do not create this table."
        fail=1
      done
    fi
  done
fi

if [ "$fail" -eq 0 ]; then
  echo "DRIFT-GATE PASS"
fi
exit "$fail"
