# frozen_string_literal: true
require 'rspec/core'

# Mimics a wrapper such as datadog-ci's RSpec integration: the example's own
# finish goes to a null reporter, and the wrapper reports it once afterwards
# with `finish(reporter, acknowledge: false)`. Loaded before rspec/queue so it
# sits below RSpec::Queue::ExampleExtension, as it does in a real application.
module SecondFinish
  def run(*args)
    @skip_reporting = true
    super
    @skip_reporting = false
    finish(reporter, acknowledge: false)
  end

  def finish(reporter)
    return super unless @skip_reporting

    super(::RSpec::Core::NullReporter)
  end
end
RSpec::Core::Example.prepend(SecondFinish)
