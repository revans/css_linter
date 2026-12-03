# Phase 0 results

Run 2026-12-03. Scripts are in this folder; run them with `RUBY=/path/to/ruby ./run_all.sh`. Raw output is in `out/run-<version>.txt`.

| Ruby | rubocop | rubocop-ast | S-A formatters | S-B config | S-C offsets | S-D patterns |
|---|---|---|---|---|---|---|
| 4.0.7 (what Founder Row pins) | 1.92.2 | 1.51.0 | 26/26 | 17/17 | 15/15 | 17/17 |
| 4.0.10 | 1.92.2 | 1.51.0 | 26/26 | 17/17 | 15/15 | 17/17 |
| 3.4.13 (gems in a scratch dir) | 1.92.2 | 1.54.0 | 26/26 | 17/17 | 15/15 | 17/17 |

75 checks, 0 failures, on each. Two `INFO` lines differ by machine and are explained below. **Not tested: Ruby 3.3** (RuboCop is not installed for it here), **any `rubocop` other than 1.92.2**, **Windows or macOS**.

What a pass means: that thing worked in a small script on hand-built input. Nothing here parses real CSS yet; that is Phase 1.

---

## S-A: can RuboCop's formatters print CSS offenses? Yes, most of them.

Question from the plan: if they work, we get every output format for free.

**Works (offenses built with `RuboCop::Cop::Offense.new(severity, range, message, cop_name, :unsupported)` where `range` is a `Parser::Source::Range` on a CSS buffer):** `progress`, `simple`, `clang` (prints the CSS line and a caret), `emacs`, `json` (start and last line and column, length), `github` (`::error file=…,line=2,col=14::…`), `markdown`, `files`, `quiet`, `tap`, `worst offenders`, `html`, `sarif`, and `FormatterSet` with two formatters, one writing to a file. A custom formatter subclassing `RuboCop::Formatter::BaseFormatter` printed the one-line JSON contract the design team's agents read.

**Does not work for us:**

| Formatter | Why |
|---|---|
| `junit` | Produced 613 test cases: every RuboCop Ruby cop, none of ours. It reads `Cop::Registry.all`. Write our own if wanted. |
| `offenses` (offense count) | `NoMethodError`: it calls `Registry.global.find_by_cop_name(name).new`, and our cops are not in RuboCop's registry. Write our own if wanted. |

**Cosmetic:** the markdown formatter's heading is "RuboCop Inspection Report" and it fences CSS as `rb`.

**Rules we must follow to use them:**
1. The file name must be a path under the current directory (the worst-offenders formatter raised `different prefix` for a relative name that did not match the cwd).
2. The `simple` formatter prints the message only, not the cop name. Our commissioner must put `Style/Important: ` in the message, as RuboCop's `Cop::Base` does.
3. `column` is 0-based on the offense; formatters print it 1-based (`real_column`).

**Answer: yes.** Use RuboCop's formatters for `progress`, `simple`, `clang`, `emacs`, `json`, `github`, `sarif`, `files`, `quiet`, `tap`, `worst`; write our own `agent` formatter (the JSON last line). Skip `junit` and `offenses` until someone asks.

## S-B: can RuboCop's `ConfigLoader` read our `.css_linter.yml`? Yes, with four rules.

**Works:** `load_file` with `inherit_from`; per-cop keys survive the merge; a child's `Exclude` adds to the base's; `Enabled: false` is read; `inherit_mode: merge: [Words]` makes a child list *add to* the base list; `inherit_gem` pulls a YAML out of an installed gem (tested with a tiny fake gem so it works on any Ruby). **RuboCop's own default config is not mixed in** (no `Layout/LineLength` and so on appear), which is what we want.

