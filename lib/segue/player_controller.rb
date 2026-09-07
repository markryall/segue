# frozen_string_literal: true

require_relative "artwork"
require_relative "player"
require_relative "duration"
require_relative "track"
require_relative "preferences"
require_relative "queue"
require_relative "notifiers"
require_relative "prefetch"
require_relative "source"

module Segue
  class PlayerController
    CROSSFADE_TRIGGER_SECONDS = 5

    def initialize
      @player = Segue::Player.new
      @preferences = Segue::Preferences.new
      @queue = Segue::Queue.new
      @notifiers = Segue::Notifiers.new
      @track = nil
      @artwork = nil
      @showing_track = false
      @suspended = false
    end

    # An ordered chain of guard clauses - the priority between them is the
    # point, so leave it flat rather than nesting it to please the metrics
    # rubocop:disable Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity
    def next
      return when_fading if @player.fading?
      return on_play if @preferences.play? && @suspended
      return on_pause if @preferences.pause? && !@suspended
      return on_stop if @preferences.stop? && !@suspended
      return build if @suspended
      return when_playing if @track && @player.playing?
      return when_auto if @preferences.continue?

      when_manual
    end
    # rubocop:enable Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity

    # When the head of the queue is due to start, for the playlist to count
    # its times from: as the playing track hands over, or straight away when
    # nothing is playing and the player will carry on by itself. Paused,
    # stopped or told not to carry on, nothing is due.
    def next_start(now = Time.now)
      return if @suspended || !@preferences.continue?
      return now unless @track && @player.playing?

      now + [@player.remaining - overlap, 0].max
    end

    # How much of each track's ending the next one plays over.
    def overlap
      @preferences.crossfade? ? CROSSFADE_TRIGGER_SECONDS : 0
    end

    def cleanup
      @notifiers.track_suspended
      @player.fadeout
      @player.cleanup
    end

    # The cover belongs with the track lines, so it comes and goes with them -
    # there is nothing to look at while the player sits paused or waiting.
    def artwork
      @showing_track ? @artwork : nil
    end

    private

    def on_pause
      suspend("Now Paused", :pause)
    end

    def on_stop
      suspend("Now Stopped", :stop)
    end

    # The pause or stop happens on the fade thread once the ramp finishes, so
    # the order is preserved without this call waiting for it.
    def suspend(status, method)
      @status = status
      @suspended = true
      @notifiers.track_suspended
      @player.fadeout { @player.send(method) }
      build
    end

    def on_play
      @suspended = false
      @player.fadein
      @notifiers.track_resumed(@track, @player.time)
      when_playing_track(@player.remaining)
    end

    def when_playing
      return on_skip if @preferences.skip?
      return on_crossfade if @preferences.crossfade? && @player.remaining < CROSSFADE_TRIGGER_SECONDS

      when_playing_track(@player.remaining)
    end

    def on_skip
      @notifiers.track_suspended
      advance
    end

    def on_crossfade
      @notifiers.track_finished(@track)
      advance
    end

    def advance
      @track = @queue.next
      unless @track
        @player.fadeout
        return when_empty
      end

      started
      @player.crossfade(Segue::Source.location(@track))
      when_playing_track(@player.remaining)
    end

    # Art is looked up here rather than on every frame, since finding it means
    # reading the track.
    #
    # Warming what comes next is left to a thread: for a remote collection it
    # is a download, and the panel has to keep redrawing and keys keep working
    # while it happens. One at a time, so a slow warm-up can't pile threads up
    # behind it - and the art of the next track is warmed with it, which is why
    # only the first track of a session waits for its own.
    def started
      @artwork = Segue::Artwork.for(@track)
      @notifiers.track_started(@track, @artwork)
      @prefetch = Segue::Prefetch.call(Segue::Queue.peek) unless @prefetch&.alive?
    end

    def when_auto
      @notifiers.track_finished(@track)
      @track = @queue.next
      return when_empty unless @track

      started
      @player.play(Segue::Source.location(@track))
      when_playing_track(@track[:length])
    end

    # A ramp is running on another thread - keep redrawing, but issue nothing
    # new. A keypress during a fade stays set in preferences and is picked up
    # on the next tick rather than being dropped.
    def when_fading
      return build unless @track

      build(*track_lines(@player.remaining))
    end

    def when_playing_track(remaining)
      @status = "Now Playing"
      build(*track_lines(remaining))
    end

    # Artist and album are left out entirely when the file had no such tag,
    # rather than rendering a dangling "by" or "from".
    def track_lines(remaining)
      remaining = remaining.to_i
      lines = [[2, Segue::Track.title(@track)], [0, "\n"]]
      lines += [[0, "by "], [11, @track[:artist]], [0, "\n"]] if Segue::Track.present?(@track[:artist])
      lines += [[0, "from "], [6, @track[:album]], [0, "\n"]] if Segue::Track.present?(@track[:album])
      lines + [
        [remaining < 30 ? 9 : 5, Segue::Duration.clock(remaining)],
        [0, " of "],
        [0, Segue::Duration.clock(@track[:length])],
        [0, " remaining\n"]
      ]
    end

    def when_empty
      @status = "Now Waiting"
      build
    end

    def when_manual
      @status = "Now Waiting"
      build
    end

    def build(*extra)
      @showing_track = !extra.empty?
      autoplay = @preferences[:autoplay] ? "+" : "-"
      crossfade = @preferences[:crossfade] ? "+" : "-"
      scrobble = @preferences[:scrobble] ? "+" : "-"
      [
        [0, Segue::Duration.time_of_day(Time.now)],
        [0, "\n"],
        [0, @status],
        [0, "\n"],
        [8, "#{autoplay}autoplay #{crossfade}crossfade #{scrobble}scrobble"],
        [0, "\n"]
      ] + extra
    end
  end
end
