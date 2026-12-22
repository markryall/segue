# frozen_string_literal: true

module Segue
  # What the controller reports about itself, apart from the controller so
  # that deciding what to play and describing it don't share a class.
  # Expects the controller's own state - @status, @track, @cues and the rest.
  module ControllerState
    FLAGS = %i[autoplay crossfade scrobble].freeze

    # Everything a screen needs to draw the player, as plain data that can go
    # down a socket: the daemon sends it, clients do the formatting.
    def state(now = Time.now)
      { status: @status, artwork: artwork, next_start: next_start(now)&.to_f, overlap: overlap }
        .merge(track_state).merge(flags)
    end

    private

    # Times are whole seconds, rounded up for the countdowns so they reach
    # zero as the mark arrives rather than a second before it.
    def track_state
      return { track: nil } unless @showing_track

      {
        track: @track.slice(:title, :artist, :album, :length, :path),
        remaining: @remaining,
        length: @cues.length.round,
        intro: @cues.until(:intro, @position)&.ceil,
        outro: @cues.until(:outro, @position)&.ceil,
        marks: @cues.marks,
        gain: @gain,
        markable: markable?
      }
    end

    def flags
      FLAGS.to_h { |name| [name, @preferences[name] ? true : false] }
           .merge(ducked: ducked?, loudness: !Segue::Loudness.target(@preferences).nil?)
    end
  end
end
