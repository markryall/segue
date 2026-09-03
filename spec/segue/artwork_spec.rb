# frozen_string_literal: true

RSpec.describe Segue::Artwork, :sandboxed do
  around do |example|
    Dir.mktmpdir("segue-album") { |dir| @album = dir and example.run }
  end

  def path(name)
    File.join(@album, name)
  end

  # Real files rather than stand-ins, since finding art means running ffmpeg
  # over it - a fixture full of "not an image" would only prove ffmpeg says no.
  def image(name, directory: @album)
    File.join(directory, name).tap do |file|
      system("ffmpeg", "-v", "error", "-y", "-f", "lavfi", "-i", "color=c=red:s=16x16",
             "-frames:v", "1", file, out: File::NULL, err: File::NULL)
    end
  end

  def track(name = "track.mp3", art: nil)
    file = File.join(@album, name)
    arguments = art ? ["-i", art, "-map", "0:a", "-map", "1:v", "-c:v", "copy", "-disposition:v", "attached_pic"] : []
    system("ffmpeg", "-v", "error", "-y", "-f", "lavfi", "-i", "sine=duration=1", *arguments,
           "-id3v2_version", "3", file, out: File::NULL, err: File::NULL)
    { path: file }
  end

  describe ".for" do
    it "has nothing to show for a file that is not there" do
      expect(described_class.for(path: path("gone.mp3"))).to be_nil
    end

    it "has nothing to show for a track with no art embedded or beside it" do
      expect(described_class.for(track)).to be_nil
    end

    it "leaves no empty file behind when there is no art to find" do
      described_class.for(track)

      expect(Dir.children(Segue::Paths.artwork)).to be_empty
    end

    it "pulls art out of the track itself" do
      queued = track("track.mp3", art: image("embedded.jpg"))

      expect(described_class.for(queued)).to eq(described_class.cache_path(queued[:path]))
    end

    it "converts a cover sitting beside the track when the file has none" do
      image("cover.jpg")

      expect(described_class.for(track)).to eq(described_class.cache_path(path("track.mp3")))
    end

    it "caches art as a png whatever the cover started as" do
      image("cover.jpg")

      expect(File.binread(described_class.for(track), 8).b).to eq("\x89PNG\r\n\x1A\n".b)
    end

    # The track has no art of its own, so anything but the cached file coming
    # back would mean it had gone looking again.
    it "hands back art it has already extracted without going near the track again" do
      queued = track
      cached = described_class.cache_path(queued[:path])
      File.write(cached, "png bytes")

      expect(described_class.for(queued)).to eq(cached)
    end

    it "keeps art for two tracks apart" do
      paths = ["one.mp3", "two.mp3"].map { |name| described_class.cache_path(path(name)) }

      expect(paths.uniq.length).to eq(2)
    end
  end

  describe ".sibling" do
    it "finds nothing when the directory holds no cover" do
      expect(described_class.sibling(path("track.mp3"))).to be_nil
    end

    it "finds a cover beside the track" do
      cover = image("cover.jpg")

      expect(described_class.sibling(path("track.mp3"))).to eq(cover)
    end

    it "matches a cover whatever its case" do
      cover = image("Folder.PNG")

      expect(described_class.sibling(path("track.mp3"))).to eq(cover)
    end

    it "prefers cover to the names further down mpv's list" do
      cover = image("cover.jpg")
      image("albumart.jpg")

      expect(described_class.sibling(path("track.mp3"))).to eq(cover)
    end

    it "is not fooled by brackets in an album directory name" do
      bracketed = File.join(@album, "[2019] Album {deluxe}").tap { |dir| FileUtils.mkdir_p dir }
      cover = image("cover.jpg", directory: bracketed)

      expect(described_class.sibling(File.join(bracketed, "track.mp3"))).to eq(cover)
    end
  end
end
