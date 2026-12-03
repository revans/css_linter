# css_linter: plan

Written 2026-12-03. A plan for a Ruby CSS linter, built the way `erb_lint` is built, that enforces the CSS rules the agentic design team wrote.

Every claim below is labelled: **ran** (I ran it and saw the result), **read** (I read the code or doc, did not run it), **searched** (a web result), or **guess** (my judgement). The appendix lists what I did not check.

---

## 1. The short version

1. **The rules already exist, and so does a prototype.** `agentic-design-team/skills/css-architecture`, `css-engineering` and `design-token-system` are the rulebook. `agentic-design-team/bin/design-system-check` (730 lines, plain Ruby, no gems) already enforces about 25 checks, with a baseline, a ratchet and an overlay mode. The job is not to invent rules. It is to give those rules a real parser, a real cop structure, tests per rule, autocorrect where safe and editor/CI reach, without breaking what the agents already depend on.
2. **"Like erb_lint" does not mean "hosted by RuboCop".** erb_lint is a standalone framework (own CLI, own config, own linters, own parser, `better_html`). It uses RuboCop only to judge the Ruby inside ERB tags and borrows RuboCop's `Corrector` for autocorrect (**read**, `erb_lint-0.9.0`). CSS has no embedded Ruby, so "built on RuboCop" has to mean something else. Section 3 says what, with spikes.
3. **Recommendation:** a standalone gem shaped like erb_lint. Its AST nodes are `RuboCop::AST::Node`, so cops use RuboCop's `NodePattern` and `Corrector`. It has its own small runner. It does not run inside `rubocop`. I ran each of those pieces on CSS and they work (section 3).
4. **The parser is the real risk, not RuboCop.** `crass` cannot parse native CSS nesting, and the design team *requires* nesting. Recommendation: write our own tokenizer and parser to the CSS Syntax spec, with a position on every node, and prove it on the 70 real stylesheets before any cop is written.
5. **How we know it is right:** the new linter must produce the same findings as `design-system-check` on Founder Row, rule by rule and file by file. Today that is **21,214 findings** (**ran**). Any difference is explained one at a time.

Five decisions for Robert are in section 9. None block Phase 0.

---

## 2. What we are enforcing

### 2.1 Source of truth

| Document | What it fixes |
|---|---|
| `skills/css-architecture/SKILL.md` | where a style lives, one block per file, layers, BEM, state, breakpoints, nesting, file anatomy and section markers, page root, component index |
| `skills/design-token-system/SKILL.md` | where custom properties are declared, `tokens.css` sections, token names, "every value is a token", spacing, colour roles, motion |
| `skills/css-engineering/SKILL.md` | the engineer's steps, the "never" list, the pre-commit checks |
| `docs/design-system-tools.md` | the baseline, overlay, `check.json`, layer table |
| `bin/design-system-check` | the executable form of all of the above (**read**, and **ran** once) |

Rule: the skills stay the policy. A cop's message and its docs link back to the skill section. When a skill and a cop disagree, the skill wins and the cop is the bug.

### 2.2 The checks that exist today (read from `bin/design-system-check`)

Proposed cop names use departments so `.css_lint.yml` reads like `.rubocop.yml`. The department names are a guess and cheap to change.

