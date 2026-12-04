# frozen_string_literal: true
require 'test_helper'

class CI::Queue::StaticTest < Minitest::Test
  include SharedQueueAssertions

  def test_expired
    queue = CI::Queue.from_uri('list:foo:bar:plop%3Ffizz', config)
    assert queue.expired?

    queue.created_at = Time.now
    refute queue.expired?
  end

  def test_build_trusts_the_worker_flag_for_an_unreported_result
    build = build_queue.build
    assert build.awaiting_result?('ATest#test_foo')
    assert_nil build.record_unreported_result('ATest#test_foo', 'worker 1')
  end

  private

  def build_queue
    CI::Queue::Static.new(TEST_LIST.map(&:id), config)
  end

  def test_from_uri
    queue = CI::Queue.from_uri('list:foo:bar:plop%3Ffizz', config)
    assert_instance_of CI::Queue::Static, queue
    assert_equal %w(foo bar plop?fizz), queue.to_a
  end
end
