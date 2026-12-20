# frozen_string_literal: true

RSpec.describe Segue::PlayerController, :sandboxed do
  # Plays nothing: it remembers what it was asked to load, and its position is
  # whatever the spec says it is.
  let(:player) do
    Class.new do
      attr_accessor :position
      attr_reader :loads

      def initialize
        @loads = []
        @position = 0.0
      end

      def play(path = nil, start: nil, finish: nil)
        @loads << { how: :play, path: path, start: start, finish: finish }
        @position = start.to_f
      end

      def crossfade(path, start: nil, finish: nil)
        @loads << { how: :crossfade, path: path, start: start, finish: finish }
        @position = start.to_f
      end

      def playing? = !@loads.empty?
      def fading? = false
      def fadeout = nil
      def cleanup = nil
    end.new
  end

  let(:notifiers) { instance_double(Segue::Notifiers, track_started: nil, track_finished: nil, track_suspended: nil) }
  let(:controller) { described_class.new(player: player, notifiers: notifiers) }
  let(:library) { Segue::Library.new }

  before do
    allow(Segue::Artwork).to receive(:for).and_return(nil)
    allow(Segue::Prefetch).to receive(:call).and_return(nil)
  end

  def enqueue(name, length: 200)
    path = File.join(Dir.tmpdir, "#{name}.mp3").tap { |file| FileUtils.touch(file) }
    Segue::Queue.enqueue(key: "#{name}.mp3", path: path, title: name, length: length)
  end

  it "starts a track at its cue in and has mpv stop it at its cue out" do
    library.set_cue("one.mp3", :cue_in, 2.5)
    library.set_cue("one.mp3", :cue_out, 190)
    enqueue("one")
    controller.next

    expect(player.loads.last).to include(how: :play, start: 2.5, finish: 190)
  end

  it "plays a track with no cues from the top to the end of the file" do
    enqueue("one")
    controller.next

    expect(player.loads.last).to include(start: 0.0, finish: nil)
  end

  it "reports the time left to the cue out, and the length between the cues" do
    library.set_cue("one.mp3", :cue_in, 10)
    library.set_cue("one.mp3", :cue_out, 190)
    enqueue("one")
    controller.next

    expect(controller.state).to include(remaining: 180, length: 180)
  end

  it "counts down to the intro and the outro" do
    library.set_cue("one.mp3", :intro, 14)
    library.set_cue("one.mp3", :outro, 170)
    enqueue("one")
    controller.next
    player.position = 10.2
    controller.next

    expect(controller.state).to include(intro: 4, outro: 160)
  end

  it "crossfades into the next track at the start-next mark" do
    library.set_cue("one.mp3", :segue, 150)
    enqueue("one")
    enqueue("two")
    controller.next
    player.position = 149
    controller.next
    expect(player.loads.length).to eq(1)

    player.position = 150
    controller.next
    expect(player.loads.last).to include(how: :crossfade, path: end_with("two.mp3"))
  end

  it "crossfades the overlap before the end when there is no start-next mark" do
    enqueue("one")
    enqueue("two")
    controller.next
    player.position = 196
    controller.next

    expect(player.loads.last).to include(how: :crossfade)
  end

  it "says when the next track is due from the start-next mark" do
    now = Time.new(2026, 12, 21, 9, 0, 0)
    library.set_cue("one.mp3", :segue, 150)
    enqueue("one")
    enqueue("two")
    controller.next
    player.position = 100

    expect(controller.next_start(now)).to eq(now + 50)
  end
end
