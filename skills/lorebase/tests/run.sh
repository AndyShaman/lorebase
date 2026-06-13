#!/usr/bin/env bash
# Test suite for Lorebase scripts (init / route / scan / unprocessed / lint / verify).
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
out=$(bash "$SCRIPTS/lint.sh" "$KB" 2>&1); rc=$?
assert_absent "A lint: no false broken link on .pdf" "$out" "raw/papers/test.pdf"
assert_absent "A lint: no false broken link on .png" "$out" "raw/images/img.png"
assert_contains "A lint: ran to completion" "$out" "Summary:"
if [ "$rc" -eq 0 ]; then echo ">> PASS: A lint exits 0 on clean KB"; else echo ">> FAIL: A lint should exit 0 (rc=$rc)"; FAILS=$((FAILS + 1)); fi
out=$(bash "$SCRIPTS/verify.sh" "$KB" page-a.md 2>&1); rc=$?
assert_absent "B verify: no false broken link on raw source" "$out" "broken link: [[raw/"
assert_contains "B verify: positive result" "$out" "0 failed"
if [ "$rc" -eq 0 ]; then echo ">> PASS: B verify exits 0 on valid page"; else echo ">> FAIL: B verify should exit 0 (rc=$rc)"; FAILS=$((FAILS + 1)); fi
rm -rf "$KB"

echo "===== Bug 2: index coverage must use strict match, not substring ====="
KB=$(mktemp -d); mkkb "$KB"
out=$(bash "$SCRIPTS/verify.sh" "$KB" rag.md 2>&1); rc=$?
assert_contains "C verify: catches rag missing from index" "$out" "missing entry for wiki/rag.md"
if [ "$rc" -ne 0 ]; then echo ">> PASS: C verify exits non-zero on missing index entry"; else echo ">> FAIL: C verify should exit non-zero"; FAILS=$((FAILS + 1)); fi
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

echo "===== I: scan.sh counts files from a NUL-delimited list ====="
KB=$(mktemp -d)
mkdir -p "$KB/sub"
echo "# one" > "$KB/a.md"
echo "# two" > "$KB/with space.md"   # space in name — why the list is NUL-delimited
echo "data"  > "$KB/sub/c.txt"
out=$(bash "$SCRIPTS/scan.sh" "$KB" 2>&1) || true
assert_contains "I scan: reports 3 files total" "$out" "Total: 3 files"
assert_contains "I scan: counts .md by type"    "$out" ".md"
assert_contains "I scan: counts .txt by type"   "$out" ".txt"
rm -rf "$KB"

echo "===== J: verify.sh validates companion JSON ====="
if command -v python3 >/dev/null 2>&1; then
  KB=$(mktemp -d); mkkb "$KB"
  printf '{ broken,,, }' > "$KB/wiki/data/page-a.json"
  out=$(bash "$SCRIPTS/verify.sh" "$KB" page-a.md 2>&1); rc=$?
  assert_contains "J verify: flags broken companion JSON" "$out" "page-a.json"
  if [ "$rc" -ne 0 ]; then echo ">> PASS: J verify exits non-zero on bad JSON"; else echo ">> FAIL: J verify should exit non-zero"; FAILS=$((FAILS + 1)); fi
  rm -rf "$KB"
else
  echo ">> SKIP: J (python3 not available)"
fi

echo "===== K: verify.sh checks wiki/data/ in structure ====="
KB=$(mktemp -d); mkkb "$KB"
rm -rf "$KB/wiki/data"
out=$(bash "$SCRIPTS/verify.sh" "$KB" page-a.md 2>&1) || true
assert_contains "K verify: missing wiki/data caught" "$out" "wiki/data/ missing"
rm -rf "$KB"

echo "===== L: route.sh maps extensions to raw/ subdirs ====="
assert_contains "L route: .pdf -> papers"    "$(bash "$SCRIPTS/route.sh" doc.pdf)"  "papers"
assert_contains "L route: .md -> notes"       "$(bash "$SCRIPTS/route.sh" note.md)"  "notes"
assert_contains "L route: .PNG -> images"     "$(bash "$SCRIPTS/route.sh" pic.PNG)"  "images"
assert_contains "L route: .mp4 -> youtube"    "$(bash "$SCRIPTS/route.sh" clip.mp4)" "youtube"
assert_contains "L route: unknown -> notes"   "$(bash "$SCRIPTS/route.sh" file.xyz)" "notes"

