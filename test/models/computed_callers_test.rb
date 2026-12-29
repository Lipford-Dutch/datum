require "test_helper"
require "prism"

# These two plain Ruby classes have no framework callbacks. Check call
# names outside tests, allowing both explicit and implicit receivers.
class ComputedCallersTest < ActiveSupport::TestCase
  test "the public methods on computed plans and sources have callers" do
    names = [ Computed::Plan, Computed::Sources ].flat_map { it.public_instance_methods(false) }.to_set
    Dir.glob("{app,lib}/**/*.rb").each do |file|
      Prism.parse_file(file).value.breadth_first_search do |node|
        names.delete(node.name) if node.is_a?(Prism::CallNode)
        names.empty?
      end
      break if names.empty?
    end
    assert_empty names, "Check for dynamic callers before removing an unused method"
  end
end
