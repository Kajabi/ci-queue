# frozen_string_literal: true

# Leaves the example's acknowledged result unrecorded, the way a wrapper that skips its final
# report would: ci-queue's BuildStatusRecorder never clears the awaiting-results entry.
module SkipResultReported
  private

  def result_reported(_example); end
end
RSpec::Queue::BuildStatusRecorder.prepend(SkipResultReported)

RSpec.describe "a result that is never recorded" do
  it "passes" do
    expect(1).to eq(1)
  end
end
