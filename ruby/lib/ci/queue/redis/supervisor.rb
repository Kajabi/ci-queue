# frozen_string_literal: true

module CI
  module Queue
    module Redis
      class Supervisor < Base
        def master?
          false
        end

        def total
          wait_for_master(timeout: config.queue_init_timeout)
          redis.get(key('total')).to_i
        end

        def build
          @build ||= CI::Queue::Redis::BuildRecord.new(self, redis, config)
        end

        def wait_for_workers
          duration = measure do
            wait_for_master(timeout: config.queue_init_timeout)
          end

          yield if block_given?

          @time_left = config.report_timeout - duration.to_i
          @time_left_with_no_workers = config.inactive_workers_timeout
          until exhausted? || @time_left <= 0 || max_test_failed? || @time_left_with_no_workers <= 0
            @time_left -= 1
            sleep 1

            if active_workers?
              @time_left_with_no_workers = config.inactive_workers_timeout
            else
              @time_left_with_no_workers -= 1
            end

            yield if block_given?
          end

          exhausted?
        rescue CI::Queue::Redis::LostMaster
          false
        end

        attr_reader :time_left, :time_left_with_no_workers

        # The least time --report waits for in-flight results (capped at the report timeout), even
        # when wait_for_workers used up the report timeout, so a result recorded just after the
        # queue empties isn't reported as missing.
        MINIMUM_RESULT_WAIT = 30

        # How often the wait says what it's waiting for, so CI sees output.
        RESULT_WAIT_PROGRESS_INTERVAL = 30

        # A worker acknowledges a test before it records the result, so the queue can read as
        # exhausted while a result is still on its way. Waits until every acknowledged test has
        # recorded its result: within what's left of the report timeout, but at least
        # MINIMUM_RESULT_WAIT and at most config.result_wait_timeout (--result-wait-timeout). A
        # result normally lands within seconds of its acknowledgement; past the cap it's treated as
        # lost, since waiting out the rest of the report timeout only hides which tests they are
        # (and outlasts CI no-output limits). A wrapper that retries a test before recording its
        # result (such as Datadog's) needs a cap longer than its retries take. Yields (awaiting, seconds_left)
        # every progress_interval seconds while it waits. Returns the tests still awaiting a
        # result (empty when all were recorded).
        def wait_for_recorded_results(poll_interval: 0.1, progress_interval: RESULT_WAIT_PROGRESS_INTERVAL)
          floor = [MINIMUM_RESULT_WAIT, config.report_timeout].min
          time_left = [@time_left || config.report_timeout, floor].max
          time_left = [time_left, config.result_wait_timeout].min
          next_progress = progress_interval
          waited = 0
          loop do
            awaiting = build.awaiting_results
            return awaiting if awaiting.empty? || time_left <= 0

            if block_given? && waited >= next_progress
              yield awaiting, time_left
              next_progress += progress_interval
            end

            sleep poll_interval
            time_left -= poll_interval
            waited += poll_interval
          end
        end

        private

        def active_workers?
          # if there are running jobs we assume there are still agents active
          redis.zrangebyscore(key('running'), CI::Queue.time_now.to_f - config.timeout, "+inf", limit: [0,1]).count > 0
        end
      end
    end
  end
end
