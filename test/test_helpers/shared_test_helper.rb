module SharedTestHelper
  private
    def with_env(values)
      saved = values.keys.to_h { [ it, ENV[it] ] }
      values.each { |name, value| ENV[name] = value }
      yield
    ensure
      saved.each { |name, value| ENV[name] = value }
    end

    def seconds
      started = Process.clock_gettime(Process::CLOCK_PROCESS_CPUTIME_ID)
      yield
      Process.clock_gettime(Process::CLOCK_PROCESS_CPUTIME_ID) - started
    end

    def start_log_capture
      @log = Rails.root.join("log/test.log")
      @log_start = File.size?(@log).to_i
    end

    # A rotated log starts over at byte zero.
    def log_since_setup
      start = File.size(@log) < @log_start ? 0 : @log_start
      File.binread(@log, nil, start)
    end
end

ActiveSupport.on_load(:active_support_test_case) { include SharedTestHelper }