echo "===== M: unprocessed.sh finds un-logged raw files ====="
KB=$(mktemp -d); mkkb "$KB"      # log records raw/papers/test.pdf
echo "new" > "$KB/raw/notes/fresh.md"
out=$(bash "$SCRIPTS/unprocessed.sh" "$KB" 2>&1) || true
assert_contains "M unprocessed: lists un-logged file" "$out" "raw/notes/fresh.md"
assert_absent  "M unprocessed: skips logged file"     "$out" "raw/papers/test.pdf"
rm -rf "$KB"

echo "===== N: init.sh scaffolds the full structure (idempotent) ====="
PARENT=$(mktemp -d); KB="$PARENT/kb"
bash "$SCRIPTS/init.sh" "$KB" >/dev/null 2>&1; rc=$?
bash "$SCRIPTS/init.sh" "$KB" >/dev/null 2>&1; rc2=$?   # run twice — must be idempotent
miss=""
for d in raw/articles raw/papers raw/notes raw/youtube raw/images wiki/_templates wiki/data outputs; do
  { [ -d "$KB/$d" ] && [ -f "$KB/$d/.gitkeep" ]; } || miss="$miss $d"
done
if [ -z "$miss" ]; then echo ">> PASS: N init creates all dirs + .gitkeep"; else echo ">> FAIL: N init missing:$miss"; FAILS=$((FAILS + 1)); fi
if [ "$rc" -eq 0 ] && [ "$rc2" -eq 0 ]; then echo ">> PASS: N init is idempotent (exit 0 twice)"; else echo ">> FAIL: N init not idempotent (rc=$rc rc2=$rc2)"; FAILS=$((FAILS + 1)); fi
# init.sh and verify.sh must agree: a freshly-scaffolded KB passes the structure check
touch "$KB/CLAUDE.md"
printf '# Index\n' > "$KB/wiki/index.md"
printf '# Wiki Log\n\n## [%s] init | created\n' "$TODAY" > "$KB/wiki/log.md"
out=$(bash "$SCRIPTS/verify.sh" "$KB" 2>&1) || true
assert_absent "N init/verify agree: no missing dirs" "$out" "missing"
rm -rf "$PARENT"

echo "===== O: index coverage requires a real [[wiki/...]] link, not prose ====="
KB=$(mktemp -d); mkkb "$KB"
cat > "$KB/wiki/index.md" <<EOF
# Knowledge Base Index

## test
- [[wiki/rag-patterns]]
Note: page-a covers the basics.
EOF
out=$(bash "$SCRIPTS/verify.sh" "$KB" page-a.md 2>&1); rc=$?
assert_contains "O verify: prose mention is not an index entry" "$out" "missing entry for wiki/page-a.md"
if [ "$rc" -ne 0 ]; then echo ">> PASS: O verify exits non-zero"; else echo ">> FAIL: O verify should exit non-zero"; FAILS=$((FAILS + 1)); fi
rm -rf "$KB"

echo "===== P: verify.sh rejects malformed dates ====="
KB=$(mktemp -d); mkkb "$KB"
cat > "$KB/wiki/bad-date.md" <<EOF
---
type: concept
domain: test
created: June 13 2026
updated: $TODAY
sources: []
tags: [t]
---
# Bad Date
Related: [[wiki/page-a]].
EOF
printf -- '- [[wiki/bad-date]]\n' >> "$KB/wiki/index.md"
out=$(bash "$SCRIPTS/verify.sh" "$KB" bad-date.md 2>&1); rc=$?
assert_contains "P verify: malformed created flagged" "$out" "created not YYYY-MM-DD"
if [ "$rc" -ne 0 ]; then echo ">> PASS: P verify exits non-zero"; else echo ">> FAIL: P should exit non-zero"; FAILS=$((FAILS + 1)); fi
rm -rf "$KB"

echo "===== Q: verify.sh rejects scalar sources/tags ====="
KB=$(mktemp -d); mkkb "$KB"
cat > "$KB/wiki/scalar.md" <<EOF
---
type: concept
domain: test
created: $TODAY
updated: $TODAY
sources: []
tags: justone
---
# Scalar Tags
Related: [[wiki/page-a]].
EOF
printf -- '- [[wiki/scalar]]\n' >> "$KB/wiki/index.md"
out=$(bash "$SCRIPTS/verify.sh" "$KB" scalar.md 2>&1) || true
assert_contains "Q verify: scalar tags flagged" "$out" "must be a list"
rm -rf "$KB"

echo ""
echo "===== RESULT: $FAILS failing assertion(s) ====="
exit "$FAILS"