| Existing rule id | What it checks | Proposed cop | Needs other files? |
|---|---|---|---|
| `parse` | unclosed `{`, stray `}`, unclosed comment | `Lint/Syntax` | no |
| `legacy-file`, `legacy-rules` | a file outside the structure is counted, and rules added to it fail | `Structure/LegacyFile`, `Structure/LegacyRuleCount` | config only |
| `file-name` | lowercase kebab-case (pages also allow `_`) | `Structure/StylesheetName` | no |
| `header` | first comment reads `name (kind): purpose.` | `Structure/HeaderComment` | no |
| `sections` | markers `/* @tokens */` etc.: missing, unknown, inside a rule, duplicated, out of order; the table-of-contents comment in `tokens.css` | `Structure/Sections` | no |
| `sections` (rule before first marker) | no rule outside a section | `Structure/RuleOutsideSection` | no |
| `section-content` | `@tokens` holds custom properties only; `@responsive` holds `@media`/`@container`/`@supports` only | `Structure/SectionContent` | no |
| `tokens-section` | a shared token sits under the section its first word names | `Tokens/Section` | no |
| `custom-property` | where a custom property may be declared and named: component `--{block}-`, forms `--form-`, page/layout only a token a component declares and only to another token, `base.css` none | `Tokens/Declaration` | **yes** (which tokens components declare) |
| `plain-value` | no plain colour, length, time, percentage or flagged unitless value in a rule body | `Tokens/PlainValue` | no |
| `undefined-token` | `var(--x)` with no declaration anywhere (no fallback) | `Tokens/Undefined` | **yes** |
| `important` | `!important` only in `base.css` | `Style/Important` | no |
| `layer-statement`, `import` | `@layer` and `@import` only in the manifest | `Structure/ManifestOnly` | no |
| `breakpoint` | only `(width >= 48rem)` and `(width >= 64rem)` | `Responsive/Breakpoint` | no |
| `nesting` | `&` joined to a name (`&__part`) is invalid in a browser | `Nesting/AmpersandJoined` | no |
| `bem` | class is `block`, `block__element` or `block--modifier`, one element level | `Naming/Bem` | no |
| `abbreviation` | banned abbreviated words, one-letter prefixes | `Naming/Abbreviation` | config |
| `state-modifier` | no modifier named for a state (`--open`, `--active`) | `Naming/StateModifier` | no |
| `block-name` | every class in a component file is that file's block; `forms.css` classes start `form` | `Naming/BlockMatchesFile` | no |
| `restyles-component` | a page or layout never styles a component's block | `Structure/NoRestyle` | **yes** (component list) |
| `page-root` | every rule in a page file sits under `[data-page="name"]` | `Structure/PageRoot` | no |
| `index-entry` | each component has a line in `components.md` | `Structure/ComponentIndex` | **yes** (a Markdown file) |
| `manifest` | the manifest is current (shells out to `design-system-manifest --check`) | `Structure/ManifestCurrent` | **yes** |

Skipped on purpose by the prototype, and to be ported as data: bodies of `@font-face`, `@property`, `@page`, `@counter-style`; `@keyframes` for BEM; the percent exemptions; the named-colour list; `STATE_WORDS`; `ABBREVIATIONS`.

### 2.3 Rules the skills state that nothing checks yet

From the skills, not from the code. Candidates for after parity, not before.

- Two mechanisms for one state (a modifier, a `data-state` and an `aria-*` all meaning "open"). The skill says the check does not do this. A heuristic cop is possible. **guess:** it will have false positives, so it ships as a warning.
- Approved class prefixes from the project's `design_system/README.md` (the check bans a word list instead).
- `@scope` only as a one-component trial.
- Contrast of colour roles. `bin/design-system-contrast` already computes it; it can become a cop on `tokens.css` that reuses that code.
- A token added for a single declaration ("do not add a token for one declaration").

---

## 3. "Built on RuboCop": what that can mean, tested

I tried each way of using RuboCop on CSS.

### 3.1 What I ran

| # | Experiment | Result |
|---|---|---|
| S1 | A custom RuboCop cop (`on_other_file`) on a `.css` file, config `Include: **/*.css` | **Works**: correct line and column. But every `.css` file also gets `F: Lint/Syntax: unexpected token tDOT`, because RuboCop parses CSS as Ruby first. An empty `.css` file is valid Ruby, so *Ruby* cops run on it (`Lint/EmptyFile` fired). |
| S2 | Excluding `Lint/Syntax` for `**/*.css` | Failed with a silent exit 2. **Cause not investigated.** |
| S3 | Loading a plugin through `plugins:` with a bare file path | Silent exit 2. `plugins:` needs a gem whose gemspec names the plugin class. `require:` plus `inherit_from:` works. |
| S4 | `RuboCop::AST::NodePattern` (`def_node_matcher`, `def_node_search`) on a hand-built tree of custom node types (`:rule`, `:decl`, `:value`) | **Works**, once the `Node` subclass defines `decl_type?`-style predicates for its types. Without them: `NoMethodError: undefined method 'decl_type?'`. |
| S5 | `Node#each_descendant(:decl)`, `node.source` from a `Parser::Source::Map` | **Works.** |
| S6 | `RuboCop::Cop::Corrector` (`replace`, `remove`, `rewrite`) on a `Parser::Source::Buffer` holding CSS | **Works.** `0px` became `0` and ` !important` was removed in one rewrite. |

