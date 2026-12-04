# frozen_string_literal: true

# Records the acknowledged result but leaves this instance's awaiting flag set, the way a
# wrapper that reports a copy of the example would: Redis is cleared, the instance isn't.
module ReportResultOnACopy
  private

  def result_reported(example)
    return unless example.ci_queue_awaiting_result?

    build.record_result_reported(example.id)
  end
end
RSpec::Queue::BuildStatusRecorder.prepend(ReportResultOnACopy)

RSpec.describe "a result reported on a copy" do
  it "passes" do
    expect(1).to eq(1)
  end
end
