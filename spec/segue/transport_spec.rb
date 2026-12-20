# frozen_string_literal: true

RSpec.describe "Segue transport commands", :sandboxed do
  it "leaves a flag for the next player when no daemon is running" do
    Segue.skip

    expect(Segue::Preferences.new[:skip]).to be(true)
  end

  it "leaves no flag behind when a daemon took the command" do
    allow(Segue::Client).to receive(:command).with(:pause).and_return(true)
    Segue.pause

    expect(Segue::Preferences.new[:pause]).to be_falsey
  end
end
