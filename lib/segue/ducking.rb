# frozen_string_literal: true

module Segue
  # Talk-over: one command dips the music so the presenter can be heard over
  # it, and the same command brings it back. Included in PlayerController.
  #
  # The dip is set in decibels, as a desk would have it. mpv's volume is
  # cubic - half volume is 18dB down, not 6 - so the level it is given is
  # worked back from that.
  module Ducking
    DUCK_DB = 12
    DUCK_SECONDS = 0.5

    def ducked?
      @ducked ? true : false
    end

    def duck
      @ducked = !@ducked
      @player.duck(@ducked ? duck_volume : Segue::Player::MAX_VOLUME, duck_seconds)
    end

    private

    def duck_volume
      (Segue::Player::MAX_VOLUME * (10**(-duck_db / 60.0))).round(1)
    end

    def duck_db
      (@preferences[:duck_db] || DUCK_DB).to_f.abs
    end

    def duck_seconds
      (@preferences[:duck_seconds] || DUCK_SECONDS).to_f
    end
  end
end
