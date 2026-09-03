# frozen_string_literal: true

RSpec.describe Segue::Artwork, :sandboxed do
  around do |example|
    Dir.mktmpdir("segue-album") do |dir|
      @album = dir
      example.run
    end
  end

  def track(name = "track.mp3")
    { path: File.join(@album, name) }
  end

  def write(name, content = "not really audio")
    File.join(@album, name).tap { |path| File.write(path, content) }
  end

  it "has nothing to show for a file that is not there" do
    expect(described_class.for(path: File.join(@album, "gone.mp3"))).to be_nil
  end

  it "has nothing to show for a track with no art embedded or beside it" do
    write("track.mp3")

    expect(described_class.for(track)).to be_nil
  end

  it "leaves no empty file behind when ffmpeg finds no art" do
    write("track.mp3")
    described_class.for(track)

    expect(Dir.children(Segue::Paths.artwork)).to be_empty
  end

  it "falls back to art sitting beside the track" do
    write("track.mp3")
    cover = write("cover.jpg", "jpeg bytes")

    expect(described_class.for(track)).to eq(cover)
  end

  it "matches art beside the track whatever its case" do
    write("track.mp3")
    cover = write("Folder.PNG", "png bytes")

    expect(described_class.for(track)).to eq(cover)
  end

  it "prefers cover to the names further down mpv's list" do
    write("track.mp3")
    cover = write("cover.jpg")
    write("albumart.jpg")

    expect(described_class.for(track)).to eq(cover)
  end

  it "is not fooled by brackets in an album directory name" do
    bracketed = File.join(@album, "[2019] Album {deluxe}")
    FileUtils.mkdir_p bracketed
    File.write(File.join(bracketed, "track.mp3"), "not really audio")
    cover = File.join(bracketed, "cover.jpg").tap { |path| File.write(path, "jpeg bytes") }

    expect(described_class.for(path: File.join(bracketed, "track.mp3"))).to eq(cover)
  end

  it "hands back art it has already extracted without going near the file again" do
    write("track.mp3")
    cached = described_class.cache_path(File.join(@album, "track.mp3"))
    File.write(cached, "png bytes")

    expect(described_class.for(track)).to eq(cached)
  end

  it "keeps art for two tracks apart" do
    paths = ["one.mp3", "two.mp3"].map { |name| described_class.cache_path(File.join(@album, name)) }

    expect(paths.uniq.length).to eq(2)
  end
end
