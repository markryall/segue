# frozen_string_literal: true

RSpec.describe Segue::Source do
  let(:remote) { "http://localhost:8080" }
  let(:track) { { key: "aphex/xtal.flac", path: "/Volumes/music/aphex/xtal.flac" } }

  describe ".location" do
    it "plays from the file when nothing remote is configured" do
      expect(described_class.location(track, nil)).to eq("/Volumes/music/aphex/xtal.flac")
    end

    it "plays from the url when one is configured" do
      expect(described_class.location(track, remote)).to eq("http://localhost:8080/aphex/xtal.flac")
    end

    # queued from a path rather than found in the library, so there is no key
    # to hang off the url and nowhere else it could come from
    it "plays a track with no library key from where it sits" do
      expect(described_class.location({ path: "/tmp/demo.mp3" }, remote)).to eq("/tmp/demo.mp3")
    end

    it "does not double the separator when the url ends in one" do
      expect(described_class.location(track, "http://localhost:8080/")).to eq("http://localhost:8080/aphex/xtal.flac")
    end
  end

  describe ".escape" do
    it "escapes spaces" do
      expect(described_class.escape("The xx/01 Intro.mp3")).to eq("The%20xx/01%20Intro.mp3")
    end

    # a hash would start a fragment and a question mark a query, so either
    # would cut the url short of the track it names
    it "escapes the characters that would end the path early" do
      expect(described_class.escape("a#b?c&d.mp3")).to eq("a%23b%3Fc%26d.mp3")
    end

    it "keeps the separators between segments" do
      expect(described_class.escape("a/b/c.mp3")).to eq("a/b/c.mp3")
    end

    it "escapes characters outside ascii" do
      expect(described_class.escape("Björk.flac")).to eq("Bj%C3%B6rk.flac")
    end
  end

  describe ".local?" do
    it "knows a url from a path" do
      expect(described_class.local?("/Volumes/music/a.flac")).to be true
      expect(described_class.local?("http://localhost:8080/a.flac")).to be false
      expect(described_class.local?("https://example.com/a.flac")).to be false
    end
  end

  describe ".available?" do
    it "is whether the file is there when playing locally" do
      expect(described_class.available?({ path: __FILE__ }, nil)).to be true
      expect(described_class.available?({ path: "/nope/gone.mp3" }, nil)).to be false
    end

    # asking would cost a request per queued track, every time the queue is read
    it "takes a remote track on trust rather than asking for it" do
      expect(described_class.available?(track, remote)).to be true
    end
  end
end
