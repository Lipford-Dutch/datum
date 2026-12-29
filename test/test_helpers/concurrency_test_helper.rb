module ConcurrencyTestHelper
  private
    def at_once(count)
      gate = Queue.new
      threads = count.times.map do |i|
        Thread.new do
          gate.pop
          Rails.application.executor.wrap { yield i }
        end
      end
      count.times { gate << :go }
      threads.map(&:value)
    end

    def restore_fixtures
      ActiveRecord::FixtureSet.reset_cache
      ActiveRecord::FixtureSet.create_fixtures(self.class.fixture_paths.first, %w[members pages])
    end
end
