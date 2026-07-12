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
  mkdir -p "$KB"/raw/{articles,papers,notes,youtube,images,chats} \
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
See [[raw/papers/test.pdf]] and [[raw/images/img.png]]. Related: [[wiki/rag-patterns]], [[wiki/rag]].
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
# mkkb builds a fully-connected KB, so a clean run must report zero warnings —
# this proves the fixture really is clean (not just that ERRORs are absent).
assert_contains "A lint: clean KB has no warnings" "$out" "0 errors, 0 warnings"
if [ "$rc" -eq 0 ]; then echo ">> PASS: A lint exits 0 (no blocking errors)"; else echo ">> FAIL: A lint should exit 0 (rc=$rc)"; FAILS=$((FAILS + 1)); fi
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
out=$(bash "$SCRIPTS/verify.sh" "$KB" 2>&1); rc=$?
assert_contains "D verify: zero-page run still checks log.md" "$out" "wiki/log.md missing"
if [ "$rc" -ne 0 ]; then echo ">> PASS: D verify exits non-zero (zero-page, broken log)"; else echo ">> FAIL: D should exit non-zero (rc=$rc)"; FAILS=$((FAILS + 1)); fi
rm -rf "$KB"

echo "===== #2: verify must check required subdirectories ====="
KB=$(mktemp -d); mkkb "$KB"
rm -rf "$KB/raw/images"
out=$(bash "$SCRIPTS/verify.sh" "$KB" page-a.md 2>&1); rc=$?
assert_contains "E verify: missing raw/images caught" "$out" "raw/images/ missing"
if [ "$rc" -ne 0 ]; then echo ">> PASS: E verify exits non-zero on missing dir"; else echo ">> FAIL: E should exit non-zero (rc=$rc)"; FAILS=$((FAILS + 1)); fi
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
out=$(bash "$SCRIPTS/verify.sh" "$KB" no-meta.md 2>&1); rc=$?
assert_contains "F verify: missing sources/tags caught" "$out" "missing frontmatter fields"
if [ "$rc" -ne 0 ]; then echo ">> PASS: F verify exits non-zero on missing fields"; else echo ">> FAIL: F should exit non-zero (rc=$rc)"; FAILS=$((FAILS + 1)); fi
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
out=$(bash "$SCRIPTS/verify.sh" "$KB" page-a.md 2>&1); rc=$?
assert_contains "K verify: missing wiki/data caught" "$out" "wiki/data/ missing"
if [ "$rc" -ne 0 ]; then echo ">> PASS: K verify exits non-zero on missing wiki/data"; else echo ">> FAIL: K should exit non-zero (rc=$rc)"; FAILS=$((FAILS + 1)); fi
rm -rf "$KB"

echo "===== L: route.sh maps extensions to raw/ subdirs ====="
assert_contains "L route: .pdf -> papers"    "$(bash "$SCRIPTS/route.sh" doc.pdf)"  "papers"
assert_contains "L route: .md -> notes"       "$(bash "$SCRIPTS/route.sh" note.md)"  "notes"
assert_contains "L route: .PNG -> images"     "$(bash "$SCRIPTS/route.sh" pic.PNG)"  "images"
assert_contains "L route: .mp4 -> youtube"    "$(bash "$SCRIPTS/route.sh" clip.mp4)" "youtube"
assert_contains "L route: unknown -> notes"   "$(bash "$SCRIPTS/route.sh" file.xyz)" "notes"
assert_contains "L route: WhatsApp export -> chats" "$(bash "$SCRIPTS/route.sh" "WhatsApp Chat with Andy.txt")" "chats"
assert_contains "L route: Telegram export -> chats" "$(bash "$SCRIPTS/route.sh" ChatExport_2026-07-12.html)"    "chats"
assert_contains "L route: Telegram JSON -> chats"   "$(bash "$SCRIPTS/route.sh" result.json)"                   "chats"
assert_contains "L route: plain .json stays notes"  "$(bash "$SCRIPTS/route.sh" data.json)"                     "notes"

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
for d in raw/articles raw/papers raw/notes raw/youtube raw/images raw/chats wiki/_templates wiki/data outputs; do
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
out=$(bash "$SCRIPTS/verify.sh" "$KB" scalar.md 2>&1); rc=$?
assert_contains "Q verify: scalar tags flagged" "$out" "must be a list"
if [ "$rc" -ne 0 ]; then echo ">> PASS: Q verify exits non-zero on scalar list"; else echo ">> FAIL: Q should exit non-zero (rc=$rc)"; FAILS=$((FAILS + 1)); fi
rm -rf "$KB"

