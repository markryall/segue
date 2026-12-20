# frozen_string_literal: true

RSpec.describe Segue::Library, :sandboxed do
  subject(:library) { described_class.new }

  def index(key, attributes = {})
    library.upsert({
      key: key, title: "xtal", artist: "aphex twin", album: "selected ambient works",
      albumartist: nil, length: 292, number: "1", date: "1992",
      size: 10, mtime: 20, generation: 1
    }.merge(attributes))
  end

  it "finds a track by any of its tags" do
    index("a.flac")

    expect(library.search("aphex").map { |track| track[:title] }).to eq(["xtal"])
    expect(library.search("ambient").map { |track| track[:title] }).to eq(["xtal"])
    expect(library.search("xtal").map { |track| track[:title] }).to eq(["xtal"])
  end

  it "requires every word to match" do
    index("a.flac")
    index("b.flac", title: "pulsewidth", artist: "someone else")

    expect(library.search("aphex xtal").length).to eq(1)
    expect(library.search("aphex pulsewidth")).to be_empty
  end

  it "matches on the start of a word so half a name is enough" do
    index("a.flac")

    expect(library.search("aph")).not_to be_empty
  end

  # fts5 reads punctuation as query syntax, so this would raise rather than
  # simply finding nothing
  it "searches for words with punctuation in them" do
    index("a.flac", title: "ok computer!")

    expect(library.search("ok computer!").length).to eq(1)
    expect(library.search("-")).to be_empty
  end

  it "resolves a key against the root" do
    library.root = "/Volumes/music"
    index("aphex/xtal.flac")

    expect(library.search("xtal").first[:path]).to eq("/Volumes/music/aphex/xtal.flac")
  end

  it "replaces the tags of a track that is indexed again" do
    index("a.flac")
    index("a.flac", title: "tha", artist: "aphex twin")

    expect(library.count).to eq(1)
    expect(library.search("xtal")).to be_empty
    expect(library.search("tha").length).to eq(1)
  end

  it "reports size and mtime for what it already holds" do
    index("a.flac", size: 100, mtime: 200)

    expect(library.fingerprints).to eq("a.flac" => [100, 200])
  end

  it "sweeps away tracks that were not seen by the latest scan" do
    index("gone.flac", generation: 1)
    index("here.flac", title: "pulsewidth", generation: 2)

    expect(library.sweep(2)).to eq(1)
    expect(library.count).to eq(1)
    expect(library.search("xtal")).to be_empty
    expect(library.search("pulsewidth").length).to eq(1)
  end

  describe "#fetch" do
    it "returns tracks in the order the ids were asked for" do
      index("a.flac", title: "one")
      index("b.flac", title: "two")
      index("c.flac", title: "three")

      expect(library.fetch([3, 1, 2]).map { |track| track[:title] }).to eq(%w[three one two])
    end

    it "repeats a track that was asked for twice" do
      index("a.flac", title: "one")

      expect(library.fetch([1, 1]).map { |track| track[:title] }).to eq(%w[one one])
    end

    # a range is a blunt thing to type, so ids in it that match nothing are
    # simply not there rather than an error
    it "leaves out ids that match no track" do
      index("a.flac", title: "one")

      expect(library.fetch([1, 999]).map { |track| track[:title] }).to eq(%w[one])
      expect(library.fetch([999])).to be_empty
      expect(library.fetch([])).to be_empty
    end
  end

  # an id that is on screen from an earlier search would otherwise queue a
  # different track than the one it was printed for
  it "does not hand a swept track's id to the next track indexed" do
    index("a.flac", generation: 1)
    index("gone.flac", generation: 1)
    library.touch("a.flac", 2)
    library.sweep(2)

    index("new.flac", generation: 2)

    expect(library.fetch([2])).to be_empty
    expect(library.fetch([3]).first[:key]).to eq("new.flac")
  end

  it "numbers each scan after the last, so two in the same second differ" do
    expect(library.next_generation).to eq(1)
    expect(library.next_generation).to eq(2)
    expect(described_class.new.next_generation).to eq(3)
  end

  it "leaves a track alone when only its scan marker moves" do
    index("a.flac")
    library.touch("a.flac", 99)

    expect(library.sweep(99)).to be_zero
    expect(library.search("xtal").length).to eq(1)
  end

  describe "cues" do
    it "keeps the marks for a track by its key" do
      library.set_cue("a.flac", :intro, 14.5)

      expect(library.cues(["a.flac", "b.flac"])).to eq("a.flac" => { intro: 14.5 })
    end

    it "prefers a mark set by hand over one that was detected" do
      library.set_cue("a.flac", :cue_out, 290, source: "detected")
      library.set_cue("a.flac", :cue_out, 280)

      expect(library.cues(["a.flac"])["a.flac"][:cue_out]).to eq(280)
    end

    it "falls back to the detected mark once the hand-set one is cleared" do
      library.set_cue("a.flac", :cue_out, 290, source: "detected")
      library.set_cue("a.flac", :cue_out, 280)
      library.clear_cue("a.flac", :cue_out)

      expect(library.cues(["a.flac"])["a.flac"][:cue_out]).to eq(290)
    end

    it "keeps cues through a rescan that sweeps and rewrites the tracks" do
      index("a.flac")
      library.set_cue("a.flac", :intro, 14)
      index("a.flac", generation: 2, title: "retitled")
      library.sweep(2)

      expect(library.cues(["a.flac"])).to eq("a.flac" => { intro: 14.0 })
    end
  end
end
