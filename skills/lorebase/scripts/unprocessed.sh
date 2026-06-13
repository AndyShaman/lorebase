#!/usr/bin/env bash
# unprocessed.sh — Find raw files not yet ingested
# Usage: unprocessed.sh <kb-directory>
#
# Compares files in raw/ against Source: entries in wiki/log.md.
# Outputs list of files that have never been ingested.
#
# Exit 0 = found unprocessed files (list on stdout).
# Exit 1 = all files processed (nothing to do).
# Exit 2 = usage error.
# Works on macOS (bash 3.x) and Linux.

set -euo pipefail

if [ $# -lt 1 ]; then
  echo "Usage: unprocessed.sh <kb-directory>" >&2
  exit 2
fi

KB_DIR="$1"
RAW_DIR="$KB_DIR/raw"
LOG_FILE="$KB_DIR/wiki/log.md"

if [ ! -d "$RAW_DIR" ]; then
  echo "ERROR: raw/ directory not found in $KB_DIR" >&2
  exit 2
fi

# --- Collect all files in raw/ -----------------------------------------------
# Relative to KB_DIR (e.g., "raw/articles/2026-04-11-article.md")

RAW_FILES=()
while IFS= read -r -d '' f; do
  rel="${f#"$KB_DIR"/}"
  RAW_FILES+=("$rel")
done < <(find "$RAW_DIR" -type f -not -name '.gitkeep' -not -name '.DS_Store' -print0 | sort -z)

if [ ${#RAW_FILES[@]} -eq 0 ]; then
  echo "No files in raw/"
  exit 1
fi

# --- Extract processed paths from log.md ------------------------------------
# Look for lines matching: "- Source: raw/..." or "- Source: `raw/...`"
# Also match: "raw/..." appearing anywhere in ingest log entries

PROCESSED=""
if [ -f "$LOG_FILE" ]; then
  # Extract raw/ paths from log. Two patterns:
  # 1. "- Source: <path>" structured entry — strip trailing space and any
  #    `backtick` or [[wikilink]] wrappers; keep paths that contain spaces.
  # 2. bare "raw/path" fallback — stop at whitespace, ), `, or ].
  PROCESSED=$(
    {
      grep -E '^[[:space:]]*-[[:space:]]*Source:' "$LOG_FILE" 2>/dev/null \
        | sed 's/^.*Source:[[:space:]]*//' \
        | sed 's/[[:space:]]*$//' \
        | sed 's/^`//; s/`$//' \
        | sed 's/^\[\[//; s/\]\]$//'
      grep -oE 'raw/[^] )`]+' "$LOG_FILE" 2>/dev/null
    } | sort -u || true
  )
fi

# --- Diff: files in raw/ minus processed ------------------------------------

UNPROCESSED=()

for rawfile in "${RAW_FILES[@]}"; do
  found=0
  if [ -n "$PROCESSED" ]; then
    while IFS= read -r processed_path; do
      [ -z "$processed_path" ] && continue
      # Normalize: remove trailing .md if comparing
      if [ "$rawfile" = "$processed_path" ]; then
        found=1
        break
      fi
    done <<< "$PROCESSED"
  fi

  if [ "$found" -eq 0 ]; then
    UNPROCESSED+=("$rawfile")
  fi
done

# --- Output ------------------------------------------------------------------

if [ ${#UNPROCESSED[@]} -eq 0 ]; then
  echo "All ${#RAW_FILES[@]} files in raw/ have been processed."
  exit 1
fi

echo "=== Unprocessed: ${#UNPROCESSED[@]} of ${#RAW_FILES[@]} files ==="
for f in "${UNPROCESSED[@]}"; do
  echo "  $f"
done
echo "==="

exit 0
