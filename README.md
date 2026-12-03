# css_linter

A CSS linter on RuboCop's engine. It parses CSS into a `RuboCop::AST` tree, runs cops over it, and reuses RuboCop's config loader, node patterns, correctors and formatters. Its cops enforce a design system's structure: tokens instead of literals, one block per component file, section markers, BEM names, a manifest that loads everything in layer order.

```
gem install css_linter          # or: gem "css_linter" in a Gemfile, then bundle exec
```

## Executables

| Command | What it does |
|---|---|
| `css_linter [paths]` | The linter. Reads `.css_linter.yml`. Formats: `agent` (default; a report ending in one JSON line), RuboCop's `simple`, `json`, `github`, `sarif`... Exit 0 clean, 1 findings, 2 could not run. `--list-cops`, `--only COP,COP`, `--autocorrect`, `--migrate-check-json FILE`. |
| `design-system-check [--dir D] [--root R] [--overlay DIR] [--write-baseline \| --ratchet] [--all]` | The design team's check on these cops: findings counted per rule and per file against `check-baseline.json`, `check.json` for project settings, the report and the last JSON line the design skills expect. Exit 0 or 1. |
| `design-system-manifest [--check] [--force] [--load-all]` | Writes the one stylesheet that loads the design system: the layer order, then each file in its layer (`application.css` in a Rails app, `design_system/index.css` in plain HTML). |

## Configuration

`.css_linter.yml`, found upwards from the working directory:

```yaml
root: app/assets/stylesheets/design_system
legacy: ["walkthrough/*.css"]       # files held to plain values and !important only
unloaded: ["previews/*.css"]        # legacy files the manifest does not import
Naming/Abbreviation:
  AdditionalWords: [sidebr]
Style/Important:
  Enabled: false                    # but see below: a directive needs a reason
```

An inline directive needs a reason, or it does nothing and is itself reported:

```css
/* css_linter:disable-next-line Tokens/PlainValue -- gradient stop fixed by the brand */
```

`design-system-check` reads the older `design_system/check.json` (`legacy`, `unloaded`, `abbreviations`); `css_linter --migrate-check-json` prints the YAML equivalent.

## Cops

`Lint/Syntax`, `Style/Important`, `Tokens/PlainValue`, `Tokens/Section`, `Tokens/Undefined`, `Tokens/Declaration`, `Responsive/Breakpoint`, `Nesting/AmpersandJoined`, `Naming/Bem`, `Naming/Abbreviation`, `Naming/StateModifier`, `Naming/BlockMatchesFile`, `Structure/ManifestOnly`, `Structure/PageRoot`, `Structure/StylesheetName`, `Structure/HeaderComment`, `Structure/Sections`, `Structure/RuleOutsideSection`, `Structure/SectionContent`, `Structure/NoRestyle`, `Structure/ComponentIndex`, `Structure/LegacyFile`. `css_linter --list-cops` prints them with their state.

## Writing a cop

```ruby
class Style::NoUniversal < CSSLinter::Cop
  skip_kinds :legacy
  def on_universal_selector(node) = add_offense(node, message: "no `*`")
end
```

Callbacks are `on_<node type>`; `investigate` runs once per file. Node shapes: `NODES.md` in the source repository. Test with `expect_offense` / `expect_findings` from `test/test_helper.rb`.

## Development

`rake test` (Minitest). Runs on Ruby 3.4 and 4.0.
