# Phase 3 results (running log, one section per batch)

## Batch A: Tokens/PlainValue, Responsive/Breakpoint, Structure/ManifestOnly (2026-12-03)

Parity on Founder Row (`ruby bench/parity.rb PROJECT ROOT`, **ran**):

| Cop | Old | New | Result |
|---|---|---|---|
| Style/Important | 188 | 188 | identical |
| Tokens/PlainValue | 12,981 | 12,981 | same findings per file and message; 472 differ only in line number |
| Responsive/Breakpoint | 4 | 4 | identical |
| Structure/ManifestOnly | 0 | 0 | identical (no cases in this corpus, so only unit tests cover it) |
| Lint/Syntax | 0 | 1 | new: the stray `)` at agent-run.css:418 |

Whole run: 13,174 findings = 13,173 + 1.

**Intended change:** the old tool reports the line a declaration starts on; the new cop reports the line of the literal. For a multi-line `linear-gradient(...)` that is the line of the `60%`, not of `background:`. To keep `disable-next-line` above the declaration working, an offense can carry an `anchor:` node, and the directive check also tests the anchor's first line.

**Tests:** 233 runs, 0 failures, 11 skips on Ruby 4.0.7 (**ran**); 4.0.10 and 3.4.13 not re-run for this batch. One existing framework test used `color: red` as its "clean" file; it now trips Tokens/PlainValue, so I changed the fixture.

**Not verified:** the 472 line differences were checked by per-file message counts, not one by one. Structure/ManifestOnly has no real-world case. Responsive/Breakpoint's handling of `@media` conditions with `and`/`or` mixes is tested on a handful of shapes only.

## Batch B: selectors (2026-12-03)

Cops: `Nesting/AmpersandJoined`, `Naming/Bem`, `Naming/Abbreviation`, `Naming/StateModifier`, `Naming/BlockMatchesFile`, `Structure/PageRoot`. Shared helper: `lib/css_linter/selector_support.rb`.

Parity (**ran**, `bench/parity.rb`):

| Cop | Founder Row old / new | Synthetic project old / new |
|---|---|---|
| Naming/BlockMatchesFile | 187 / 187, same per file and message; 8 differ by line only | 11 / 11 identical |
| Nesting/AmpersandJoined | 0 / 0 | 3 / 3 identical |
| Naming/Bem | 0 / 0 | 3 / 3 identical |
| Naming/Abbreviation | 0 / 0 | 7 / 7 identical |
| Naming/StateModifier | 0 / 0 | 2 / 2 identical |
| Structure/PageRoot | 0 / 0 | 2 / 2 identical |

Whole Founder Row run: 13,361 findings = 13,174 + 187.

**Tests:** 252 runs, 0 failures, 11 skips on Ruby 4.0.7, 4.0.10 and 3.4.13 (**ran**). 19 new, in `test/cops/selectors_test.rb`.

**Caveat on the evidence:** Founder Row is clean for five of the six rules, so real-code parity exists only for `BlockMatchesFile`. For the other five, the proof is the synthetic project (`/tmp/cl_b_proj`, 5 small files I wrote from my reading of the old tool), so a case I did not think of is not covered by either side.

**Behaviour kept from the old tool on purpose:**
- A nested rule is checked against its parents' classes too, so one bad parent class is reported again for each nested rule. That is noise, and a later deliberate change.
- One `AmpersandJoined` and one `PageRoot` finding per rule, not per selector.

**Intended changes:**
- Line numbers: the old tool reports the rule's first line; the new cops report the line of the class or selector. Inherited parent classes are reported on the nested rule's selector list.
- The old `check.json` `abbreviations` becomes `Naming/Abbreviation: AdditionalWords:` in `.css_linter.yml`. Not yet read from `check.json`; that is Phase 4.

**Not verified:** `:is()`/`:has()` relative selectors beyond one test; escaped class names (`.a\:b`); the old tool's 200-selector cap is gone, so a rule with a huge cross-product behaves differently (not tested); `Naming/BlockMatchesFile` uses the file name without checking it is itself valid kebab-case (that is batch C).

## Batch C: file anatomy (2026-12-03)

Cops: `Structure/StylesheetName`, `Structure/HeaderComment`, `Structure/Sections`, `Structure/RuleOutsideSection`, `Structure/SectionContent`, `Tokens/Section`. Tables shared in `lib/css_linter/file_anatomy.rb`.

**Rename:** the plan's `Structure/FileName` is `Structure/StylesheetName`. RuboCop's config loader treats a cop called `FileName` as its own renamed `Naming/FileName` and rejected the config as "unknown cop". Found because the first parity run printed zero findings for three cops (the CLI had exited 2); `bench/parity.rb` now aborts if the new tool did not run.

Parity (**ran**):

