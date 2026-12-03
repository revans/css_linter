# Phase 5: the gem, and the design team's side

Run 2026-12-03, after Robert's decision: **css_linter is a gem; its executables live in `exe/` and are listed in the gemspec, so any system that installs the gem has the commands; it is self-contained; the skills stay with the design team, and are updated.**

## The gem (**ran**)

| | |
|---|---|
| `css_linter.gemspec`, `Gemfile`, `README.md` | Name `css_linter`, version 0.1.0, Ruby `>= 3.4`, depends on `rubocop >= 1.90, < 2` and `rubocop-ast >= 1.50, < 2`. Files: `lib/`, `config/`, `exe/`, `README.md` (53 files). |
| `exe/css_linter` | The native linter. |
| `exe/design-system-check` | The design team's check on css_linter's cops (Phase 4's shim, now a gem executable; no `CSS_LINTER_LIB` any more: it loads the gem it sits in). |
| `exe/design-system-manifest` | **New.** `lib/css_linter/manifest.rb` is the design team's `design-system-manifest` ported (same flags, wording and JSON line), because the check's manifest rule needed it and the gem must not depend on the team's `bin/`. The check calls it in-process. |

Checked: `gem build`, then `gem install --local` into an empty `GEM_HOME`, then ran `css_linter`, `design-system-check` and `design-system-manifest` from `$GEM_HOME/bin` on Founder Row from an unrelated directory (**ran**). Result `design-system-check`: 21,215 findings in 265 places, which is the old 21,214 plus the one stray `)` the old reader missed, with the real manifest check now running (it reports `application.css was not written by this tool`, as the old tool did).

Own suite: **302 runs, 0 failures, 11 skips** on Ruby 4.0.7, 4.0.10 and 3.4.13 (9 new in `test/framework/manifest_test.rb`).

## The design team's repo (`agentic-teams/teams/agentic-design-team`, **changes not committed**)

- `bin/design-system-check` and `bin/design-system-manifest` removed (`git rm`, staged).
- Skills `css-architecture`, `css-engineering`, `design-system-bootstrap`, `design-system-workflow`, `design-token-system`; agents `frontend-design`, `code-review-design`, `design-orchestrator`; `docs/design-system-tools.md`, `docs/installer.md`, `README.md`: the two commands are named without `bin/`; the gem is named as where they come from, with how to install it. `css-architecture` also gains the inline-exception rule (always with a reason), the rule-name versus cop-name note, and `--migrate-check-json`. `design-system-bootstrap` gains step 0, "make sure the gem is installed".
- `bin/design-system-init` finds `design-system-manifest` through RubyGems (or `CSS_LINTER_EXE`), and says "the css_linter gem is not installed" when it is missing (**ran** with an empty gem home).
- `test/design_system_tools_test.rb` uses the gem's executables (installed, or `CSS_LINTER_EXE=/path/css_linter/exe`).
- `VERSION` 0.9.0, a `CHANGELOG.md` entry, `manifest.yml` regenerated with `bin/team-manifest` (67 files, no `design-system-check` or `-manifest` in it).

**Tests (ran):** the team's `design_system_tools_test.rb`: **30 runs, 286 assertions, 0 failures**, once against the installed gem and once against the checkout; `design_research_tools_test.rb`: 11 runs, 0 failures.

## Things to decide or know

- **Authors, homepage and licence in the gemspec are not set.** I did not know them; `gem build` warns about the missing licence. The author is the placeholder "css_linter contributors".
- **The gem is not published and not in any project's Gemfile.** Founder Row and the other projects still have the old vendored `bin/design-system-check` until `/design-update` syncs 0.9.0 (which removes it) and the gem is installed there. Until then, an installed project running the new team files without the gem gets "the css_linter gem is not installed" from init, and no check.
- The team's principle "standard library only, no gems" no longer holds for these two tools: the gem needs RuboCop (about 0.9 s to load per call). I did not profile or reduce it.
- **Version bounds untested at the edges:** rubocop 1.90 to 1.92 and rubocop-ast 1.50 to 1.54 only; Ruby 3.3 not run (the gemspec says `>= 3.4`).
- The team's other installed tools (`design-system-contrast`, `-snapshot`, `design-slop-scan`...) are unchanged and still read `check.json`.
- `docs/design-concepts/experiments/**` contains old generated copies that mention `bin/design-system-check`; I left them, they are records.
- Nothing is committed in either repository, and `css_linter/` is still not a git repository.

## Native baseline flags (2026-12-03)

`css_linter --write-baseline | --ratchet | --overlay DIR | --baseline FILE` now exist, so the native command no longer says "above the baseline" against a baseline of zero.

- **Decision (mine, easy to change):** the native file is `.css_linter_baseline.json` next to the config, keyed by **cop name** (`Tokens/PlainValue`). The compat command keeps `check-baseline.json` and the old rule names. The two do not read each other's file.
- Counts are per cop and per file under the root, plus `Structure/LegacyRuleCount` (style rules in legacy files, only on a run without `--only`).
- A run's report and exit code come from the places above the baseline; other formats (`emacs`, `json`...) get only those places' offenses too.
- `--write-baseline` and `--ratchet` refuse a run with paths or `--only` (exit 2): the counts of the files it skipped would otherwise be zeroed. `--write-baseline` refuses to overwrite.
- `Overlay` is now one class shared with the compat command.
- **Ran:** Founder Row, native: write then re-run gives `nothing above the baseline (21214 counted, 0 lowerable)`, exit 0. 313 tests, 0 failures on Ruby 4.0.7, 4.0.10, 3.4.13; 11 new in `test/framework/native_baseline_test.rb`.
- **Not verified:** a baseline written by one version and read by another; Windows path separators in the baseline keys.
