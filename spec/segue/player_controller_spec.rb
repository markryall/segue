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

      def play(path = nil, start: nil, finish: nil, gain: nil)
        @loads << { how: :play, path: path, start: start, finish: finish, gain: gain }
        @position = start.to_f
      end

      def crossfade(path, start: nil, finish: nil, gain: nil, **ramps)
        @loads << { how: :crossfade, path: path, start: start, finish: finish, gain: gain, **ramps }
        @position = start.to_f
      end

      attr_accessor :moved_on

      def follow(path, start: nil, finish: nil, gain: nil)
        @loads << { how: :follow, path: path, start: start, finish: finish, gain: gain }
      end

      def followed? = @moved_on

      attr_reader :finish

      def finish_at(finish)
        @finish = finish
      end

      def time = @position.round
      def fadein = nil
      def duck(level, seconds) = (@ducks ||= []) << [level, seconds]
      attr_accessor :gain

      def ducks = @ducks || []

      def playing? = !@loads.empty?
      def fading? = false
      def fadeout = nil
      def cleanup = nil
    end.new
  end

  let(:notifiers) { instance_double(Segue::Notifiers, track_started: nil, track_finished: nil, track_suspended: nil) }
  let(:now) { [100.0] }
  let(:controller) { described_class.new(player: player, notifiers: notifiers, clock: -> { now.first }) }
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

  it "turns a track down by however far it is louder than the target" do
    library.record_loudness("one.mp3", { lufs: -9.5, peak: 0.0 })
    enqueue("one")
    controller.next

    expect(player.loads.last).to include(gain: -6.5)
  end

  it "plays a track that has not been measured as it is" do
    enqueue("one")
    controller.next

    expect(player.loads.last).to include(gain: 0.0)
  end

  it "evens out the loudness of a track that follows with no gap too" do
    library.record_loudness("two.mp3", { lufs: -20.0, peak: -8.0 })
    library.set_cue("one.mp3", :segue, 200)
    enqueue("one")
    enqueue("two")
    controller.next
    player.position = 199
    controller.next

    expect(player.loads.last).to include(how: :follow, gain: 4.0)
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

  it "brings the next track straight in over a track that fades out by itself" do
    library.set_cue("one.mp3", :segue, 192)
    library.set_cue("one.mp3", :cue_out, 199)
    enqueue("one")
    enqueue("two")
    controller.next
    player.position = 192
    controller.next

    expect(player.loads.last).to include(how: :crossfade, fade_in: 0.3, fade_out: 7.0)
  end

  it "takes a short tail down gently rather than in a jolt" do
    library.set_cue("one.mp3", :segue, 199.5)
    library.set_cue("one.mp3", :cue_out, 201)
    enqueue("one")
    enqueue("two")
    controller.next
    player.position = 200.8
    controller.next

    expect(player.loads.last).to include(fade_out: 1.0)
  end

  it "fades a skip out and the next track up evenly, whatever the ending" do
    library.set_cue("one.mp3", :segue, 192)
    enqueue("one")
    enqueue("two")
    controller.next
    controller.command(:skip)
    controller.next

    expect(player.loads.last.keys).not_to include(:fade_in)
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

  it "queues the next track on the same instance a little before a hard ending" do
    library.set_cue("one.mp3", :segue, 200)
    library.set_cue("two.mp3", :cue_in, 1.5)
    enqueue("one")
    enqueue("two")
    controller.next
    player.position = 197
    controller.next
    expect(player.loads.length).to eq(1)

    player.position = 198
    controller.next
    expect(player.loads.last).to include(how: :follow, path: end_with("two.mp3"), start: 1.5)
  end

  it "takes the followed track as playing once mpv has moved on to it" do
    library.set_cue("one.mp3", :segue, 200)
    enqueue("one")
    enqueue("two")
    controller.next
    player.position = 198.5
    controller.next
    player.moved_on = true
    player.position = 0.2
    controller.next

    expect(controller.state[:track]).to include(title: "two")
    expect(notifiers).to have_received(:track_finished).with(include(title: "one"))
  end

  it "follows rather than crossfades every track when crossfading is off" do
    Segue::Preferences.new[:crossfade] = false
    enqueue("one")
    enqueue("two")
    controller.next
    player.position = 198.5
    controller.next

    expect(player.loads.last).to include(how: :follow)
  end

  it "plays the followed track next if mpv never got to it" do
    library.set_cue("one.mp3", :segue, 200)
    enqueue("one")
    enqueue("two")
    enqueue("three")
    controller.next
    player.position = 198.5
    controller.next
    allow(player).to receive(:playing?).and_return(false)
    controller.next

    expect(player.loads.last).to include(how: :play, path: end_with("two.mp3"))
  end

  it "does not take a stall part way through a track for its end" do
    library.set_cue("one.mp3", :segue, 150)
    enqueue("one")
    enqueue("two")
    controller.next
    player.position = 100
    controller.next
    now[0] += 60
    controller.next

    expect(player.loads.length).to eq(1)
  end

  it "crossfades a mark in the last moments, when the position stops short of it" do
    library.set_cue("one.mp3", :segue, 150)
    enqueue("one")
    enqueue("two")
    controller.next
    player.position = 149.7
    controller.next
    now[0] += 0.35
    controller.next

    expect(player.loads.last).to include(how: :crossfade)
  end

  it "fades out a skip even from a track with a hard ending" do
    library.set_cue("one.mp3", :segue, 200)
    enqueue("one")
    enqueue("two")
    controller.next
    controller.command(:skip)
    controller.next

    expect(player.loads.last).to include(how: :crossfade, path: end_with("two.mp3"))
  end

  it "skips to the track already queued to follow rather than past it" do
    library.set_cue("one.mp3", :segue, 200)
    enqueue("one")
    enqueue("two")
    enqueue("three")
    controller.next
    player.position = 198.5
    controller.next
    controller.command(:skip)
    controller.next

    expect(player.loads.last).to include(how: :crossfade, path: end_with("two.mp3"))
  end

  it "says how long until the next handover, so the daemon can wake for it" do
    library.set_cue("one.mp3", :segue, 150)
    enqueue("one")
    controller.next
    player.position = 149.7

    expect(controller.wake_in).to be_within(0.001).of(0.3)
  end

  it "counts down to the handover by the clock while the position stands still" do
    library.set_cue("one.mp3", :segue, 150)
    enqueue("one")
    controller.next
    player.position = 149.7
    controller.wake_in
    now[0] += 0.2

    expect(controller.wake_in).to be_within(0.001).of(0.1)
  end

  it "wakes in time to queue the next track ahead of a hard ending" do
    library.set_cue("one.mp3", :segue, 200)
    enqueue("one")
    controller.next
    player.position = 197.5

    expect(controller.wake_in).to be_within(0.001).of(0.5)
  end

  it "has no handover to wake for when nothing is playing" do
    expect(controller.wake_in).to be_nil
  end

  describe "marking the playing track" do
    before do
      library
      enqueue("one")
      controller.next
      player.position = 14.537
    end

    it "sets a mark where the track has got to, by hand" do
      controller.command(:mark, cue: "intro")

      expect(library.cue_sources("one.mp3")).to eq([{ name: :intro, source: "manual", seconds: 14.54 }])
    end

    it "uses the mark at once" do
      controller.command(:mark, cue: "outro")
      player.position = 10
      controller.next

      expect(controller.state).to include(outro: 5, marks: { outro: 14.54 })
    end

    it "moves where mpv stops the track when the cue out is marked" do
      controller.command(:mark, cue: "cue_out")

      expect(player.finish).to eq(14.54)
    end

    it "clears a mark set by hand, falling back to one that was found" do
      library.set_cue("one.mp3", :cue_out, 190, source: "detected")
      controller.command(:mark, cue: "cue_out")
      controller.command(:unmark, cue: "cue_out")

      expect(player.finish).to eq(190)
    end

    it "ignores a mark it has never heard of" do
      controller.command(:mark, cue: "chorus")

      expect(library.cue_sources("one.mp3")).to be_empty
    end

    it "says a track from the library can be marked" do
      expect(controller.state[:markable]).to be(true)
    end
  end

  it "says a track queued from a file cannot be marked" do
    library
    Segue::Queue.enqueue(path: File.join(Dir.tmpdir, "loose.mp3").tap { |f| FileUtils.touch(f) }, title: "loose",
                         length: 100)
    controller.next

    expect(controller.state[:markable]).to be(false)
  end

  it "waits rather than falling over when played after a stop with nothing queued" do
    allow(notifiers).to receive(:track_resumed)
    controller.command(:stop)
    controller.next
    controller.command(:play)
    controller.next

    expect(controller.state).to include(status: "Now Waiting", track: nil)
  end

  describe "shutting down" do
    def queued_titles
      Segue::Queue.entries.map { |entry| YAML.load_file(entry)[:title] }
    end

    it "puts the playing track back at the front of the queue" do
      enqueue("one")
      enqueue("two")
      controller.next
      controller.cleanup

      expect(queued_titles).to eq(%w[one two])
    end

    it "puts back a track already lined up to follow, behind the playing one" do
      library.set_cue("one.mp3", :segue, 200)
      enqueue("one")
      enqueue("two")
      enqueue("three")
      controller.next
      player.position = 198.5
      controller.next
      controller.cleanup

      expect(queued_titles).to eq(%w[one two three])
    end

    it "puts back a track that was paused" do
      enqueue("one")
      controller.next
      controller.command(:pause)
      controller.next
      controller.cleanup

      expect(queued_titles).to eq(%w[one])
    end

    it "does not put back a track that played to its end with autoplay off" do
      enqueue("one")
      controller.next
      Segue::Preferences.new[:autoplay] = false
      player.loads.clear
      controller.next
      controller.cleanup

      expect(queued_titles).to be_empty
    end

    it "puts nothing back when nothing was playing" do
      enqueue("one")
      controller.cleanup

      expect(queued_titles).to eq(%w[one])
    end
  end

  describe "a track queued from a file" do
    let(:files) { Segue::FileAnalysis.new }

    def enqueue_file(name, length: 200)
      path = File.join(ENV.fetch("SEGUE_HOME"), "#{name}.mp3").tap { |file| File.write(file, name) }
      Segue::Queue.enqueue(path: path, title: name, length: length)
      path
    end

    it "plays with the marks and loudness a listen found" do
      path = enqueue_file("one")
      files.record(path, { cue_in: 1.5, cue_out: 190.0 }, { lufs: -10.0, peak: 0.0 })
      controller.next

      expect(player.loads.last).to include(start: 1.5, finish: 190.0, gain: -6.0)
    end

    it "picks up what a listen finds while it is already playing" do
      path = enqueue_file("one")
      controller.next
      expect(player.loads.last).to include(gain: 0.0)

      files.record(path, { segue: 185.0, cue_out: 190.0 }, { lufs: -10.0, peak: 0.0 })
      player.position = 20
      controller.next

      expect(player.gain).to eq(-6.0)
      expect(player.finish).to eq(190.0)
      expect(controller.state).to include(gain: -6.0, remaining: 170)
    end

    it "asks the listener to look as each track starts" do
      listener = instance_double(Segue::BackgroundAnalysis, start: nil, poke: nil)
      enqueue_file("one")
      described_class.new(player: player, notifiers: notifiers, analysis: listener, clock: -> { now.first }).next

      expect(listener).to have_received(:poke)
    end
  end

  describe "keys for settings" do
    it "turns autoplay off and back on" do
      controller.command(:autoplay)
      expect(controller.state[:autoplay]).to be(false)

      controller.command(:autoplay)
      expect(controller.state[:autoplay]).to be(true)
    end

    it "turns evening out off for the playing track at once, and back on" do
      library.record_loudness("one.mp3", { lufs: -9.5, peak: 0.0 })
      enqueue("one")
      controller.next
      expect(controller.state).to include(loudness: true, gain: -6.5)

      controller.command(:loudness)
      expect(player.gain).to eq(0.0)
      expect(controller.state).to include(loudness: false, gain: 0.0)

      controller.command(:loudness)
      expect(player.gain).to eq(-6.5)
    end

    it "keeps a target set from the command line through turning it off and on" do
      Segue::Preferences.new[:loudness] = -14.0
      2.times { controller.command(:loudness) }

      expect(Segue::Loudness.target).to eq(-14.0)
    end
  end

  describe "talk-over" do
    it "dips the music 12dB by default, which is volume 63 on mpv's cubic scale, and says so" do
      controller.command(:duck)

      expect(player.ducks).to eq([[63.1, 0.5]])
      expect(controller.state[:ducked]).to be(true)
    end

    it "brings it back up with the same command" do
      2.times { controller.command(:duck) }

      expect(player.ducks.last).to eq([100, 0.5])
      expect(controller.state[:ducked]).to be(false)
    end

    it "dips by as much and as fast as the preferences say" do
      Segue::Preferences.new[:duck_db] = 6
      Segue::Preferences.new[:duck_seconds] = 1.5
      controller.command(:duck)

      expect(player.ducks).to eq([[79.4, 1.5]])
    end
  end
end
