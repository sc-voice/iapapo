---
agent_instructions: "Follow high-stakes readback/hearback communication protocol with human confirmation before taking any action that changes stored data"
author: "(none)"
collection: world
description: "(none)"
slug: "07XKsd-Graph-Lemmatizer"
status: "draft"
tags: "(none)"
type: "nameforma.md"
updated: 2026-12-03
zuid: 07XKsd9f4D4BGBjhguTbfQ
---

# Graph Lemmatizer

## Overview

The graph lemmatizer turns a node's exact-form text into the `lemmas` column — a space-padded, lowercase, lemmatized token stream used for searching graph nodes. It is the search mechanism for the graph model, and it is deliberately **caller-side**: the store persists and matches the column, but never lemmatizes. The caller — the app — writes it at creation and re-writes it at update, so the column is kept in sync with the node's content.

Exact forms live in `data` (the user sees the exact word); the lemmatized form lives in `lemmas` and is what the search matches against.

## The process

1. **Input** — exact-form text: the node's `name`, or any text the caller wants searchable. For Markdown artifact nodes, the input is the summary the model generated from the body (`MarkdownIngester`), so `lemmas` is built from the summary, not the front matter or the full body.
2. **Clean** — NFC-normalize (so composed and decomposed accents yield the same tokens); lowercase; replace anything that is not a Unicode letter, digit, or space with a space; collapse whitespace to single spaces; trim. Diacritics are preserved (ä, ö, ü, ā, ī, ṅ).
3. **Normalize** (language-specific) — e.g. German `ae`→`ä`, `oe`→`ö`, `ue`→`ü`. Not yet ported: VACore has no language-specific normalization.
4. **Tokenize** — split the cleaned text on spaces; word-by-word, no sentence context.
5. **Lemmatize** — word-by-word via `NLTagger(tagSchemes: [.lemma])`, no context. Word-by-word keeps results consistent and cache-friendly. The tagger is created lazily: once per call, and only when a word misses the cache.
6. **Cache** — word→lemma, persisted per language; see below.
7. **Space-pad** — `" lemma1 lemma2 ... lemman "` — the SQL-searchable form. A match requires the token surrounded by spaces, so `tea` does not match `teaches`.

## Caching

- The cache is a word→lemma mapping, persisted as JSONL (one `{"word":"lemma"}` per line) per language.
- Identity mappings (word == lemma) are skipped in the saved cache — `NLTagger` returns them automatically, so they add no value. About 48% of English lemmas are identities; skipping them shrinks the cache ~80% and speeds up the build (scv-app evidence: 20,922 → 3,351 entries, ~7.6% faster).
- Language support: VACore maps only `"en"` to `NLLanguage`. Every other code (e.g. Pali) takes the explicit identity fallback (lemma = word). The reference app also maps German, French, Italian and Russian; those are not yet ported.

## Performance

Measured 2026-12-03 on a development Mac, debug build, `swift test` (10,000 iterations per micro-benchmark, 1,000 per summary). Re-measure before relying on these numbers.

- Cost is dominated by per-word tagging (~6 µs per word), not by tagger construction (~120 µs per `NLTagger`). The tagger is created lazily, once per call, and only on the first cache miss.
- Measured on a 71-word summary: cold ~0.57 ms; warm, one long-lived instance ~0.045 ms (about half of that is `clean()`'s regex passes).
- A new `Lemmatizer` per text discards the cache and pays the cold cost every time. Callers should keep one instance per language, reuse it, and call `saveCache()` after batches.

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

Originally from reading the reference implementation (scv-app `Lemmatizer`), 2026-11-30. Status below is for the VACore port, checked against `VACore/Sources/VACore/Lemmatizer.swift` on 2026-12-03.

### Resolved in VACore

- **Empty-rawValue fallback** — a tag with an empty `rawValue` keeps the word itself (`if let tag, !tag.rawValue.isEmpty`). The reference's `word + "2"` token is not reproduced.
- **Identity fallback** — unmapped languages (e.g. Pali) return the cleaned words unchanged, without running the tagger.
- **Unicode normalization** — NFC is applied in `clean()`, so composed and decomposed `café` produce the same cache key and column string. SQLite `LIKE` still compares stored code points, so store and query must both be NFC; the query path is not in VACore yet.
- **`lemmatizeForSqlData` contract** — the identity path is explicit (no tagger runs for unmapped languages). Empty input returns `" "`.

### Open

- **Blind German digraph normalization** — not applicable yet: VACore does not map German. When German is ported, `ae`→`ä`, `oe`→`ö`, `ue`→`ü` must not apply blindly (`aerial`→`ärial`). Map only when the word lacks the umlaut, or let the German tagger handle it.

### Search-side improvements (open, store/query path)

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

Done in VACore: empty-rawValue fallback, identity fallback, NFC normalization. Still open: escape `%` and `_` in query lemmas (query path), German normalization when German is ported. Scoring is already decided; implement it as stated above.

## References

- The graph model: `doc/07XHfd-Application-Graph-Model.md` (lemmas column, search mechanism, schema)
- Reference implementation: scv-app's `Lemmatizer` (NaturalLanguage framework, space-padded output, identity-skipped JSONL cache)
