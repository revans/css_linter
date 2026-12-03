# Phase 1 results: the parser

Run 2026-12-03. Code: `lib/css_linter/syntax/` and `lib/css_linter/ast/`. Tests: `test/syntax/`, run with `rake test`. Benchmarks: `bench/`.
Labels: **ran** (I executed it and read the output), **read** (I read it, did not run it), **guess**.

## What exists

| File | What |
|---|---|
| `syntax/tokenizer.rb`, `tokens.rb` | CSS Syntax 3 tokenizer on bytes. Two parallel arrays (`kinds`, `starts`), no token objects. Never raises, every branch consumes a byte. |
| `syntax/tree_builder.rb` | Tokens to tree. One pass matches every bracket, so jumping over `( [ {` is O(1). Selector and value parsing live here. Depth cap 256. |
| `syntax/offset_map.rb` | Sparse byte-to-character map (spike S-C, now real). ASCII files build nothing. |
| `syntax/buffer.rb` | `Parser::Source::Buffer` subclass: keeps `\r\n`, and a linear `line_begins` (see findings 2 and 3). |
| `ast/node.rb` | `CSSLinter::AST::Node < RuboCop::AST::Node`, `<type>_type?` for every type, `AST::Location` (names `name`, `colon`, `important`, `begin`, `end`). |
| `ast/section_map.rb` | `SectionMap`: `section_at(pos)`, `section_of(node)`, built from marker comments, held on the result, not on a node. |
| `syntax.rb` | `CSSLinter::Syntax.parse(text, path:)` returns `Result(ast, buffer, tokens, offsets, text, scrubbed)` and `result.sections`. |

## Gates from the plan, and where they stand

| Gate | Result |
|---|---|
| `css-parsing-tests` tokenizer conformance | **39 of 50 cases pass, 11 skipped, 0 fail** (**ran**). The 11 are skipped on purpose: the suite copy I fetched encodes things the current spec removed (`unicode-range` tokens, and `~= ^= |=` as single tokens). That file has only 50 cases, so it is probably older or trimmed; I did not check which. |
| Round-trip identity (I1) on all 70 Founder Row stylesheets and the design team's seed files | **Passes on 251 files** (71 in Founder Row's folder, 180 in `agentic-teams/`) (**ran**) |
| Coverage (I2) and node soundness (children inside parent, siblings ordered) | **Passes on the same 251 files**, and on every fixture and fuzz case |
| Zero `:error` nodes on those files | **0 errors** (**ran**). One `invalid_part`: a real stray `)` in Founder Row, `design_system/walkthrough/agent-run.css` line 417 to 418 (`h3,` newline `p) {`). Listed in `corpus_test.rb` as a known defect. |
| Fixtures: nesting, `@layer`, `@container`, `&__part`, unclosed brace, unclosed comment | **Pass** (`shapes_test.rb`, 37 cases plus 21 behaviour tests, each also checks I1, soundness and I2) |
| Parse time for the 39,834 lines, measured | See below |
| Every at-rule in the corpus fits one `value` prelude shape (NODES.md open question 1) | **Yes**, for the 11 at-rule shapes in 251 files: `@container @font-face @import @keyframes @layer @media @property @supports` (**ran**, `corpus_test.rb`) |

**Test totals:** 156 runs, 0 failures, 0 errors, 11 skips, on Ruby 4.0.7, 4.0.10 and 3.4.13 (**ran**). The assertion count differs between 3.4.13 (4.4M) and 4.0.x (8.3M) because they load Minitest 5.25.4 and 6.1.0 and count differently; I checked that both visit the same number of nodes on a sample file (575).

## Performance (**ran**, Ruby 4.0.7, one machine, 71 files, 921,259 bytes, 39,834 lines, 248,330 tokens, 145,957 nodes)

| | Plain | `--yjit` |
|---|---|---|
| Tokenize everything, cold process (3 runs) | 76, 79, 80 ms | 48, 50, 56 ms |
| Tokenize and build the whole tree, cold process (3 runs) | 444, 468, 483 ms | 270, 271, 288 ms |
| Whole parse, warm, best of 5 | 420 ms | 224 ms |

Where the time goes (StackProf, cpu): node construction in the two gems' `initialize` methods about a quarter (it hashes children and sets parent links); the tokenizer about 17%; the rest is spread across the builder with no hotspot. GC is under 8%. A plain `Map` instead of `AST::Location` for nodes with no named ranges gained about 3%. **Cost grows linearly** with input in six shapes (rules, declarations, selectors, values, comments, multibyte), tested as "4x the input takes less than 9x the time"; a tiny rule costs about 25 microseconds, that is roughly 3 to 5 microseconds per node.

