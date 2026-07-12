# Page Templates

> Write page content in the KB language declared in `CLAUDE.md`. Terms and proper nouns stay in original form.

**How to extract a template:** each `## Template: <type>` section below has two parts — the frontmatter inside the ```yaml fence, and the markdown body that follows it, up to the next `## Template:` heading. The bare `---` lines are section separators, not frontmatter. Save each as `wiki/_templates/<type>.md`: write the frontmatter as a real `---`-delimited YAML block (no code fence) followed by the body.

**Placeholders:** every template uses `{{title}}` (the page title) and `{{date}}` (today, `YYYY-MM-DD`). Replace both when instantiating a page, and fill `domain`, `sources`, `tags`, and `aliases` (alternative names — translations, abbreviations, synonyms; leave `[]` if none). No `{{...}}` token may remain in a saved page — `verify.sh` rejects any that does.

**Exact data:** when a page needs precise numbers or formulas, store them in `wiki/data/<page>.json` and reference that file from the body — do not hard-code exact values into the prose.

**Status:** new pages start as `status: active`. The other lifecycle values (`contested`, `superseded`, `stale`) are set later by Ingest/Lint — see SKILL.md Conventions; the vocabulary is closed, `verify.sh` rejects anything else.

---

## Template: entity

```yaml
---
type: entity
domain:
created: {{date}}
updated: {{date}}
sources: []
tags: []
aliases: []
status: active
---
```

# {{title}}

## Summary
<!-- Short description: what it is and why it exists -->

## Key Details
<!-- Key facts, properties, characteristics -->

## Use Cases
<!-- Where and how it is used -->

## Related
<!-- Related wiki pages -->

## Sources
<!-- Links to sources -->

---

## Template: concept

```yaml
---
type: concept
domain:
created: {{date}}
updated: {{date}}
sources: []
tags: []
aliases: []
status: active
---
```

# {{title}}

## Summary
<!-- Short description of the concept in 1-2 sentences -->

## Core Idea
<!-- The essence of the idea, pattern, or methodology -->

## How It Works
<!-- How it works: mechanism, principles, stages -->

## Examples
<!-- Concrete usage examples -->

## Related
<!-- Related wiki pages -->

## Sources
<!-- Links to sources -->

---

## Template: person

```yaml
---
type: person
domain:
created: {{date}}
updated: {{date}}
sources: []
tags: []
aliases: []
status: active
---
```

# {{title}}

## Summary
<!-- Who this is and why they matter -->

## Background
<!-- Biography, education, career -->

## Key Contributions
<!-- Main achievements and contributions -->

## Quotes/Ideas
<!-- Notable quotes and ideas -->

## Related
<!-- Related wiki pages -->

## Sources
<!-- Links to sources -->

---

## Template: project

```yaml
---
type: project
domain:
created: {{date}}
updated: {{date}}
sources: []
tags: []
aliases: []
status: active
---
```

# {{title}}

## Summary
<!-- Short description of the project and its goal -->

## Goals
<!-- Goals and expected outcomes -->

## Status
<!-- Current status: planning / in progress / done -->

## Key Decisions
<!-- Decisions made and their rationale -->

## Related
<!-- Related wiki pages -->

## Sources
<!-- Links to sources -->

---

## Template: comparison

```yaml
---
type: comparison
domain:
created: {{date}}
updated: {{date}}
sources: []
tags: []
aliases: []
status: active
---
```

# {{title}}

## Summary
<!-- What is being compared and why -->

## Comparison Table
<!-- Comparison table by key criteria -->

## Analysis
<!-- Detailed breakdown of differences and similarities -->

## Verdict
<!-- Verdict: when to use which -->

## Related
<!-- Related wiki pages -->

## Sources
<!-- Links to sources -->

---

## Template: summary

```yaml
---
type: summary
domain:
created: {{date}}
updated: {{date}}
sources: []
tags: []
aliases: []
status: active
---
```

# {{title}}

## Source Info
<!-- title: / author: / date: / url: -->

## Key Takeaways
<!-- Key takeaways from the source -->

## Detailed Notes
<!-- Detailed notes on the content -->

## Quotes
<!-- Important quotes from the source -->

## Related
<!-- Related wiki pages -->

## Sources
<!-- Links to sources -->
