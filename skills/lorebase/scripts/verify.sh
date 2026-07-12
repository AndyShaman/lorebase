#!/usr/bin/env bash
# verify.sh — Verify Lorebase operation results
# Usage: verify.sh <kb-directory> [page1.md page2.md ...]
#
# Run after Init or Ingest to catch LLM errors:
#   - Missing pages that should have been created
#   - Invalid/incomplete frontmatter
#   - Index not updated
#   - Log not updated
#   - Broken cross-references in new pages
#
# If page names are passed, only those pages are checked (Ingest mode).
# If no pages passed, all wiki pages are checked (Init/full verify mode).
#
# Exit 0 = all checks pass. Exit 1 = failures found.
# Works on macOS (bash 3.x) and Linux.

set -euo pipefail

# --- Args -------------------------------------------------------------------

if [ $# -lt 1 ]; then
  echo "Usage: verify.sh <kb-directory> [page1.md page2.md ...]" >&2
  exit 2
fi

KB_DIR="$1"
shift

if [ ! -d "$KB_DIR" ]; then
  echo "FAIL: KB directory not found: $KB_DIR" >&2
  exit 2
fi

# Resolve wiki dir
if [ -d "$KB_DIR/wiki" ]; then
  WIKI_DIR="$KB_DIR/wiki"
else
  echo "FAIL: wiki/ directory not found in $KB_DIR" >&2
  exit 1
fi

FAILURES=0
PASSES=0

pass() {
  PASSES=$((PASSES + 1))
  echo "  PASS: $1"
}

fail() {
  FAILURES=$((FAILURES + 1))
  echo "  FAIL: $1"
  # Persist failures to an error log so they can be reviewed later.
  printf '[%s] verify | %s\n' "$(date +%Y-%m-%dT%H:%M:%S)" "$1" >> "$WIKI_DIR/errors.log"
}

# Validate every wiki/data/<page>.json. Defined as a function so both the
# zero-page early-return branch and the full run use the SAME check — otherwise
# a broken companion file slips through when there are no content pages yet.
check_data_json() {
  echo "[Data]"
  if command -v python3 >/dev/null 2>&1; then
    local bad_json=0 jf
    while IFS= read -r -d '' jf; do
      if ! python3 -c "import json,sys; json.load(open(sys.argv[1]))" "$jf" >/dev/null 2>&1; then
        fail "invalid companion JSON: ${jf#"$KB_DIR"/}"
        bad_json=$((bad_json + 1))
      fi
    done < <(find "$WIKI_DIR/data" -type f -name '*.json' -print0 2>/dev/null || true)
    if [ "$bad_json" -eq 0 ]; then
      pass "companion JSON valid"
    fi
  else
    echo "  (python3 not available — JSON validation skipped)"
  fi
  echo ""
}

# --- Collect pages to check --------------------------------------------------

PAGES_TO_CHECK=()

if [ $# -gt 0 ]; then
  # Specific pages passed (Ingest mode)
  for p in "$@"; do
    # Accept both "wiki/page.md" and "page.md"
    case "$p" in
      wiki/*) full="$KB_DIR/$p" ;;
      *)      full="$WIKI_DIR/$p" ;;
    esac
    PAGES_TO_CHECK+=("$full")
  done
else
  # Full verify — all wiki pages except index, log, templates
  while IFS= read -r -d '' f; do
    base="$(basename "$f")"
    case "$base" in
      index.md|log.md) continue ;;
    esac
    case "$f" in
      */_templates/*) continue ;;
    esac
    PAGES_TO_CHECK+=("$f")
  done < <(find "$WIKI_DIR" -type f -name '*.md' -print0 | sort -z)
fi

if [ ${#PAGES_TO_CHECK[@]} -eq 0 ]; then
  echo "=== Verify: $KB_DIR ==="
  echo ""
  echo "[Structure]"
  for dir in raw wiki outputs \
             raw/articles raw/papers raw/notes raw/youtube raw/images raw/chats \
             wiki/_templates wiki/data; do
    if [ -d "$KB_DIR/$dir" ]; then pass "$dir/ exists"; else fail "$dir/ missing"; fi
  done
  if [ -f "$KB_DIR/CLAUDE.md" ]; then pass "CLAUDE.md exists"; else fail "CLAUDE.md missing"; fi
  # Init creates index.md and log.md even when no content pages exist yet —
  # verify them here, otherwise this early return skips the Index/Log checks.
  if [ -f "$WIKI_DIR/index.md" ]; then pass "wiki/index.md exists"; else fail "wiki/index.md missing"; fi
  if [ -f "$WIKI_DIR/log.md" ]; then
    if grep -q "$(date +%Y-%m-%d)" "$WIKI_DIR/log.md"; then
      pass "wiki/log.md exists (has today's entry)"
    else
      fail "wiki/log.md missing entry for today"
    fi
  else
    fail "wiki/log.md missing"
  fi
  echo ""
  echo "[Pages: 0 to verify — no wiki pages found (excluding index/log/templates)]"
  echo ""
  # Companion JSON can exist before any content page does — validate it here too,
  # otherwise this early return would skip the [Data] check entirely.
  check_data_json
  echo "=== Result: $PASSES passed, $FAILURES failed ==="
  [ "$FAILURES" -gt 0 ] && exit 1
  exit 0
fi

echo "=== Verify: $KB_DIR ==="
echo ""

# --- CHECK 1: Structure exists -----------------------------------------------

echo "[Structure]"

for dir in raw wiki outputs \
           raw/articles raw/papers raw/notes raw/youtube raw/images raw/chats \
           wiki/_templates wiki/data; do
  if [ -d "$KB_DIR/$dir" ]; then
    pass "$dir/ exists"
  else
    fail "$dir/ missing"
  fi
done

if [ -f "$KB_DIR/CLAUDE.md" ]; then
  pass "CLAUDE.md exists"
else
  fail "CLAUDE.md missing"
fi

echo ""

# --- CHECK 2: Pages exist and have valid frontmatter -------------------------

echo "[Pages: ${#PAGES_TO_CHECK[@]} to verify]"

REQUIRED_FIELDS=("type" "domain" "created" "updated" "sources" "tags")

for page in "${PAGES_TO_CHECK[@]}"; do
  rel="${page#"$KB_DIR"/}"

  if [ ! -f "$page" ]; then
    fail "$rel — file does not exist"
    continue
  fi

  # Check frontmatter exists
  first_line=""
  while IFS= read -r fl; do
    if [ -n "$fl" ]; then
      first_line="$fl"
      break
    fi
  done < "$page"

  if [ "$first_line" != "---" ]; then
    fail "$rel — no frontmatter"
    continue
  fi

  # Extract frontmatter
  frontmatter=""
  in_fm=0
  while IFS= read -r fmline; do
    if [ "$in_fm" -eq 0 ]; then
      if [ "$fmline" = "---" ]; then
        in_fm=1
        continue
      fi
    else
      if [ "$fmline" = "---" ]; then
        break
      fi
      frontmatter="$frontmatter"$'\n'"$fmline"
    fi
  done < "$page"

  # Check required fields
  missing=()
  for field in "${REQUIRED_FIELDS[@]}"; do
    if ! echo "$frontmatter" | grep -qE "^${field}:"; then
      missing+=("$field")
    fi
  done

  if [ ${#missing[@]} -gt 0 ]; then
    missing_str=$(IFS=", "; echo "${missing[*]}")
    fail "$rel — missing frontmatter fields: $missing_str"
  else
    pass "$rel — frontmatter valid"
  fi

  # Field formats: created/updated must be YYYY-MM-DD; sources/tags must be a
  # list ([...] inline or a block of "- " items), never a bare scalar.
  # Extraction uses `sed -n`, NOT grep: under `set -euo pipefail` a no-match
  # grep exit(1) inside $() kills the whole script mid-run, silently skipping
  # every later check whenever a field is absent.
  for datef in created updated; do
    dval=$(echo "$frontmatter" | sed -n "s/^${datef}:[[:space:]]*//p" | head -1 | awk '{print $1}')
    if [ -n "$dval" ] && ! printf '%s' "$dval" | grep -qE '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'; then
      fail "$rel — ${datef} not YYYY-MM-DD: $dval"
    fi
  done
  for listf in sources tags; do
    if ! echo "$frontmatter" | grep -qE "^${listf}:"; then
      continue   # field absent — already reported by the required-fields check
    fi
    lval=$(echo "$frontmatter" | sed -n "s/^${listf}:[[:space:]]*//p" | head -1 | sed 's/[[:space:]]*$//')
    if [ -n "$lval" ]; then
      case "$lval" in
        '['*) : ;;   # inline array — ok
        *) fail "$rel — ${listf} must be a list ([...] or block), not scalar: $lval" ;;
      esac
    else
      # Empty value on the field line. Valid only if the NEXT line is a block
      # list item ("  - ..."). A bare "sources:" with nothing after it is YAML
      # null, not a list — reject it.
      next=$(echo "$frontmatter" | grep -A1 -E "^${listf}:" | sed -n '2p')
      if ! printf '%s' "$next" | grep -qE '^[[:space:]]*-[[:space:]]'; then
        fail "$rel — ${listf} must be a list ([...] or block), not empty/null"
      fi
    fi
  done

  # status is optional (absent = active) but its vocabulary is CLOSED — Query
  # behaviour keys off it, so a typo ("staled") would silently change how the
  # page ranks in answers. Extracted via `sed -n` (not grep): under
  # `set -euo pipefail` a no-match grep exit(1) inside $() kills the script,
  # and most pages legitimately have no status field.
  # Parsing: strip an inline YAML comment ("# ..."), then quotes, then trim —
  # and validate the WHOLE remaining value, not its first word, so
  # "superseded by X" cannot sneak through as "superseded".
  # KEEP IN SYNC with the same parsing in lint.sh CHECK 8.
  sval=$(echo "$frontmatter" | sed -n "s/^status:[[:space:]]*//p" | head -1 \
         | sed -e 's/[[:space:]]*#.*$//' -e "s/[\"']//g" -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')
  if [ -n "$sval" ]; then
    case "$sval" in
      active|contested|superseded|stale) : ;;
      *) fail "$rel — invalid status: $sval (allowed: active, contested, superseded, stale)" ;;
    esac
  fi

  # Check page has content after frontmatter (not just a stub)
  content_after_fm=""
  fm_closed=0
  in_fm2=0
  while IFS= read -r cline; do
    if [ "$fm_closed" -eq 1 ]; then
      content_after_fm="$content_after_fm"$'\n'"$cline"
    elif [ "$in_fm2" -eq 0 ]; then
      if [ "$cline" = "---" ]; then
        in_fm2=1
      fi
    else
      if [ "$cline" = "---" ]; then
        fm_closed=1
      fi
    fi
  done < "$page"

  trimmed=$(echo "$content_after_fm" | tr -d '[:space:]')
  if [ -z "$trimmed" ]; then
    fail "$rel — empty content (stub page)"
  fi

  # Reject pages that still carry the template placeholders verbatim — a page
  # created from a template but never filled in. Match only the known template
  # tokens ({{title}}, {{date}}) so a page legitimately discussing "{{...}}"
  # syntax isn't false-flagged.
  if grep -qE '\{\{(title|date)\}\}' "$page"; then
    fail "$rel — unresolved template placeholder ({{title}}/{{date}})"
  fi
