# frozen_string_literal: true

require_relative "artwork"
require_relative "controller_state"
require_relative "cues"
require_relative "transitions"
require_relative "handover"
require_relative "ducking"
require_relative "live_cues"
require_relative "loudness"
require_relative "toggles"
require_relative "file_tracks"
require_relative "library"
require_relative "paths"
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
    include Segue::ControllerState
    include Segue::Transitions
    include Segue::LiveCues
    include Segue::Ducking
    include Segue::Toggles
    include Segue::FileTracks

    def initialize(player: nil, notifiers: nil, analysis: nil,
                   clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) })
      @clock = clock
      @analysis = analysis&.tap { |listener| listener.start(-> { @track }) }
      @player = player || Segue::Player.new
      @preferences = Segue::Preferences.new
      @queue = Segue::Queue.new
      @notifiers = notifiers || Segue::Notifiers.new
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
      return waiting if @suspended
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

      now + [@cues.handover(overlap) - @player.position, 0].max
    end

    # Whatever was playing, or lined up to follow it, has been taken off the
    # queue and not finished, so it goes back to the front to play first next
    # time - shutting down shouldn't lose a track. A paused or stopped one
    # counts; one that played to its end with autoplay off doesn't.
    def cleanup
      @analysis&.stop
      Segue::Queue.requeue([@track, @following].compact) if @suspended || @player.playing?
      @notifiers.track_suspended
      @player.fadeout
      @player.cleanup
    end

    # The cover belongs with the track lines, so it comes and goes with them -
    # there is nothing to look at while the player sits paused or waiting.
    def artwork
      @showing_track ? @artwork : nil
    end

    COMMANDS = %i[pause play stop skip].freeze
    # Commands acted on as they arrive rather than on the next tick.
    ACTIONS = { duck: :duck, autoplay: :toggle_autoplay, loudness: :toggle_loudness }.freeze

    # Commands land as the same flags the queue subcommands set, so a client
    # on the socket and a subcommand in another shell are acted on alike.
    def command(name, cue: nil)
      name = name.to_sym
      return send(name, cue) if %i[mark unmark].include?(name)
      return send(ACTIONS[name]) if ACTIONS.key?(name)

      @preferences[name] = true if COMMANDS.include?(name)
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
      waiting
    end

    def on_play
      @suspended = false
      @handover&.reset
      @player.fadein
      @notifiers.track_resumed(@track, @player.time)
      @track ? when_playing_track : when_empty
    end

    def when_playing
      pick_up_analysis
      return on_skip if @preferences.skip?
      return on_followed if @following && @player.followed?
      return on_follow if follow_due?
      return on_crossfade if crossfade_due?

      when_playing_track
    end

    # A skip always fades out, whatever the track's ending - it is being
    # taken off part way through, not reaching its end.
    def on_skip
      @notifiers.track_suspended
      advance
    end

    def on_crossfade
      @notifiers.track_finished(@track)
      advance(**ramps(@cues, @player.position))
    end

    def advance(**ramps)
      @track = take_next
      unless @track
        @player.fadeout
        return when_empty
      end

      started
      @player.crossfade(Segue::Source.location(@track), **placement(@track, @cues), **ramps)
      when_playing_track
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
      @cues = cues_for(@track)
      @handover = Segue::Handover.new(@cues, @clock)
      @gain = Segue::Loudness.for(@track, library, files)
      await_analysis
      @artwork = Segue::Artwork.for(@track)
      @notifiers.track_started(@track, @artwork)
      @prefetch = Segue::Prefetch.call(Segue::Queue.peek) unless @prefetch&.alive?
    end

    def when_auto
      @notifiers.track_finished(@track)
      @track = take_next
      return when_empty unless @track

      started
      @player.play(Segue::Source.location(@track), **placement(@track, @cues))
      when_playing_track
    end

    # A ramp is running on another thread - keep redrawing, but issue nothing
    # new. A keypress during a fade stays set in preferences and is picked up
    # on the next tick rather than being dropped.
    def when_fading
      return waiting unless @track

      showing
    end

    def when_playing_track
      @status = "Now Playing"
      showing
    end

    def when_empty
      @status = "Now Waiting"
      waiting
    end

    def when_manual
      @status = "Now Waiting"
      waiting
    end

    # The track is on show while it plays or fades; while paused, stopped or
    # waiting there is only the status.
    def showing
      @showing_track = true
      @position = @player.position
      @remaining = [(@cues.finish - @position).round, 0].max
    end

    def waiting
      @showing_track = false
    end
  end
end
