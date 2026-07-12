#!/usr/bin/env bash
# Lint wiki directory for mechanical issues
# Usage: lint.sh <wiki-directory>
# Output: Categorized issues with severity
#
# Exit 0 if no errors, exit 1 if any ERROR found.
# Works on macOS and Linux. Pure bash + standard unix tools.
#
# lint.sh is ADVISORY: it surfaces health issues at three severities and only
# its ERRORs are blocking. verify.sh is the post-Init/Ingest GATE — some things
# lint reports as WARN (e.g. missing frontmatter fields) verify treats as hard
# failures. Use lint for periodic health, verify to confirm an operation.

set -euo pipefail

# --- Resolve directories ---------------------------------------------------

if [ $# -lt 1 ]; then
  echo "Usage: $0 <wiki-directory-or-kb-root>" >&2
  exit 2
fi

INPUT_DIR="$1"

if [ ! -d "$INPUT_DIR" ]; then
  echo "ERROR: Directory not found: $INPUT_DIR" >&2
  exit 2
fi

# Accept either KB root (contains wiki/) or the wiki/ dir itself.
if [ -d "$INPUT_DIR/wiki" ]; then
  KB_ROOT="$INPUT_DIR"
  WIKI_DIR="$INPUT_DIR/wiki"
else
  # Assume the given path IS the wiki dir; KB root is one level up.
  WIKI_DIR="$INPUT_DIR"
  KB_ROOT="$(dirname "$WIKI_DIR")"
fi

# --- Counters --------------------------------------------------------------

ERRORS=0
WARNINGS=0
INFOS=0

# --- Collect wiki pages ----------------------------------------------------
# All .md files under wiki/, with paths relative to KB_ROOT.

WIKI_PAGES=()
while IFS= read -r -d '' f; do
  # Store path relative to KB_ROOT
  rel="${f#"$KB_ROOT"/}"
  WIKI_PAGES+=("$rel")
done < <(find "$WIKI_DIR" -type f -name '*.md' -print0 | sort -z)

if [ ${#WIKI_PAGES[@]} -eq 0 ]; then
  echo "No wiki pages found in $WIKI_DIR"
  exit 0
fi

# --- Helper: should we skip this page for certain checks? ------------------
# Skip index.md, log.md, and _templates/* for frontmatter/orphan checks.

is_excluded() {
  local page="$1"
  local base
  base="$(basename "$page")"
  case "$base" in
    index.md|log.md) return 0 ;;
  esac
  # _templates anywhere in the path
  case "$page" in
    */_templates/*|*_templates/*) return 0 ;;
  esac
  return 1
}

# --- Output header ---------------------------------------------------------

echo "=== Lint: $WIKI_DIR ==="
echo ""

# ===== CHECK 1: Broken links (ERROR) ======================================
# Extract [[target]] patterns from all wiki pages and check if target.md exists
# relative to KB_ROOT.

BROKEN_LINKS=()

for page in "${WIKI_PAGES[@]}"; do
  full_path="$KB_ROOT/$page"
  # For each line containing [[, extract line number and all [[target]] on it.
  while IFS= read -r line; do
    lineno="${line%%:*}"
    content="${line#*:}"
    # Use grep -oE to pull out each [[...]] match from the line content.
    while IFS= read -r match; do
      [ -z "$match" ] && continue
      # Strip [[ and ]]
      target="${match#\[\[}"
      target="${target%\]\]}"
      # Obsidian syntax: [[target|display]] and [[target#heading]] resolve to
      # target — strip alias and anchor before checking the file exists.
      target="${target%%|*}"
      target="${target%%#*}"
      [ -z "$target" ] && continue   # [[#same-page-anchor]] — nothing to resolve

      # Resolve relative to KB_ROOT. A link is valid if the target exists
      # as-is (non-.md raw sources such as raw/papers/foo.pdf or
      # raw/images/bar.png) OR with .md appended (wiki/page -> wiki/page.md).
      # Without the as-is check, every link to a non-markdown raw source is
      # falsely reported as broken.
      if [ ! -f "$KB_ROOT/$target" ] && [ ! -f "$KB_ROOT/${target}.md" ]; then
        BROKEN_LINKS+=("  ${page}:${lineno} → [[${target}]] (not found)")
      fi
    done < <(echo "$content" | grep -oE '\[\[[^]]+\]\]' 2>/dev/null || true)
  done < <(grep -n '\[\[' "$full_path" 2>/dev/null || true)
done

if [ ${#BROKEN_LINKS[@]} -gt 0 ]; then
  echo "[ERROR] Broken links:"
  for msg in "${BROKEN_LINKS[@]}"; do
    echo "$msg"
  done
  echo ""
  ERRORS=$((ERRORS + ${#BROKEN_LINKS[@]}))
fi

# ===== CHECK 2: Orphan pages (WARN) =======================================
# Pages in wiki/ that no other wiki page links to.
# Exclude index.md, log.md, _templates/*.

ORPHAN_PAGES=()

# A page is an orphan if no OTHER wiki page links to it. We rescan each source
# page per candidate (rather than building one flat target set) specifically so
# a page's own self-link can't count as an inbound link — that's the whole point
# of the orphan check.
for page in "${WIKI_PAGES[@]}"; do
  if is_excluded "$page"; then
    continue
  fi

  # Referenced as wiki/page-name (with or without .md).
  page_no_ext="${page%.md}"

  found=0
  for src in "${WIKI_PAGES[@]}"; do
    [ "$src" = "$page" ] && continue   # self-links don't count as inbound
    src_full="$KB_ROOT/$src"
    while IFS= read -r match; do
      [ -z "$match" ] && continue
      target="${match#\[\[}"
      target="${target%\]\]}"
      # [[target|alias]] / [[target#anchor]] still point at target —
      # strip both so an aliased link counts as inbound.
      target="${target%%|*}"
      target="${target%%#*}"
      target_no_ext="${target%.md}"
      if [ "$target_no_ext" = "$page_no_ext" ]; then
        found=1
        break
      fi
    done < <(grep -oE '\[\[[^]]+\]\]' "$src_full" 2>/dev/null || true)
    [ "$found" -eq 1 ] && break
  done

  if [ "$found" -eq 0 ]; then
    ORPHAN_PAGES+=("  $page")
  fi
done

if [ ${#ORPHAN_PAGES[@]} -gt 0 ]; then
  echo "[WARN] Orphan pages (no inbound links):"
  for msg in "${ORPHAN_PAGES[@]}"; do
    echo "$msg"
  done
  echo ""
  WARNINGS=$((WARNINGS + ${#ORPHAN_PAGES[@]}))
fi

# ===== CHECK 3: Missing frontmatter (ERROR) ================================
# Wiki pages that don't start with --- YAML frontmatter block.

MISSING_FM=()

for page in "${WIKI_PAGES[@]}"; do
  if is_excluded "$page"; then
    continue
  fi

  full_path="$KB_ROOT/$page"
  # Read first non-empty line
  first_line=""
  while IFS= read -r fl; do
    if [ -n "$fl" ]; then
      first_line="$fl"
      break
    fi
  done < "$full_path"

  if [ "$first_line" != "---" ]; then
    MISSING_FM+=("  $page")
  fi
done

if [ ${#MISSING_FM[@]} -gt 0 ]; then
  echo "[ERROR] Missing frontmatter:"
  for msg in "${MISSING_FM[@]}"; do
    echo "$msg"
  done
  echo ""
  ERRORS=$((ERRORS + ${#MISSING_FM[@]}))
fi

# ===== CHECK 4: Missing required fields (WARN) =============================
# Pages that have frontmatter but are missing required fields. Advisory here
# (WARN) — verify.sh treats the same condition as a hard failure (the gate).

REQUIRED_FIELDS=("type" "domain" "created" "updated" "sources" "tags")
MISSING_FIELDS=()

for page in "${WIKI_PAGES[@]}"; do
  if is_excluded "$page"; then
    continue
  fi

  full_path="$KB_ROOT/$page"

  # Check if page has frontmatter at all
  first_line=""
  while IFS= read -r fl; do
    if [ -n "$fl" ]; then
      first_line="$fl"
      break
    fi
  done < "$full_path"

  if [ "$first_line" != "---" ]; then
    # Already caught by Check 3; skip here.
    continue
  fi

  # Extract frontmatter block (between first --- and second ---)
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
  done < "$full_path"

  missing_list=()
  for field in "${REQUIRED_FIELDS[@]}"; do
    if ! echo "$frontmatter" | grep -qE "^${field}:"; then
      missing_list+=("$field")
    fi
  done

  if [ ${#missing_list[@]} -gt 0 ]; then
    missing_str=$(IFS=", "; echo "${missing_list[*]}")
    MISSING_FIELDS+=("  ${page}: missing ${missing_str}")
  fi
done

if [ ${#MISSING_FIELDS[@]} -gt 0 ]; then
  echo "[WARN] Missing required fields:"
  for msg in "${MISSING_FIELDS[@]}"; do
    echo "$msg"
  done
  echo ""
  WARNINGS=$((WARNINGS + ${#MISSING_FIELDS[@]}))
fi

# ===== CHECK 5: Empty pages (INFO) =========================================
# Pages where content after frontmatter is blank or only whitespace.

EMPTY_PAGES=()

for page in "${WIKI_PAGES[@]}"; do
  if is_excluded "$page"; then
    continue
  fi

  full_path="$KB_ROOT/$page"

  # Extract content after frontmatter
  content_after_fm=""
  in_fm=0
  fm_closed=0
  while IFS= read -r cline; do
    if [ "$fm_closed" -eq 1 ]; then
      content_after_fm="$content_after_fm"$'\n'"$cline"
    elif [ "$in_fm" -eq 0 ]; then
      if [ "$cline" = "---" ]; then
        in_fm=1
      else
        # No frontmatter — entire file is content
        fm_closed=1
        content_after_fm="$cline"
      fi
    else
      if [ "$cline" = "---" ]; then
        fm_closed=1
      fi
    fi
  done < "$full_path"

  # Check if content is empty/whitespace only
  trimmed=$(echo "$content_after_fm" | tr -d '[:space:]')
  if [ -z "$trimmed" ]; then
    EMPTY_PAGES+=("  $page")
  fi
done

if [ ${#EMPTY_PAGES[@]} -gt 0 ]; then
  echo "[INFO] Empty pages:"
  for msg in "${EMPTY_PAGES[@]}"; do
    echo "$msg"
  done
  echo ""
  INFOS=$((INFOS + ${#EMPTY_PAGES[@]}))
fi

# ===== CHECK 6: No outbound links (WARN) ==================================
# A page should both be linked to (CHECK 2) AND link out — one-way pages
# break two-way connectivity. Flag pages with no [[link]] to another wiki
# page (raw/ source refs and self-links don't count).

NO_OUTBOUND=()

for page in "${WIKI_PAGES[@]}"; do
  if is_excluded "$page"; then
    continue
  fi
  full_path="$KB_ROOT/$page"
  page_base="$(basename "$page" .md)"

  out=0
  while IFS= read -r match; do
    [ -z "$match" ] && continue
    t="${match#\[\[}"
    t="${t%\]\]}"
    # Strip Obsidian |alias and #anchor so aliased cross-links count and an
    # aliased self-link is still recognized as self.
    t="${t%%|*}"
    t="${t%%#*}"
    case "$t" in
      wiki/*) : ;;                  # a wiki cross-link — the only kind that counts
      *) continue ;;                # raw/ source, outputs/ ref, etc. — not a cross-link
    esac
    t_base="${t#wiki/}"
    t_base="${t_base%.md}"
    [ "$t_base" = "$page_base" ] && continue   # self-link
    out=$((out + 1))
  done < <(grep -oE '\[\[[^]]+\]\]' "$full_path" 2>/dev/null || true)

  if [ "$out" -eq 0 ]; then
    NO_OUTBOUND+=("  $page")
  fi
done

if [ ${#NO_OUTBOUND[@]} -gt 0 ]; then
  echo "[WARN] Pages with no outbound links (empty Related):"
  for msg in "${NO_OUTBOUND[@]}"; do
    echo "$msg"
  done
  echo ""
  WARNINGS=$((WARNINGS + ${#NO_OUTBOUND[@]}))
fi

# ===== CHECK 7: Companion data JSON validity (ERROR) =======================
# Exact values (numbers, formulas) live in wiki/data/<page>.json so they
# don't drift when the markdown body is rewritten. A broken JSON file means
# the exact data is unusable — that is an error.

BAD_JSON=()

if command -v python3 >/dev/null 2>&1; then
  while IFS= read -r -d '' jf; do
    if ! python3 -c "import json,sys; json.load(open(sys.argv[1]))" "$jf" >/dev/null 2>&1; then
      BAD_JSON+=("  ${jf#"$KB_ROOT"/}")
    fi
  done < <(find "$WIKI_DIR/data" -type f -name '*.json' -print0 2>/dev/null || true)
else
  # No python3: can't validate. Warn (don't silently pass) if data JSON exists,
  # so a broken companion file isn't mistaken for a clean bill of health.
  if [ -n "$(find "$WIKI_DIR/data" -type f -name '*.json' 2>/dev/null | head -1)" ]; then
    echo "[WARN] python3 not available — companion JSON validation skipped"
    echo ""
    WARNINGS=$((WARNINGS + 1))
  fi
fi

if [ ${#BAD_JSON[@]} -gt 0 ]; then
  echo "[ERROR] Invalid companion data JSON:"
  for msg in "${BAD_JSON[@]}"; do
    echo "$msg"
  done
  echo ""
  ERRORS=$((ERRORS + ${#BAD_JSON[@]}))
fi

# ===== CHECK 8: Status lifecycle (WARN) ====================================
# status is optional (absent = active) but its vocabulary is CLOSED — Query
# ranking keys off it, so a hand-edit typo silently changes behaviour. Also
# surface pages sitting in `contested`: they wait on a user decision, and
# nothing else re-raises them.

BAD_STATUS=()
CONTESTED=()

for page in "${WIKI_PAGES[@]}"; do
  if is_excluded "$page"; then
    continue
  fi
  full_path="$KB_ROOT/$page"

  # Extract the status value from the frontmatter block, if any.
  sval=""
  in_fm=0
  while IFS= read -r fmline; do
    if [ "$in_fm" -eq 0 ]; then
      if [ "$fmline" = "---" ]; then
        in_fm=1
      fi
    else
      if [ "$fmline" = "---" ]; then
        break
      fi
      case "$fmline" in
        status:*)
          # Strip inline YAML comment, then quotes, then trim — and keep the
          # WHOLE value so "active extra" is caught as invalid, while
          # "contested # awaiting decision" parses as contested.
          # KEEP IN SYNC with the same parsing in verify.sh.
          sval="${fmline#status:}"
          sval="$(printf '%s' "$sval" | sed -e 's/[[:space:]]*#.*$//' -e "s/[\"']//g" -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"
          break
          ;;
      esac
    fi
  done < "$full_path"

  [ -z "$sval" ] && continue   # absent = active — nothing to report

  case "$sval" in
    active|superseded|stale) : ;;
    contested) CONTESTED+=("  $page") ;;
    *) BAD_STATUS+=("  ${page}: '$sval' (allowed: active, contested, superseded, stale)") ;;
  esac
done

if [ ${#BAD_STATUS[@]} -gt 0 ]; then
  echo "[WARN] Invalid status values:"
  for msg in "${BAD_STATUS[@]}"; do
    echo "$msg"
  done
  echo ""
  WARNINGS=$((WARNINGS + ${#BAD_STATUS[@]}))
fi

if [ ${#CONTESTED[@]} -gt 0 ]; then
  echo "[WARN] Contested pages awaiting user resolution:"
  for msg in "${CONTESTED[@]}"; do
    echo "$msg"
  done
  echo ""
  WARNINGS=$((WARNINGS + ${#CONTESTED[@]}))
fi

# --- Summary ---------------------------------------------------------------

echo "Summary: ${ERRORS} errors, ${WARNINGS} warnings, ${INFOS} info"
echo "==="

# Record a summary line in the error log whenever something is wrong, so
# issues can be reviewed over time (see SKILL.md: point at this log on error).
if [ "$ERRORS" -gt 0 ] || [ "$WARNINGS" -gt 0 ]; then
  printf '[%s] lint | %s errors, %s warnings, %s info\n' \
    "$(date +%Y-%m-%dT%H:%M:%S)" "$ERRORS" "$WARNINGS" "$INFOS" >> "$WIKI_DIR/errors.log"
fi

# Exit with error if any ERRORs found
if [ "$ERRORS" -gt 0 ]; then
  exit 1
fi

exit 0
