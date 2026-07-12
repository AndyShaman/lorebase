#!/usr/bin/env bash
# route.sh — Determine target raw/ subdirectory for a file
# Usage: route.sh <file-path>
# Output: subdirectory name (articles, papers, notes, youtube, images, chats)
#
# Deterministic routing: messenger-export filenames first (their extensions
# are too generic to route by), then file extension.
# Used by Ingest to place external files into correct raw/ subdir.
#
# Exit 0 = route determined. Exit 2 = usage error.

set -euo pipefail

if [ $# -lt 1 ]; then
  echo "Usage: route.sh <file-path>" >&2
  exit 2
fi

FILE="$1"
BASENAME="${FILE##*/}"

# Chat exports: recognized by canonical messenger export filenames — their
# extensions (.txt/.json/.html) would otherwise fall through to notes/.
# Anything the user *says* is a chat dump also belongs in chats/ (the skill
# passes user intent through without calling this script).
case "$BASENAME" in
  "WhatsApp Chat with"*)  echo "chats"; exit 0 ;;   # WhatsApp .txt/.zip export
  ChatExport_*)           echo "chats"; exit 0 ;;   # Telegram Desktop export
  result.json)            echo "chats"; exit 0 ;;   # Telegram JSON export
esac

# Extract extension (lowercase)
case "$BASENAME" in
  *.*) EXT=".$(printf '%s' "${BASENAME##*.}" | tr '[:upper:]' '[:lower:]')" ;;
  *)   EXT="" ;;
esac

case "$EXT" in
  # Articles: web pages, office docs, presentations
  .html|.htm)
    echo "articles" ;;
  .docx|.doc|.odt|.pages)
    echo "articles" ;;
  .pptx|.ppt|.key|.odp)
    echo "articles" ;;

  # Papers: PDFs, e-books, academic
  .pdf|.epub|.djvu)
    echo "papers" ;;
  .mobi|.azw3|.fb2)
    echo "papers" ;;
  .tex|.latex)
    echo "papers" ;;

  # Notes: text, markdown, data, exports, code
  .md|.mdx|.txt|.rtf|.org|.rst|.adoc)
    echo "notes" ;;
  .json|.csv|.tsv|.xlsx|.xls|.ods|.numbers|.xml|.yaml|.yml)
    echo "notes" ;;
  .eml|.mbox|.enex|.opml)
    echo "notes" ;;
  .sql|.sqlite|.db|.log)
    echo "notes" ;;
  .py|.js|.ts|.go|.rb|.rs|.java|.swift|.kt|.sh|.zsh)
    echo "notes" ;;
  .zip|.tar|.gz|.rar|.7z)
    echo "notes" ;;

  # Images
  .png|.jpg|.jpeg|.gif|.svg|.webp|.bmp|.tiff|.tif|.heic|.avif)
    echo "images" ;;
  .cbz|.cbr)
    echo "images" ;;

  # Media: transcripts + audio/video (need transcription before ingest)
  .srt|.vtt|.ass)
    echo "youtube" ;;
  .mp3|.mp4|.m4a|.wav|.webm|.mov|.mkv|.ogg|.flac)
    echo "youtube" ;;

  # Fallback: unknown → notes
  *)
    echo "notes" ;;
esac

exit 0
