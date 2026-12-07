# frozen_string_literal: true

RSpec.describe 'examples reported by a second finish' do
  it 'passes' do
    expect(1 + 1).to be == 2
  end

  it 'is skipped' do
    skip 'not now'
  end

  it 'fails on the first attempt only' do
    $second_finish_attempts = $second_finish_attempts.to_i + 1
    expect($second_finish_attempts).to be == 2
  end
end