**The four rules:**
1. **Set `RuboCop::ConfigLoader.ignore_unrecognized_cops = true` and validate cop names ourselves.** Without it, loading a file that inherits another raises `ValidationError: unrecognized cop or department Style/Important`, even with `check: false`, because our cops are not in RuboCop's registry. (Found on the first run: the plan's assumption that `check: false` was enough was wrong.)
2. **Paths.** RuboCop resolves `Include`/`Exclude` against the config file's folder only when its file name starts with `.rubocop`; otherwise against the current directory. A `.css_linter.yml` would resolve `legacy/**/*` against wherever you ran the command. Fix, tested: load with the cwd set to the config's folder and call `RuboCop::PathUtil.reset_pwd` before and after, which is process-global state (it memoizes `Dir.pwd`), so load the config once at startup, before any parallel work. Then `file_to_exclude?` is right even when called later from another directory.
3. **Arrays replace by default.** A project's `Words: [msg]` replaces the default list. The default config needs `inherit_mode: merge: [Words]` (and the same for other list keys) so a project adds to it, or the docs must say so.
4. **A config we ship in a gem must not declare `plugins:` or `require:`.** Inheriting from `rubocop-rails-omakase` (which Robert's apps do) activates `rubocop-rails`, which needs `activesupport`. On Ruby 4.0.7 that worked; on 4.0.10 it raised `Gem::MissingSpecError` (an uncaught `LoadError`) because `activesupport` is not installed for that Ruby here; on 3.4.13 the omakase gem is not installed. Also, a missing gem in `inherit_gem` raises `Gem::LoadError`. Wrap config loading in `rescue LoadError, RuboCop::ValidationError` and turn it into a clear message.

**Answer: yes.** Same YAML semantics as `.rubocop.yml`, which is what the team already knows. The price is a dependency on the full `rubocop` gem (about 200 ms to load against 92 ms for `rubocop-ast` alone, **ran**).

## S-C: byte offsets versus character offsets. Confirmed, with a design.

See `NODES.md` section 2 for the full write-up. In short: a byte offset used as a character offset points at `"mportant; "`, reports the wrong column and makes autocorrect produce `.b { margin: 0px !i}`. The fix is a **sparse `OffsetMap`** built from a binary copy of the text: 1 ms on a realistic file, exact at every character boundary (including inside runs of adjacent multibyte characters and a 4-byte emoji), and correct on all 8 real Founder Row stylesheets with multibyte characters.

**Found while doing it:** `MatchData#begin`, `String#index` and `StringScanner#charpos` are all O(n) per call on a multibyte string. My first sparse-map builder used `MatchData#begin` and ran for over a minute on a worst case. The parser must keep all offsets in bytes and convert only through the `OffsetMap`.

## S-D: do the planned node shapes and patterns work in `NodePattern`? Yes.

17 of 17: capture, negative cases, `&__part` / `&-x` match while `&:hover` and `& .x` do not, string-literal and integer-literal children, the `@media` breakpoint pattern with a union `{48 64}`, `#predicate` calls, `def_node_search`, `each_descendant`, and `to_sexp`.

**One design change from it:** `RuboCop::AST::Node` already has `type`, `class` and `hash` methods. Node types with those names were renamed (`class_selector`, `type_selector`, `hash_token`, and the rest of the selector family for consistency). `NODES.md` is updated.

---

## What I did not verify

- Ruby 3.3, other RuboCop versions, other operating systems.
- That `html` formatter output is sensible (it produced 15 KB; I did not open it).
- `Corrector` autocorrect on overlapping edits from two cops in one run.
- Whether the per-cop `Include`/`Exclude` globs match through RuboCop's own matcher: my check accepts either that matcher or a plain `File.fnmatch?` on the config's folder, so it shows the globs *can* be matched, not that RuboCop does it for us.
- Anything about the parser, performance of the whole linter, or the cross-file `Project` pass. Those are Phases 1 to 3.

## Decisions for Phase 0 (and which of them are mine, not yours)

| # | Decision | Status |
|---|---|---|
| 1 | Language: Ruby first | **Robert, 2026-12-03** |
| 2 | Standalone, erb_lint-shaped, not hosted inside `rubocop` | **My assumption**, supported by S-A to S-D. Veto if you want one `rubocop` command |
| 3 | Use RuboCop's `ConfigLoader` and formatters, under the rules above | follows from S-A and S-B |
| 4 | Gem name `css_linter` (module `CSSLinter`, command `css_linter`, `.css_linter.yml`) | **My pick.** RubyGems returned 404 (free) at 08:38 and again at 09:25 today; that does not reserve it |
| 5 | Minimum Ruby `>= 3.4`; depend on `rubocop ~> 1.92` | tested on 3.4.13, 4.0.7, 4.0.10 and rubocop 1.92.2 only; Ruby 3.3 and older RuboCop are untested, so the floor is where the evidence stops |
| 6 | Gem or vendored for the installer; keep the JSON last line and a `bin/design-system-check` shim; formatting out of scope; own parser | **assumed** (gem; yes; yes; out; own). Not decided by Robert. None of them blocks Phase 1 |
