# frozen_string_literal: true

RSpec.describe Segue::NowPlaying do
  let(:now) { Time.new(2026, 12, 20, 21, 0, 0) }

  def text(state)
    described_class.lines(state, now).map(&:last).join
  end

  it "shows the clock, the status and the preferences" do
    state = { status: "Now Waiting", autoplay: true, crossfade: false, scrobble: false }

    expect(text(state)).to eq("21:00:00\nNow Waiting\n+autoplay -crossfade -scrobble\n")
  end

  it "shows the playing track and how long it has left" do
    track = { title: "Roads", artist: "Portishead", album: "Dummy", length: 305 }
    state = { status: "Now Playing", track: track, remaining: 61 }

    expect(text(state)).to include("Roads\nby Portishead\nfrom Dummy\n01:01 of 05:05 remaining\n")
  end

  it "leaves out a missing artist and album rather than a dangling by or from" do
    state = { status: "Now Playing", track: { title: "Roads", length: 305 }, remaining: 61 }

    expect(text(state)).not_to include("by ")
  end

  it "turns the countdown red in the last thirty seconds" do
    state = { status: "Now Playing", track: { title: "Roads", length: 305 }, remaining: 29 }

    expect(described_class.lines(state, now)).to include([9, "00:29"])
  end
end