echo "===== R: zero-page verify still validates companion JSON ====="
if command -v python3 >/dev/null 2>&1; then
  KB=$(mktemp -d); mkkb "$KB"
  rm -f "$KB"/wiki/page-a.md "$KB"/wiki/rag.md "$KB"/wiki/rag-patterns.md  # zero content pages
  printf '{ broken,,, }' > "$KB/wiki/data/orphan.json"
  out=$(bash "$SCRIPTS/verify.sh" "$KB" 2>&1); rc=$?
  assert_contains "R verify: zero-page run flags bad JSON" "$out" "orphan.json"
  if [ "$rc" -ne 0 ]; then echo ">> PASS: R verify exits non-zero on bad JSON (zero-page)"; else echo ">> FAIL: R should exit non-zero (rc=$rc)"; FAILS=$((FAILS + 1)); fi
  rm -rf "$KB"
else
  echo ">> SKIP: R (python3 not available)"
fi

echo "===== S: verify rejects null (empty) sources/tags ====="
KB=$(mktemp -d); mkkb "$KB"
cat > "$KB/wiki/null-src.md" <<EOF
---
type: concept
domain: test
created: $TODAY
updated: $TODAY
sources:
tags: [t]
---
# Null Src
Related: [[wiki/page-a]].
EOF
printf -- '- [[wiki/null-src]]\n' >> "$KB/wiki/index.md"
out=$(bash "$SCRIPTS/verify.sh" "$KB" null-src.md 2>&1); rc=$?
assert_contains "S verify: empty/null sources flagged" "$out" "must be a list"
if [ "$rc" -ne 0 ]; then echo ">> PASS: S verify exits non-zero"; else echo ">> FAIL: S should exit non-zero (rc=$rc)"; FAILS=$((FAILS + 1)); fi
rm -rf "$KB"

echo "===== T: verify rejects unresolved template placeholders ====="
KB=$(mktemp -d); mkkb "$KB"
cat > "$KB/wiki/tmpl.md" <<EOF
---
type: concept
domain: test
created: $TODAY
updated: $TODAY
sources: []
tags: [t]
---
# {{title}}
Related: [[wiki/page-a]].
EOF
printf -- '- [[wiki/tmpl]]\n' >> "$KB/wiki/index.md"
out=$(bash "$SCRIPTS/verify.sh" "$KB" tmpl.md 2>&1); rc=$?
assert_contains "T verify: unresolved {{title}} flagged" "$out" "unresolved template placeholder"
if [ "$rc" -ne 0 ]; then echo ">> PASS: T verify exits non-zero"; else echo ">> FAIL: T should exit non-zero (rc=$rc)"; FAILS=$((FAILS + 1)); fi
rm -rf "$KB"

echo "===== U: lint orphan check ignores self-links ====="
KB=$(mktemp -d); mkkb "$KB"
cat > "$KB/wiki/lonely.md" <<EOF
---
type: concept
domain: test
created: $TODAY
updated: $TODAY
sources: []
tags: [t]
---
# Lonely
Links out to [[wiki/page-a]] but only self-references back: [[wiki/lonely]].
EOF
# Nothing else links to lonely; its only inbound is its own self-link.
out=$(bash "$SCRIPTS/lint.sh" "$KB" 2>&1) || true
# lonely links out (to page-a) so it is NOT in the no-outbound list; if it shows
# up at all it is from the orphan section — i.e. the self-link was not counted.
assert_contains "U lint: self-only page flagged orphan" "$out" "lonely.md"
rm -rf "$KB"

echo "===== V: lint outbound counts only wiki/* cross-links ====="
KB=$(mktemp -d); mkkb "$KB"
echo "report" > "$KB/outputs/r.md"
cat > "$KB/wiki/onlyout.md" <<EOF
---
type: concept
domain: test
created: $TODAY
updated: $TODAY
sources: []
tags: [t]
---
# OnlyOut
Links only to an output: [[outputs/r]].
EOF
printf '\nSee also [[wiki/onlyout]].\n' >> "$KB/wiki/page-a.md"   # give onlyout an inbound so it is not an orphan
out=$(bash "$SCRIPTS/lint.sh" "$KB" 2>&1) || true
assert_contains "V lint: page linking only to outputs/ has no wiki outbound" "$out" "onlyout.md"
rm -rf "$KB"

