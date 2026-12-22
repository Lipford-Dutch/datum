namespace :docs do
  desc "Write the MCP server's tools, resources and prompts into the docs (#98)"
  task mcp: :environment do
    Mcp::Reference::FILES.each do |path|
      file = Rails.root.join(path)
      file.write(Mcp::Reference.written(file.read))
      puts "Wrote the MCP reference into #{path}."
    end
  end
end
