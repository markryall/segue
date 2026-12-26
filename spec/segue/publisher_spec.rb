# frozen_string_literal: true

require "stringio"

RSpec.describe Segue::Publisher, :sandboxed do
  subject(:publisher) { described_class.new(library, out: out) }

  let(:out) { StringIO.new }
  let(:library) { Segue::Library.new }
  let(:published) { File.join(@root, ".segue") }
  let(:manifest) { JSON.parse(File.read(File.join(published, "manifest.json"))) }

  around do |example|
    Dir.mktmpdir("segue-collection") { |dir| @root = dir and example.run }
  end

  before do
    library.root = @root
    index("a.mp3")
  end

  def index(key)
    library.upsert(key: key, title: key, artist: "a", album: "b", albumartist: nil, length: 5, number: nil,
                   date: nil, size: 1, mtime: 1, generation: 0)
  end

  def names(directory = published)
    Dir.children(directory).sort
  end

  it "publishes a library that opens and matches what the manifest says of it" do
    publisher.publish
    file = manifest["files"]["library"]
    data = Zlib::Inflate.new(-Zlib::MAX_WBITS).inflate(File.binread(File.join(published, file["name"])))
    copy = File.join(@root, "copy.db").tap { |path| File.binwrite(path, data) }

    expect(Digest::SHA256.hexdigest(data)).to eq(file["sha256"])
    expect(SQLite3::Database.new(copy).get_first_value("SELECT key FROM tracks")).to eq("a.mp3")
    expect(manifest).to include("version" => 1, "tracks" => 1)
    expect(manifest["files"].keys).to eq(["library"])
  end

  it "publishes covers once there are some, and leaves them be when only the library changes" do
    Segue::Covers.new(library, out: out)
    publisher.publish
    covers = manifest["files"]["covers"]
    index("b.mp3")
    publisher.publish

    now = JSON.parse(File.read(File.join(published, "manifest.json")))
    expect(now["files"]["covers"]).to eq(covers)
    expect(now["tracks"]).to eq(2)
    expect(names.length).to eq(3)
  end

  it "takes away only what it put there" do
    publisher.publish
    File.write(File.join(published, "notes.txt"), "mine")
    before = names
    index("b.mp3")
    publisher.publish

    expect(names).to include("notes.txt", "manifest.json")
    expect(names.length).to eq(before.length)
  end

  it "uploads to somewhere rclone can reach, touching nothing else there" do
    Dir.mktmpdir("segue-bucket") do |bucket|
      File.write(File.join(bucket, "song.mp3"), "music")
      publisher.publish(bucket)
      index("b.mp3")
      publisher.publish(bucket)

      expect(names(bucket)).to eq([".segue", "song.mp3"])
      expect(names(File.join(bucket, ".segue"))).to eq(names)
    end
  end

  it "isn't taken for music by a scan" do
    publisher.publish
    Segue::Scanner.new(library, out: out).scan(@root)

    expect(library.count).to eq(0)
  end

  it "says so when the drive isn't there" do
    library.root = "/nowhere"

    expect { publisher.publish }.to raise_error(described_class::Failure, /isn't at/)
  end
end
