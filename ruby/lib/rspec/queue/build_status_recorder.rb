# frozen_string_literal: true
module RSpec
  module Queue
    class BuildStatusRecorder
      ::RSpec::Core::Formatters.register self, :example_passed, :example_failed, :example_pending

      class << self
        attr_accessor :build
      end

      def initialize(*)
      end

      def example_passed(notification)
        example = notification.example
        build.record_success(example.id)
        result_reported(example)
      end

      def example_failed(notification)
        example = notification.example
        build.record_error(example.id, [
          notification.fully_formatted(nil),
          colorized_rerun_command(example),
        ].join("\n"))
        result_reported(example)
      end

      def example_pending(notification)
        result_reported(notification.example)
      end

      private

      # After the result is recorded, so a supervisor waiting on the awaiting-results set reads it.
      def result_reported(example)
        return unless example.respond_to?(:ci_queue_awaiting_result?) && example.ci_queue_awaiting_result?

        build.record_result_reported(example.id)
        example.ci_queue_result_reported!
      end

      def colorized_rerun_command(example, colorizer=::RSpec::Core::Formatters::ConsoleCodes)
        colorizer.wrap("rspec #{example.location_rerun_argument}", RSpec.configuration.failure_color) + " " +
        colorizer.wrap("# #{example.full_description}",   RSpec.configuration.detail_color)
      end

      def build
        self.class.build
      end
    end
  end
end
