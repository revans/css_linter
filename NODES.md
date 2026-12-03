# css_linter: parser and node shapes

Written 2026-12-03, updated the same day after Phase 1 was built (`PHASE1.md` has the results; the code is in `lib/css_linter/`). Labels as in the plan: **ran**, **read**, **guess**. Where this document and the code disagree, the code and its tests are right; section 3 now describes what was built.

---

## 1. Three layers

```text
source text ──► Tokens ──► Tree (RuboCop::AST::Node subclass) ──► derived views
  (String)     (lossless)   (what cops match on)                    SectionMap, Project facts
```

1. **Tokens are the lossless layer.** Two parallel `Array<Integer>`: `kinds[i]` and `starts[i]`. The end of token `i` is `starts[i + 1]`. No token objects, so 253,000 tokens cost two arrays, not 253,000 allocations.
2. **The tree is the layer cops use.** Whitespace is not a node. Comments are.
3. **Derived views** are computed once from the tree and held on the `ProcessedSource`, never inside a node (section 5 says why).

Two invariants, each its own test, so "lossless" is checkable and not a claim:

- **I1 (tokens):** joining the text of every token gives the original source, byte for byte, for any input including garbage.
- **I2 (coverage):** every non-whitespace token lies inside the range of exactly one deepest node, or is a piece of punctuation the node shapes below name (`{ } ; :`). Nothing is silently dropped.

The plan's round-trip gate is I1 plus I2 run over all 70 Founder Row stylesheets.

---

## 2. Tokens

Follow CSS Syntax Level 3 tokenization. Kinds, as small integers (constants, not symbols, to keep the arrays unboxed):

`WS`, `COMMENT`, `IDENT`, `FUNCTION` (ident + `(`), `AT_KEYWORD`, `HASH`, `STRING`, `BAD_STRING`, `URL`, `BAD_URL`, `DELIM`, `NUMBER`, `PERCENTAGE`, `DIMENSION`, `COLON`, `SEMICOLON`, `COMMA`, `LBRACKET`, `RBRACKET`, `LPAREN`, `RPAREN`, `LCURLY`, `RCURLY`, `CDO`, `CDC`, `EOF`.

Decisions that make it robust:

