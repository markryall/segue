# frozen_string_literal: true

require "stringio"

RSpec.describe Segue::CueCommand, :sandboxed do
  let(:library) { Segue::Library.new }
  let(:output) { StringIO.new }
  let(:id) { Segue::Ids.label(library.fetch([1]).first[:id]) }

  before do
    library.upsert(key: "a/roads.flac", title: "Roads", artist: "Portishead", album: "Dummy", albumartist: nil,
                   length: 305, number: "1", date: nil, size: 1, mtime: 1, generation: 1)
  end

  def run(*args)
    described_class.new(library, output: output).call(args)
    output.string
  end

  it "says a track with no cues plays from top to end" do
    expect(run(id)).to include("Roads").and(include("no cues"))
  end

  it "sets a cue by hand and shows it" do
    expect(run(id, "intro", "0:14.5")).to match(/intro\s+0:14\.5\s+manual/)
    expect(library.cues(["a/roads.flac"])).to eq("a/roads.flac" => { intro: 14.5 })
  end

  it "clears a hand-set cue" do
    run(id, "intro", "14")
    run(id, "intro", "off")

    expect(library.cues(["a/roads.flac"])).to eq({})
  end

  it "refuses a cue it has never heard of" do
    expect(run(id, "chorus", "14")).to include("cues are in, intro, next, outro, out")
  end

  it "refuses a time it cannot read" do
    expect(run(id, "intro", "soon")).to include("a time looks like")
  end

  it "refuses a time past the end of the track" do
    expect(run(id, "out", "6:00")).to include("only 5:05.0 long")
  end

  it "says so when there is no such track" do
    expect(run("zzz")).to include("no track has the id")
  end
end
