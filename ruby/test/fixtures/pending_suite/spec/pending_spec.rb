# frozen_string_literal: true

RSpec.describe 'pending and skipped examples' do
  it 'passes' do
    expect(1 + 1).to be == 2
  end

  it 'is skipped from its body' do
    skip 'not now'
  end

  xit 'is skipped with xit' do
    expect(1 + 1).to be == 42
  end

  it 'is pending and fails as expected' do
    pending 'known bug'
    expect(1 + 1).to be == 42
  end
end
