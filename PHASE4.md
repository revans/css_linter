# Phase 4 results: baseline, ratchet, overlay, legacy, shim

Run 2026-12-03. Labels: **ran**, **read**, **guess**.

## What exists

| File | What |
|---|---|
| `lib/css_linter/baseline.rb` | `Baseline`: read, write, `over`, `lowerable`, `ratcheted`. The file is the design team's `check-baseline.json` (`{"version":1,"counts":{rule:{file:n}}}`). |
| `lib/css_linter/compat/design_system_check.rb` | The old command line on the new cops: `--dir --root --overlay --write-baseline --ratchet --all`, `check.json` (`legacy`, `unloaded`, `abbreviations`), the old report, old rule names, last-line JSON, exit 0/1. The legacy rule count (`legacy-rules`, rule nodes per legacy file) and the manifest check live here. |
| `exe/design-system-check` | The shim. Copy it to the team's `bin/` beside `design-system-manifest`; it finds css_linter through `CSS_LINTER_LIB` or as an installed gem. |
| `css_linter --migrate-check-json FILE` | Prints the `.css_linter.yml` that says what a `check.json` says. Writes nothing; warns about keys with no equivalent. |
| `Config.from_hash`, `ProcessedSource#proposed?` | The overlay's proposed `core/tokens.css` is a proposed file: it is not asked for every section or the contents comment. |

## Done when: the team's `design_system_tools_test.rb` passes with the shim in place of the old script

**Met (ran).** I copied `agentic-teams/teams/agentic-design-team` to `/tmp/cl_team`, replaced `bin/design-system-check` with the shim, and ran the team's own test file: **30 runs, 286 assertions, 0 failures** on Ruby 4.0.7, 4.0.10 and 3.4.13. The same file against the unchanged copy gives the same 30 / 286. With `CSS_LINTER_LIB` pointing nowhere the same file gives 14 errors, so the shim really is what the tests ran. The team's repo itself is untouched.

**Full-report parity on Founder Row (ran):** `design-system-check --all` old versus shim, comparing every `file: rule n` header and every finding with line numbers removed. Both end in `21214 findings above the baseline in 264 places`. The only differences: the old report has `application.css: manifest 1` (the shim run had no `design-system-manifest` beside it, so that check did not run) and the shim has `walkthrough/agent-run.css: parse 1` (the stray `)` at line 418 that the old reader never reported). Those two happen to be one finding each, which is why the totals agree.

**Own tests:** 293 runs, 0 failures, 11 skips on the same three Rubies; 9 new in `test/framework/compat_test.rb` (report wording, baseline write/refuse/rise/lower, ratchet never raises, `check.json`, error JSON, overlay, `--migrate-check-json`).

## Decisions

| Decision | Why |
|---|---|
| The baseline file keeps the **old rule names** (`plain-value`, `sections`...), not cop names. | The file is in projects already, and the skills mention it. Two cops (`Sections`, `RuleOutsideSection`) share the old rule `sections`, and `ManifestOnly` splits into `layer-statement` and `import` by message, so cop names would not have lined up. |
| The manifest check still **runs the old `design-system-manifest --check`**. | It is a generator; rewriting it is separate work. The shim calls the tool beside it, as before. |
| `LegacyRuleCount` is a **count in the compat layer**, not a cop. | It is a number compared with the baseline, not a finding with a place. |
| A cop that crashes makes the shim stop with a failed JSON line naming the cop and file. | The old tool had no such state; hiding it would let a broken cop pass as "no findings" (it nearly did in batch D). |

## Not done, and not verified

- The **native** `css_linter` command has no `--write-baseline`, `--ratchet` or `--overlay`: only the shim does. Its report still says "above the baseline" with a baseline of zero. Wiring `Baseline` into the native CLI is the open item, and I have not decided with you what the native baseline file should be called.
- Speed: the team's test file takes about 10.9 s with the shim and 4.5 s with the old script. Each call loads RuboCop (this said "about 0.9 s": wrong, measured later at about 0.23 s, and PHASE5.md "Load time" removed most of it).  an agent that calls the check many times will notice. A resident process or a lighter load of rubocop-ast alone are the two ideas, neither tried.
- The shim's `parse` wording is mapped from the new messages by pattern for three cases (unclosed `{`, stray `}`, unclosed comment); other parse messages differ from the old ones (`not a declaration: ...` is cut).
- Ruby 3.3 and other RuboCop versions not run. The shim was run on 4.0.7, 4.0.10 and 3.4.13 only.
- Directive problems (`Lint/DirectiveReason`) appear in the shim report under their cop name, a rule the old tool does not have.
- `--overlay` with a proposed `components.md` and proposed tokens is tested in the team's suite and once here; overlay of a file that replaces a real one is not.
- Not run against any project other than Founder Row and the test fixtures.

> **Superseded in part by `PHASE5.md`:** the shim is now `exe/design-system-check` of the gem (no `CSS_LINTER_LIB`, no copying into `bin/`), and the manifest check runs the gem's own `design-system-manifest` instead of the team's script.
