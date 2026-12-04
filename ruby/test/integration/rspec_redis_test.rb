# frozen_string_literal: true
require 'test_helper'
require 'timeout'

module Integration
  class RSpecRedisTest < Minitest::Test
    include OutputTestHelpers

    def setup
      @redis_url = ENV.fetch('REDIS_URL', 'redis://localhost:6379/0')
      @redis = Redis.new(url: @redis_url)
      @redis.flushdb
      @exe = File.expand_path('../../../exe/rspec-queue', __FILE__)

      @order_path = File.expand_path('../../fixtures/log/test_order.log', __FILE__)
      File.delete(@order_path) if File.exist?(@order_path)
    end

    def test_redis_runner
      out, err = capture_subprocess_io do
        system(
          { 'BUILDKITE' => '1', 'BUILDKITE_COMMIT' => 'aaaaaaaaaaaaa' },
          @exe,
          '--queue', @redis_url,
          '--seed', '123',
          '--build', '1',
          '--worker', '1',
          '--timeout', '1',
          '--max-requeues', '1',
          '--requeue-tolerance', '1',
          chdir: 'test/fixtures/',
        )
        assert_equal 0, $?.exitstatus
      end

      assert_empty err
      expected_output = strip_heredoc <<-EOS
        Worker electected as leader, pushing 3 tests to the queue.

        Finished pushing 3 tests to the queue in X.XXs.

        Randomized with seed 123
        ..*.

        Pending: (Failures listed here are expected and do not affect your suite's status)

          1) Object doesn't work on first try
             # The example failed, but another attempt will be done to rule out flakiness

             Failure/Error: expect(1 + 1).to be == 42

               expected: == 42
                    got:    2
             # ./spec/dummy_spec.rb:12:in `block (2 levels) in <top (required)>'
             # ./spec/dummy_spec.rb:7

        Finished in X.XXXXX seconds (files took X.XXXXX seconds to load)
        4 examples, 0 failures, 1 pending

        Randomized with seed 123

      EOS

      assert_equal expected_output, normalize(out)


      expected_test_order = [
        "./spec/dummy_spec.rb[1:1]\n",
        "./spec/dummy_spec.rb[1:3:1]\n",
        "./spec/dummy_spec.rb[1:2]\n",
        "./spec/dummy_spec.rb[1:2]\n",
      ]

      assert_equal expected_test_order, File.read(@order_path).lines
    end

    def test_redis_runner_retry
      out, err = capture_subprocess_io do
        system(
          { 'BUILDKITE' => '1', 'BUILDKITE_COMMIT' => 'aaaaaaaaaaaaa' },
          @exe,
          '--queue', @redis_url,
          '--seed', '123',
          '--build', '1',
          '--worker', '1',
          '--timeout', '1',
          '--max-requeues', '1',
          '--requeue-tolerance', '1',
          chdir: 'test/fixtures/',
        )
      end

      assert_empty err
      expected_output = strip_heredoc <<-EOS
        Worker electected as leader, pushing 3 tests to the queue.

        Finished pushing 3 tests to the queue in X.XXs.

        Randomized with seed 123
        ..*.

        Pending: (Failures listed here are expected and do not affect your suite's status)

          1) Object doesn't work on first try
             # The example failed, but another attempt will be done to rule out flakiness

             Failure/Error: expect(1 + 1).to be == 42

               expected: == 42
                    got:    2
             # ./spec/dummy_spec.rb:12:in `block (2 levels) in <top (required)>'
             # ./spec/dummy_spec.rb:7

        Finished in X.XXXXX seconds (files took X.XXXXX seconds to load)
        4 examples, 0 failures, 1 pending

        Randomized with seed 123

      EOS
      assert_equal expected_output, normalize(out)
      assert_equal 0, $?.exitstatus

      out, err = capture_subprocess_io do
        system(
          { 'BUILDKITE' => '1', 'BUILDKITE_COMMIT' => 'aaaaaaaaaaaaa' },
          @exe,
          '--queue', @redis_url,
          '--seed', '123',
          '--build', '1',
          '--worker', '1',
          '--timeout', '1',
          '--max-requeues', '1',
          '--requeue-tolerance', '1',
          chdir: 'test/fixtures/',
        )
      end

      assert_empty err
      expected_output = strip_heredoc <<-EOS
        Found 0 tests to retry, processing the main queue.

        Randomized with seed 123


        Finished in X.XXXXX seconds (files took X.XXXXX seconds to load)
        0 examples, 0 failures

        Randomized with seed 123

      EOS

      assert_equal expected_output, normalize(out)
      assert_equal 0, $?.exitstatus
    end

    def test_retry_report
      # Run first worker, failing all tests
      out, err = capture_subprocess_io do
        system(
          @exe,
          '--queue', @redis_url,
          '--seed', '123',
          '--build', '1',
          '--worker', '1',
          '--timeout', '1',
          chdir: 'test/fixtures/',
        )
      end

      assert_empty err
      expected_output = "3 examples, 1 failure"

      assert_match expected_output, normalize(out)
      assert_equal 1, $?.exitstatus

      # Run the reporter
      out, err = capture_subprocess_io do
        system(
          @exe,
          '--queue', @redis_url,
          '--build', '1',
          '--report',
          '--timeout', '5',
          '--result-wait-timeout', '60',
          chdir: 'test/fixtures/',
        )
      end

      assert_empty err
      expected_output = strip_heredoc <<-EOS
        Waiting for workers to complete
        1 error found

          Object doesn't work on first try
          Failure/Error: expect(1 + 1).to be == 42

            expected: == 42
                 got:    2
          # ./spec/dummy_spec.rb:12:in `block (2 levels) in <top (required)>'

        rspec ./spec/dummy_spec.rb:7 # Object doesn't work on first try
      EOS

      assert_equal expected_output, normalize(out)


      # Re-run the tests expecting a pass
      out, err = capture_subprocess_io do
        system(
          { 'RETRIED' => '1' },
          @exe,
          '--queue', @redis_url,
          '--seed', '123',
          '--build', '1',
          '--timeout', '1',
          '--worker', '1',
          chdir: 'test/fixtures/',
        )
      end

      expected_retry_output = strip_heredoc <<-EOS
        Retrying 1 failed tests.

        Randomized with seed 123
        .

        Finished in X.XXXXX seconds (files took X.XXXXX seconds to load)
        1 example, 0 failures

        Randomized with seed 123

      EOS

      assert_empty err
      assert_equal expected_retry_output, normalize(out)
      assert_equal 0, $?.exitstatus

       # Run the reporter
       out, err = capture_subprocess_io do
        system(
          @exe,
          '--queue', @redis_url,
          '--build', '1',
          '--report',
          '--timeout', '5',
          chdir: 'test/fixtures/',
        )
      end

      assert_empty err
      expected_report_output = strip_heredoc <<-EOS
        Waiting for workers to complete
        No errors found
      EOS

      assert_equal expected_report_output, normalize(out)
    end


    def test_before_suite_errors
      out, err = capture_subprocess_io do
        system(
          { 'BUILDKITE' => '1', 'BUILDKITE_COMMIT' => 'aaaaaaaaaaaaa' },
          @exe,
          '--queue', @redis_url,
          '--seed', '123',
          '--build', '1',
          '--worker', '1',
          '--timeout', '1',
          '--max-requeues', '1',
          '--requeue-tolerance', '1',
          chdir: 'test/fixtures/before_suite',
        )
      end

      assert_empty err
      expected_output = strip_heredoc <<-EOS
        Worker electected as leader, pushing 2 tests to the queue.

        Finished pushing 2 tests to the queue in X.XXs.

        Randomized with seed 123

        An error occurred in a `before(:suite)` hook.
        Failure/Error: raise "Whoops"

        RuntimeError:
          Whoops
        # ./spec/spec_helper.rb:5:in `block (2 levels) in <top (required)>'


        Finished in X.XXXXX seconds (files took X.XXXXX seconds to load)
        0 examples, 0 failures, 1 error occurred outside of examples

        Randomized with seed 123

      EOS

      assert_equal expected_output, normalize(out)
      assert_equal 0, $?.exitstatus
    end

    def test_watchdog_aborts_a_stuck_worker
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      _out, err = capture_subprocess_io do
        system(
          { 'BUILDKITE' => '1', 'BUILDKITE_COMMIT' => 'aaaaaaaaaaaaa' },
          @exe,
          '--queue', @redis_url,
          '--seed', '123',
          '--build', '1',
          '--worker', '1',
          '--timeout', '1',
          '--watchdog', '1',
          chdir: 'test/fixtures/watchdog',
        )
      end
      elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started

      assert_equal 43, $?.exitstatus
      assert_includes err, '[ci-queue watchdog] no activity for'
      assert_includes err, 'running ./spec/stuck_spec.rb[1:1]'
      assert_match(/stuck_spec\.rb:\d+/, err)
      assert_operator elapsed, :<, 20
    end

    def test_watchdog_survives_into_at_exit
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      _out, err = capture_subprocess_io do
        system(
          { 'BUILDKITE' => '1', 'BUILDKITE_COMMIT' => 'aaaaaaaaaaaaa' },
          @exe,
          '--queue', @redis_url,
          '--seed', '123',
          '--build', '1',
          '--worker', '1',
          '--timeout', '1',
          '--watchdog', '1',
          chdir: 'test/fixtures/watchdog_at_exit',
        )
      end
      elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started

      assert_equal 43, $?.exitstatus
      assert_includes err, 'exiting (at_exit hooks)'
      assert_operator elapsed, :<, 20
    end

    def test_report
      out, err = capture_subprocess_io do
        system(
          { 'BUILDKITE' => '1', 'BUILDKITE_COMMIT' => 'aaaaaaaaaaaaa' },
          @exe,
          '--queue', @redis_url,
          '--seed', '123',
          '--build', '1',
          '--worker', '1',
          '--timeout', '1',
          '--max-requeues', '0',
          '--requeue-tolerance', '0',
          chdir: 'test/fixtures/',
        )
        assert_equal 1, $?.exitstatus
      end

      assert_empty err
      expected_output = strip_heredoc <<-EOS
        Worker electected as leader, pushing 3 tests to the queue.

        Finished pushing 3 tests to the queue in X.XXs.

        Randomized with seed 123
        ..F

        Failures:

          1) Object doesn't work on first try
             Failure/Error: expect(1 + 1).to be == 42

               expected: == 42
                    got:    2
             # ./spec/dummy_spec.rb:12:in `block (2 levels) in <top (required)>'

        Finished in X.XXXXX seconds (files took X.XXXXX seconds to load)
        3 examples, 1 failure

        Failed examples:

        rspec ./spec/dummy_spec.rb:7 # Object doesn't work on first try

        Randomized with seed 123

      EOS

      assert_equal expected_output, normalize(out)

      out, err = capture_subprocess_io do
        system(
          { 'BUILDKITE' => '1', 'BUILDKITE_COMMIT' => 'aaaaaaaaaaaaa' },
          @exe,
          '--queue', @redis_url,
          '--build', '1',
          '--report',
          '--timeout', '5',
          chdir: 'test/fixtures/',
        )
      end

      assert_empty err
      expected_output = strip_heredoc <<-EOS
        --- Waiting for workers to complete
        +++ 1 error found

          Object doesn't work on first try
          Failure/Error: expect(1 + 1).to be == 42

            expected: == 42
                 got:    2
          # ./spec/dummy_spec.rb:12:in `block (2 levels) in <top (required)>'

        rspec ./spec/dummy_spec.rb:7 # Object doesn't work on first try
      EOS

      assert_equal expected_output, normalize(out)
    end

    def test_report_waits_for_a_failure_recorded_after_the_acknowledgement
      worker = Process.spawn(
        { 'BUILDKITE' => '1', 'BUILDKITE_COMMIT' => 'aaaaaaaaaaaaa', 'LATE_RESULT_DELAY' => '3' },
        @exe,
        '--queue', @redis_url,
        '--seed', '123',
        '--build', '1',
        '--worker', '1',
        '--timeout', '10',
        chdir: 'test/fixtures/late_result/',
        out: File::NULL,
        err: File::NULL,
      )

      # The worker acknowledges the example (emptying the queue) about 3s before it records
      # the failure; --report must not read the errors in between.
      Timeout.timeout(20) { sleep 0.05 until @redis.scard('build:1:processed') == 1 }
      assert_equal ['./spec/late_result_spec.rb[1:1]'], @redis.smembers('build:1:awaiting-results')
      assert_empty @redis.hkeys('build:1:error-reports')

      out, _err = capture_subprocess_io do
        system(
          { 'BUILDKITE' => '1', 'BUILDKITE_COMMIT' => 'aaaaaaaaaaaaa' },
          @exe,
          '--queue', @redis_url,
          '--build', '1',
          '--report',
          '--timeout', '20',
          chdir: 'test/fixtures/late_result/',
        )
        assert_equal 1, $?.exitstatus
      end

      assert_includes normalize(out), '1 error found'
      assert_empty @redis.smembers('build:1:awaiting-results')
    ensure
      Process.wait(worker) if worker
    end

    def test_report_fails_when_an_acknowledged_test_never_records_a_result
      # An exhausted queue (nothing queued or running) whose one test was acknowledged by a
      # worker that died before recording its result.
      @redis.set('build:1:master-status', 'finished')
      @redis.set('build:1:total', '1')
      @redis.sadd('build:1:awaiting-results', 'a_spec.rb[1:1]')

      out, _err = capture_subprocess_io do
        system(
          { 'BUILDKITE' => '1', 'BUILDKITE_COMMIT' => 'aaaaaaaaaaaaa' },
          @exe,
          '--queue', @redis_url,
          '--build', '1',
          '--report',
          '--timeout', '1',
          chdir: 'test/fixtures/',
        )
        assert_equal 1, $?.exitstatus
      end

      assert_includes normalize(out), '1 acknowledged tests never recorded a result'
      assert_includes out, "a_spec.rb[1:1]\n  acknowledged by worker unknown\n  no worker noted it"
    end

    def test_worker_and_report_say_which_acknowledged_result_was_never_recorded
      worker_out, _err = capture_subprocess_io do
        system(
          { 'BUILDKITE' => '1', 'BUILDKITE_COMMIT' => 'aaaaaaaaaaaaa' },
          @exe,
          '--queue', @redis_url,
          '--seed', '123',
          '--build', '1',
          '--worker', '3',
          '--timeout', '10',
          chdir: 'test/fixtures/unreported_result/',
        )
      end

      id = './spec/unreported_result_spec.rb[1:1]'
      assert_includes worker_out, "ci-queue: #{id} was acknowledged but its result was not recorded " \
        '(worker 3, status :passed, exception none, reported to RSpec 1x, 1x as this instance, wants_to_quit false)'
      assert_equal [id], @redis.smembers('build:1:awaiting-results')

      out, _err = capture_subprocess_io do
        system(
          { 'BUILDKITE' => '1', 'BUILDKITE_COMMIT' => 'aaaaaaaaaaaaa' },
          @exe,
          '--queue', @redis_url,
          '--build', '1',
          '--report',
          '--timeout', '1',
          '--result-wait-timeout', '1',
          chdir: 'test/fixtures/unreported_result/',
        )
        assert_equal 1, $?.exitstatus
      end

      output = normalize(out)
      assert_includes output, '1 acknowledged tests never recorded a result'
      assert_includes output, "#{id}\n  acknowledged by worker 3\n  that worker noted: worker 3, status :passed"
      assert_includes output, 'A rerun normally passes.'
    end

    def test_worker_does_not_note_a_result_recorded_from_a_copy_of_the_example
      worker_out, _err = capture_subprocess_io do
        system(
          { 'BUILDKITE' => '1', 'BUILDKITE_COMMIT' => 'aaaaaaaaaaaaa' },
          @exe,
          '--queue', @redis_url,
          '--seed', '123',
          '--build', '1',
          '--worker', '3',
          '--timeout', '10',
          chdir: 'test/fixtures/result_reported_elsewhere/',
        )
      end

      refute_includes worker_out, 'was acknowledged but its result was not recorded'
      assert_equal [], @redis.smembers('build:1:awaiting-results')
      assert_equal({}, @redis.hgetall('build:1:unreported-results'))
    end

    def test_world_wants_to_quit
      out, err = capture_subprocess_io do
        system(
          { 'EARLY_EXIT' => '1' },
          @exe,
          '--queue', @redis_url,
          '--seed', '123',
          '--build', '1',
          '--worker', '1',
          '--timeout', '1',
          chdir: 'test/fixtures/early_exit_suite',
        )
      end

      assert_empty err

      expected_output = strip_heredoc <<-EOS


      Finished in X.XXXXX seconds (files took X.XXXXX seconds to load)
      0 examples, 0 failures

      EOS
      assert_equal expected_output, normalize(out)

      assert_equal 1, $?.exitstatus


      out, err = capture_subprocess_io do
        system(
          @exe,
          '--queue', @redis_url,
          '--seed', '123',
          '--build', '1',
          '--worker', '2',
          '--timeout', '1',
          chdir: 'test/fixtures/early_exit_suite',
        )
      end

      assert_empty err
      expected_output = strip_heredoc <<-EOS
        Worker electected as leader, pushing 1 tests to the queue.

        Finished pushing 1 tests to the queue in X.XXs.

        Randomized with seed 123
        F

        Failures:

          1) Object should be executed
             Failure/Error: expect(1 + 1).to be == 4

               expected: == 4
                    got:    2
             # ./spec/dummy_spec.rb:6:in `block (2 levels) in <top (required)>'

        Finished in X.XXXXX seconds (files took X.XXXXX seconds to load)
        1 example, 1 failure

        Failed examples:

        rspec ./spec/dummy_spec.rb:5 # Object should be executed

        Randomized with seed 123

      EOS

      assert_equal expected_output, normalize(out)
      assert_equal 1, $?.exitstatus
    end

    private

    def normalize(output)
      strip_blank_lines(rewrite_paths(freeze_timing(decolorize_output(output))))
    end
  end
end
