# frozen_string_literal: true

RSpec.describe Segue::Queue, :sandboxed do
  def enqueue(title)
    described_class.enqueue(title: title, artist: "artist", album: "album", length: 10, path: __FILE__)
  end

  def titles
    described_class.to_enum(:each).map { |track| track[:title] }
  end

  it "keeps tracks in the order they were added" do
    %w[one two three].each { |title| enqueue(title) }

    expect(titles).to eq(%w[one two three])
  end

  it "keeps ordering stable when tracks are added within the same millisecond" do
    20.times { |index| enqueue("track-#{index}") }

    expect(titles).to eq(Array.new(20) { |index| "track-#{index}" })
  end

  it "puts tracks back ahead of everything queued, in the order given" do
    enqueue("three")
    described_class.requeue([{ title: "one", path: __FILE__ }, { title: "two", path: __FILE__ }])

    expect(titles).to eq(%w[one two three])
  end

  it "leaves behind when the cut-short play started, so the queue can still be read" do
    described_class.requeue([{ title: "one", path: __FILE__, start_time: Time.now }])

    expect(titles).to eq(%w[one])
  end

  it "puts tracks back into an empty queue" do
    described_class.requeue([{ title: "one", path: __FILE__ }])

    expect(titles).to eq(%w[one])
  end

  it "reports the number of queued tracks" do
    2.times { |index| enqueue("track-#{index}") }

    expect(described_class.length).to eq(2)
  end

  it "removes the track at a position" do
    %w[one two three].each { |title| enqueue(title) }
    described_class.remove(1) { nil }

    expect(titles).to eq(%w[one three])
  end

  it "swaps two positions" do
    %w[one two three].each { |title| enqueue(title) }
    described_class.swap(0, 2) { nil }

    expect(titles).to eq(%w[three two one])
  end

  it "clears the queue" do
    enqueue("one")
    described_class.clear

    expect(described_class.length).to be_zero
  end

  it "counts only what is still to come, not the track it just handed out" do
    %w[one two three].each { |title| enqueue(title) }
    queue = described_class.new

    queue.next
    expect(described_class.length).to eq(2)
    queue.next
    expect(described_class.length).to eq(1)
    queue.next
    expect(described_class.length).to be_zero
  end

  it "hands out tracks one at a time and drops them as it goes" do
    %w[one two].each { |title| enqueue(title) }
    queue = described_class.new

    expect(queue.next[:title]).to eq("one")
    expect(queue.next[:title]).to eq("two")
    expect(queue.next).to be_nil
  end

  it "shows what is next without handing it out" do
    %w[one two].each { |title| enqueue(title) }

    expect(described_class.peek[:title]).to eq("one")
    expect(described_class.length).to eq(2)
  end

  it "has nothing to show at the end of the queue" do
    expect(described_class.peek).to be_nil
  end

  # the file is on the other side of a url, so there is nothing to look for
  # here - mpv reports it if it turns out not to be there
  it "keeps a library track that is played from a url, wherever its file was" do
    Segue::Preferences.new[:remote] = "http://localhost:8080"
    described_class.enqueue(title: "remote", artist: "a", album: "b", length: 1,
                            key: "a/remote.mp3", path: "/nope/gone.mp3")

    expect(described_class.new.next[:title]).to eq("remote")
  end

  it "skips queued tracks whose file has gone away" do
    described_class.enqueue(title: "missing", artist: "a", album: "b", length: 1, path: "/nope/gone.mp3")
    enqueue("present")

    expect(described_class.new.next[:title]).to eq("present")
  end
end
