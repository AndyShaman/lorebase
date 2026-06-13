#!/usr/bin/env bash
# Test suite for wiki-base scripts (lint.sh / verify.sh / scan.sh / unprocessed.sh).
# Portable: resolves the scripts relative to this file, so it works after the
# skill is cloned anywhere. Run: bash tests/run.sh
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
SCRIPTS="$HERE/../scripts"
TODAY=$(date +%Y-%m-%d)
FAILS=0

assert_contains() { # <label> <haystack> <needle>
  if printf '%s' "$2" | grep -qF "$3"; then
    echo ">> PASS: $1"
  else
    echo ">> FAIL: $1 (expected to find: $3)"; FAILS=$((FAILS + 1))
  fi
}
assert_absent() { # <label> <haystack> <needle>
  if printf '%s' "$2" | grep -qF "$3"; then
    echo ">> FAIL: $1 (unexpected: $3)"; FAILS=$((FAILS + 1))
  else
    echo ">> PASS: $1"
  fi
}

# Build a valid KB into $1.
mkkb() {
  local KB="$1"
  mkdir -p "$KB"/raw/{articles,papers,notes,youtube,images} \
           "$KB"/wiki/_templates "$KB"/wiki/data "$KB"/outputs
  echo "KB" > "$KB/CLAUDE.md"
  printf '%%PDF-1.4\n' > "$KB/raw/papers/test.pdf"
  printf '\x89PNG\n'   > "$KB/raw/images/img.png"

  cat > "$KB/wiki/page-a.md" <<EOF
---
type: concept
domain: test
created: $TODAY
updated: $TODAY
sources:
  - "[[raw/papers/test.pdf]]"
tags: [t]
---
# Page A
See [[raw/papers/test.pdf]] and [[raw/images/img.png]]. Related: [[wiki/rag-patterns]].
EOF

  local n
  for n in rag rag-patterns; do
    cat > "$KB/wiki/$n.md" <<EOF
---
type: concept
domain: test
created: $TODAY
updated: $TODAY
sources: []
tags: [t]
---
# $n
Related: [[wiki/page-a]].
EOF
  done

  cat > "$KB/wiki/index.md" <<EOF
# Knowledge Base Index

## test
- [[wiki/page-a]]
- [[wiki/rag-patterns]]
EOF

  cat > "$KB/wiki/log.md" <<EOF
# Wiki Log

## [$TODAY] ingest | test
- Source: raw/papers/test.pdf
EOF
}

echo "===== Bug 1: links to non-.md raw sources must NOT be flagged broken ====="
KB=$(mktemp -d); mkkb "$KB"
out=$(bash "$SCRIPTS/lint.sh" "$KB" 2>&1) || true
assert_absent "A lint: no false broken link on .pdf" "$out" "raw/papers/test.pdf"
assert_absent "A lint: no false broken link on .png" "$out" "raw/images/img.png"
out=$(bash "$SCRIPTS/verify.sh" "$KB" page-a.md 2>&1) || true
assert_absent "B verify: no false broken link on raw source" "$out" "broken link: [[raw/"
rm -rf "$KB"

echo "===== Bug 2: index coverage must use strict match, not substring ====="
KB=$(mktemp -d); mkkb "$KB"
out=$(bash "$SCRIPTS/verify.sh" "$KB" rag.md 2>&1) || true
assert_contains "C verify: catches rag missing from index" "$out" "missing entry for wiki/rag.md"
rm -rf "$KB"

echo "===== #1: zero-page verify must check index.md / log.md ====="
KB=$(mktemp -d); mkkb "$KB"
rm -f "$KB"/wiki/page-a.md "$KB"/wiki/rag.md "$KB"/wiki/rag-patterns.md  # no content pages
rm -f "$KB/wiki/log.md"                                                 # break log
out=$(bash "$SCRIPTS/verify.sh" "$KB" 2>&1) || true
assert_contains "D verify: zero-page run still checks log.md" "$out" "wiki/log.md missing"
rm -rf "$KB"

echo "===== #2: verify must check required subdirectories ====="
KB=$(mktemp -d); mkkb "$KB"
rm -rf "$KB/raw/images"
out=$(bash "$SCRIPTS/verify.sh" "$KB" page-a.md 2>&1) || true
assert_contains "E verify: missing raw/images caught" "$out" "raw/images/ missing"
rm -rf "$KB"

echo "===== #3 / B1: sources & tags are required frontmatter fields ====="
KB=$(mktemp -d); mkkb "$KB"
cat > "$KB/wiki/no-meta.md" <<EOF
---
type: concept
domain: test
created: $TODAY
updated: $TODAY
---
# No Meta
Related: [[wiki/page-a]].
EOF
out=$(bash "$SCRIPTS/verify.sh" "$KB" no-meta.md 2>&1) || true
assert_contains "F verify: missing sources/tags caught" "$out" "missing frontmatter fields"
rm -rf "$KB"

echo "===== B3: invalid companion data JSON is an error ====="
if command -v python3 >/dev/null 2>&1; then
  KB=$(mktemp -d); mkkb "$KB"
  printf '{ not json,,, }' > "$KB/wiki/data/page-a.json"
  out=$(bash "$SCRIPTS/lint.sh" "$KB" 2>&1) || true
  assert_contains "G lint: broken companion JSON flagged" "$out" "Invalid companion data JSON"
  rm -rf "$KB"
else
  echo ">> SKIP: G (python3 not available)"
fi

echo "===== B7: failures are written to wiki/errors.log ====="
KB=$(mktemp -d); mkkb "$KB"
rm -f "$KB/wiki/log.md"
bash "$SCRIPTS/verify.sh" "$KB" page-a.md >/dev/null 2>&1 || true
if [ -s "$KB/wiki/errors.log" ]; then
  echo ">> PASS: H verify writes errors.log"
else
  echo ">> FAIL: H errors.log not written"; FAILS=$((FAILS + 1))
fi
rm -rf "$KB"

echo ""
echo "===== RESULT: $FAILS failing assertion(s) ====="
exit "$FAILS"
