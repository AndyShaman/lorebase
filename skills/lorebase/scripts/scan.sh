#!/usr/bin/env bash
# scan.sh — Scan directory for knowledge base ingest
# Usage: scan.sh <directory>
# Output: Structured summary for Claude to parse
#
# Counts files by extension, reports total size,
# and warns about files larger than 100KB.
# Works on macOS (bash 3.x) and Linux with standard unix tools.
# No associative arrays — compatible with bash 3.2+.

set -euo pipefail

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

usage() {
  echo "Usage: scan.sh <directory>" >&2
  exit 1
}

error() {
  echo "Error: $1" >&2
  exit 1
}

# Human-readable size from raw byte count.
# Portable: uses awk instead of numfmt (not available on macOS).
human_size() {
  local bytes="$1"
  awk -v b="$bytes" 'BEGIN {
    if (b >= 1073741824) printf "%.1fG", b / 1073741824
    else if (b >= 1048576) printf "%.1fM", b / 1048576
    else if (b >= 1024)    printf "%.1fK", b / 1024
    else                   printf "%dB", b
  }'
}

# Portable file size in bytes (macOS vs Linux stat)
file_size() {
  if stat --version >/dev/null 2>&1; then
    stat -c '%s' "$1" 2>/dev/null || echo 0
  else
    stat -f '%z' "$1" 2>/dev/null || echo 0
  fi
}

# ---------------------------------------------------------------------------
# Argument validation
# ---------------------------------------------------------------------------

if [[ $# -lt 1 ]]; then
  usage
fi

DIR="$1"

if [[ ! -e "$DIR" ]]; then
  error "Path does not exist: $DIR"
fi

if [[ ! -d "$DIR" ]]; then
  error "Not a directory: $DIR"
fi

# ---------------------------------------------------------------------------
# Collect file list (regular files only)
# ---------------------------------------------------------------------------

file_list=$(mktemp)
trap 'rm -f "$file_list"' EXIT

# Find all regular files; keep NUL-delimited end to end so names containing
# spaces OR newlines are handled safely.
find "$DIR" -type f -print0 | sort -z > "$file_list"

# Count entries by counting NUL terminators (one per file).
total_files=$(tr -cd '\0' < "$file_list" | wc -c | tr -d ' ')

if [[ "$total_files" -eq 0 ]]; then
  echo "=== Scan: $DIR ==="
  echo "Directory is empty (no files found)."
  echo "==="
  exit 0
fi

# ---------------------------------------------------------------------------
# Single pass: count by extension, total size, find large files
# ---------------------------------------------------------------------------

# Extension counters (bash 3.x compatible — plain variables)
count_md=0
count_txt=0
count_pdf=0
count_html=0
count_json=0
count_csv=0
count_other=0

total_bytes=0
large_threshold=102400  # 100KB
large_files=""

while IFS= read -r -d '' f; do
  # --- File size ---
  s=$(file_size "$f")
  total_bytes=$((total_bytes + s))

  # --- Extension ---
  basename="${f##*/}"
  case "$basename" in
    *.*) ext=".${basename##*.}" ;;
    *)   ext="" ;;
  esac

  # Lowercase extension for matching
  ext_lower=$(printf '%s' "$ext" | tr '[:upper:]' '[:lower:]')

  case "$ext_lower" in
    .md)   count_md=$((count_md + 1)) ;;
    .txt)  count_txt=$((count_txt + 1)) ;;
    .pdf)  count_pdf=$((count_pdf + 1)) ;;
    .html) count_html=$((count_html + 1)) ;;
    .json) count_json=$((count_json + 1)) ;;
    .csv)  count_csv=$((count_csv + 1)) ;;
    *)     count_other=$((count_other + 1)) ;;
  esac

  # --- Large file check ---
  if [[ "$s" -gt "$large_threshold" ]]; then
    size_k=$(awk -v b="$s" 'BEGIN { printf "%dK", b / 1024 }')
    # Path relative to scanned directory
    rel="${f#"$DIR"}"
    rel="${rel#/}"
    entry=$(printf "%6s  %s" "$size_k" "$rel")
    if [[ -z "$large_files" ]]; then
      large_files="$entry"
    else
      large_files="$large_files
$entry"
    fi
  fi
done < "$file_list"

total_human=$(human_size "$total_bytes")

# ---------------------------------------------------------------------------
# Output
# ---------------------------------------------------------------------------

echo "=== Scan: $DIR ==="
echo "Total: $total_files files, $total_human"
echo ""
echo "By type:"

# Print known extensions in fixed order — skip zeros
if [[ $count_md   -gt 0 ]]; then printf "  %-6s %d\n" ".md"   "$count_md";   fi
if [[ $count_txt  -gt 0 ]]; then printf "  %-6s %d\n" ".txt"  "$count_txt";  fi
if [[ $count_pdf  -gt 0 ]]; then printf "  %-6s %d\n" ".pdf"  "$count_pdf";  fi
if [[ $count_html -gt 0 ]]; then printf "  %-6s %d\n" ".html" "$count_html"; fi
if [[ $count_json -gt 0 ]]; then printf "  %-6s %d\n" ".json" "$count_json"; fi
if [[ $count_csv  -gt 0 ]]; then printf "  %-6s %d\n" ".csv"  "$count_csv";  fi
if [[ $count_other -gt 0 ]]; then printf "  %-6s %d\n" "other" "$count_other"; fi

if [[ -n "$large_files" ]]; then
  echo ""
  echo "Large files (>100KB):"
  # Print each line with indentation
  while IFS= read -r entry; do
    echo "  $entry"
  done <<< "$large_files"
fi

echo ""
echo "==="

exit 0