Read, not run: `RuboCop::Cop::Commissioner#investigate` only walks cops when `processed_source.valid_syntax?`, and its `on_<type>` dispatch is generated from Ruby's node types, so a custom type like `:rule` would not dispatch through it. `RuboCop::Runner.ruby_extractors` hands RuboCop Ruby fragments only.

### 3.2 The options

| Option | What it is | For | Against |
|---|---|---|---|
| **A. Standalone, erb_lint-shaped (recommended)** | Own CLI, config, registry, parser and a small commissioner. Borrow `RuboCop::AST::Node`, `NodePattern`, `Corrector`, `Parser::Source::Range`, and (spike) formatters and config loading. | Same pattern as erb_lint and Robert's `.erb_lint.yml`. Full control of file kinds, cross-file facts, baseline, overlay. No Ruby parse of CSS. Cops stay short because of `NodePattern`. | A second command next to `rubocop` and `erb_lint`. |
| B. RuboCop plugin, CSS cops on `on_other_file` | One `rubocop` command. | S1 shows it can work. | The fatal `Lint/Syntax` on every file (S1, S2 unresolved); Ruby cops can run on valid-Ruby CSS; cross-file facts and file kinds would be bolted on; relies on RuboCop internals that are not documented for this. **guess:** this is the one that breaks on a RuboCop upgrade. |
| C. Wrap the prototype | Keep `design-system-check` and add features. | Zero migration. | The 730-line script already holds the scanner, the rules and the CLI in one file; it has no cop boundary, so each new rule grows it. |

I would not do B. If Robert wants one command later, a thin adapter that makes `rubocop` shell out to `css_linter` is a smaller bet than hosting inside RuboCop. That is Phase 6.

### 3.3 What we borrow from RuboCop, and how sure I am

| Piece | Status |
|---|---|
| `RuboCop::AST::Node` + `NodePattern` | **ran** (S4, S5). Needs type predicates; define them per CSS node type. |
| `RuboCop::Cop::Corrector` | **ran** (S6) |
| `Parser::Source::Buffer` / `Range` | **ran** (S1, S4, S6) |
| `RuboCop::Formatter::*` | **ran** (Phase 0, S-A). Yes for progress, simple, clang, emacs, json, github, sarif, files, quiet, tap, worst-offenders. **No** for `junit` (it lists RuboCop's 613 Ruby cops, none of ours) and `offenses` (needs our cops in RuboCop's registry). We add our own `agent` formatter. `spikes/RESULTS.md`. |
| `RuboCop::ConfigLoader` (`inherit_from`, `inherit_mode`, `inherit_gem`, per-cop keys) | **ran** (Phase 0, S-B). Yes, with four rules: set `ignore_unrecognized_cops = true` and validate cop names ourselves; load with the cwd set to the config's folder and `PathUtil.reset_pwd` (RuboCop only resolves globs against the config's folder for files named `.rubocop*`); lists replace unless `inherit_mode merge`; a gem config must not declare `plugins:`. `spikes/RESULTS.md`. |
| `RuboCop::Cop::Base` as our cop base class | **not run, probably not.** It assumes Ruby's `processed_source`. We write a small own base with the same method names (`add_offense`, `cop_config`, `def_node_matcher`), so a RuboCop author feels at home. |

---

## 4. The parser

### 4.1 What the rules need from it

- **Comments are data.** Section markers (`/* @tokens */`), the header comment and the `tokens.css` table of contents are all comments. A parser that drops comments cannot enforce the file anatomy.
- **Native nesting.** The skill requires `&:hover`, `&[data-state="open"]`, `@media` inside a rule. It also says `&__part` is invalid and the browser drops it, so the parser has to keep that rule instead of rejecting it, and the cop reports it.
- **Positions on every node**, so a finding lands on the right line and column, and so a corrector can edit exactly the right range.
- **Error tolerance.** Unclosed braces and strings must come back as `:error` nodes plus a finding, never an exception.
- **Raw custom-property values.** `--x: …` may contain nearly anything.
- **Selectors broken into parts** (class, id, attribute, pseudo, `&`, combinators), with nesting resolved the way `resolved_selectors` does in the prototype.

