#!/usr/bin/env bash
# init.sh — Create the Lorebase directory structure for a new knowledge base.
# Usage: init.sh <kb-directory>
#
# Deterministic, idempotent scaffolding: makes every directory verify.sh expects,
# drops a .gitkeep in each so empty dirs survive git, and initialises a git repo
# if one doesn't already exist. Does NOT create CLAUDE.md / wiki/index.md /
# wiki/log.md / templates — those carry conversation-specific content and are
# written by the skill itself.
#
# Exit 0 = structure ready. Exit 2 = usage error.
# Works on macOS (bash 3.x) and Linux.

set -euo pipefail

if [ $# -lt 1 ]; then
  echo "Usage: init.sh <kb-directory>" >&2
  exit 2
fi

KB_DIR="$1"

# Canonical structure. KEEP IN SYNC with verify.sh's [Structure] checks —
# this script and that check are the two halves of one contract.
DIRS=(
  "raw/articles" "raw/papers" "raw/notes" "raw/youtube" "raw/images" "raw/chats"
  "wiki/_templates" "wiki/data"
  "outputs"
)

for d in "${DIRS[@]}"; do
  mkdir -p "$KB_DIR/$d"
  [ -e "$KB_DIR/$d/.gitkeep" ] || : > "$KB_DIR/$d/.gitkeep"
done

# git init if not already under version control (SKILL.md Init expects this).
if command -v git >/dev/null 2>&1; then
  if [ ! -d "$KB_DIR/.git" ] && ! git -C "$KB_DIR" rev-parse --git-dir >/dev/null 2>&1; then
    git -C "$KB_DIR" init -q
  fi
fi

echo "=== Init: $KB_DIR ==="
echo "Created/verified ${#DIRS[@]} directories (+ .gitkeep)."
echo "Next (skill writes these): CLAUDE.md, wiki/index.md, wiki/log.md, wiki/_templates/."
echo "==="
exit 0
