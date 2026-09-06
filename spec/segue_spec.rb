# frozen_string_literal: true

require "stringio"

RSpec.describe Segue do
  it "has a version number" do
    expect(Segue::VERSION).not_to be nil
  end
end

RSpec.describe "Segue.add", :sandboxed do
  def index(key, title)
    Segue::Library.new.upsert(
      key: key, title: title, artist: "aphex twin", album: "ambient works", albumartist: nil,
      length: 100, number: "1", date: "1992", size: 1, mtime: 1, generation: 1
    )
  end

  def add(text)
    original = $stdout
    $stdout = StringIO.new
    Segue.add(text.split)
    $stdout.string
  ensure
    $stdout = original
  end

  def queued
    Segue::Queue.to_enum(:each).map { |track| track[:title] }
  end

  before do
    Segue::Library.new.root = "/music"
    %w[one two three].each { |title| index("#{title}.flac", title) }
  end

  it "queues the tracks named by their ids" do
    add "1 3"

    expect(queued).to eq(%w[one three])
  end

  it "queues them in the order the ids were given, not the order they are indexed" do
    add "3 1 2"

    expect(queued).to eq(%w[three one two])
  end

  it "queues a range of ids" do
    add "1-3"

    expect(queued).to eq(%w[one two three])
  end

  # the tags are already in the library, and the file may be on a drive that is
  # slow or not plugged in at all
  it "does not read the file again to find tags that are already indexed" do
    expect(Segue::Ffmpeg).not_to receive(:new)

    add "1"
  end

  it "queues what it can and says how many ids matched nothing" do
    output = add "1 zz"

    expect(queued).to eq(%w[one])
    expect(output).to include("1 of the ids given matched no track")
  end

  it "resolves the path a track will be played from" do
    add "1"

    expect(Segue::Queue.to_enum(:each).first[:path]).to eq("/music/one.flac")
  end

  # the key is what an object store holds the track under, and survives the
  # collection being somewhere other than where it was scanned
  it "keeps the library key on the queued track" do
    add "1"

    expect(Segue::Queue.to_enum(:each).first[:key]).to eq("one.flac")
  end

  it "queues nothing when no ids were given" do
    add ""

    expect(queued).to be_empty
  end
end
