# frozen_string_literal: true
require 'test_helper'

class CI::Queue::Redis::SupervisorTest < Minitest::Test
  include QueueHelper

  def setup
    @redis_url = ENV.fetch('REDIS_URL', 'redis://localhost:6379/0')
    @redis = ::Redis.new(url: @redis_url)
    @redis.flushdb
    @supervisor = supervisor
  end

  def test_wait_for_master_timeout
    assert_raises CI::Queue::Redis::LostMaster do
      @supervisor.wait_for_master(timeout: 0.2)
    end
  end

  def test_wait_for_master
    master_found = false
    thread = Thread.start do
      master_found = @supervisor.wait_for_master
    end
    thread.wakeup
    worker(1)
    thread.join
    assert_equal true, master_found
  end

  def test_wait_for_workers
    workers_done = false
    thread = Thread.start do
      workers_done = @supervisor.wait_for_workers
    end
    thread.wakeup
    poll(worker(1))
    thread.join
    assert_equal true, workers_done
  end

  def test_wait_for_recorded_results_waits_a_minimum_when_the_report_timeout_is_used_up
    @redis.sadd('build:42:awaiting-results', 'a_spec.rb[1:1]')
    @supervisor.instance_variable_set(:@time_left, 0)
    recorder = Thread.start do
      sleep 0.5
      @redis.srem('build:42:awaiting-results', 'a_spec.rb[1:1]')
    end

    assert_equal [], @supervisor.wait_for_recorded_results
    recorder.join
  end

  def test_wait_for_recorded_results_gives_up_after_the_report_timeout
    @redis.sadd('build:42:awaiting-results', 'a_spec.rb[1:1]')
    supervisor = supervisor(timeout: 0.3)

    assert_equal ['a_spec.rb[1:1]'], supervisor.wait_for_recorded_results
  end

  def test_wait_for_recorded_results_stops_at_the_maximum_wait
    @redis.sadd('build:42:awaiting-results', 'a_spec.rb[1:1]')
    @supervisor.instance_variable_set(:@time_left, 1000)
    sleeps = 0.0
    @supervisor.stub(:sleep, ->(seconds) { sleeps += seconds }) do
      assert_equal ['a_spec.rb[1:1]'], @supervisor.wait_for_recorded_results(poll_interval: 1)
    end

    assert_equal CI::Queue::Configuration::DEFAULT_RESULT_WAIT_TIMEOUT, sleeps
  end

  def test_wait_for_recorded_results_stops_at_the_configured_result_wait_timeout
    @redis.sadd('build:42:awaiting-results', 'a_spec.rb[1:1]')
    supervisor = supervisor(timeout: 1000, result_wait_timeout: 300)
    supervisor.instance_variable_set(:@time_left, 1000)
    sleeps = 0.0
    supervisor.stub(:sleep, ->(seconds) { sleeps += seconds }) do
      assert_equal ['a_spec.rb[1:1]'], supervisor.wait_for_recorded_results(poll_interval: 1)
    end

    assert_equal 300, sleeps
  end

  def test_wait_for_recorded_results_reports_progress_while_waiting
    @redis.sadd('build:42:awaiting-results', 'a_spec.rb[1:1]')
    @supervisor.instance_variable_set(:@time_left, 1000)
    progress = []
    @supervisor.stub(:sleep, ->(_seconds) {}) do
      @supervisor.wait_for_recorded_results(poll_interval: 1) do |awaiting, seconds_left|
        progress << [awaiting, seconds_left]
      end
    end

    expected_reports = CI::Queue::Configuration::DEFAULT_RESULT_WAIT_TIMEOUT /
      CI::Queue::Redis::Supervisor::RESULT_WAIT_PROGRESS_INTERVAL - 1
    assert_equal expected_reports, progress.size
    assert_equal [['a_spec.rb[1:1]'], 90], progress.first
  end

  def test_num_workers
    assert_equal 0, @supervisor.workers_count
    worker(1)
    assert_equal 1, @supervisor.workers_count
  end

  private

  def worker(id)
    CI::Queue::Redis.new(
      @redis_url,
      CI::Queue::Configuration.new(
        build_id: '42',
        worker_id: id.to_s,
        timeout: 0.2,
      ),
    ).populate(SharedQueueAssertions::TEST_LIST)
  end

  def supervisor(timeout: 30, queue_init_timeout: nil, result_wait_timeout: nil)
    CI::Queue::Redis::Supervisor.new(
      @redis_url,
      CI::Queue::Configuration.new(
        build_id: '42',
        timeout: timeout,
        queue_init_timeout: queue_init_timeout,
        result_wait_timeout: result_wait_timeout,
      ),
    )
  end
end
