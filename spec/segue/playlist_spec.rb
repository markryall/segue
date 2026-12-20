# frozen_string_literal: true

RSpec.describe Segue::Playlist, :sandboxed do
  let(:marks) { {} }
  let(:playlist) { described_class.new(marks: ->(keys) { marks.slice(*keys) }) }
  let(:nine) { Time.new(2026, 12, 20, 21, 0, 0) }

  def enqueue(*titles, length: 200)
    titles.each do |title|
      Segue::Queue.enqueue(title: title, key: "#{title}.flac", artist: "artist", album: "album",
                           length: length, path: __FILE__)
    end
  end

  def titles
    Segue::Queue.to_enum(:each).map { |track| track[:title] }
  end

  def text(rows = 20, **options)
    playlist.lines(rows, **options).map(&:last).join
  end

  def selected
    text[/▸ .*$/]
  end

  describe ".schedule" do
    def plain(*lengths)
      lengths.map { |length| Segue::Cues.new(length) }
    end

    it "starts each track when the one before it ends" do
      starts, finish = described_class.schedule(plain(200, 100, 300), nine, 0)

      expect(starts).to eq([nine, nine + 200, nine + 300])
      expect(finish).to eq(nine + 600)
    end

    it "starts each track the overlap early when tracks crossfade" do
      starts, finish = described_class.schedule(plain(200, 100, 300), nine, 5)

      expect(starts).to eq([nine, nine + 195, nine + 290])
      expect(finish).to eq(nine + 590)
    end

    it "hands over at a track's start-next mark rather than the overlap" do
      cues = [Segue::Cues.new(200, segue: 180), Segue::Cues.new(100)]

      expect(described_class.schedule(cues, nine, 5).first.last).to eq(nine + 180)
    end

    it "counts a track from its cue in and ends the last one at its cue out" do
      cues = [Segue::Cues.new(200, cue_in: 10, segue: 180), Segue::Cues.new(100, cue_in: 5, cue_out: 90)]
      starts, finish = described_class.schedule(cues, nine, 5)

      expect(starts.last).to eq(nine + 170)
      expect(finish).to eq(nine + 170 + 85)
    end

    it "has no times when there is nothing to count from" do
      expect(described_class.schedule(plain(200, 100), nil, 5)).to eq([[nil, nil], nil])
    end

    it "ends when it starts when there is nothing queued" do
      expect(described_class.schedule([], nine, 5)).to eq([[], nine])
    end
  end

  describe "#lines" do
    it "says so when the queue is empty" do
      expect(text).to include("Playlist empty")
    end

    it "sums up the tracks, their total length and when they run out" do
      enqueue("one", "two", "three")

      expect(text(first_start: nine)).to include("3 tracks  10:00  ends 21:10:00")
    end

    it "leaves out the end time when nothing is due to start" do
      enqueue("one")

      expect(text).to include("1 track  03:20").and(exclude_text("ends"))
    end

    it "shows each track's position, start time, length, title and artist" do
      enqueue("one", "two")

      expect(text(first_start: nine, overlap: 5)).to include("  1  21:03:15  03:20  two  artist")
    end

    it "shows each track's length between its cue in and cue out" do
      marks["one.flac"] = { cue_in: 10, cue_out: 150 }
      enqueue("one")

      expect(text).to include("02:20  one")
    end

    it "times the tracks from their cues" do
      marks["one.flac"] = { segue: 150 }
      enqueue("one", "two")

      expect(text(first_start: nine, overlap: 5)).to include("  1  21:02:30  03:20  two")
    end

    it "marks the first track as selected to begin with" do
      enqueue("one", "two")

      expect(selected).to include("one")
    end

    it "shows only as many tracks as fit below the header" do
      enqueue(*Array.new(10) { |index| "track-#{index}" })

      expect(text(4)).to include("track-2").and(exclude_text("track-3"))
    end
  end

  describe "the cursor" do
    before { enqueue("one", "two", "three") }

    it "moves down and up" do
      playlist.down
      playlist.down
      playlist.up

      expect(selected).to include("two")
    end

    it "stops at either end" do
      playlist.up
      expect(selected).to include("one")

      5.times { playlist.down }
      expect(selected).to include("three")
    end

    it "stays on the same track when the head of the queue is played off" do
      playlist.down
      text
      Segue::Queue.new.next

      expect(selected).to include("two")
    end

    it "lands on the next track when the selected one goes" do
      playlist.down
      text
      Segue::Queue.remove(1) { nil }

      expect(selected).to include("three")
    end

    it "scrolls to keep the selected track in view" do
      enqueue(*Array.new(10) { |index| "more-#{index}" })
      8.times { playlist.down }

      expect(text(4)).to include("more-5").and(exclude_text("▸   0"))
    end
  end

  describe "moving and removing" do
    before { enqueue("one", "two", "three") }

    it "moves the selected track down, and the cursor with it" do
      playlist.move_down

      expect(titles).to eq(%w[two one three])
      expect(selected).to include("one")
    end

    it "moves the selected track up, and the cursor with it" do
      playlist.down
      playlist.down
      playlist.move_up

      expect(titles).to eq(%w[one three two])
      expect(selected).to include("three")
    end

    it "does not move a track past either end" do
      playlist.move_up

      expect(titles).to eq(%w[one two three])
    end

    it "shows the moved tracks in their new order rather than as they were read" do
      text
      playlist.move_down

      expect(text.index("two  artist")).to be < text.index("one  artist")
    end

    it "removes the selected track" do
      playlist.down
      playlist.remove

      expect(titles).to eq(%w[one three])
      expect(selected).to include("three")
    end

    it "does nothing when there is nothing to remove" do
      Segue::Queue.clear
      playlist.remove

      expect(titles).to be_empty
    end
  end

  def exclude_text(fragment)
    satisfy("not include #{fragment.inspect}") { |actual| !actual.include?(fragment) }
  end
end
