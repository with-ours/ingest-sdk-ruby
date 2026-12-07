# frozen_string_literal: true

# Formats `*.rbs` files in place: `ruby scripts/utils/rbs_format.rb [--] FILE...`
#
# The layout follows syntax_tree-rbs (https://github.com/ruby-syntax-tree/syntax_tree-rbs),
# which is archived. Parsing comes from `rbs` and layout from `prettier_print`.
#
# Portions copyright (c) 2022-present Kevin Newton, used under the MIT License:
#
# Permission is hereby granted, free of charge, to any person obtaining a copy
# of this software and associated documentation files (the "Software"), to deal
# in the Software without restriction, including without limitation the rights
# to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
# copies of the Software, and to permit persons to whom the Software is
# furnished to do so, subject to the following conditions:
#
# The above copyright notice and this permission notice shall be included in
# all copies or substantial portions of the Software.
#
# THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
# IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
# FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
# AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
# LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
# OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
# THE SOFTWARE.

require "prettier_print"
require "rbs"

module RBSFormat
  MAX_WIDTH = 80

  def self.format(source, maxwidth = MAX_WIDTH)
    _, _, declarations = RBS::Parser.parse_signature(source)
    q = Printer.new(source, [], maxwidth)
    Visitor.new(q).visit_root(declarations)
    q.flush
    q.output.join
  end

  # Tracks the source (for literals and annotations) and whether unions and
  # intersections must be parenthesized.
  class Printer < PrettierPrint
    attr_reader :source

    def initialize(source, *rest)
      super(*rest)
      @source = source
      @force_parens = false
    end

    def force_parens
      old = @force_parens
      @force_parens = true
      yield
    ensure
      @force_parens = old
    end

    def force_parens? = @force_parens
  end

  class Visitor
    D = RBS::AST::Declarations
    M = RBS::AST::Members
    T = RBS::Types

    VISITS = {
      RBS::TypeName => :visit_type_name,
      D::Class => :visit_class_declaration,
      D::Module => :visit_module_declaration,
      D::Interface => :visit_interface_declaration,
      D::Constant => :visit_constant_declaration,
      D::Global => :visit_global_declaration,
      D::TypeAlias => :visit_type_alias,
      D::ClassAlias => :visit_class_alias,
      D::ModuleAlias => :visit_module_alias,
      M::Alias => :visit_alias,
      M::AttrAccessor => :visit_attr_accessor_member,
      M::AttrReader => :visit_attr_reader_member,
      M::AttrWriter => :visit_attr_writer_member,
      M::ClassInstanceVariable => :visit_class_instance_variable_member,
      M::ClassVariable => :visit_class_variable_member,
      M::InstanceVariable => :visit_instance_variable_member,
      M::Extend => :visit_extend_member,
      M::Include => :visit_include_member,
      M::Prepend => :visit_prepend_member,
      M::MethodDefinition => :visit_method_definition_member,
      M::Private => :visit_private_member,
      M::Public => :visit_public_member,
      T::Alias => :visit_alias_type,
      T::Bases::Any => :visit_base_type,
      T::Bases::Bool => :visit_base_type,
      T::Bases::Bottom => :visit_base_type,
      T::Bases::Class => :visit_base_type,
      T::Bases::Instance => :visit_base_type,
      T::Bases::Nil => :visit_base_type,
      T::Bases::Self => :visit_base_type,
      T::Bases::Top => :visit_base_type,
      T::Bases::Void => :visit_base_type,
      T::ClassInstance => :visit_name_and_args,
      T::Interface => :visit_name_and_args,
      T::ClassSingleton => :visit_class_singleton_type,
      T::Function::Param => :visit_function_param_type,
      T::Intersection => :visit_intersection_type,
      T::Literal => :visit_literal_type,
      T::Optional => :visit_optional_type,
      T::Proc => :visit_proc_type,
      T::Record => :visit_record_type,
      T::Tuple => :visit_tuple_type,
      T::Union => :visit_union_type,
      T::Variable => :visit_variable_type
    }.freeze

    attr_reader :q

    def initialize(q)
      @q = q
    end

    def visit(node)
      return if node.nil?

      method = VISITS.fetch(node.class) do
        raise(ArgumentError, "rbs_format: unsupported #{node.class} at #{node.location}")
      end
      send(method, node)
    end

    def visit_root(declarations)
      separator = -> do
        q.breakable(force: true)
        q.breakable(force: true)
      end
      q.seplist(declarations, separator) { visit(_1) }
      q.breakable(force: true)
    end

    def visit_base_type(node) = q.text(node.to_s)

    def visit_type_name(node) = q.text(node.to_s)

    def visit_alias_type(node) = visit(node.name)

    def visit_variable_type(node) = q.text(node.name)

    def visit_private_member(_node) = q.text("private")

    def visit_public_member(_node) = q.text("public")

    def visit_name_and_args(node) = print_name_and_args(node)

    def visit_alias(node)
      print_comment(node)
      print_annotations(node)
      if node.kind == :singleton
        q.text("alias self.")
        q.text(node.new_name)
        q.text(" self.")
      else
        q.text("alias ")
        q.text(node.new_name)
        q.text(" ")
      end
      q.text(node.old_name)
    end

    def visit_attr_accessor_member(node) = print_attribute(:accessor, node)

    def visit_attr_reader_member(node) = print_attribute(:reader, node)

    def visit_attr_writer_member(node) = print_attribute(:writer, node)

    def visit_class_declaration(node)
      print_comment(node)
      print_annotations(node)
      q.group do
        q.text("class ")
        print_name_and_type_params(node)
        if node.super_class
          q.text(" < ")
          print_name_and_args(node.super_class)
        end
        q.indent { print_members(node) }
        q.breakable(force: true)
        q.text("end")
      end
    end

    def visit_module_declaration(node)
      print_comment(node)
      print_annotations(node)
      q.group do
        q.text("module ")
        print_name_and_type_params(node)
        if node.self_types.any?
          q.text(" : ")
          q.seplist(node.self_types, -> { q.text(", ") }) { print_name_and_args(_1) }
        end
        q.indent { print_members(node) }
        q.breakable(force: true)
        q.text("end")
      end
    end

    def visit_interface_declaration(node)
      print_comment(node)
      print_annotations(node)
      q.group do
        q.text("interface ")
        print_name_and_type_params(node)
        q.indent { print_members(node) }
        q.breakable(force: true)
        q.text("end")
      end
    end

    def visit_class_alias(node) = print_declaration_alias("class", node)

    def visit_module_alias(node) = print_declaration_alias("module", node)

    def visit_class_instance_variable_member(node)
      print_comment(node)
      q.group do
        q.text("self.")
        q.text(node.name)
        q.text(": ")
        visit(node.type)
      end
    end

    def visit_class_singleton_type(node)
      q.text("singleton(")
      visit(node.name)
      q.text(")")
    end

    def visit_constant_declaration(node)
      print_comment(node)
      q.group do
        visit(node.name)
        q.text(": ")
        visit(node.type)
      end
    end

    def visit_global_declaration(node) = print_variable(node)

    def visit_class_variable_member(node) = print_variable(node)

    def visit_instance_variable_member(node) = print_variable(node)

    def visit_extend_member(node) = print_mixin("extend", node)

    def visit_include_member(node) = print_mixin("include", node)

    def visit_prepend_member(node) = print_mixin("prepend", node)

    def visit_function_param_type(node)
      visit(node.type)
      return unless node.name

      q.text(" ")
      q.text(keyword_safe(node.name))
    end

    def visit_intersection_type(node)
      separator = -> do
        q.breakable
        q.text("& ")
      end
      q.text("(") if q.force_parens?
      q.group do
        q.force_parens { q.seplist(node.types, separator) { visit(_1) } }
      end
      q.text(")") if q.force_parens?
    end

    def visit_union_type(node)
      separator = -> do
        q.breakable
        q.text("| ")
      end
      q.text("(") if q.force_parens?
      q.group { q.seplist(node.types, separator) { visit(_1) } }
      q.text(")") if q.force_parens?
    end

    def visit_literal_type(node)
      unless node.literal.is_a?(String)
        q.text(node.literal.inspect)
        return
      end

      # Read the source: `String#inspect` would rewrite escape sequences.
      source = q.source[node.location.range]
      quote = source.include?("\\") ? source[0] : "\""
      source = normalize_quotes(source[1..-2], quote)
      q.text(quote)
      q.seplist(source.split(/\r?\n/), -> { q.breakable(force: true) }) { q.text(_1) }
      q.text(quote)
    end

    def visit_method_definition_member(node)
      print_comment(node)
      print_annotations(node)
      q.group do
        q.text("#{node.visibility} ") if node.visibility
        q.text("def ")
        case node.kind
        in :singleton then q.text("self.")
        in :singleton_instance then q.text("self?.")
        else nil
        end
        q.text(keyword_safe(node.name))
        q.text(":")

        if node.overloads.length == 1 && !node.overloading?
          q.text(" ")
          print_method_signature(node.overloads.first.method_type)
        else
          separator = -> do
            q.breakable
            q.text("| ")
          end
          q.group do
            q.indent do
              q.breakable
              q.seplist(node.overloads, separator) { print_method_signature(_1.method_type) }
              if node.overloading?
                separator.call
                q.text("...")
              end
            end
          end
        end
      end
    end

    def visit_optional_type(node)
      q.force_parens { visit(node.type) }
      q.text("?")
    end

    def visit_proc_type(node)
      q.group do
        q.text("(") if q.force_parens?
        q.text("^")
        print_method_signature(node)
        q.text(")") if q.force_parens?
      end
    end

    def visit_record_type(node)
      separator = -> do
        q.text(",")
        q.breakable
      end
      q.group do
        q.text("{")
        q.indent do
          q.breakable
          q.seplist(node.all_fields, separator, :each_pair) do |key, (type, required)|
            q.text("?") unless required
            if key.is_a?(Symbol) && key.match?(/\A[A-Za-z_][A-Za-z_]*\z/)
              q.text("#{key}: ")
            else
              q.text("#{key.inspect} => ")
            end
            visit(type)
          end
        end
        q.breakable
        q.text("}")
      end
    end

    def visit_tuple_type(node)
      # An empty tuple keeps its space so the parser doesn't read `[]`.
      if node.types.empty?
        q.text("[ ]")
        return
      end

      q.group do
        q.text("[")
        q.seplist(node.types, -> { q.text(", ") }) { visit(_1) }
        q.text("]")
      end
    end

    def visit_type_alias(node)
      print_comment(node)
      print_annotations(node)
      q.group do
        q.text("type ")
        visit(node.name)
        q.text(" =")
        q.group do
          q.indent do
            q.breakable
            visit(node.type)
          end
        end
      end
    end

    private

    def keyword_safe(name) = RBS::Parser::KEYWORDS.include?(name.to_s) ? "`#{name}`" : name.to_s

    # Escapes or unescapes quotes so `content` can be enclosed by `enclosing`.
    def normalize_quotes(content, enclosing)
      return content if enclosing != "\"" && enclosing != "'"

      content.gsub(/\\([\s\S])|(['"])/) do
        _match, escaped, quote = Regexp.last_match.to_a
        if quote == enclosing
          "\\#{quote}"
        elsif quote
          quote
        else
          "\\#{escaped}"
        end
      end
    end

    def print_declaration_alias(keyword, node)
      print_comment(node)
      print_annotations(node)
      q.text("#{keyword} ")
      visit(node.new_name)
      q.text(" = ")
      visit(node.old_name)
    end

    def print_variable(node)
      print_comment(node)
      q.group do
        q.text(node.name)
        q.text(": ")
        visit(node.type)
      end
    end

    def print_mixin(keyword, node)
      print_comment(node)
      print_annotations(node)
      q.group do
        q.text("#{keyword} ")
        print_name_and_args(node)
      end
    end

    def print_annotations(node)
      annotations = node.annotations
      return if annotations.empty?

      q.seplist(annotations, -> { q.breakable(force: true) }) do |annotation|
        if annotation.string.match?(/[{}]/)
          # Braces would need escaping; keep the source text instead.
          q.text(q.source[annotation.location.range])
        else
          q.text("%a{")
          q.text(annotation.string)
          q.text("}")
        end
      end
      q.breakable(force: true)
    end

    def print_attribute(type, node)
      print_comment(node)
      print_annotations(node)
      q.group do
        q.text("#{node.visibility} ") if node.visibility
        q.text("attr_#{type} ")
        q.text("self.") if node.kind == :singleton
        q.text(node.name)
        if node.ivar_name == false
          q.text("()")
        elsif node.ivar_name
          q.text("(")
          q.text(node.ivar_name)
          q.text(")")
        end
        q.text(": ")
        visit(node.type)
      end
    end

    def print_comment(node)
      comment = node.comment
      return unless comment

      q.seplist(comment.string.split(/\r?\n/), -> { q.breakable(force: true) }) { q.text("# #{_1}") }
      q.breakable(force: true)
    end

    # Keeps a single blank line wherever the source separated two members.
    def print_members(node)
      last_line = nil
      node.members.each do |member|
        q.breakable(force: true)
        q.breakable(force: true) if last_line && member.location.start_line - last_line >= 2
        visit(member)
        last_line = member.location.end_line
      end
    end

    def print_method_signature(node)
      q.group do
        if node.respond_to?(:type_params) && node.type_params.any?
          q.text("[")
          q.seplist(node.type_params, -> { q.text(", ") }) { q.text(_1.name) }
          q.text("] ")
        end

        params = function_params(node.type)
        if params.any?
          q.text("(")
          q.indent do
            q.breakable("")
            q.seplist(params, &:call)
          end
          q.breakable("")
          q.text(") ")
        end

        if node.respond_to?(:block) && node.block
          q.text("?") unless node.block.required
          q.text("{")
          q.indent do
            q.breakable
            print_method_signature(node.block)
          end
          q.breakable
          q.text("} ")
        end

        q.text("-> ")
        q.force_parens { visit(node.type.return_type) }
      end
    end

    def function_params(fn)
      unless fn.is_a?(T::Function)
        raise(ArgumentError, "rbs_format: unsupported #{fn.class} at #{fn.location}")
      end

      params = []
      fn.required_positionals.each { |param| params << -> { visit(param) } }
      fn.optional_positionals.each do |param|
        params << -> do
          q.text("?")
          visit(param)
        end
      end
      if fn.rest_positionals
        params << -> do
          q.text("*")
          visit(fn.rest_positionals)
        end
      end
      fn.trailing_positionals.each { |param| params << -> { visit(param) } }
      fn.required_keywords.each do |name, param|
        params << -> do
          q.text("#{name}: ")
          visit(param)
        end
      end
      fn.optional_keywords.each do |name, param|
        params << -> do
          q.text("?#{name}: ")
          visit(param)
        end
      end
      if fn.rest_keywords
        params << -> do
          q.text("**")
          visit(fn.rest_keywords)
        end
      end
      params
    end

    def print_name_and_args(node)
      q.group do
        visit(node.name)
        if node.args.any?
          q.text("[")
          q.seplist(node.args, -> { q.text(", ") }) { visit(_1) }
          q.text("]")
        end
      end
    end

    def print_name_and_type_params(node)
      visit(node.name)
      return if node.type_params.empty?

      q.text("[")
      q.seplist(node.type_params, -> { q.text(", ") }) do |param|
        parts = []
        parts << "unchecked" if param.unchecked?
        case param.variance
        in :covariant then parts << "out"
        in :contravariant then parts << "in"
        else nil
        end
        parts << param.name
        q.text(parts.join(" "))
        if param.upper_bound
          q.text(" < ")
          visit(param.upper_bound)
        end
      end
      q.text("]")
    end
  end
end

if $PROGRAM_NAME == __FILE__
  ARGV.shift if ARGV.first == "--"
  ARGV.each do |path|
    source = File.read(path)
    formatted = RBSFormat.format(source)
    File.write(path, formatted) unless formatted == source
  rescue StandardError
    warn(path)
    raise
  end
end
