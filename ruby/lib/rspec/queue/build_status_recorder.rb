# frozen_string_literal: true
require 'rspec/queue/failure_formatter'
require 'rspec/queue/error_report'

module RSpec
  module Queue
    class BuildStatusRecorder
      ::RSpec::Core::Formatters.register self, :example_passed, :example_failed, :example_pending

      class << self
        attr_accessor :build
        attr_accessor :failure_formatter
      end
      self.failure_formatter = FailureFormatter

      def initialize(*)
      end

      def example_passed(notification)
        example = notification.example
        entry = CI::Queue::QueueEntry.format(example.id, example.file_path)
        build.record_success(entry)
      end

      # A skipped or pending example finishes through example_pending, not
      # example_passed. Without this it is never acknowledged: it stays in
      # `running`, and reserve_lost hands it out again after every timeout, so the
      # queue is never exhausted. A requeued example is also reported as pending
      # (see ExampleExtension#mark_as_requeued!), and that one must stay
      # unacknowledged so the next attempt can record its result.
      def example_pending(notification)
        example = notification.example
        return if example.metadata[:ci_queue_requeued]

        entry = CI::Queue::QueueEntry.format(example.id, example.file_path)
        build.record_success(entry)
      end

      def example_failed(notification)
        example = notification.example
        entry = CI::Queue::QueueEntry.format(example.id, example.file_path)
        build.record_error(entry, dump(notification))
      end

      private

      def dump(notification)
        ErrorReport.new(self.class.failure_formatter.new(notification).to_h).dump
      end

      def build
        self.class.build
      end
    end
  end
end
