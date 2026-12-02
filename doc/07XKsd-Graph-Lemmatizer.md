---
agent_instructions: "Follow high-stakes readback/hearback communication protocol with human confirmation before taking any action that changes stored data"
author: "(none)"
collection: world
description: "(none)"
slug: "07XKsd-Graph-Lemmatizer"
status: "draft"
tags: "(none)"
type: "nameforma.md"
updated: 2026-11-30
zuid: 07XKsd9f4D4BGBjhguTbfQ
---

# Graph Lemmatizer

## Overview

The graph lemmatizer turns a node's exact-form text into the `lemmas` column — a space-padded, lowercase, lemmatized token stream used for searching graph nodes. It is the search mechanism for the graph model, and it is deliberately **caller-side**: the store persists and matches the column, but never lemmatizes. The caller — the app — writes it at creation and re-writes it at update, so the column is kept in sync with the node's content.

Exact forms live in `data` (the user sees the exact word); the lemmatized form lives in `lemmas` and is what the search matches against.

## The process

1. **Input** — exact-form text: the node's `name`, or any text the caller wants searchable.
2. **Clean** — lowercase; replace anything that is not a Unicode letter, digit, or space with a space; collapse whitespace to single spaces; trim. Diacritics are preserved (ä, ö, ü, ā, ī, ṅ).
3. **Normalize** (language-specific) — e.g. German `ae`→`ä`, `oe`→`ö`, `ue`→`ü`.
4. **Tokenize** — word-by-word, no sentence context (`NLTokenizer(unit: .word)`).
5. **Lemmatize** — word-by-word via `NLTagger(scheme: .lemma)`, no context. Word-by-word keeps results consistent and cache-friendly.
6. **Cache** — word→lemma, persisted per language; see below.
7. **Space-pad** — `" lemma1 lemma2 ... lemman "` — the SQL-searchable form. A match requires the token surrounded by spaces, so `tea` does not match `teaches`.

## Caching

- The cache is a word→lemma mapping, persisted as JSONL (one `{"word":"lemma"}` per line) per language.
- Identity mappings (word == lemma) are skipped in the saved cache — `NLTagger` returns them automatically, so they add no value. About 48% of English lemmas are identities; skipping them shrinks the cache ~80% and speeds up the build (scv-app evidence: 20,922 → 3,351 entries, ~7.6% faster).
- Language support: English, German, French, Italian, Russian (mapped to `NLLanguage`). Other languages — e.g. Pali — are unsupported. The intended behavior is identity fallback (lemma = word), which is not yet implemented; see Known issues.

## Application: searching graph nodes

The store keeps the column; the query path is:

1. Lemmatize the query with the same process.
2. For each query lemma, match against the column: `WHERE lemmas LIKE '% lemma %'`.
3. Score: one point per matched query lemma.
4. Sort by score descending.

Space-padding is the false-match guard: a match requires the token surrounded by spaces, so `tea` does not match `teaches`. The result set is a list of nodes ordered by score — no FTS, no ranking beyond the simple weighted match, by design.

## Honest limits

- **LIKE is a full scan** — no index helps a leading-wildcard LIKE. Proven at 140k-segment scale in scv-app; the graph's scale is smaller. A label-match path, FTS, or richer ranking is deliberately deferred until a use case appears.
- **Word-by-word lemmatization is context-free** — consistent but not contextually aware.
- **Identity fallback** (unsupported languages) means search works without lemmatization — silently less accurate.
- **The column is derived data** — it must be kept in sync with the node's content. If the caller forgets to update it, search silently misses. The store does not check.

## Known issues & improvements

Analysis from reading the reference implementation (scv-app `Lemmatizer`), 2026-11-30. Items marked **verified** were checked against `scv-core/Sources/Lemmatizer.swift` on 2026-12-01.

### Bugs / correctness

- **Empty-rawValue fallback** (verified, `Lemmatizer.swift:264-265`) — when `NLTagger` returns a non-nil tag with an empty `rawValue`, the lemma becomes `word + "2"` — a nonsense token that gets cached and persisted to the JSONL cache. Should fall back to `word`, like the `tag == nil` branch.
- **Identity fallback not guaranteed** — unsupported languages (e.g. Pali) run the tagger with the default language (locale/English) rather than short-circuiting to identity; the claim that unsupported languages fall back to `lemma = word` is not currently true. Fix: if the language is unmapped, return the cleaned words unchanged. (Verified: `nlLanguage(for:)` returns `nil` for Pali and any unmapped code, `Lemmatizer.swift:187-203`.)
- **Blind German digraph normalization** — `ae`→`ä`, `oe`→`ö`, `ue`→`ü` are applied to any word containing the digraph (e.g. `aerial`→`ärial`). Safer: only map when the word lacks the umlaut, or let the German tagger handle it.
- **No Unicode normalization** — composed and decomposed accents produce different cache keys and different column strings (e.g. `café` vs `café`). Apply NFC in `clean()` (verified: `Lemmatizer.swift:169-181` has no normalization step). This also matters for search: SQLite `LIKE` compares stored code points, so a decomposed query accent will not match a composed stored one.
- **`lemmatizeForSqlData` fallback breaks the contract** (verified, `Lemmatizer.swift:291`) — when the tagger yields no lemmas, it returns padded but un-lemmatized cleaned text. For Pali this is effectively the identity fallback, but only by accident: the tagger still runs first. Make the identity path explicit instead.

### Search-side improvements

- **Scoring (decided, per the graph model).** One point per distinct query lemma matched. No normalization. Ties are broken by incoming-edge count, so hubs rank higher. Distinct lemmas also dedupe a repeated query word, so `"head head"` counts once.
- **Escape LIKE wildcards** (not yet in the source) — query lemmas containing `%` or `_` act as wildcards in `LIKE`, so they match too broadly. Escape them, with an `ESCAPE` clause.
- **Derived-data invariant** — the store persists and matches but never lemmatizes, so a caller that forgets to update `lemmas` is invisible to search. The store could validate or recompute on create/update (optional; the caller-side design is deliberate).

### Deliberate choices kept

- Caller-side lemmatization (the store never lemmatizes).
- Word-by-word, context-free lemmatization (consistency/cacheability over context-awareness).
- LIKE full scan (no FTS or richer ranking until a use case appears).
- Identity-skip in the saved cache.

### Minor nits

- The cache file has a `.json` extension while containing JSONL.
- `loadCache`/`saveCache` swallow errors silently.

### Priority

Fix the empty-rawValue fallback, the identity fallback, and NFC normalization. Escape `%` and `_` in query lemmas. Scoring is already decided; implement it as stated above.

## References

- The graph model: `doc/07XHfd-Application-Graph-Model.md` (lemmas column, search mechanism, schema)
- Reference implementation: scv-app's `Lemmatizer` (NaturalLanguage framework, space-padded output, identity-skipped JSONL cache)