done

echo ""

# --- CHECK 3: Index coverage -------------------------------------------------

echo "[Index]"

INDEX_FILE="$WIKI_DIR/index.md"

if [ ! -f "$INDEX_FILE" ]; then
  fail "wiki/index.md does not exist"
else
  index_content=$(cat "$INDEX_FILE")
  missing_from_index=0

  for page in "${PAGES_TO_CHECK[@]}"; do
    [ ! -f "$page" ] && continue
    rel="${page#"$KB_DIR"/}"
    # Page name without extension for index lookup
    pagename="$(basename "$page" .md)"

    # Require a real [[wiki/<name>]] link (optionally with .md, #anchor, or
    # |alias — Obsidian forms), not just the name appearing in prose. The
    # [[ ]] delimiters are the boundary, so a longer name ("rag" vs
    # "rag-patterns") can't false-match either.
    esc_name=$(printf '%s' "$pagename" | sed 's/[][\.*^$/+?(){}|]/\\&/g')
    if echo "$index_content" | grep -qiE "\[\[wiki/${esc_name}(\.md)?(#[^]|]*)?(\|[^]]*)?\]\]"; then
      : # found as a wiki-link in the index
    else
      fail "wiki/index.md — missing entry for $rel"
      missing_from_index=$((missing_from_index + 1))
    fi
  done

  if [ "$missing_from_index" -eq 0 ] && [ ${#PAGES_TO_CHECK[@]} -gt 0 ]; then
    pass "wiki/index.md — all pages indexed"
  fi
fi

echo ""

# --- CHECK 4: Log has recent entry -------------------------------------------

echo "[Log]"

LOG_FILE="$WIKI_DIR/log.md"
TODAY=$(date +%Y-%m-%d)

if [ ! -f "$LOG_FILE" ]; then
  fail "wiki/log.md does not exist"
else
  if grep -q "$TODAY" "$LOG_FILE"; then
    pass "wiki/log.md — has entry for today ($TODAY)"
  else
    fail "wiki/log.md — no entry for today ($TODAY)"
  fi
fi

echo ""

# --- CHECK 5: Cross-references in checked pages resolve ----------------------

echo "[Cross-references]"

broken_refs=0

for page in "${PAGES_TO_CHECK[@]}"; do
  [ ! -f "$page" ] && continue
  rel="${page#"$KB_DIR"/}"

  while IFS= read -r match; do
    [ -z "$match" ] && continue
    target="${match#\[\[}"
    target="${target%\]\]}"
    # Obsidian syntax: [[target|display]] and [[target#heading]] resolve to
    # target — strip alias and anchor before checking the file exists.
    target="${target%%|*}"
    target="${target%%#*}"
    [ -z "$target" ] && continue   # [[#same-page-anchor]] — nothing to resolve

    # Valid if the target exists as-is (non-.md raw sources like .pdf/.png)
    # or with .md appended (wiki pages referenced without extension).
    if [ ! -f "$KB_DIR/$target" ] && [ ! -f "$KB_DIR/${target}.md" ]; then
      fail "$rel — broken link: [[${target}]]"
      broken_refs=$((broken_refs + 1))
    fi
  done < <(grep -oE '\[\[[^]]+\]\]' "$page" 2>/dev/null || true)
done

if [ "$broken_refs" -eq 0 ] && [ ${#PAGES_TO_CHECK[@]} -gt 0 ]; then
  pass "All cross-references resolve"
fi

echo ""

# --- CHECK 6: Companion data JSON is valid -----------------------------------
# SKILL.md requires every wiki/data/<page>.json to be valid JSON, so exact
# values can't drift. verify is the post-Ingest gate where these are written.
# Same check as the zero-page branch (see check_data_json definition).

check_data_json

# --- Summary -----------------------------------------------------------------

echo "=== Result: $PASSES passed, $FAILURES failed ==="

if [ "$FAILURES" -gt 0 ]; then
  echo "ACTION REQUIRED: Fix all failures before reporting success."
  exit 1
fi

exit 0
