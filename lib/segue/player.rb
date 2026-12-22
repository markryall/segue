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
    FADE_SECONDS = 5.0
    # How often a ramp moves. Fine enough that a fade is a slope rather than a
    # staircase - at half a second a step, the quiet end of a fade jumped
    # several dB at a time, which you could hear on anything sustained.
    STEP_SECONDS = 0.05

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
      start_fade([@current, :level, 0, FADE_SECONDS], &)
    end

    def fadein
      @current.set("volume", 0)
      play
      start_fade([@current, 0, :level, FADE_SECONDS])
    end

    # Dips whatever is playing to a level and holds it there - through
    # crossfades, pauses and new tracks - until it is brought back up with
    # MAX_VOLUME. A fade already under way just aims for the new level,
    # rather than being waited out first.
    def duck(level, seconds)
      @level = level
      return if fading?

      start_fade([@current, @current.get("volume") || MAX_VOLUME, :level, seconds])
    end

    # Loading is done up front and the instances swapped straight away, so the
    # incoming track is what time/remaining/playing? report while it fades up.
    # The two ramps can take different times: after a track that fades out by
    # itself, the next comes in almost at once while the old one's tail is
    # taken down over whatever is left of it.
    def crossfade(path, fade_in: FADE_SECONDS, fade_out: FADE_SECONDS, **placement)
      outgoing = @current
      incoming = @other
      incoming.set("volume", 0)
      load(incoming, path, placement[:start], placement[:finish], placement[:gain])
      @current = incoming
      @other = outgoing
      @stopped = nil

      start_fade([outgoing, :level, 0, fade_out], [incoming, 0, :level, fade_in]) { outgoing.command("stop") }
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

    # Turns the playing track up or down, in dB, as it plays.
    def gain=(gain)
      @current.set("volume-gain", gain.to_f)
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

    # Each ramp is [mpv, from, to, seconds]. They start together, which is
    # what makes a crossfade a crossfade rather than two sequential fades, and
    # each finishes in its own time - the whole thing is done when the longest
    # is. Runs off the main thread so the display keeps redrawing and keys
    # keep responding while it happens. Goes by the clock rather than counting
    # steps, so a slow reply from mpv doesn't stretch the fade.
    #
    # :level stands for the level the music is meant to be at, read at every
    # step, so ducking part way through a fade bends it to the new level.
    def start_fade(*ramps, &after)
      await_fade
      @fade = Thread.new do
        began = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        loop do
          elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - began
          ramps = ramps.reject { |ramp| move(ramp, elapsed) >= 1.0 }
          break if ramps.empty?

          sleep STEP_SECONDS
        end
        after&.call
      end
    end

    # Moves one ramp to where it should be by now, and says how far along
    # it is - 1.0 once it has got there.
    def move(ramp, elapsed)
      mpv, from, to, seconds = ramp
      progress = seconds.to_f.positive? ? [elapsed / seconds, 1.0].min : 1.0
      mpv.set("volume", level(from, to, progress))
      progress
    end

    def level(from, to, progress)
      from, to = [from, to].map { |end_of_ramp| end_of_ramp == :level ? @level : end_of_ramp }
      (from + ((to - from) * progress)).round(1)
    end
  end
end