### 4.2 The candidates (all tested by me)

| | `crass` 1.0.9 | `minicss` 0.1.7 | own parser |
|---|---|---|---|
| Native nesting | **Fails** (**ran**). `.card { color: red; &:hover { color: blue } … }` gives `color: red` and then one `:error` node; the rest of the rule is gone. | **Works** (**ran**): `child_rules`, `decls`, `@media` in a rule | by design |
| Positions | tokens have `:pos`; `style_rule` nodes have none (**ran**) | tokens have offset, line, column; **AST nodes have no position** (**ran**) | by design |
| Comments | `preserve_comments` option (**searched**, README) | not shown in the quick start (**not checked**) | by design |
| Weight | pure Ruby, about 655M downloads (**searched**, RubyGems API) | C extension, Ruby 3.4+, 4,329 downloads, one author, 31 stars (**searched**) | ours |
| Verdict | **out**: the design team requires nesting | usable as a tokenizer; not as the tree | **recommended** |

**Recommendation (guess, supported by the table):** write the tokenizer and parser ourselves in pure Ruby, to the CSS Syntax Level 3 algorithm plus nesting. It is a small, precisely specified algorithm. Two gates stop it from being a trap:

1. **Conformance:** pass the `css-parsing-tests` JSON suite. `minicss` vendors it as a git submodule (**searched**), so it is known to be usable for this.
2. **Round-trip:** `source_of(parse(text)) == text` for every stylesheet under `founder_row/app/assets/stylesheets` (70 files, 39,834 lines when I counted, **ran**) and for the design team's seed files. A parser that keeps all trivia passes this by construction, and it is the strongest cheap proof that no byte was dropped.

If Phase 1 goes badly, fall back to using minicss's tokenizer under our own tree builder. The tree interface is the same either way, which is why Phase 1 defines it first.

### 4.3 Node types (built; the list is in `NODES.md` section 3, the code in `lib/css_linter/ast/node.rb`)

`stylesheet`, `comment`, `rule`, `at_rule`, `block`, `decl`, `error`; selectors `selector_list`, `selector`, `type_selector`, `universal_selector`, `class_selector`, `id_selector`, `attribute_selector`, `pseudo_class`, `pseudo_element`, `nesting`, `combinator`, `nth_expr`, `keyframe_selector`, `invalid_part`; values `value`, `ident`, `number`, `dimension`, `percentage`, `hash_token`, `string`, `url`, `function`, `paren`, `bracket`, `curly`, `delim`, `at_keyword`. The first proposal here (`custom_decl`, `hex`, `class`, `id`, ...) was replaced after Phase 0 (name clashes with `RuboCop::AST::Node`) and Phase 1 (one `decl` type for custom properties too).

Sections are not tree nodes. A `SectionMap` built from marker comments gives every top-level node its `section`, the way the prototype's `assign_sections` does.

---

## 5. Design

### 5.1 Layout of the gem

```text
css_linter/
  exe/css_linter
  lib/css_linter.rb
  lib/css_linter/
    cli.rb  runner.rb  commissioner.rb  config.rb  baseline.rb  overlay.rb
    processed_source.rb  file_kind.rb  project.rb          # Project = cross-file facts
    offense.rb  corrector.rb                               # thin over RuboCop's
    syntax/  tokens.rb  tokenizer.rb  offset_map.rb  buffer.rb  tree_builder.rb   # selectors and values are parsed inside tree_builder.rb
    ast/     node.rb  section_map.rb
    cop.rb  cop/registry.rb
    cops/    structure/  tokens/  naming/  nesting/  responsive/  style/  lint/
    formatters/  agent_json.rb  (+ whatever S-A lets us reuse)
  config/default.yml
  test/                                                    # Minitest, no RSpec (house rule)
  docs/cops/                                               # one page per cop, generated
```

### 5.2 The one thing erb_lint does not have: cross-file facts

erb_lint judges one file at a time. Several of our rules need to know about other files: which custom properties components declare, which blocks are components, which lines `components.md` has, whether the manifest is current. The prototype handles this with loops over all sheets before the checks (**read**, lines 415–437).

Design: two passes.