echo "===== W: unprocessed ignores raw/ paths outside Source: lines ====="
KB=$(mktemp -d); mkkb "$KB"
echo "fresh" > "$KB/raw/notes/fresh.md"
cat >> "$KB/wiki/log.md" <<EOF

## [$TODAY] query | something
- Looked at raw/notes/fresh.md while answering
EOF
out=$(bash "$SCRIPTS/unprocessed.sh" "$KB" 2>&1) || true
assert_contains "W unprocessed: query-mentioned file still unprocessed" "$out" "raw/notes/fresh.md"
rm -rf "$KB"

echo "===== X: Obsidian [[target|alias]] and [[target#anchor]] links resolve ====="
KB=$(mktemp -d); mkkb "$KB"
cat > "$KB/wiki/obsi.md" <<EOF
---
type: concept
domain: test
created: $TODAY
updated: $TODAY
sources: []
tags: [t]
---
# Obsi
Aliased: [[wiki/page-a|Page A alias]] and anchored: [[wiki/rag#Summary]].
EOF
printf -- '- [[wiki/obsi|Obsi Title]]\n' >> "$KB/wiki/index.md"     # index entry via alias
printf '\nSee [[wiki/obsi|the obsi page]].\n' >> "$KB/wiki/rag.md"  # inbound link only via alias
out=$(bash "$SCRIPTS/lint.sh" "$KB" 2>&1) || true
assert_absent "X lint: no false broken link on |alias" "$out" "page-a|"
assert_absent "X lint: no false broken link on #anchor" "$out" "rag#"
assert_absent "X lint: aliased inbound link counts (no orphan)" "$out" "obsi.md"
out=$(bash "$SCRIPTS/verify.sh" "$KB" obsi.md 2>&1); rc=$?
assert_contains "X verify: aliased/anchored links + aliased index entry pass" "$out" "0 failed"
if [ "$rc" -eq 0 ]; then echo ">> PASS: X verify exits 0"; else echo ">> FAIL: X verify should exit 0 (rc=$rc)"; FAILS=$((FAILS + 1)); fi
rm -rf "$KB"

echo "===== Y: verify enforces the closed status vocabulary ====="
# Pages WITHOUT status pass everywhere (tests A/B above) — that is the
# backward-compat guarantee. Here: a valid value passes, a typo fails.
KB=$(mktemp -d); mkkb "$KB"
cat > "$KB/wiki/old-take.md" <<EOF
---
type: concept
domain: test
created: $TODAY
updated: $TODAY
sources: []
tags: [t]
status: superseded
---
> Superseded $TODAY → [[wiki/page-a]]
# Old Take
Related: [[wiki/page-a]].
EOF
printf -- '- [[wiki/old-take]]\n' >> "$KB/wiki/index.md"
out=$(bash "$SCRIPTS/verify.sh" "$KB" old-take.md 2>&1); rc=$?
assert_contains "Y verify: valid status passes" "$out" "0 failed"
if [ "$rc" -eq 0 ]; then echo ">> PASS: Y verify exits 0 on valid status"; else echo ">> FAIL: Y verify should exit 0 (rc=$rc)"; FAILS=$((FAILS + 1)); fi
cat > "$KB/wiki/typo-status.md" <<EOF
---
type: concept
domain: test
created: $TODAY
updated: $TODAY
sources: []
tags: [t]
status: staled
---
# Typo Status
Related: [[wiki/page-a]].
EOF
printf -- '- [[wiki/typo-status]]\n' >> "$KB/wiki/index.md"
out=$(bash "$SCRIPTS/verify.sh" "$KB" typo-status.md 2>&1); rc=$?
assert_contains "Y verify: unknown status flagged" "$out" "invalid status: staled"
if [ "$rc" -ne 0 ]; then echo ">> PASS: Y verify exits non-zero on bad status"; else echo ">> FAIL: Y should exit non-zero (rc=$rc)"; FAILS=$((FAILS + 1)); fi
cat > "$KB/wiki/multi-word.md" <<EOF
---
type: concept
domain: test
created: $TODAY
updated: $TODAY
sources: []
tags: [t]
status: active extra
---
# Multi Word
Related: [[wiki/page-a]].
EOF
printf -- '- [[wiki/multi-word]]\n' >> "$KB/wiki/index.md"
out=$(bash "$SCRIPTS/verify.sh" "$KB" multi-word.md 2>&1); rc=$?
assert_contains "Y verify: multi-word status flagged whole, not by first word" "$out" "invalid status: active extra"
if [ "$rc" -ne 0 ]; then echo ">> PASS: Y verify exits non-zero on multi-word status"; else echo ">> FAIL: Y should exit non-zero (rc=$rc)"; FAILS=$((FAILS + 1)); fi
cat > "$KB/wiki/commented.md" <<EOF
---
type: concept
domain: test
created: $TODAY
updated: $TODAY
sources: []
tags: [t]
status: active   # optional lifecycle
---
# Commented
Related: [[wiki/page-a]].
EOF
printf -- '- [[wiki/commented]]\n' >> "$KB/wiki/index.md"
out=$(bash "$SCRIPTS/verify.sh" "$KB" commented.md 2>&1); rc=$?
assert_contains "Y verify: inline YAML comment on valid status passes" "$out" "0 failed"
if [ "$rc" -eq 0 ]; then echo ">> PASS: Y verify exits 0 on commented status"; else echo ">> FAIL: Y verify should exit 0 (rc=$rc)"; FAILS=$((FAILS + 1)); fi
rm -rf "$KB"

echo "===== Z: lint surfaces contested pages and status typos ====="
KB=$(mktemp -d); mkkb "$KB"
cat > "$KB/wiki/disputed.md" <<EOF
---
type: concept
domain: test
created: $TODAY
updated: $TODAY
sources: []
tags: [t]
status: contested
---
# Disputed
Related: [[wiki/page-a]].
EOF
printf '\nSee [[wiki/disputed]].\n' >> "$KB/wiki/page-a.md"
printf -- '- [[wiki/disputed]]\n' >> "$KB/wiki/index.md"
out=$(bash "$SCRIPTS/lint.sh" "$KB" 2>&1) || true
assert_contains "Z lint: contested page surfaced" "$out" "Contested pages awaiting user resolution"
assert_contains "Z lint: contested page named" "$out" "disputed.md"
sed -i.bak 's/^status: contested$/status: resolved/' "$KB/wiki/disputed.md" && rm -f "$KB/wiki/disputed.md.bak"
out=$(bash "$SCRIPTS/lint.sh" "$KB" 2>&1) || true
assert_contains "Z lint: unknown status value warned" "$out" "Invalid status values"
sed -i.bak 's/^status: resolved$/status: contested # awaiting decision/' "$KB/wiki/disputed.md" && rm -f "$KB/wiki/disputed.md.bak"
out=$(bash "$SCRIPTS/lint.sh" "$KB" 2>&1) || true
assert_contains "Z lint: inline comment stripped, contested still surfaced" "$out" "Contested pages awaiting user resolution"
assert_absent   "Z lint: commented status not misread as invalid" "$out" "Invalid status values"
rm -rf "$KB"

echo "===== AA: verify must run ALL checks even when a page misses fields ====="
# Regression: field extraction via grep inside \$() used to kill the script
# under set -euo pipefail when a field was absent — later checks (broken
# links, index, log, JSON) were silently skipped and no summary was printed.
KB=$(mktemp -d); mkkb "$KB"
# The page misses list fields (sources/tags) AND a date field (updated) — the
# two extraction code paths that used to die independently.
cat > "$KB/wiki/half-broken.md" <<EOF
---
type: concept
domain: test
created: $TODAY
---
# Half Broken
Missing sources/tags/updated AND a broken link: [[wiki/does-not-exist]].
EOF
printf -- '- [[wiki/half-broken]]\n' >> "$KB/wiki/index.md"
out=$(bash "$SCRIPTS/verify.sh" "$KB" half-broken.md 2>&1); rc=$?
assert_contains "AA verify: missing fields still reported"   "$out" "missing frontmatter fields"
assert_contains "AA verify: later broken-link check still ran" "$out" "broken link: [[wiki/does-not-exist]]"
assert_contains "AA verify: summary line printed (no early death)" "$out" "=== Result:"
if [ "$rc" -ne 0 ]; then echo ">> PASS: AA verify exits non-zero"; else echo ">> FAIL: AA should exit non-zero (rc=$rc)"; FAILS=$((FAILS + 1)); fi
rm -rf "$KB"

echo ""
echo "===== RESULT: $FAILS failing assertion(s) ====="
exit "$FAILS"
