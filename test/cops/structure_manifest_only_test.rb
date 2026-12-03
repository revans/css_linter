# frozen_string_literal: true

require_relative "../test_helper"

class StructureManifestOnlyTest < Minitest::Test
  include CopTesting
  Cop = CSSLinter::Cops::Structure::ManifestOnly

  def test_layer_statement_block_and_import_are_reported_on_the_keyword
    expect_findings(Cop, "@layer base, components;\n@layer base { a { b: c } }\n@import url(\"x.css\");\n",
                    [["@layer", "@layer is written in the manifest only"], ["@layer", "@layer is written in the manifest only"],
                     ["@import", "@import is written in the manifest only"]])
  end

  def test_other_at_rules_are_fine
    expect_no_offenses(Cop, "@media (width >= 48rem) {}\n@keyframes s { from { a: b } }\n@font-face { font-family: X }\n")
  end

  def test_nested_layer_is_reported_too
    expect_findings(Cop, "@media (width >= 48rem) { @layer x { a { b: c } } }\n", [["@layer", "@layer is written in the manifest only"]])
  end

  def test_legacy_files_are_not_checked
    expect_no_offenses(Cop, "@import url(\"x.css\");\n", kind: :legacy)
  end
end