1. **Index pass.** Parse every file, classify it (`FileKind`: tokens, base, forms, layout, component, page, legacy, manifest, using the table in `design-system-tools.md`), and build a read-only `Project` (declared custom properties by file, component blocks, index entries).
2. **Cop pass.** Each cop runs per file with `processed_source.project` available. A cop declares which kinds it applies to, so `Structure/PageRoot` never sees a component.

### 5.3 What a cop looks like (illustrative sketch, not run; the NodePattern parts are what S4 ran)

```ruby
module CSSLint
  module Cops
    module Style
      # Skill: css-architecture, "Modern CSS": no !important outside base.css.
      class Important < CSSLint::Cop
        applies_to :component, :page, :layout, :forms, :tokens   # base.css may; legacy has its own count
        MSG = "%<property>s: !important outside base.css. Expose a token, a modifier or a state on the component instead."

        def_node_matcher :important_decl?, "(decl $_ _ :important)"

        def on_decl(node)
          important_decl?(node) { |property| add_offense(node, message: format(MSG, property: property)) }
        end
      end
    end
  end
end
```

Messages keep the prototype's wording, which tells the reader how to fix it. The agents read these messages, so they are part of the interface.

### 5.4 Config: replaces `check.json` and the baseline's role

```yaml
# .css_lint.yml
inherit_from:
  - ./skills/css-architecture/css_lint/default.yml     # same pattern as rails-principles' erb_lint/default.yml (read)
root: app/assets/stylesheets/design_system              # or design_system/ in plain HTML
legacy:      [components/content.css]                   # was check.json "legacy"
unloaded:    [walkthrough/*-preview.css]                # was "unloaded"
Naming/Abbreviation:
  Words: [cta]                                          # was "abbreviations"
Structure/ComponentIndex:
  Enabled: true
```

Migration helper: `css_linter --migrate-check-json` writes the YAML from an existing `check.json`.

### 5.5 CLI

```text
css_linter [paths]                    # lint; exit 1 on findings above the baseline
css_linter --autocorrect              # safe corrections only
css_linter --overlay DIR              # check proposed files against the real system, baseline zero
css_linter --write-baseline | --ratchet
css_linter --format agent|simple|json|github
css_linter --list-cops | --show-cop Naming/Bem
css_linter --only Tokens/PlainValue
```

Inline disable: `/* css_lint:disable Tokens/PlainValue -- reason */`, same shape as erb_lint and RuboCop. Robert's house rule is "never disable a cop to make a run pass", so the comment *requires* a reason, and a cop reports one without it.

### 5.6 Things we must keep so nothing downstream breaks

- **The last line of output is one JSON object** `{"status":"ok"|"failed","detail":"…", …}` and the exit code is 0 or 1 (**read**, `design-system-tools.md`). The design team's agents read it. The `agent` formatter reproduces it exactly.
- **A shim `bin/design-system-check`** that runs `css_linter` with that formatter and the same flags (`--dir`, `--root`, `--overlay`, `--write-baseline`, `--ratchet`, `--all`). Skills and agent prompts that name the old tool then keep working while they are updated.
- **The baseline semantics:** counts per rule per file, fail only when a count rises, a file with no entry has baseline zero, `--write-baseline` never overwrites, `--ratchet` only lowers (**read**). Same JSON file name at first, so existing baselines keep working.
- **Legacy files are counted, not failed**, and checked only for plain values and `!important`.

One weakness I noticed in the baseline, **guess**, not tested: it counts findings per rule per file, so fixing one finding and adding another in the same file leaves the count unchanged and passes. RuboCop's todo file has the same property. A fingerprint (rule, file, normalised source line) would close it. Not for the first release; it goes in the Phase 6 list.

---

## 6. Phases

No dates. Each phase says what "done" means, so you can stop at any of them and have something that works.

### Phase 0: decide and finish the spikes. **Done 2026-12-03** (results: `spikes/RESULTS.md`)
- **S-A formatters: yes** (most; not `junit` or `offenses`). **S-B config: yes**, with four rules. **S-C offsets:** confirmed the byte/character trap and settled a design, a sparse `OffsetMap` (see `NODES.md` section 2). **S-D patterns: yes**; three node types were renamed.
- 75 checks, 0 failures, on Ruby 3.4.13, 4.0.7 and 4.0.10, all against rubocop 1.92.2 (rubocop-ast 1.51.0 and, on 3.4.13, 1.54.0). Ruby 3.3 and other RuboCop versions were not tested.
- Language: Ruby (Robert). Gem name `css_linter`, minimum Ruby `>= 3.4`, `rubocop ~> 1.92`: my picks, recorded in `spikes/RESULTS.md`.
- **Done when** (met): S-A and S-B each have a written yes/no, and the decisions are recorded. Section 9 questions 2 to 5 are still Robert's; Phase 1 does not depend on them.

