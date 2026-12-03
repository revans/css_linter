# Phase 2 results: the framework

Run 2026-12-03. Code: `lib/css_linter/` (everything except `syntax/` and `ast/`), `exe/css_linter`, `config/default.yml`. Tests: `test/cops/`, `test/framework/`. Labels: **ran**, **read**, **guess**.

## What exists

| File | What |
|---|---|
| `cop.rb`, `registry.rb` | `CSSLinter::Cop`: `on_<node type>` callbacks, `investigate` for whole-file rules, `applies_to` / `skip_kinds`, `add_offense(node_or_range, message:) { |corrector| }`. The cop name comes from the class (`Cops::Style::Important` is `Style/Important`). Own registry, RuboCop's is not used. |
| `commissioner.rb` | One walk of the tree for all cops, in source order, iterative (deep trees cannot overflow the stack). A cop that raises is recorded and the others carry on. Autocorrect: one pass, corrections that collide with an accepted one are skipped. |
| `directives.rb` | `/* css_linter:disable COP -- reason */`, `enable`, `disable-next-line`, `all`. A `disable` with no reason does nothing and is reported as `Lint/DirectiveReason`, which cannot itself be switched off. `enable` needs no reason. |
| `config.rb`, `config/default.yml` | `.css_linter.yml` read by RuboCop's `ConfigLoader`, with the four Phase 0 rules built in. Keys: `root`, `legacy`, `unloaded`, `AllCops: Exclude`, per-cop `Enabled`/`Include`/`Exclude`/options. Unknown cop names and unknown settings are errors that list the known ones. |
| `file_kind.rb`, `processed_source.rb` | The old tool's path-to-kind table; one parsed file with its kind, tree, buffer and sections. |
| `runner.rb`, `cli.rb`, `exe/css_linter` | Finds files under `root`, runs, feeds a formatter. Exit 0 clean, 1 findings, 2 the tool could not run. `--config --root --format --only --autocorrect --all --list-cops --version`. |
| `formatters/agent.rb` | The design team's report and, as the last line, one JSON object `{"status","detail","counted","over"}`. Other formats use RuboCop's own: `simple clang emacs json github sarif progress files quiet tap worst`. |
| `cops/style/important.rb`, `cops/lint/syntax.rb` | The first two cops. `Lint/Syntax` is the old `parse` rule plus a stray `)` in a selector, which the old tool never reported. |
| `test/test_helper.rb` | `expect_offense` with `^^^` under the range and the full message, `expect_no_offenses`, `expect_correction` (RuboCop's own helper is RSpec-bound). |

## "Done when" from the plan: `Style/Important` works end to end, from CLI to JSON line, including an inline disable

**Met (ran).**

- On Founder Row (`--root app/assets/stylesheets/design_system`) the new `Style/Important` reports **188 findings, and they are identical to the old tool's 188**: same file, same line, same message, with the shorter wording for legacy files. I compared the two reports line by line (`only old: 0, only new: 0`). That is the parity result for this one cop; the other 21,026 findings the old tool makes are other rules and not ported yet.
- `Lint/Syntax` finds exactly one thing in the whole tree: the stray `)` at `walkthrough/agent-run.css:418` that Phase 1 found.
- The last line of output is one JSON object and the exit code follows it (tests: clean run is `status ok` and exit 0, findings is `failed` and exit 1, a bad config is exit 2 with a message).
- Inline disable: tested for `disable` / `enable`, `disable-next-line`, `all`, a missing reason, the reason report being un-disableable, and a correction not being applied to a disabled line.

**Tests:** 198 runs, 0 failures, 0 errors, 11 skips (the obsolete conformance cases from Phase 1), on Ruby 4.0.7, 4.0.10 and 3.4.13 (**ran**). 49 of them are new in this phase.

**Time:** the whole CLI on Founder Row's 70 stylesheets takes about 1.3 s (0.9 s with `--yjit`), measured once each. About 0.2 s of that is loading `rubocop`, about 0.45 s parsing (Phase 1), the rest walking 146,000 nodes and printing. Not profiled yet.

## Decisions I made that you may want to change

| Decision | Why |
|---|---|
| A `disable` directive without ` -- reason` does **nothing** (not "works but is reported"). | Your house rule is that a cop is never switched off to make a run pass. Doing nothing is the stricter reading and is easy to explain. An `enable` without a reason is allowed. |
| Exit code 2 for "the tool could not run", 1 for findings. | The old tool exits 0 or 1 only. The Phase 4 shim should map 2 to 1 so agents see no change. |
| `Style/Important` keeps the **old wording** (`color: !important outside base.css`), not the longer hint in the plan's sketch. | The agents read these messages and parity needed identical text. Adding advice is a later, deliberate change. |
| Offense ranges are the `!important` text itself, not the whole declaration. | A corrector can remove exactly that; the old tool only had a line number. |
| The cop name is part of the message text (`Style/Important: ...`). | RuboCop's `simple` and `emacs` formatters print the message only (Phase 0, S-A). The agent report strips it again in its own lines. |

## Not done, on purpose, or not verified

- **Not in Phase 2:** the cross-file `Project`, baseline, `--ratchet`, `--overlay`, `--write-baseline`, `legacy-rules` counting, the `bin/design-system-check` shim, `--migrate-check-json` (Phases 3 to 4). Every finding currently counts as above the baseline, and the agent line says "above the baseline" accordingly.
- `inherit_gem`, `inherit_from` with `inherit_mode: merge`, and per-cop `Include`/`Exclude` were proven in Phase 0 against the loader; in this phase only `inherit_from` and per-cop `Exclude` have a test on the new `Config` class. `inherit_gem` and `merge` do not.
- Autocorrect is tested with throwaway cops only, and only the one-pass case. No shipped cop corrects. Overlapping corrections from two real cops are untested (carried over from Phase 0).
- `unloaded:` is read from the config and not used yet. Files named in `legacy:` change the kind (tested).
- A directive that names a cop that does not exist is not reported. `disable-line` (a trailing comment on the same line) is not supported.
- The `simple` formatter dropped backticks from a message in my first manual run (RuboCop's formatter, not our text); I did not look into why.
- The `json` formatter includes RuboCop's version in its metadata; the `sarif` formatter's rule descriptions are only cop names (Phase 0).
- `Config.load` sets RuboCop's process-global `ignore_unrecognized_cops` and resets its memoized `pwd`; load once, before any parallel work (Phase 0 rule 2).
- Reading a file with invalid UTF-8 scrubs it (Phase 1); autocorrect would then write the scrubbed text back. Not handled.
- No gemspec yet: Phase 5 settles gem versus vendored.
