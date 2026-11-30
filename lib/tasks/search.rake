namespace :search do
  desc "Build the search index again from every page (M13), to repair it"
  task rebuild: :environment do
    Search::Index.rebuild
    puts "The search index holds #{ActiveRecord::Base.connection.select_value("SELECT count(*) FROM search_index")} pages."
  end
end