### Phase 1: parser. **Done 2026-12-03** (results: `PHASE1.md`)
- Tokenizer, tree builder, selector and value parsers, `SectionMap`, positions, trivia kept. Namespace `CSSLinter::Syntax` (not `Parser`: it would hide the gem's `::Parser`).
- **Met:** the `css-parsing-tests` cases pass (39 of 50, the other 11 skipped as obsolete syntax); I1, soundness and I2 hold on 251 stylesheets (71 Founder Row, 180 design team); zero `:error` nodes on them (one real stray `)` in Founder Row's `agent-run.css`, listed); fixtures for nesting, `@layer`, `@container`, `&__part`, unclosed brace and unclosed comment pass; a 1,500-run mutation fuzz and 15 pathological inputs pass; 156 tests, 0 failures on Ruby 4.0.7, 4.0.10 and 3.4.13.
- **Measured:** the 39,834 lines parse in about 450 ms cold (about 270 ms with `--yjit`), 76 ms of that is tokenizing; cost is linear in input. No budget set yet; memory and the cache were not done.
- **Found on the way** (details in `PHASE1.md`): the `parser` gem's buffer rewrites CRLF and is quadratic on non-ASCII text (25 s for 1 MB); both fixed in `syntax/buffer.rb`, which depends on two of the parent's instance variables.

### Phase 2: framework. **Done 2026-12-03** (results: `PHASE2.md`)
- Built: `Cop` and registry, commissioner, config (RuboCop's loader, the four Phase 0 rules), `FileKind`, `ProcessedSource`, runner, CLI, the `agent` formatter plus RuboCop's own, inline directives (a `disable` needs a reason), a Minitest annotated-source helper, and the first two cops, `Style/Important` and `Lint/Syntax`.
- **Met:** `Style/Important` runs from CLI to the JSON last line with inline disable working. On Founder Row it reports 188 findings, identical to the old tool's 188 (same file, line and message). 198 tests, 0 failures on Ruby 4.0.7, 4.0.10 and 3.4.13.
- **Left for Phases 3 and 4:** `Project` (cross-file), baseline, ratchet, overlay, the shim, `unloaded:`, autocorrect on a shipped cop.

### Phase 3: port the rules, in four batches
Ordered by what they depend on, so each batch is testable alone.

| Batch | Cops | Why this order |
|---|---|---|
| A. per declaration | `Style/Important`, `Tokens/PlainValue`, `Responsive/Breakpoint`, `Structure/ManifestOnly` | need only the declaration/at-rule nodes; `PlainValue` is 12,981 of the 21,214 findings, so it is the biggest parity test |
| B. selectors (**done 2026-12-03**, `PHASE3.md`) | `Nesting/AmpersandJoined`, `Naming/Bem`, `Naming/Abbreviation`, `Naming/StateModifier`, `Naming/BlockMatchesFile`, `Structure/PageRoot` | need the selector parser and nesting resolution |
| C. file anatomy (**done 2026-12-03**, `PHASE3.md`; `Structure/FileName` is now `StylesheetName`) | `Structure/StylesheetName`, `HeaderComment`, `Sections`, `RuleOutsideSection`, `SectionContent`, `Tokens/Section` | need `SectionMap` and comments |
| D. cross-file (**done 2026-12-03**, `PHASE3.md`, except `LegacyRuleCount` and `ManifestCurrent`, which move to Phase 4) | `Tokens/Undefined`, `Tokens/Declaration`, `Structure/NoRestyle`, `Structure/ComponentIndex`, `Structure/ManifestCurrent`, `Structure/LegacyFile`, `LegacyRuleCount` | need `Project` |

- **Done when (parity):** a report compares old and new per rule per file on Founder Row (the old tool's per-rule totals, **ran**: plain-value 12,981; legacy-rules 7,566; sections 209; important 188; block-name 187; legacy-file 62; index-entry 8; header 8; breakpoint 4; manifest 1). Every difference is classified as "old tool bug", "new cop bug" or "intended change", with a fixture for each. The 615-line `test/design_system_tools_test.rb` cases about `check` are ported as characterization tests first, before the cops, so they act as the spec.

### Phase 4: baseline, ratchet, overlay, legacy, shim. **Done 2026-12-03** (results: `PHASE4.md`; the native CLI has no baseline flags yet)
- `Baseline`, `--ratchet`, `Overlay` (proposed files laid over a temporary copy of the real tree, reported against zero), legacy handling, `--migrate-check-json`, shim `bin/design-system-check`.
- **Done when:** the design team's existing `design_system_tools_test.rb` passes with the shim in place of the old script.

### Phase 5: roll-out. **Gem and design-team side done 2026-12-03** (`PHASE5.md`); publishing and per-project install not done
- Decide gem versus vendored (section 9, decision 2). Update the installer (`design-team-setup-project`) and the Rails engineering team's install step, following the `rails-principles/erb_lint/default.yml` pattern (**read**).
- Update the "Checks" sections of the three skills and `docs/design-system-tools.md` to name the new tool; keep the old one as the shim until nothing names it.
- Wire into Founder Row CI beside `bin/rubocop` and `erb_lint` (the `enforced-by-rubocop.md` list is the model, **read**). Bump the team's `VERSION` (0.8.0) and `CHANGELOG`, per its convention.
- **Done when:** Founder Row's CI runs `css_linter` and the old script is only a shim.

### Phase 6: beyond parity (pick any, any order)
- A suggestion for `Tokens/PlainValue`: when a literal equals the value of exactly one token in the right section, say so, and offer it as an unsafe autocorrect. **guess:** high value for the agents, since the finding becomes the fix.
- `Tokens/Contrast` reusing `design-system-contrast`.
- A heuristic cop for two mechanisms for one state; approved prefixes from the README.
- Baseline fingerprints.
- A cache like erb_lint's `--cache`.
- An erb_lint linter that lints `<style>` blocks in views (3 views have `<style`, 32 have `style="` attributes; **ran**, grep).
- A `rubocop` adapter, if one command is wanted.
- An editor integration (a language server is the usual route; **not researched**).

---

## 7. Testing

- **Minitest**, not RSpec: Robert's own `RailsPrinciples/NoRSpec` cop forbids it (**read**).
- Per cop: a file of annotated offense/no-offense cases, plus autocorrect cases where a cop corrects.
- Parser: the conformance suite, the round-trip, fixtures per construct.
- Parity: the Founder Row comparison above, re-run until the differences list is empty or fully explained.
- Self-hosting: the gem's own `test/fixtures` includes a minimal valid design system produced by `design-system-init`; the linter must pass it (the existing test `test_init_creates_a_system_that_passes_its_own_check`, **read**, is the model).
- Not tested by any of this: whether the CSS looks right in a browser. The skills already say Propshaft's behavior was tested separately, and so does this plan: out of scope.

---

## 8. Naming (point-in-time check against the RubyGems API, 2026-12-03 08:38 MST)

| Name | Result |
|---|---|
| `css_lint` | **taken** (HTTP 200) |
| `css-lint` | **taken** |
| `css_linter` | free (404 at 08:38, and again at 09:25 on the same day). Matches the directory name. |
| `rubocop-css` | free, but the name promises a RuboCop plugin, which option A is not |
| `csslint` | free, but I believe it is also the name of an older, well-known JavaScript tool (**guess**, not checked) |

Recommendation: `css_linter`, module `CSSLinter`, command `css_linter`, config `.css_linter.yml`. The plan above writes `CSSLint` and `.css_lint.yml` for brevity; global-replace if Robert picks differently. A 404 today does not reserve the name.

---

## 9. Decisions for Robert

Status 2026-12-03: **language is decided (Ruby, Robert).** Item 1 is *assumed* standalone, supported by the Phase 0 spikes, and still open to a veto. Items 2 to 5 are open; the Phase 0 assumptions are in `spikes/RESULTS.md`. Item 5 (own parser) is now built and passed its gates (`PHASE1.md`), so reversing it means throwing that work away.

1. **Standalone, erb_lint-shaped (recommended) or inside `rubocop`?** Section 3 has the test results. My view: standalone. If you still want one `rubocop` command, say so and I will cost option B properly instead of dismissing it.
2. **Gem or vendored?** The design team's tools are plain Ruby with no gems on purpose, and the installer copies `bin/` into each project (**read**), including plain-HTML projects (`--mode html`) that have no Gemfile. A gem needs `gem install` there (Ruby is already required for the old tools). Rails projects like Founder Row already carry `rubocop` and `erb_lint` in the Gemfile, so for them it is one more line. Options: gem only; gem plus a self-contained vendored build for html projects; keep the old script for html only. I lean to gem only, with html projects running `gem install css_linter`, but this is your call about what the installer should promise.
3. **Keep the JSON last-line contract and a shim?** I assume yes, because the agents read it.
4. **Is formatting in scope?** The design team's rules cover structure, naming and tokens. They say nothing about indentation, spacing or quote style. Founder Row's CSS looks machine-formatted (long values wrapped onto an indented second line in `controls.css`), but I did not find what formats it. If nothing does, a small set of `Layout/*` cops is easy once the parser exists. If something does, we stay out of its way.
5. **Own parser or minicss?** Section 4. My recommendation is our own, behind the Phase 1 gates; the cost is that we maintain a CSS parser.

---

## 10. Risks

| Risk | Likelihood / cost | Handling |
|---|---|---|
| The parser has bugs in edge CSS | the main risk | the two gates in 4.2, the real stylesheets as corpus, `:error` nodes instead of exceptions |
| RuboCop's AST or Corrector API changes | **guess:** low to medium; erb_lint depends on the same Corrector and `Team` internals and has kept working (**read**) | depend on `rubocop-ast` and `rubocop` with a version range; use only documented classes; our own cop base so we never touch `Commissioner` |
| Parity reveals the old tool was wrong somewhere | likely, and it is a good outcome | each difference classified, with a fixture; the skills, not the old code, decide |
| The baseline hides a rising problem inside a file | **guess** | fingerprints in Phase 6 |
| Messages get worse and the agents stop fixing things | medium | keep the old wording; test it |
| Founder Row is mid-migration (62 of 70 stylesheets are legacy, **ran**) | certain | legacy handling is Phase 4, not an afterthought; the first real value is on the 8 new-structure files and on new files via `--overlay` |

---

## Appendix: what I did and did not check

**Ran**
- Read all of `erb_lint-0.9.0` structure; ran nothing from it.
- S1 to S6 in `/tmp/claude-1000/s/220264558070/scratchpad/spike/` and the NodePattern/Corrector scripts (RuboCop 1.92.2, rubocop-ast 1.51.0, Ruby 4.0.10).
- `crass` on nested CSS; `minicss` 0.1.7 installed in the scratchpad only and probed.
- `design-system-check` against Founder Row, read-only: 70 stylesheets (8 component, 62 legacy), 21,214 findings, exit 1, no baseline file present.
- RubyGems name lookups.

**Read, not run:** the whole of `design-system-check`, the three skills, `design-system-tools.md`, erb_lint's runner, linter, offense, corrector, config and the `Rubocop` linter, RuboCop's `Commissioner`, `Runner` and `Team`, the rails-principles erb_lint config and the custom `NoViewConditionalBlocks` linter.

**Not checked**
- (Resolved in Phase 0: formatters and `ConfigLoader` on non-Ruby offenses; see `spikes/RESULTS.md`. Still not checked: Ruby 3.3, other RuboCop versions, Windows and macOS.)
- Why excluding `Lint/Syntax` exited 2.
- Whether `crass` or `minicss` keep comments the way we need (minicss not checked at all).
- Parse performance of any parser on 40k lines.
- minicss's maintenance outlook beyond "one author, last commit Oct 2025".
- What formats Founder Row's CSS today.
- stylelint and scss-lint. A web search listed stylelint as the usual JavaScript choice; I did not read either tool's source or rules, and nothing here depends on them.
- My first survey of grep counts (hex colours, `px`, physical properties) ran against all 71 files including the 62 legacy ones, and the design team's rules judge those differently, so I dropped those numbers from this plan.
- Everything was done on 2026-12-03; web pages and the gem list may have changed since.
