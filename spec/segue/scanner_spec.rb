# frozen_string_literal: true

require "stringio"

RSpec.describe Segue::Scanner, :sandboxed do
  subject(:scanner) { described_class.new(library, out: StringIO.new) }

  let(:library) { Segue::Library.new }
  let(:tagged) { [] }

  around do |example|
    Dir.mktmpdir("segue-music") do |dir|
      @root = dir
      example.run
    end
  end

  attr_reader :root

  # ffmpeg is the whole cost of a scan, so what the specs care about is which
  # files it was asked about rather than what it found in them.
  before do
    allow(Segue::Ffmpeg).to receive(:new) do |path|
      tagged << path
      instance_double(
        Segue::Ffmpeg,
        title: File.basename(path, ".*"), artist: "aphex twin", album: "ambient works",
        albumartist: nil, time: 292, track: "1", date: "1992"
      )
    end
  end

  def write(relative, contents: "audio")
    path = File.join(root, relative)
    FileUtils.mkdir_p File.dirname(path)
    File.write path, contents
    path
  end

  def keys
    library.search("aphex").map { |track| track[:key] }.sort
  end

  it "indexes every audio file under the root" do
    write "aphex/xtal.flac"
    write "aphex/tha.mp3"
    scanner.scan(root)

    expect(keys).to eq(["aphex/tha.mp3", "aphex/xtal.flac"])
  end

  it "leaves files that are not audio alone" do
    write "aphex/xtal.flac"
    write "aphex/cover.jpg"
    write "aphex/notes.txt"
    scanner.scan(root)

    expect(keys).to eq(["aphex/xtal.flac"])
  end

  # .Spotlight-V100 and friends are large and hold nothing worth playing
  it "does not descend into dotted directories" do
    write "aphex/xtal.flac"
    write ".Trashes/deleted.mp3"
    scanner.scan(root)

    expect(keys).to eq(["aphex/xtal.flac"])
  end

  # Taking every leading dot for a hidden one lost a whole discography
  it "indexes a directory whose name merely begins with dots" do
    write "...And You Will Know Us by the Trail of Dead/relative ways.mp3"
    scanner.scan(root)

    expect(keys).to eq(["...And You Will Know Us by the Trail of Dead/relative ways.mp3"])
  end

  it "still leaves a dotted file alone" do
    write "aphex/xtal.flac"
    write "aphex/._xtal.flac"
    scanner.scan(root)

    expect(keys).to eq(["aphex/xtal.flac"])
  end

  it "records the root so keys resolve back to files" do
    write "aphex/xtal.flac"
    scanner.scan(root)

    expect(library.search("xtal").first[:path]).to eq(File.join(root, "aphex/xtal.flac"))
  end

  it "does not read tags again for a file that has not changed" do
    write "aphex/xtal.flac"
    scanner.scan(root)
    tagged.clear

    scanner.scan(root)

    expect(tagged).to be_empty
    expect(keys).to eq(["aphex/xtal.flac"])
  end

  it "reads tags again when a file has been rewritten" do
    path = write "aphex/xtal.flac"
    scanner.scan(root)
    tagged.clear

    File.write path, "different audio"
    scanner.scan(root)

    expect(tagged).to eq([path])
  end

  it "reads tags again when only the modification time has moved" do
    path = write "aphex/xtal.flac"
    scanner.scan(root)
    tagged.clear

    File.utime(Time.now + 60, Time.now + 60, path)
    scanner.scan(root)

    expect(tagged).to eq([path])
  end

  it "drops tracks whose files have gone away" do
    write "aphex/xtal.flac"
    gone = write "aphex/tha.mp3"
    scanner.scan(root)

    FileUtils.rm_f gone
    scanner.scan(root)

    expect(keys).to eq(["aphex/xtal.flac"])
  end

  it "refuses a root that is not a directory" do
    expect { scanner.scan(write("aphex/xtal.flac")) }.to raise_error(ArgumentError)
  end

  it "scans the same place again when not told where" do
    scanner.scan(root)

    expect { scanner.scan }.not_to(change(library, :root))
  end

  it "says what to do when it has never been told where" do
    expect { scanner.scan }.to raise_error(ArgumentError, /say what to scan/)
  end
end
