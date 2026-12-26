# frozen_string_literal: true

require "stringio"

# Real rclone between two directories, which it treats as it does a bucket.
RSpec.describe Segue::Syncer, :sandboxed do
  let(:out) { StringIO.new }
  let(:library) { Segue::Library.new }

  around do |example|
    Dir.mktmpdir("segue-sync") do |dir|
      @root = File.join(dir, "music")
      @bucket = File.join(dir, "bucket")
      FileUtils.mkdir_p [@root, @bucket]
      example.run
    end
  end

  before do
    library.root = @root
    10.times { |number| add("a/#{number}.mp3") }
    allow($stdout).to receive(:write)
  end

  def add(key)
    File.join(@root, key).then { |path| FileUtils.mkdir_p(File.dirname(path)) && File.write(path, key) }
    library.upsert(key: key, title: key, artist: "a", album: "b", albumartist: nil, length: 5, number: nil,
                   date: nil, size: 1, mtime: 1, generation: 1)
  end

  def sync(answer = "")
    described_class.new(library, out: out, input: StringIO.new(answer)).sync(@bucket)
  end

  def bucket
    Dir.glob("**/*", base: @bucket).select { |name| File.file?(File.join(@bucket, name)) }
  end

  it "copies what is new without asking" do
    sync

    expect(bucket.length).to eq(10)
    expect(out.string).not_to include("delete")
  end

  it "deletes what has been cleared out once that is agreed to" do
    sync
    FileUtils.rm File.join(@root, "a/3.mp3")
    sync("n\n")
    expect(bucket.length).to eq(10)
    expect(out.string).to include("  a/3.mp3", "nothing was changed")

    sync("y\n")
    expect(bucket).not_to include("a/3.mp3")
    expect(bucket.length).to eq(9)
  end

  it "stops when the drive isn't there, or has left an empty directory behind" do
    sync
    FileUtils.rm_r File.join(@root, "a")
    expect { sync("y\n") }.to raise_error(described_class::Failure, /only 0 of 10/)

    FileUtils.rm_r @root
    expect { sync("y\n") }.to raise_error(described_class::Failure, /is the drive connected/)
    expect(bucket.length).to eq(10)
  end

  it "stops when there is no index to tell by" do
    library.sweep(2)

    expect { sync("y\n") }.to raise_error(described_class::Failure, /nothing has been scanned/)
  end
end
