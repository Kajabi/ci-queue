# frozen_string_literal: true

# Records each failure some time after ci-queue acknowledged the example, the way a formatter
# that reports late (such as Datadog's retry wrapper) does. Registered before ci-queue's
# BuildStatusRecorder, so the failure reaches Redis only after this sleep.
class SlowToReportFormatter
  RSpec::Core::Formatters.register self, :example_failed

  def initialize(_output); end

  def example_failed(_notification)
    sleep Float(ENV.fetch('LATE_RESULT_DELAY', '3'))
  end
end

RSpec.configure { |config| config.add_formatter(SlowToReportFormatter) }

RSpec.describe "a failure recorded late" do
  it "fails" do
    expect(1).to eq(2)
  end
end
