require "test_helper"

# #98: the docs list every MCP tool, resource and prompt the server has,
# exactly as Mcp::Reference writes them from the server's own lists.
class McpReferenceTest < ActiveSupport::TestCase
  Mcp::Reference::FILES.each do |path|
    test "#{path} lists what the MCP server has (bin/rails docs:mcp writes it)" do
      written = Mcp::Reference.in(Rails.root.join(path).read)
      assert written, "#{path} has no MCP reference block"
      assert_equal Mcp::Reference.markdown, written, "#{path} differs from the server: run bin/rails docs:mcp"
    end
  end

  test "the reference names every tool, resource and prompt" do
    reference = Mcp::Reference.markdown
    Mcp::Tools::LIST.each { assert_includes reference, "| `#{it.name}` |" }
    Mcp::Resources.list.each { assert_includes reference, it["uri"] }
    Mcp::Resources.templates.each { assert_includes reference, it["uriTemplate"] }
    Mcp::Prompts.list.each { assert_includes reference, "| `#{it["name"]}` |" }
  end
end
