# Page Templates

> Content in Russian. Terms and proper nouns in original.

**How to extract a template:** each `## Template: <type>` section below has two parts — the frontmatter inside the ```yaml fence, and the markdown body that follows it, up to the next `## Template:` heading. The bare `---` lines are section separators, not frontmatter. Save each as `wiki/_templates/<type>.md`: write the frontmatter as a real `---`-delimited YAML block (no code fence) followed by the body.

**Placeholders:** every template uses `{{title}}` (the page title) and `{{date}}` (today, `YYYY-MM-DD`). Replace both when instantiating a page, and fill `domain`, `sources`, `tags`. No `{{...}}` token may remain in a saved page — `verify.sh` rejects any that does.

**Exact data:** when a page needs precise numbers or formulas, store them in `wiki/data/<page>.json` and reference that file from the body — do not hard-code exact values into the prose.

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
---
```

# {{title}}

## Summary
<!-- Краткое описание: что это и зачем существует -->

## Key Details
<!-- Ключевые факты, свойства, характеристики -->

## Use Cases
<!-- Где и как применяется -->

## Related
<!-- Связанные страницы wiki -->

## Sources
<!-- Ссылки на источники -->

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
---
```

# {{title}}

## Summary
<!-- Краткое описание концепции в 1-2 предложениях -->

## Core Idea
<!-- Суть идеи, паттерна или методологии -->

## How It Works
<!-- Механизм работы, принципы, этапы -->

## Examples
<!-- Конкретные примеры применения -->

## Related
<!-- Связанные страницы wiki -->

## Sources
<!-- Ссылки на источники -->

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
---
```

# {{title}}

## Summary
<!-- Кто это и почему важен -->

## Background
<!-- Биография, образование, карьера -->

## Key Contributions
<!-- Главные достижения и вклад -->

## Quotes/Ideas
<!-- Значимые цитаты и идеи -->

## Related
<!-- Связанные страницы wiki -->

## Sources
<!-- Ссылки на источники -->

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
---
```

# {{title}}

## Summary
<!-- Краткое описание проекта и его цель -->

## Goals
<!-- Цели и ожидаемые результаты -->

## Status
<!-- Текущий статус: планирование / в работе / завершён -->

## Key Decisions
<!-- Принятые решения и их обоснование -->

## Related
<!-- Связанные страницы wiki -->

## Sources
<!-- Ссылки на источники -->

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
---
```

# {{title}}

## Summary
<!-- Что сравнивается и зачем -->

## Comparison Table
<!-- Таблица сравнения по ключевым критериям -->

## Analysis
<!-- Подробный разбор различий и сходств -->

## Verdict
<!-- Вывод: когда что лучше использовать -->

## Related
<!-- Связанные страницы wiki -->

## Sources
<!-- Ссылки на источники -->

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
---
```

# {{title}}

## Source Info
<!-- title: / author: / date: / url: -->

## Key Takeaways
<!-- Главные выводы из источника -->

## Detailed Notes
<!-- Подробные заметки по содержанию -->

## Quotes
<!-- Важные цитаты из источника -->

## Related
<!-- Связанные страницы wiki -->

## Sources
<!-- Ссылки на источники -->
