# Lorebase

[![tests](https://github.com/AndyShaman/lorebase/actions/workflows/tests.yml/badge.svg)](https://github.com/AndyShaman/lorebase/actions/workflows/tests.yml)

**Your self-maintaining knowledge base for [Claude Code](https://claude.com/claude-code).**

Drop in raw sources — articles, papers, YouTube videos, notes, screenshots — and Lorebase synthesizes a persistent, cross-linked wiki that compounds over time. It implements [Andrej Karpathy's LLM-wiki pattern](https://gist.github.com/karpathy/442a6bf555914893e9891c11519de94f): immutable sources go in, structured knowledge comes out, and every session leaves the base a little smarter.

Plain Markdown + YAML. Obsidian-compatible `[[wikilinks]]`. Exact numbers kept in companion JSON so they never drift. No database, no lock-in — just files you own.

What sets it apart: Lorebase doesn't trust the model to grade its own work. Every Init and Ingest ends with a **mandatory deterministic verify gate** — zero-dependency bash scripts, tested in CI on macOS and Linux — that fails loudly if a page is missing, a link is broken, or the index wasn't updated. Verified, not vibes.

---

## Why

LLM chats forget. A knowledge base shouldn't.

Most "second brain" setups make *you* do the filing. Lorebase flips it: you hand Claude a source, it extracts the entities, concepts, and facts, files them into atomic pages, wires up two-way `[[links]]`, and logs what it did. Ask it a question later and it reads its own wiki to answer — with citations back to the original source.

- **Atomic pages.** One concept per file, heavily tagged. Many small linked notes beat one giant document.
- **No orphans.** Every page links out *and* is linked to. Lint catches the ones that aren't.
- **Exact data stays exact.** Numbers, formulas, and benchmarks live in `wiki/data/<page>.json`, never retyped into prose — so a rewrite can't corrupt them.
- **Facts age; the wiki keeps up.** New information is adjudicated against old at write time: updates rewrite the claim in place, genuine conflicts are marked `contested` for you to resolve, and superseded pages stop competing in answers instead of silently winning them.
- **Self-auditing.** `lint.sh` and `verify.sh` check for broken links, missing frontmatter, contradictions, and stale claims. Failures are logged to `wiki/errors.log`.
- **Portable.** No hooks, no crons, no background daemons baked in. The skill runs only when you invoke it, on any project.

## How it works

```
raw/        immutable sources you drop in (articles, papers, notes, youtube, images, chats)
   │
   ▼  ingest — Claude reads, extracts, synthesizes
wiki/       atomic Markdown pages + YAML frontmatter + [[wikilinks]]
   ├─ index.md      hierarchical map of content (domain → sub-topic → pages)
   ├─ log.md        append-only operation log
   ├─ data/         companion JSON for exact values
   └─ errors.log    lint/verify failures
   │
   ▼  query — Claude reads its own wiki to answer
outputs/    saved answers and synthesized documents
```

## Operations

| You say | Lorebase does |
|---|---|
| "create a knowledge base about X" | **Init** — scaffolds the directory, writes a project `CLAUDE.md`, templates, index, and log |
| "process this file / folder / URL / video" | **Ingest** — routes the source into `raw/`, extracts knowledge, creates/updates wiki pages, wires cross-links |
| "process new files" | **Ingest (unprocessed)** — finds sources in `raw/` not yet in the log and processes only those |
| "what do I know about X?" | **Query** — reads the wiki, synthesizes an answer with citations, optionally saves to `outputs/` |
| "check the wiki" / "lint" | **Lint** — runs mechanical checks + LLM review for contradictions and gaps |

After every Init and Ingest, Lorebase runs **Verify** automatically: it confirms every claimed page exists, frontmatter is valid, the index and log are updated, links resolve, and companion JSON parses.

## Install

Lorebase is a Claude Code plugin. Add the marketplace and install:

```
/plugin marketplace add AndyShaman/lorebase
/plugin install lorebase
```

Then, in any project where you want a knowledge base:

```
create a knowledge base about <your domains>
```

## Requirements

Lorebase runs anywhere Claude Code runs — the skill logic is executed by Claude, so it's platform-independent.

The bundled helper scripts (`route` / `scan` / `unprocessed` / `lint` / `verify` / `init`) are POSIX bash and assume `find`, `sed`, `grep`, `awk`, `sort`, and optionally `python3` (for JSON validation). They run on **macOS and Linux** out of the box. On **Windows** they need a Unix-like shell — **Git Bash** (which Claude Code already uses for its shell on Windows) or **WSL** — and POSIX-style paths (`/c/Users/...` or `/mnt/c/...`, not `C:\Users\...`). Without one, the scripts don't run, but the skill still works: SKILL.md instructs Claude to perform the same checks manually whenever a script is unavailable.

## What's inside

```
skills/lorebase/
├─ SKILL.md                     operation routing + instructions for Claude
├─ references/
│  ├─ claude-md-template.md      the CLAUDE.md written into each new KB
│  └─ page-templates.md          frontmatter templates per page type
├─ scripts/                      deterministic helpers (bash, macOS + Linux)
│  ├─ init.sh                    scaffold the KB directory structure
│  ├─ route.sh                   route a source file by extension (chat exports — by filename)
│  ├─ scan.sh                    scan a folder for ingestable files
│  ├─ unprocessed.sh             find raw sources not yet in the log
│  ├─ lint.sh                    mechanical health checks
│  └─ verify.sh                  post-operation integrity checks
└─ tests/run.sh                  portable test suite for the scripts
```

## Design choices

- **Files over databases.** Everything is Markdown + JSON you can read, grep, diff, and open in Obsidian. If you stop using Lorebase tomorrow, your knowledge is still right there.
- **Flat wiki, hierarchical index.** Pages live in one flat `wiki/` directory (stable paths, easy linking); the *index* provides the browsable hierarchy.
- **The LLM owns `wiki/`, you own `raw/`.** Sources are immutable. Claude writes and maintains the wiki; you read it.

## License

MIT © 2026 AndyShaman