| Cop (old rule) | Founder Row old / new | Synthetic project old / new |
|---|---|---|
| Structure/HeaderComment (`header`) | 8 / 8 identical | 2 / 2 identical |
| Structure/Sections (`sections`, all but one message) | 40 / 40 identical | 22 / 22 identical |
| Structure/RuleOutsideSection (`sections`, "rule before the first section marker") | 169 / 169 identical | 1 / 1 identical |
| Structure/StylesheetName (`file-name`) | 0 / 0 | 2 / 2 identical |
| Structure/SectionContent (`section-content`) | 0 / 0 | 4 / 4 identical |
| Tokens/Section (`tokens-section`) | 0 / 0 | 4 / 4 identical |

The old tool's 209 `sections` findings are 40 + 169. Whole Founder Row run: 13,578 findings = 13,361 + 8 + 209.

**Tests:** 270 runs, 0 failures, 11 skips on Ruby 4.0.7, 4.0.10 and 3.4.13 (**ran**); 18 new in `test/cops/anatomy_test.rb`. The framework tests now switch off every cop except `Style/Important` and `Lint/Syntax`, because each new default cop would otherwise find something in their tiny fixtures.

**A difference I found and did not fix (intended, by Phase 1's design):** a section marker comment that sits inside a rule's prelude is not seen, because comments inside a selector or value are not nodes. Example: a stray `nothing here` line before `/* @tokens */` and a rule makes the marker part of that rule's selector. The old tool still registered the marker. Only a malformed file does this, and `Lint/Syntax` is the better place to flag the malformation, but nothing flags it yet. My first synthetic run hit exactly this (it printed "missing section marker @tokens" and "sections out of order" instead of the old tool's one finding).

**Also different:** a top-level `color: red;` (a declaration outside any rule) is a parse error node here; the old tool counted it as an item and could report "rule before the first section marker" for it. `Lint/Syntax` reports the error instead.

**Not verified:** the contents-comment rule for tokens.css against a real tokens file with findings (Founder Row's is clean; only the synthetic file exercises it); the `proposed/` overlay path (Phase 4); header comments that are not the file's first comment but come after a BOM or `@charset`.

## Batch D: cross-file (2026-12-03)

Built: `Project` (`lib/css_linter/project.rb`): the component blocks, every custom property declared anywhere, the ones a component or forms.css declares, the lines of `components.md`, the unloaded globs. The runner now parses every stylesheet under the root once, builds the `Project` from all of them (also when a run is narrowed to some paths), and checks the selected ones from the same parse. Cops reach it as `project`.

Cops: `Tokens/Undefined`, `Tokens/Declaration`, `Structure/NoRestyle`, `Structure/ComponentIndex`, `Structure/LegacyFile`. `Tokens/Declaration` asks `Tokens/PlainValue.literals` whether a value is free of literals.

**Not ported in this batch, on purpose:**
- `LegacyRuleCount` (the old `legacy-rules`, 7,566 on Founder Row): it is not a finding but a per-file count of rules compared with the baseline. It belongs with the baseline in Phase 4.
- `Structure/ManifestCurrent` (the old `manifest`, 1): the old tool runs a separate generator, `bin/design-system-manifest --check`. Rewriting the generator is its own piece of work. In Phase 4 the shim keeps calling that tool as before.

Parity (**ran**):

| Cop (old rule) | Founder Row old / new | Synthetic project old / new |
|---|---|---|
| Structure/ComponentIndex (`index-entry`) | 8 / 8 identical | 1 / 1 identical |
| Structure/LegacyFile (`legacy-file`) | 62 / 62 identical | 3 / 3 identical |
| Tokens/Undefined (`undefined-token`) | 0 / 0 | 8 / 8 identical |
| Tokens/Declaration (`custom-property`) | 0 / 0 | 7 / 7 identical |
| Structure/NoRestyle (`restyles-component`) | 0 / 0 | 3 / 3 identical |

Whole Founder Row run: 13,648 findings = 13,578 + 8 + 62, in about 1.3 s.

**Tests:** 284 runs, 0 failures, 11 skips on Ruby 4.0.7, 4.0.10 and 3.4.13 (**ran**); 14 new in `test/cops/cross_file_test.rb`.

**A miss of mine:** my first `NoRestyle` referred to `Bem` where Ruby could not find it (it lives in `Naming`). The commissioner caught the error and went on, so the parity script printed "new 0" and I almost read it as no findings. The Agent report does print `internal error in ...`; the parity script now aborts on that line. A cop that crashes on every file should arguably fail more loudly than one line; that is open (see below).

**Intended changes:** a `var(--x)` is looked for as a real function node, so `"var(--x)"` inside a string is no longer matched; the old regex matched it. Line numbers: the finding sits on the `var(...)` or the property name, not the declaration's first line.

**Not verified:** `Tokens/Undefined` on `var()` written with an escaped name; the unloaded-globs path only with one hand-written glob; components.md with a Windows line ending; a project with two component files of the same stem (impossible within one folder). Whether an internal error should make the exit code 2 rather than 1.
