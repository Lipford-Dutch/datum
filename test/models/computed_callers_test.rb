require "test_helper"
require "prism"

# These two plain Ruby classes have no framework callbacks. Check call
# names outside tests without trying to infer the receiver's type.
class ComputedCallersTest < ActiveSupport::TestCase
  test "the public methods on computed plans and sources have callers" do
    names = [ Computed::Plan, Computed::Sources ].flat_map { it.public_instance_methods(false) }.to_set
    Dir.glob("{app,lib}/**/*.{rb,erb}").each do |file|
      remove_calls(names, File.read(file), template: file.end_with?(".erb"))
      break if names.empty?
    end
    assert_empty names, "Check for dynamic callers before removing an unused method"
  end

  test "a symbol block and an ERB expression count as calls, a definition alone does not" do
    names = Set[:via_block, :via_view, :unused]
    remove_calls(names, "def unused = 1\nplans.map(&:via_block)")
    remove_calls(names, "<%= plan.via_view %>", template: true)
    assert_equal Set[:unused], names
  end

  private
    def remove_calls(names, source, template: false)
      source = ActionView::Template::Handlers::ERB.erb_implementation.new(source).src if template
      Prism.parse(source).value.breadth_first_search do |node|
        if node.is_a?(Prism::CallNode)
          names.delete(node.name)
        elsif node.is_a?(Prism::BlockArgumentNode) && node.expression.is_a?(Prism::SymbolNode)
          names.delete(node.expression.unescaped.to_sym)
        end
        names.empty?
      end
    end
end
