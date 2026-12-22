# frozen_string_literal: true

RSpec.describe Segue::NowPlaying do
  let(:now) { Time.new(2026, 12, 20, 21, 0, 0) }

  def text(state)
    described_class.lines(state, now).map(&:last).join
  end

  it "shows the clock, the status and the preferences" do
    state = { status: "Now Waiting", autoplay: true, crossfade: false, scrobble: false }

    expect(text(state)).to eq("21:00:00\nNow Waiting\n+autoplay -crossfade -loudness -scrobble\n")
  end

  it "shows what evening out is doing to the playing track beside it" do
    state = { status: "Now Playing", track: { title: "Roads", length: 305 }, remaining: 61, loudness: true,
              gain: -6.5 }

    expect(text(state)).to include("+loudness -6.5dB")
  end

  it "shows no gain with evening out off, or for a track not measured" do
    track = { title: "Roads", length: 305 }

    expect(text({ track: track, loudness: false, gain: -6.5 })).to include("-loudness -scrobble")
    expect(text({ track: track, loudness: true, gain: 0.0 })).to include("+loudness -scrobble")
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

  it "shows the length between the cues rather than the whole file" do
    state = { status: "Now Playing", track: { title: "Roads", length: 305 }, remaining: 61, length: 290 }

    expect(text(state)).to include("01:01 of 04:50 remaining")
  end

  it "counts down to the intro and the outro" do
    state = { status: "Now Playing", track: { title: "Roads", length: 305 }, remaining: 61, intro: 8, outro: 40 }

    expect(text(state)).to include("intro 00:08  outro 00:40\n")
  end

  it "leaves the countdowns out once their marks have passed" do
    state = { status: "Now Playing", track: { title: "Roads", length: 305 }, remaining: 61 }

    expect(text(state)).not_to include("intro")
    expect(text(state)).not_to include("outro")
  end

  it "shows where the playing track's marks are, in the order they come" do
    state = { status: "Now Playing", track: { title: "Roads", length: 305 }, remaining: 61,
              marks: { cue_out: 300.0, intro: 14.5, cue_in: 1.2 } }

    expect(text(state)).to include("in 0:01.2  intro 0:14.5  out 5:00.0\n")
  end

  it "says so beside the status when the music is ducked" do
    text = described_class.lines({ status: "Now Playing", ducked: true }, Time.now).map(&:last).join

    expect(text).to include("Now Playing  ▼ ducked")
  end
end