I have not set a regression budget yet, and I did not measure memory.

**Reading (guess):** about half a second cold for the whole project is fine for a CI check and tolerable for an agent loop, but it is not instant. The cache from NODES.md section 4 (hash of the source to the tree) is what makes a re-run cheap, and it is not built. The old Ruby prototype's time on the same files was not measured, so I cannot say if this is faster or slower than it.

## Findings (things that were wrong or surprising, with what I did)

1. **Tokenizer bug, found by the corpus.** `url(` followed by a quote returned a FUNCTION token without its `(`, so the `(` became a separate token and the FUNCTION was never matched. 16 files showed `unclosed_block`. Fixed; there is a regression test.
2. **`Parser::Source::Buffer` rewrites `\r\n` to `\n`** (its `raw_source=` runs `gsub`). With our byte-based offsets, every range after line 1 of a CRLF file would have been off by one character per line, and a corrector would have written back LF. `NODES.md` had said "do not normalise". The buffer is now a subclass that keeps the text as read. **It sets two instance variables of the parent** (`@source`, `@slice_source`), so a `parser` upgrade could break it; `buffer_test.rb` is written to fail loudly if so.
3. **`Buffer#line_begins` is quadratic on non-ASCII text.** The parent calls `String#index("\n", from)` in a loop, which scans from the start on a multibyte string: the first `loc.line` on a 1 MB stylesheet with a `→` took **25 s** (272 KB: 1.6 s). Replaced with one linear pass, checked equal to the parent's result on 200 random inputs; same call now takes **0.39 s** for 1 MB. Same family as the S-C finding. RuboCop's own Ruby parsing probably has it too; I did not check.
4. **Fuzz found a dropped comment.** A comment after an at-rule or a bad rule was skipped instead of becoming a node (the declaration path already handled it). Fixed, and the fuzz now runs 1,500 mutated inputs (4 seed files, one with CRLF) with I1, soundness and I2 on each.
5. **Hash kinds.** `#0f0` and `#19262b` are "unrestricted" hashes, not ids, per the spec (`#-0red` too). My first tree builder and my first test both got this wrong; the conformance suite caught the builder.
6. **Namespace.** Inside `module CSSLinter`, a `Parser::Source::Range` would have resolved to my own `CSSLinter::Parser`. The module is `CSSLinter::Syntax`.
7. **NUL** counts as a name character (the spec's preprocessing turns it into U+FFFD).
8. **A real defect in Founder Row's CSS** that the old Ruby check did not report (it reports `block-name` and other rules, but nothing about selector syntax, **read** from the rule list): `p) {` at `agent-run.css:418`. In a browser that rule is dropped. **Not fixed**: it is Robert's repo and not part of this task.

## Where the implementation differs from NODES.md (the doc is updated to match)

- New node types: `nth_expr`, `keyframe_selector`, `invalid_part`, `at_keyword`.
- `decl` and `block` carry named ranges (`loc.name`, `loc.colon`, `loc.important`, `loc.begin`, `loc.end`); all nodes carry `loc.expression`.
- Comments **inside a value or a selector** are dropped, not nodes. Comments between block items and at the top level are nodes.
- A stray `;` at the top level or in a block is skipped silently; a top-level `a;` becomes `(error :bad_rule)`. The spec would instead start a rule prelude at the `;`.
- A declaration's range excludes its `;`. A rule's and a block's range include `}`.
- An unclosed block gets an `(error :unclosed_block)` as its last child with a zero-length range at end of file; the opener is `block.loc.begin`.
- `url()` text is trimmed and unescaped; strings are unescaped; class and id names are not (as in NODES.md).

## Not verified

- Ruby 3.3, other `rubocop`/`rubocop-ast`/`parser` versions (4.0.7, 4.0.10 and 3.4.13 only, rubocop-ast 1.51.0 and 1.54.0), Windows, macOS.
- Selector parsing and the value grammar beyond what the fixtures and the 251 files exercise: there is no conformance suite for selectors in this repo. `:is()`/`:has()` with relative selectors, `@page` margin boxes, namespaces (`svg|a`), and `@supports` conditions are read only as far as the shapes allow, not tested against a second parser or a browser.
- A lone `\` at the very end of a file outside an identifier is a DELIM here; I did not check the spec's exact result for that case (the conformance cases that include it pass).
- Lone `\r` line endings (old Mac): `Parser::Source::Buffer` does not treat them as newlines, so line numbers would be wrong.
- Memory use, and any cache.
- Whether the 11 skipped conformance cases pass under the current spec's expectations: I did not find a current copy of the suite.
- The 8.2 million assertions are mostly one invariant checked on every node; passing says the invariants hold, not that the tree means what a browser would make of the CSS.
