# frozen_string_literal: true

require_relative "loudness"

module Segue
  # Settings flipped from the player's keys rather than from another shell.
  # Included in PlayerController. Each writes the same preference its
  # subcommand does, so the two can't disagree.
  module Toggles
    # Carry on into the next track, or stop and wait once this one ends.
    def toggle_autoplay
      @preferences[:autoplay] = !@preferences[:autoplay]
    end

    # Evening out takes effect on the playing track at once, not from the
    # next one - it's flipped to hear the difference.
    def toggle_loudness
      @preferences[:loudness_off] = !Segue::Loudness.target(@preferences).nil?
      regain
    end

    private

    # The gain for the playing track as things stand, applied to it.
    def regain
      @gain = @track ? Segue::Loudness.for(@track, library, files) : 0.0
      @player.gain = @gain if @track
    end
  end
end
