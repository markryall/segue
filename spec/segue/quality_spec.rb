# frozen_string_literal: true

require "stringio"

RSpec.describe Segue::Quality, :sandboxed do
  around do |example|
    Dir.mktmpdir("segue-quality") { |dir| @dir = dir and example.run }
  end

  # In stereo, as a mono file at 128k has enough to spare to keep its treble.
  def encode(name, *arguments, from: nil)
    source = from ? ["-i", from] : ["-f", "lavfi", "-i", "anoisesrc=duration=5:color=pink:amplitude=0.4:seed=1"]
    File.join(@dir, name).tap { |file| system("ffmpeg", "-v", "error", "-y", *source, "-ac", "2", *arguments, file) }
  end

  def measure(file)
    described_class.measure(file, 5)
  end

  it "takes honest files at their word" do
    expect(measure(encode("a.flac"))).to include(codec: "flac", cliff: nil, kbps: 1411)
    expect(measure(encode("a.mp3", "-b:a", "320k"))).to include(codec: "mp3", bitrate: 320, kbps: 320)
    expect(measure(encode("b.mp3", "-b:a", "128k"))).to include(bitrate: 128, kbps: 128)
  end

  it "sees through a low bitrate encoded again at a higher one" do
    low = encode("low.mp3", "-b:a", "128k")

    expect(measure(encode("high.mp3", "-b:a", "320k", from: low))).to include(bitrate: 320, kbps: 128)
    expect(measure(encode("high.flac", from: low))).to include(codec: "flac", kbps: 128)
  end

  it "doesn't take a recording that fades out gently for a low bitrate" do
    old = encode("old.mp3", "-af", "lowpass=f=5000,lowpass=f=5000", "-b:a", "320k")

    expect(measure(old)).to include(kbps: 320)
  end

  it "has nothing to say of a file that isn't audio" do
    file = File.join(@dir, "x.mp3").tap { |path| File.write(path, "nope") }

    expect(measure(file)).to be_nil
  end

  it "names a quality" do
    expect([1411, 192, nil].map { |kbps| described_class.label(kbps) }).to eq(["lossless", "192k", nil])
  end

  describe Segue::QualityCommand do
    let(:library) { Segue::Library.new }
    let(:out) { StringIO.new }

    before { library.root = @dir }

    def index(key, mtime: 1)
      library.upsert(key: key, title: key, artist: "a", album: "b", albumartist: nil, length: 5, number: nil,
                     date: nil, size: 1, mtime: mtime, generation: 1)
    end

    it "measures each track once, until it changes" do
      encode("a.mp3", "-b:a", "192k")
      File.write(File.join(@dir, "bad.mp3"), "nope")
      %w[a.mp3 bad.mp3].each { |key| index(key) }
      described_class.new(library, out: out).run

      expect(library.quality(["a.mp3"])["a.mp3"]).to include(bitrate: 192, kbps: 192)
      expect(library.quality_counts).to include("192k to 255k" => 1, "unreadable" => 1)
      expect(library.unmeasured).to be_empty

      index("a.mp3", mtime: 2)
      expect(library.unmeasured.map { |track| track[:key] }).to eq(["a.mp3"])
    end

    it "leaves a track that isn't there for another run" do
      index("gone.mp3")
      described_class.new(library, out: out).run

      expect(library.unmeasured.length).to eq(1)
    end

    it "does nothing without the drive" do
      library.root = "/nowhere"
      described_class.new(library, out: out).run

      expect(out.string).to include("the collection isn't at /nowhere")
    end
  end
end
