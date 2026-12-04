# frozen_string_literal: true
module CI
  module Queue
    module Redis
      class BuildRecord
        def initialize(queue, redis, config)
          @queue = queue
          @redis = redis
          @config = config
        end

        def progress
          @queue.progress
        end

        def queue_exhausted?
          @queue.exhausted?
        end

        def report_worker_error(error)
          redis.pipelined do |pipeline|
            pipeline.hset(key('worker-errors'), config.worker_id, error.message)
            pipeline.expire(key('worker-errors'), config.redis_ttl)
          end
        end

        def worker_errors
          redis.hgetall(key('worker-errors'))
        end

        def reset_worker_error
          redis.hdel(key('worker-errors'), config.worker_id)
        end

        def failed_tests
          redis.hkeys(key('error-reports'))
        end

        TOTAL_KEY = "___total___"
        def requeued_tests
          requeues = redis.hgetall(key('requeues-count'))
          requeues.delete(TOTAL_KEY)
          requeues
        end

        def pop_warnings
          warnings = redis.multi do |transaction|
            transaction.lrange(key('warnings'), 0, -1)
            transaction.del(key('warnings'))
          end.first

          warnings.map { |p| Marshal.load(p) }
        end

        def record_warning(type, attributes)
          redis.pipelined do |pipeline|
            pipeline.rpush(key('warnings'), Marshal.dump([type, attributes]))
            pipeline.expire(key('warnings'), config.redis_ttl)
          end
        end

        def record_error(id, payload, stats: nil)
          redis.pipelined do |pipeline|
            pipeline.hset(
              key('error-reports'),
              id.dup.force_encoding(Encoding::BINARY),
              payload.dup.force_encoding(Encoding::BINARY),
            )
            pipeline.expire(key('error-reports'), config.redis_ttl)
            record_stats(stats, pipeline: pipeline)
          end
          nil
        end

        def record_success(id, stats: nil, skip_flaky_record: false)
          error_reports_deleted_count, requeued_count, _ = redis.pipelined do |pipeline|
            pipeline.hdel(key('error-reports'), id.dup.force_encoding(Encoding::BINARY))
            pipeline.hget(key('requeues-count'), id.b)
            record_stats(stats, pipeline: pipeline)
          end
          record_flaky(id) if !skip_flaky_record && (error_reports_deleted_count.to_i > 0 || requeued_count.to_i > 0)
          nil
        end

        # Call after the test's result is recorded: a supervisor reads the results once this set
        # is empty (see Worker#acknowledge's await_result). The acknowledging worker is only needed
        # while the result is outstanding, so drop it too: the hash would otherwise hold every test
        # in the build until the TTL.
        def record_result_reported(id)
          redis.pipelined do |pipeline|
            pipeline.srem(key('awaiting-results'), id.b)
            pipeline.hdel(key('acknowledged-by'), id.b)
          end
          nil
        end

        def awaiting_results
          redis.smembers(key('awaiting-results'))
        end

        def awaiting_result?(id)
          redis.sismember(key('awaiting-results'), id.b)
        end

        # The worker that acknowledged each test, for tests acknowledged with await_result.
        def acknowledged_by(ids)
          return {} if ids.empty?

          ids.zip(redis.hmget(key('acknowledged-by'), *ids.map(&:b))).to_h
        end

        # A worker notes a test it acknowledged but whose result it didn't record, with what it
        # knows about why, so --report can show it next to the test.
        def record_unreported_result(id, detail)
          redis.pipelined do |pipeline|
            pipeline.hset(key('unreported-results'), id.b, detail.to_s.b)
            pipeline.expire(key('unreported-results'), config.redis_ttl)
          end
          nil
        end

        def unreported_results
          redis.hgetall(key('unreported-results'))
        end

        def record_flaky(id, stats: nil)
          redis.pipelined do |pipeline|
            pipeline.sadd?(
              key('flaky-reports'),
              id.b
            )
            pipeline.expire(key('flaky-reports'), config.redis_ttl)
          end
          nil
        end

        def max_test_failed?
          return false if config.max_test_failed.nil?

          @queue.test_failures >= config.max_test_failed
        end

        def error_reports
          redis.hgetall(key('error-reports'))
        end

        def flaky_reports
          redis.smembers(key('flaky-reports'))
        end

        def fetch_stats(stat_names)
          counts = redis.pipelined do |pipeline|
            stat_names.each { |c| pipeline.hvals(key(c)) }
          end
          sum_counts = counts.map do |values|
            values.map(&:to_f).inject(:+).to_f
          end
          stat_names.zip(sum_counts).to_h
        end

        def reset_stats(stat_names)
          redis.pipelined do |pipeline|
            stat_names.each do |stat_name|
              pipeline.hdel(key(stat_name), config.worker_id)
            end
          end
        end

        private

        attr_reader :config, :redis

        def record_stats(stats, pipeline: redis)
          return unless stats
          stats.each do |stat_name, stat_value|
            pipeline.hset(key(stat_name), config.worker_id, stat_value)
            pipeline.expire(key(stat_name), config.redis_ttl)
          end
        end

        def key(*args)
          ['build', config.build_id, *args].join(':')
        end
      end
    end
  end
end