| Decision | Reason |
|---|---|
| **Do not normalise `\r\n`** (the spec's preprocessing does) | I1 and every column number depend on the original bytes. Treat `\r`, `\n`, `\f` as whitespace. Phase 1 found a second place that normalises: `Parser::Source::Buffer` does `gsub("\r\n", "\n")` on its source, which would shift every range after line 1 of a CRLF file. `syntax/buffer.rb` is a subclass that keeps the text as read (`buffer_test.rb` guards it). Lone `\r` is still not a newline to the buffer. |
| **An unclosed `/*` consumes to end of file, once** | One `skip_until("*/")`; if it fails, `terminate`. A regex like `/\*.*?\*/m` retried at every later `/*` makes pathological input quadratic. |
| **An unclosed string ends at the newline and becomes `BAD_STRING`** | The spec's rule. It stops one bad quote from swallowing the file. |
| **Strip a UTF-8 BOM, scrub invalid bytes** | The prototype already replaces invalid bytes (**read**). Founder Row has no BOMs (**ran**). |
| **A NUL or any odd byte is just a `DELIM`** | The tokenizer never raises and never loops without consuming: every branch consumes at least one character. This is property-tested (section 7). |

### Byte offsets versus character offsets (a real trap)

`StringScanner#pos` counts **bytes**. `Parser::Source::Range`, and so `Corrector` and every offense location, counts **characters**. They differ in any file with a multibyte character. 8 of Founder Row's 71 stylesheets have them (`✓ › → ↗ ✕` in `content:` strings, **ran**). Calling `StringScanner#charpos` per token is quadratic: **808 ms against 3 ms** for a 102,000-character string (**ran**).

Design: tokenize in bytes, which is fast. If `text.ascii_only?` (one linear pass), bytes equal characters and nothing more is needed. Otherwise convert each node's two offsets with an **`OffsetMap`**, built once per file. A test uses a fixture with `content: "→"` before a finding and asserts the reported column.

**Phase 0 spike S-C settled how** (`spikes/s_c_offsets.rb`, **ran** on Ruby 3.4.13, 4.0.7 and 4.0.10):

- The trap is real: with a byte offset the range points at `"mportant; "` instead of `"!important"`, the column is off by two, and an autocorrect removing "the range" turned `.b { margin: 0px !important; }` into `.b { margin: 0px !i}`.
- A full byte-to-character array works (128 ms for 1.1 MB of dense non-ASCII text) but is wasteful when only a few characters are non-ASCII.
- **Use a sparse map instead:** record only the *runs* of non-ASCII bytes (start, end, cumulative extra bytes) and binary-search them. For a realistic file (879 KB, 10 multibyte characters) it builds in **1 ms** and 250,000 lookups take 43 ms. It is exact at every character boundary, including inside a run of adjacent multibyte characters and for a 4-byte emoji, and on all 8 real Founder Row stylesheets that contain multibyte characters.
- **Build it from a binary copy of the text (`text.b`)** and a `/[\x80-\xFF]+/n` scan. My first version called `MatchData#begin` on the UTF-8 string and took over a minute on a 800,000-character worst case: like `StringScanner#charpos`, `MatchData#begin` and `String#index` convert byte to character by scanning from the start of a multibyte string. **Rule for the parser: never call a character-offset API on the source string inside a loop.** All offsets stay in bytes until the `OffsetMap` converts them.

---

## 3. Node shapes

All nodes are `CSSLinter::AST::Node < RuboCop::AST::Node`. Each has a **type**, a fixed-arity list of **children**, and a **range** (a `Parser::Source::Map` over the buffer). Fixed arity is what lets `NodePattern` work: `(decl _ _ :important)` means exactly three children.

Children are other nodes, or plain scalars (`String`, `Integer`, `Float`, `Symbol`, `nil`). A scalar is written below as `name:`, a node as `<type>`.

**Verified in Phase 0 (spike S-D, 17 checks, **ran** on three Rubies):** the patterns in this section compile and match on hand-built trees of exactly these shapes: capture of a property name, `&__part` versus `&:hover` versus `& .x`, `var(--x)` capture with a string literal, a hex colour among other value items, the `@media (width >= 48rem)` breakpoint, a `#custom_property?` predicate call, `def_node_search`, `each_descendant`, and `to_sexp` (which prints `(decl "color" (value (ident "red")) :important)`).

**Names changed because of what S-D found.** `RuboCop::AST::Node` already has methods called `type`, `class` and `hash`, and a `class_type?` of its own. A node type named `type`, `class` or `hash` would invite an accessor that shadows them. So the simple selectors are `type_selector`, `universal_selector`, `class_selector`, `id_selector`, `attribute_selector`, and the value node for `#fff` is `hash_token`. The tables below use the new names.

### Document structure

| Node | Children | Notes |
|---|---|---|
| `(stylesheet item*)` | rule, at_rule, comment, error | the root |
| `(comment text marker)` | `text:` the body without `/* */`; `marker:` `"tokens"` if the body is `@tokens`, else `nil` | the marker is parsed here, with the same pattern the prototype uses (`/\A\s*@([a-z]+)\s*\z/`, **read**), so `Structure/Sections` never re-parses strings |
| `(rule selector_list block)` | | a style rule, nested or not |
| `(at_rule name prelude block)` | `name:` lowercase without `@` (`"media"`); `prelude:` a `value`; `block:` a `block` or `nil` | `@import x;` and `@layer a, b;` have `block: nil` |
| `(block item*)` | decl, rule, at_rule, comment, error | the `{ … }` of a rule or at-rule. Rules and at-rules may sit beside declarations (nesting) |
| `(decl name value important)` | `name:` as written, see 4.3; `value:` a `value`; `important:` `:important` or `nil` | one type for ordinary and custom properties. `--x` is a custom property: predicate `custom_property?` |
| `(error reason)` | `reason:` `:unclosed_block`, `:unclosed_comment`, `:unexpected_close`, `:bad_declaration`, `:bad_string`, `:too_deep` … | covers the offending range; the tree continues after it |

### Selectors

A `selector_list` is comma-separated selectors. A `selector` is a **flat** sequence of simple selectors and combinators in source order. I chose flat over the nested "compound" grouping because it is cheaper to build and the questions cops ask (every class in this selector; the first compound; is `&` followed by a name) are one `each_child` or one pattern. A helper `selector.compounds` groups on demand.

| Node | Children | Example |
|---|---|---|
| `(selector_list selector+)` | | `.a, .b` |
| `(selector part+)` | | `.card > .title` |
| `(type_selector name)` | `name:` lowercased | `div` |
| `(universal_selector)` | | `*` |
| `(class_selector name)` | `name:` as written, case-sensitive | `.document-drawer__header` → `"document-drawer__header"` |
| `(id_selector name)` | | `#main` |
| `(attribute_selector name operator value modifier)` | `operator:` `nil`, `"="`, `"~="`, `"^="` … | `[data-page="x"]` |
| `(pseudo_class name arg)` | `name:` lowercased; `arg:` `nil`, a `selector_list` (`:is`, `:not`, `:has`, `:where`), an `(nth_expr text)`, or a `value` | `:hover`, `:is(.a, .b)` |
| `(pseudo_element name arg)` | | `::before` |
| `(nesting)` | | `&` |
| `(combinator kind)` | `kind:` `:descendant`, `:child`, `:next`, `:subsequent`, `:column` | ` `, `>`, `+`, `~` |

**`&__part`, the case the design team banned.** A browser drops it. The parser does not reject it and does not special-case it. It produces `(selector (nesting) (type_selector "__part"))`, with no combinator between, which the grammar says is invalid because a type selector may only start a compound. The cop is then a pattern, not string matching on source:

```ruby
# Nesting/AmpersandJoined  (illustrative; the NodePattern syntax is what ran in spike S4)
def_node_matcher :joined?, "(selector ... (nesting) {(type_selector _) (ident _)} ...)"
```

`&-x` tokenizes as `&` then an `IDENT` `-x`, which becomes a `(type_selector "-x")` the same way. `&.x`, `&:hover`, `&[a]`, `& .x` and `&::before` parse as valid compounds or have a combinator, so they are left alone (matching the prototype's behaviour, **read** at line 570).

### Values (CSS "component values")

Declaration values and at-rule preludes use one parser and one shape. A `value` is a flat list of component values with whitespace removed.

| Node | Children | Example |
|---|---|---|
| `(value item*)` | | the whole value |
| `(ident name)` | `name:` as written | `solid`, `--x` |
| `(number value)` | `Integer` or `Float` | `0`, `1.5` |
| `(dimension value unit)` | `unit:` lowercased | `0.625rem`, `250ms` |
| `(percentage value)` | | `50%` |
| `(hash_token text kind)` | `kind:` `:id` or `:unrestricted`; a hex colour is a hash token | `#19262b` |
| `(string text)` | unquoted, unescaped | `"primary"` |
| `(url text)` | | `url(x.png)` |
| `(function name args)` | `name:` lowercased; `args:` a `value` | `var(--space-x, 1rem)` |
| `(paren value)`, `(bracket value)`, `(curly value)` | | `(width >= 48rem)` |
| `(delim text)` | one of `, / + - * > < = ! …` | the `>=` in a media query is `(delim ">")` then `(delim "=")`, so a helper joins adjacent delims |
| `(unicode_range text)` | | rare |

Use of the shapes:

```ruby
# Style/Important:                (decl $_ _ :important)
# Tokens/Undefined, a var(--x):   (function "var" (value (ident $_) ...))
# a hex colour in a rule body:    (decl _ (value ... (hash_token _ _) ...) _)
# Responsive/Breakpoint:          (at_rule "media" (value ... (paren (value (ident "width") (delim ">") (delim "=") (dimension 48 "rem"))) ...) _)
```

The last pattern is why `(delim ">") (delim "=")` deserves a helper (`Value#comparison`), not a bare pattern in every cop. Whoever writes `Responsive/Breakpoint` should start by writing that helper with tests, because media-query syntax has two spellings (`min-width: 48rem` and `width >= 48rem`) and the prototype accepts both (**read**, line 560).

### What Phase 1 added or changed (the code is the authority)

| Change | Detail |
|---|---|
| New node types | `(nth_expr text)` for `:nth-child(2n + 1)` and its kin, the raw text only; `(keyframe_selector text)` for `50%` inside `@keyframes`; `(invalid_part text)` for anything a selector cannot hold (a stray `)`, a number, `.` with no name); `(at_keyword name)` for an `@name` inside a value. |
| Selector arguments | `:is :not :where :has :matches :host :host-context :slotted ::cue ...` take a `selector_list` (a relative selector such as `:has(> .a)` starts with a `combinator`); `nth-*` take an `nth_expr`; every other functional pseudo takes a `value`. |
| Named ranges | `decl`: `loc.name`, `loc.colon`, `loc.important` (the `!important` text, `nil` if none). `block`: `loc.begin` (`{`), `loc.end` (`}` or `nil` when unclosed). Everything: `loc.expression`. A cop that autocorrects `!important` away removes `decl.loc.important`. |
| Range edges | A `decl` does not include its `;`. A `rule`, `at_rule` with a block, and a `block` include the closing `}`. A statement at-rule (`@import x;`) does not include its `;`. |
| Unclosed block | Last child is `(error :unclosed_block)` with a zero-length range at end of file; report the problem at `block.loc.begin`. |
| Comments | Nodes between items at the top level and in blocks, and the trailing comment after a declaration or statement. **Not** nodes inside a value, a prelude or a selector: they are skipped there (the range of the enclosing node still covers them). An unclosed `/*` becomes `(error :unclosed_comment)`. |
| Stray punctuation | A `;` with nothing before it is skipped. `a;` at the top level is `(error :bad_rule)`. A `}` with no opener is `(error :unexpected_close)`. `<!--` and `-->` are `(error :cdo_cdc)`. |
| Hash kinds | `(hash_token text :id)` when the text starts like an identifier, else `:unrestricted`: `#fff` is `:id`, `#0f0` and `#19262b` are `:unrestricted`. Only matters to a selector (`#0f0 {}` is not a valid id selector and becomes an `invalid_part`). |
| Brackets | One pass pairs every `( [ {` and `FUNCTION` with its mirror; a closer that does not mirror the innermost opener is just a token. So an unclosed `(` swallows the rest, as a browser does. Nesting depth is capped at 256 (`(error :too_deep)`). |
| Tokens | A NUL byte counts as a name character (the spec makes it U+FFFD). `url(` followed by a quote is an ordinary FUNCTION token with its `(`. A byte order mark is whitespace. Invalid UTF-8 is scrubbed before parsing and `result.scrubbed` says so. |

### Normalisation rules, stated once

| Thing | Stored as | Why |
|---|---|---|
| property names, at-rule names, function names, units, `type` selectors, pseudo names | **lowercase** (custom properties `--x` are left as written: they are case-sensitive) | CSS treats them case-insensitively, so one `downcase` in the parser replaces one in every cop. A cop that forgot it would be a bug waiting. |
| class names, ids, attribute values, custom property names | as written | case-sensitive |
| the original spelling | always available as `node.source` | messages and corrections use it |
| escapes (`\31 0`) | **not** decoded in `name`; helper `unescaped_name` | decoding costs on every node, and almost no real CSS has them |

---

## 4. Sizes and cost (measured)

All on Founder Row's 71 stylesheets: 921,259 bytes, 39,834 lines. Ruby 4.0.10, one machine, my throwaway tokenizer (**not** spec-complete, so a floor on cost, not a final figure).

| Measurement | Result |
|---|---|
| Tokenize everything (`StringScanner`, struct-of-arrays) | **about 90 ms**, 253,535 tokens |
| Same, with `--yjit` | about 97 ms. One cold run, so warm-up dominates; read it as "no gain shown", not "YJIT is slower" |
| Create 30,549 `Node` + `Map` + `Range` (about one per `;` and `{`) | **15 to 26 ms** |
| Plain `Struct` for the same count | not retained (the lazy run crashed before it printed) |

Reading of the numbers (**guess**, now checked): the real parser tokenizes the project in 76 to 80 ms and builds all 145,957 nodes, with selectors and values parsed, in 444 to 483 ms cold (270 to 288 ms with `--yjit`), **ran** in `PHASE1.md`. Under a second, as guessed, but node construction costs 3 to 5 microseconds a node, several times the 0.5 to 0.9 microseconds the bare-node spike showed: the two gems' `initialize` methods hash children and set parent links, and the builder adds its own work. No regression budget is set yet.

### What the measurement changed

I had planned lazy locations and lazy selector parsing. The run ended with `FrozenError: can't modify frozen Lazy` from inside `RuboCop::AST::Node#source`: **`RuboCop::AST::Node` freezes itself after construction**, so nothing can be memoised in an instance variable. Two consequences, both accepted:

1. **Build everything eagerly.** Eager construction of 30,000 nodes costs 15 to 26 ms, so lazy locations were solving a cost that is not there.
2. **Nodes are immutable.** Selectors and values are parsed in the tree builder, so a cop gets a finished tree. Anything derived later (the selector's resolved form after nesting, a section lookup) is cached on `ProcessedSource` in a `compare_by_identity` hash, not on the node. Immutable nodes are also what makes a future parallel run (one file per worker) safe.

Cheap wins kept in the design:

- **Cache.** Key `sha256(source) + parser version` to the tree. An unchanged file costs a hash. erb_lint has a similar `--cache` (**read**).
- **One tokenizer pass per file**, shared by the tree builder and the comment/marker scan, so the file is read once.
- **No `String#+` or substring in the hot loop.** Token text is sliced with `byteslice(start, len)` only when a node needs it.
- **Parse files in parallel across processes**, with the immutable tree, if the cache is not enough. Not before measuring.

---

## 5. Derived views (outside the tree)

| View | Built from | Used by |
|---|---|---|
| `SectionMap` | `comment` nodes with a `marker`, at the top level | every node's `section` for `Structure/*` and `Tokens/Section`. `section_at(offset)` is a binary search over marker offsets, as the prototype does (**read**, `section_at`) |
| `ResolvedSelectors` | a `rule` plus its nesting ancestors | `Naming/*`, `Structure/NoRestyle`, `Structure/PageRoot`. Replaces the prototype's `resolved_selectors` and its `.first(200)` cap (**read**) with a lazy enumerator, so no arbitrary cap and no cross-product blow-up |
| `Project` | all files | declared custom properties, component blocks, `components.md` lines |

`ResolvedSelectors` is the one place with a real blow-up risk: `.a, .b { .c, .d { … } }` produces 4 selectors, and nesting multiplies. The prototype caps at 200 silently. Ours yields lazily, and a cop that only needs "does any resolved selector contain a class from another block" stops at the first hit.

---

## 6. Robustness: what "never crashes" means here

1. **The tokenizer and tree builder never raise.** Any input (random bytes, a binary file, an empty file, one 5 MB line) returns a tree; trouble becomes `(error reason)` nodes and findings from `Lint/Syntax`.
2. **Recursion depth is capped.** The tree builder is recursive, so a file of 100,000 `{` would raise `SystemStackError`. A cap (I would choose 256; the choice is arbitrary but must exist) returns `(error :too_deep)` and stops descending.
3. **Recovery follows the spec,** so one bad declaration does not hide the next. Concretely: an error inside a declaration skips to the next `;` at the same nesting level; an unexpected `}` is one `error` node; an unclosed block ends at the end of the file with `:unclosed_block`.
4. **A cop that raises does not stop the run.** The commissioner rescues per cop per file, reports it as an internal error with the cop name and file, and carries on. RuboCop does the same (**read**, `with_cop_error_handling`).
5. **No unbounded loops.** Each tokenizer branch consumes at least one character; a test asserts progress on every kind of input.

---

## 7. How we test the parser

| Test | Catches |
|---|---|
| **I1 and I2** on all 70 Founder Row files and the design team's seed files | dropped or duplicated bytes, uncovered tokens |
| **`css-parsing-tests` conformance** (JSON), tokenizer and component values | spec deviations |
| **Mutation fuzz:** take each real file, apply 1 to 20 random edits (delete a character, insert one of `{ } ( ) " ' / * ; \`, swap two lines), run the parser, assert no exception, I1 holds, and the run finishes within a time bound. A few thousand runs. | crashes, hangs, quadratic cases, lost bytes on broken input |
| **Pathological inputs, named fixtures:** 100,000 `{`; 100,000 `/*` with no end; one 5 MB line; a string that never closes; deep `calc(((((…)))))`; 10,000 selectors in one list | stack overflow, quadratic behaviour |
| **Multibyte fixtures:** `content: "→"` before a finding, an emoji in a comment, a combining character | byte versus character column errors |
| **Shape tests:** for each node type, one source string and the expected `s-expression` (`node.to_sexp`), so the shapes in section 3 are executable documentation | silent drift between this document and the parser |
| **Benchmark script, not in CI's pass/fail at first:** parse the whole corpus, print milliseconds and tokens per second | performance regressions; the budget gets set from the first real number |

---

## 8. Open questions

1. **`value` for `at_rule` preludes.** `@media (width >= 48rem)` fits component values, but `@layer a, b`, `@container name (…)` and `@import url(...) layer(x)` also parse that way. **Answered in Phase 1:** one `value` shape covers all 11 at-rule shapes in the 251 corpus files (`@container @font-face @import @keyframes @layer @media @property @supports`); it is a test in `corpus_test.rb`. Not tested: at-rules that appear in no corpus file.
2. **Custom property values.** The spec lets them contain almost anything. Parsing them as component values is tolerant but not exact; `--x: { a: b }` becomes a `curly`. Enough for `Tokens/Declaration` and `PlainValue`, which only look for `var(...)`, `calc(...)` and literals. Revisit if a rule needs the raw text (`node.source` of the `value` has it).
3. **`ResolvedSelectors` and `:is()`/`:where()`/`:has()` arguments.** For the skills' rules (BEM classes, `data-page` root, component restyling) the class names inside `:is(...)` should count. The prototype's `classes_in` does a regex over the whole text, so it already sees them (**read**). Ours must walk into `selector_list` arguments to keep parity.
4. **Whether the tokenizer should be generated from the spec's state machine or written by hand.** I would write it by hand, following the spec's numbered algorithms, because the spec's own text maps onto a `StringScanner` loop closely. Open to being wrong; the conformance suite decides.
5. **Selector level 4 and future syntax.** Unknown pseudo-classes and at-rules parse as generic nodes (`(pseudo_class name arg)` with a `value` arg, `(at_rule name prelude block)`), so new CSS does not break the parser, and cops only know the ones they look for.

---

## Appendix: what ran for this note

- Tokenizer and node benchmark: `/tmp/claude-1000/s/220264558070/scratchpad/perf.rb` (Ruby 4.0.10, rubocop-ast 1.51.0). The lazy-node case raised `FrozenError`; the Struct baseline did not print.
- `grep` of the 71 stylesheets for non-ASCII (8 files), CRLF (0), BOM (0).
- `charpos` timing script: 808 ms against 3 ms.

Not checked: any parser behaviour in this document (the parser is not written), memory use, performance with `--yjit` on a warm run, the shape of every at-rule in the corpus.
