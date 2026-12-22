# frozen_string_literal: true

require "stringio"

RSpec.describe Segue::Analyser, :sandboxed do
  let(:library) { Segue::Library.new }
  let(:output) { StringIO.new }
  let(:root) { File.join(ENV.fetch("SEGUE_HOME"), "music").tap { |dir| FileUtils.mkdir_p(dir) } }

  def analyser
    described_class.new(library, out: output, workers: 2)
  end

  # A second of silence, then tone - so a listen finds a cue in at about 1s.
  def track(key, size: 1, mtime: 1)
    path = File.join(root, key)
    system("ffmpeg", "-v", "error", "-y", "-f", "lavfi", "-i", "anullsrc=r=44100:cl=mono:d=1",
           "-f", "lavfi", "-i", "sine=f=440:d=2:sample_rate=44100",
           "-filter_complex", "[0][1]concat=n=2:v=0:a=1", path)
    library.upsert(key: key, title: key, artist: nil, album: nil, albumartist: nil, length: 3,
                   number: nil, date: nil, size: size, mtime: mtime, generation: 1)
  end

  before { library.root = root }

  it "records the cues it hears as detected" do
    track("a.mp3")
    analyser.run

    expect(library.cue_sources("a.mp3")).to include(include(name: :cue_in, source: "detected"))
  end

  it "leaves alone tracks it has already listened to" do
    track("a.mp3")
    analyser.run

    expect(library.unanalysed(described_class::VERSION)).to be_empty
  end

  it "listens again to a file that has changed since" do
    track("a.mp3")
    analyser.run
    track("a.mp3", size: 2)

    expect(library.unanalysed(described_class::VERSION).map { |row| row[:key] }).to eq(["a.mp3"])
  end

  it "replaces what it found last time rather than adding to it" do
    track("a.mp3")
    library.set_cue("a.mp3", :outro, 2, source: "detected")
    analyser.run(library.fetch([1]))

    expect(library.cue_sources("a.mp3").map { |mark| mark[:name] }).not_to include(:outro)
  end

  it "never touches a mark set by hand" do
    track("a.mp3")
    library.set_cue("a.mp3", :cue_in, 0.5)
    analyser.run

    expect(library.cues(["a.mp3"])["a.mp3"][:cue_in]).to eq(0.5)
  end

  it "leaves a track whose file is missing for another run" do
    library.upsert(key: "gone.mp3", title: "gone", artist: nil, album: nil, albumartist: nil, length: 3,
                   number: nil, date: nil, size: 1, mtime: 1, generation: 1)
    analyser.run

    expect(output.string).to include("1 not found")
    expect(library.unanalysed(described_class::VERSION).length).to eq(1)
  end

  it "reads the local file even when playback comes from a remote collection" do
    track("a.mp3")
    Segue::Preferences.new[:remote] = "http://localhost:1"
    analyser.run

    expect(library.cue_sources("a.mp3")).not_to be_empty
  end

  it "does nothing when the collection is not where it was scanned" do
    track("a.mp3")
    library.root = File.join(root, "unplugged")
    analyser.run

    expect(output.string).to include("the collection isn't at")
    expect(library.unanalysed(described_class::VERSION).length).to eq(1)
  end

  it "says to scan first when nothing has been" do
    described_class.new(Segue::Library.new(File.join(ENV.fetch("SEGUE_HOME"), "empty.db")), out: output).run

    expect(output.string).to include("run segue scan first")
  end

  it "does not record a track whose file went away while it was being read" do
    track("a.mp3")
    allow(Segue::Analysis).to receive(:listen) do |path|
      FileUtils.rm(path)
      { levels: [], loudness: nil }
    end
    analyser.run

    expect(library.unanalysed(described_class::VERSION).length).to eq(1)
  end

  it "records a file ffmpeg cannot read, so it is not tried on every run" do
    track("a.mp3")
    File.write(File.join(root, "a.mp3"), "not audio")
    analyser.run

    expect(library.unanalysed(described_class::VERSION)).to be_empty
  end

  it "records how loud each track is" do
    track("a.mp3")
    analyser.run

    expect(library.loudness(["a.mp3"])["a.mp3"]).to include(lufs: be_between(-30, -10), peak: be_between(-20, -15))
  end

  it "forgets a loudness that a later listen could not measure" do
    track("a.mp3")
    analyser.run
    File.write(File.join(root, "a.mp3"), "not audio")
    analyser.run(library.fetch([1]))

    expect(library.loudness(["a.mp3"])).to be_empty
  end

  it "keeps going past a track that fails, and leaves it for another run" do
    track("a.mp3")
    track("b.mp3")
    allow(Segue::Analysis).to receive(:listen).and_call_original
    allow(Segue::Analysis).to receive(:listen).with(end_with("a.mp3")).and_raise(ArgumentError, "invalid byte sequence")
    analyser.run

    expect(output.string).to include("a.mp3: invalid byte sequence")

    expect(output.string).to include("1 failed")
    expect(library.unanalysed(described_class::VERSION).map { |row| row[:key] }).to eq(["a.mp3"])
  end

  it "says when there is nothing to do" do
    analyser.run

    expect(output.string).to include("nothing to analyse")
  end
end
