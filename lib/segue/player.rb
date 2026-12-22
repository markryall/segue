# frozen_string_literal: true

require "fileutils"
require_relative "mpv"
require_relative "mpv_process"
require_relative "paths"

module Segue
  # Drives a pair of mpv instances so one can fade up while the other fades
  # down - mpv has no crossfade of its own.
  class Player
    MAX_VOLUME = 100
    FADE_STEPS = 10
    FADE_STEP_SECONDS = 0.5

    def initialize(executable: ENV.fetch("SEGUE_MPV", "mpv"))
      @processes = %w[a b].map { |name| Segue::MpvProcess.new(executable, name, MAX_VOLUME) }
      @current, @other = @processes.map(&:connect)
      @stopped = nil
      @finishes = {}
      @level = MAX_VOLUME
    end

    def playing?
      loaded? && @current.get("pause") == false
    end

    def time
      (@current.get("time-pos") || 0).round
    end

    # Where playback has got to in the file, to the fraction of a second -
    # cue points land on a beat, not on a second.
    def position
      (@current.get("time-pos") || 0).to_f
    end

    # Measured to the cue out mark where the track has one, since that is
    # where mpv will stop it, and to the end of the file where it doesn't.
    def remaining
      finish = @finishes[@current] || @current.get("duration")
      return 0 unless finish

      [(finish - position).round, 0].max
    end

    # True while a ramp is still running on its own thread. The caller is
    # expected to leave the player alone until it finishes.
    def fading?
      @fade&.alive? || false
    end

    def await_fade
      @fade&.join
      @fade = nil
    end

    # Ramps down and then runs the block, if given, on the fade thread - that
    # keeps "fade out and then pause" in order without the caller waiting.
    def fadeout(&)
      start_fade([@current, :level, 0], &)
    end

    def fadein
      @current.set("volume", 0)
      play
      start_fade([@current, 0, :level])
    end

    # Dips whatever is playing to a level and holds it there - through
    # crossfades, pauses and new tracks - until it is brought back up with
    # MAX_VOLUME. A fade already under way just aims for the new level,
    # rather than being waited out first.
    def duck(level, seconds)
      @level = level
      return if fading?

      start_fade([@current, @current.get("volume") || MAX_VOLUME, :level], seconds: seconds)
    end

    # Loading is done up front and the instances swapped straight away, so the
    # incoming track is what time/remaining/playing? report while it fades up.
    def crossfade(path, start: nil, finish: nil, gain: 0.0)
      outgoing = @current
      incoming = @other
      incoming.set("volume", 0)
      load(incoming, path, start, finish, gain)
      @current = incoming
      @other = outgoing
      @stopped = nil

      start_fade([outgoing, :level, 0], [incoming, 0, :level]) { outgoing.command("stop") }
    end

    # Queues the next track on the instance that is playing, to start the
    # moment this one stops - mpv joins the two without a gap, which nothing
    # watching the position from outside could manage. For a hard ending,
    # where fading the next track up would only make its opening quiet, and
    # for playing tracks back to back with crossfading off.
    def follow(path, start: nil, finish: nil, gain: 0.0)
      @current.append(path, start: start, finish: finish, gain: gain)
      @following = finish || :end
    end

    # Whether mpv has moved on to the track queued to follow - once it has,
    # it is where the instance stops that matters.
    def followed?
      return false unless @following && @current.get("playlist-pos").to_i >= 1

      @finishes[@current] = @following == :end ? nil : @following
      @following = nil
      true
    end

    # Moves where the playing track stops, as it plays.
    def finish_at(finish)
      @finishes[@current] = finish
      @current.finish_at(finish)
    end

    def play(path = nil, start: nil, finish: nil, gain: 0.0)
      if path
        @current.set("volume", @level)
        load(@current, path, start, finish, gain)
      elsif @stopped
        load(@current, @stopped[:path], @stopped[:time], @finishes[@current], @stopped[:gain])
      else
        @current.set("pause", false)
      end
      @stopped = nil
    end

    def pause
      @current.set("pause", true)
    end

    # mpv unloads the file on stop, so remember where we were to let play resume.
    # Stopping with nothing loaded leaves nothing to come back to, and play
    # then just carries on as from a pause.
    def stop
      path = @current.get("path")
      @stopped = path && { path: path, time: @current.get("time-pos"), gain: @current.get("volume-gain") }
      @current.command("stop")
    end

    def cleanup
      await_fade
      [@current, @other].compact.each(&:close)
      @current = @other = nil
      @processes.each(&:terminate)
      @processes = []
    end

    private

    # Each instance remembers where its own track stops, since the two swap
    # over at every crossfade.
    def load(mpv, path, start, finish, gain)
      @finishes[mpv] = finish
      @following = nil
      mpv.load(path, start: start, finish: finish, gain: gain || 0.0)
    end

    def loaded?
      @current.get("idle-active") == false
    end

    # Each ramp is [mpv, from, to] and they all step together, which is what
    # makes a crossfade a crossfade rather than two sequential fades. Runs off
    # the main thread so the display keeps redrawing and keys keep responding
    # for the five and a half seconds this takes.
    #
    # :level stands for the level the music is meant to be at, read at every
    # step, so ducking part way through a fade bends it to the new level.
    def start_fade(*ramps, seconds: FADE_STEPS * FADE_STEP_SECONDS, &after)
      await_fade
      @fade = Thread.new do
        (0..FADE_STEPS).each do |step|
          ramps.each { |mpv, from, to| mpv.set("volume", level(from, to, step)) }
          sleep seconds.to_f / FADE_STEPS
        end
        after&.call
      end
    end

    def level(from, to, step)
      from, to = [from, to].map { |end_of_ramp| end_of_ramp == :level ? @level : end_of_ramp }
      (from + (((to - from) * step).to_f / FADE_STEPS)).round(1)
    end
  end
end
