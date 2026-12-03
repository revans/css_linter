# S-D: the NodePattern examples promised in NODES.md section 3, run against hand-built trees of the planned shapes.
require_relative "helper"

class N < RuboCop::AST::Node
  # RuboCop's Node defines <type>_type? only for Ruby types; NodePattern calls them.
  TYPES = %i[stylesheet comment rule at_rule block decl error selector_list selector type_selector universal_selector class_selector id_selector attribute_selector
             pseudo_class pseudo_element nesting combinator value ident number dimension percentage hash_token string url function
             paren bracket curly delim].freeze
  TYPES.each { |t| define_method(:"#{t}_type?") { type == t } }
end

def n(type, *children) = N.new(type, children)
def sel(*parts) = n(:selector_list, n(:selector, *parts))
def v(*items) = n(:value, *items)

amp_joined = sel(n(:nesting), n(:type_selector, "__part"))              # &__part
amp_ok     = sel(n(:nesting), n(:pseudo_class, "hover", nil))  # &:hover
amp_dash   = sel(n(:nesting), n(:type_selector, "-x"))                  # &-x
amp_space  = sel(n(:nesting), n(:combinator, :descendant), n(:class_selector, "block__part"))  # & .block__part
plain      = sel(n(:class_selector, "a"))
decl_imp   = n(:decl, "color", v(n(:ident, "red")), :important)
decl_no    = n(:decl, "color", v(n(:ident, "red")), nil)
custom     = n(:decl, "--x", v(n(:function, "var", v(n(:ident, "--space-unit")))), nil)
hexdecl    = n(:decl, "color", v(n(:hash_token, "19262b", :unrestricted)), nil)
two_hex    = n(:decl, "border", v(n(:dimension, 1, "px"), n(:ident, "solid"), n(:hash_token, "fff", :id)), nil)
media      = n(:at_rule, "media", v(n(:paren, v(n(:ident, "width"), n(:delim, ">"), n(:delim, "="), n(:dimension, 48, "rem")))), n(:block))
media_bad  = n(:at_rule, "media", v(n(:paren, v(n(:ident, "width"), n(:delim, ">"), n(:delim, "="), n(:dimension, 50, "rem")))), n(:block))

class Cops
  extend RuboCop::AST::NodePattern::Macros
  def_node_matcher :important_name, "(decl $_ _ :important)"
  def_node_matcher :ampersand_joined?, "(selector_list <(selector ... (nesting) {(type_selector _) (ident _)} ...) ...>)"
  def_node_matcher :var_ref, "(function \"var\" (value (ident $_) ...))"
  def_node_matcher :has_hex?, "(decl _ (value ... (hash_token _ _) ...) _)"
  def_node_matcher :hex_values, "(hash_token $_ _)"
  def_node_matcher :breakpoint_ok?, "(at_rule \"media\" (value (paren (value (ident \"width\") (delim \">\") (delim \"=\") (dimension {48 64} \"rem\")))) _)"
  def_node_matcher :custom_decl?, "(decl #custom_property? ...)"
  def_node_matcher :class_selector_names, "(class_selector $_)"
  def custom_property?(name) = name.start_with?("--")
end
C = Cops.new

Spike.try("(decl $_ _ :important) captures the property name") { C.important_name(decl_imp) == "color" }
Spike.try("(decl $_ _ :important) does not match a plain declaration") { C.important_name(decl_no).nil? }

Spike.try("&__part: (selector ... (nesting) {(type_selector _) ...} ...) matches") { C.ampersand_joined?(amp_joined) }
Spike.try("&-x matches too") { C.ampersand_joined?(amp_dash) }
Spike.try("&:hover does NOT match") { !C.ampersand_joined?(amp_ok) }
Spike.try("& .block__part does NOT match (combinator between)") { !C.ampersand_joined?(amp_space) }
Spike.try("a selector with no & does NOT match") { !C.ampersand_joined?(plain) }

Spike.try("(function \"var\" (value (ident $_) ...)) captures the referenced token (string literal matches a String child)") do
  C.var_ref(custom.children[1].children[0]) == "--space-unit"
end
Spike.try("a hex colour is found inside a value with other items around it") { C.has_hex?(hexdecl) && C.has_hex?(two_hex) && !C.has_hex?(decl_no) }
Spike.try("(media with width >= 48rem) matches the allowed breakpoint") { C.breakpoint_ok?(media) }
Spike.try("(media with width >= 50rem) does NOT match, so the cop would report it") { !C.breakpoint_ok?(media_bad) }
Spike.try("a #predicate call (#custom_property?) works on a String child") { C.custom_decl?(custom) && !C.custom_decl?(decl_no) }
Spike.try("def_node_search finds every (class_selector $_) inside a selector list") do
  list = sel(n(:class_selector, "a"), n(:combinator, :child), n(:class_selector, "b"))
  RuboCop::AST::NodePattern.new("(class_selector $_)").then { |_| true } &&
    Class.new { extend RuboCop::AST::NodePattern::Macros; def_node_search :names, "(class_selector $_)" }.new.names(list).to_a == %w[a b]
end
Spike.try("each_descendant(:decl) reaches declarations through scalar children") do
  tree = n(:stylesheet, n(:rule, plain, n(:block, decl_imp, decl_no)))
  tree.each_descendant(:decl).map { |d| d.children.first } == %w[color color]
end
Spike.try("to_sexp prints the planned shape (used by the shape tests)") do
  s = decl_imp.to_sexp
  s.include?("decl") && s.include?("color") && s.include?(":important") ? s.gsub(/\s+/, " ") : (raise s)
end
# A name collision check: do our type names clash with methods RuboCop's Node already has?
clash = N::TYPES.select { |t| RuboCop::AST::Node.method_defined?(:"#{t}_type?") }
Spike.check("type names that RuboCop's Node already defines <type>_type? for (same meaning, harmless)", true, clash.inspect)
clash_methods = N::TYPES.select { |t| RuboCop::AST::Node.method_defined?(t) }
Spike.check("type names that collide with an existing Node METHOD (would shadow it if we added an accessor)", true, clash_methods.inspect)
Spike.finish
