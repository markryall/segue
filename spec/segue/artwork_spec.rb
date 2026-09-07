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
  def image(name, directory: @album, size: "16x16")
    File.join(directory, name).tap do |file|
      system("ffmpeg", "-v", "error", "-y", "-f", "lavfi", "-i", "color=c=red:s=#{size}",
             "-frames:v", "1", file, out: File::NULL, err: File::NULL)
    end
  end

  # Random bytes rather than a flat colour, because a png of one colour stays
  # small however large its dimensions - and what is wanted here is a file over
  # MAX_BYTES, which is the only thing that marks art as needing replacing.
  def noise(file, size: "1600x1600")
    system("ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", size,
           "-i", "/dev/urandom", "-frames:v", "1", file, out: File::NULL, err: File::NULL)
    file
  end

  def dimensions(file)
    arguments = ["-v", "error", "-select_streams", "v:0", "-show_entries", "stream=width,height"]
    IO.popen(["ffprobe", *arguments, "-of", "csv=p=0", file], &:read).strip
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

    # A gatefold scan runs to thousands of pixels and tens of megabytes, none
    # of which a panel a few hundred pixels wide has any use for.
    it "brings art larger than anything it is drawn on down to size" do
      queued = track("track.mp3", art: image("embedded.jpg", size: "1200x1200"))

      expect(dimensions(described_class.for(queued))).to eq("600,600")
    end

    it "leaves the shape of art it brings down alone" do
      queued = track("track.mp3", art: image("embedded.jpg", size: "1200x600"))

      expect(dimensions(described_class.for(queued))).to eq("600,300")
    end

    it "does not stretch art that is already smaller" do
      queued = track("track.mp3", art: image("embedded.jpg"))

      expect(dimensions(described_class.for(queued))).to eq("16,16")
    end

    it "replaces art it cached before art was bounded" do
      queued = track
      noise described_class.cache_path(queued[:path])

      expect(dimensions(described_class.for(queued))).to eq("600,600")
    end
  end

  describe ".bounded" do
    # Scaling the cached png rather than the track it came from is what lets
    # art warmed before a drive was detached be brought down to size after.
    it "brings cached art down with nothing but the cached art" do
      cached = described_class.cache_path(path("gone.mp3"))
      noise cached

      expect(dimensions(described_class.bounded(cached))).to eq("600,600")
    end

    it "keeps oversized art it cannot bring down at all" do
      cached = described_class.cache_path(path("track.mp3"))
      File.binwrite cached, "\0" * (described_class::MAX_BYTES + 1)

      expect(described_class.bounded(cached)).to eq(cached)
    end

    it "leaves art it cannot bring down as it found it" do
      cached = described_class.cache_path(path("track.mp3"))
      File.binwrite cached, "\0" * (described_class::MAX_BYTES + 1)
      described_class.bounded cached

      expect(File.size(cached)).to eq(described_class::MAX_BYTES + 1)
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
