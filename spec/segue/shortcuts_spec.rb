# frozen_string_literal: true

RSpec.describe "Segue.key_groups" do
  let(:described) { Segue.key_groups.flat_map(&:last).map(&:last) }

  it "covers every entry in KEYS so the help cannot drift" do
    expect(Segue::KEYS.values.map(&:to_s) - described).to be_empty
  end

  it "names every playlist action somewhere in the help" do
    labels = { up: "select", down: "select", move_up: "move", move_down: "move", remove: "remove" }

    expect(Segue::PLAYLIST_KEYS.values.map { |action| labels.fetch(action) } - described).to be_empty
  end

  it "names every mark" do
    expect(Segue::CUE_KEYS.values - described).to be_empty
  end

  it "spells the space bar out rather than showing a blank" do
    expect(Segue.key_groups.flat_map(&:last).map(&:first)).to all(satisfy { |key| !key.strip.empty? })
  end
end
