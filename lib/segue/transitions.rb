# frozen_string_literal: true

module Segue
  # How the next track comes in, for the controller that includes it: a
  # crossfade at the start-next mark, or - after a hard ending, or with
  # crossfading off - straight in with no gap, which mpv does itself when the
  # next track is queued to follow on the same instance.
  module Transitions
    CROSSFADE_TRIGGER_SECONDS = 5
    FOLLOW_AHEAD_SECONDS = 2.0
    # After a track that fades out by itself the next comes in at full level -
    # this is only long enough not to click.
    SEGUE_FADE_IN = 0.3
    # The outgoing tail is taken down over what is left of it, but never so
    # quickly that it's a jolt.
    MIN_TAIL = 1.0

    # How long until there is something to do about the next track, so the
    # daemon can wake for it rather than catch it on whatever tick comes
    # after - a crossfade late by a tick is late enough to hear.
    def wake_in
      return unless awake?
      return [@cues.finish - FOLLOW_AHEAD_SECONDS - @player.position, 0].max if gapless?
      return unless @preferences.crossfade?

      @handover.due_in(@player.position, overlap)
    end

    # How much of each track's ending the next one plays over.
    def overlap
      @preferences.crossfade? ? CROSSFADE_TRIGGER_SECONDS : 0
    end

    private

    # Playing, carrying on by itself, and nothing already under way.
    def awake?
      @track && @preferences.continue? && !@suspended && !@player.fading? && !@following
    end

    # Straight into the next track with no gap and no fade: after a hard
    # ending, or every time when crossfading is off.
    def gapless?
      @preferences.continue? && (!@preferences.crossfade? || @cues.cut?)
    end

    # The next track is handed to mpv a little ahead of the end, and mpv
    # starts it when the end comes.
    def follow_due?
      !@following && gapless? && @cues.finish - @player.position <= FOLLOW_AHEAD_SECONDS
    end

    def crossfade_due?
      @preferences.crossfade? && !@cues.cut? && @handover.due?(@player.position, overlap)
    end

    # How the two tracks swap over, from how the outgoing one ends. One that
    # fades out by itself is already doing the work, so the next comes in at
    # once - the opening hit of a song isn't swallowed by being faded up from
    # nothing - and what is left of the fade is taken down to its cue out.
    # Anything else gets the even crossfade it always did.
    def ramps(cues, position)
      return {} unless cues.fades_out?

      { fade_in: SEGUE_FADE_IN, fade_out: [cues.finish - position, MIN_TAIL].max }
    end

    # Where a track starts and stops, and how far up or down to turn it so it
    # sounds as loud as the rest - looked up as it starts, like its cues.
    def placement(track, cues)
      { start: cues.start, finish: cues.marks[:cue_out], gain: Segue::Loudness.for(track, library, files) }
    end

    # Taken off the queue as it is handed over, so the playlist stops showing
    # it as still to come. Nothing queued yet is asked about again next tick,
    # in case something turns up in time.
    def on_follow
      @following = @queue.next
      if @following
        cues = cues_for(@following)
        @player.follow(Segue::Source.location(@following), **placement(@following, cues))
      end
      when_playing_track
    end

    def on_followed
      @notifiers.track_finished(@track)
      @track = take_next
      started
      when_playing_track
    end

    # A track already handed to mpv to follow is the next one, whatever has
    # happened since - skipped to, or come round after mpv failed to play it.
    def take_next
      following = @following
      @following = nil
      following || @queue.next
    end
  end
end
