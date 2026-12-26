# frozen_string_literal: true

require "stringio"

RSpec.describe Segue::Covers, :sandboxed do
  subject(:covers) { described_class.new(library, out: out) }

  let(:out) { StringIO.new }
  let(:library) { Segue::Library.new }

  around do |example|
    Dir.mktmpdir("segue-collection") { |dir| @root = dir and example.run }
  end

  before { library.root = @root }

  def image(name, colour)
    File.join(@root, name).tap do |file|
      FileUtils.mkdir_p File.dirname(file)
      system("ffmpeg", "-v", "error", "-y", "-f", "lavfi", "-i", "color=c=#{colour}:s=800x800", "-frames:v", "1", file)
    end
  end

  def track(key, album:, art: nil, mtime: 1)
    file = File.join(@root, key)
    FileUtils.mkdir_p File.dirname(file)
    arguments = art ? ["-i", art, "-map", "0:a", "-map", "1:v", "-c:v", "copy", "-disposition:v", "attached_pic"] : []
    system("ffmpeg", "-v", "error", "-y", "-f", "lavfi", "-i", "sine=duration=0.2", *arguments, file)
    index(key, album: album, mtime: mtime)
  end

  def index(key, album:, mtime:)
    library.upsert(key: key, title: key, artist: "a", album: album, albumartist: nil, length: 1, number: nil,
                   date: nil, size: 1, mtime: mtime, generation: 1)
  end

  it "keeps one bounded jpeg for an album" do
    art = image("red.png", "red")
    track("x/1.mp3", album: "one", art: art)
    track("x/2.mp3", album: "one", art: art)
    covers.run

    file = File.join(@root, "out.jpg").tap { |path| File.binwrite(path, covers.image("x", "one")) }
    arguments = ["-v", "error", "-show_entries", "stream=codec_name,width,height", "-of", "csv=p=0", file]
    size = IO.popen(["ffprobe", *arguments], &:read).strip
    expect([covers.count, size]).to eq([1, "mjpeg,400,400"])
  end

  it "tells apart albums sharing a folder" do
    track("x/1.mp3", album: "one", art: image("red.png", "red"))
    track("x/2.mp3", album: "two", art: image("blue.png", "blue"))
    track("x/3.mp3", album: nil)
    covers.run

    expect(covers.count).to eq(2)
    expect(covers.image("x", "one")).not_to eq(covers.image("x", "two"))
  end

  it "uses art a later track has, or a cover beside them" do
    track("x/1.mp3", album: "one")
    track("x/2.mp3", album: "one", art: image("red.png", "red"))
    track("y/1.mp3", album: "two")
    image("y/cover.jpg", "blue")
    covers.run

    expect(out.string).to include("2 of 2 albums have a cover")
  end

  it "looks again only at albums that have changed or have no cover" do
    track("x/1.mp3", album: "one", art: image("red.png", "red"))
    track("y/1.mp3", album: "two")
    covers.run
    allow(described_class).to receive(:extract).and_return("new")
    covers.run

    expect(covers.image("x", "one")).not_to eq("new")
    expect(covers.image("y", "two")).to eq("new")

    index("x/1.mp3", album: "one", mtime: 2)
    covers.run
    expect(covers.image("x", "one")).to eq("new")
  end

  it "forgets albums that have gone" do
    track("x/1.mp3", album: "one", art: image("red.png", "red"))
    covers.run
    library.sweep(2)
    covers.run

    expect(covers.count).to eq(0)
  end

  it "does nothing without the drive" do
    track("x/1.mp3", album: "one", art: image("red.png", "red"))
    covers.run
    library.root = "/nowhere"
    covers.run

    expect(covers.count).to eq(1)
    expect(out.string).to include("the collection isn't at /nowhere")
  end
end
