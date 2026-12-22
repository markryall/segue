# frozen_string_literal: true

require_relative "preferences"

module Segue
  # Evens out how loud tracks sound: each one is turned up or down by however
  # far its measured loudness is from a target, so a quiet 70s master and a
  # brickwalled 2000s one come out of the speakers at about the same level.
  #
  # The gain is applied as mpv's volume-gain, which sits on top of the volume
  # property the fades and ducking ramp - so the two never fight.
  module Loudness
    module_function

    # Where streaming services and most broadcast-ish playout land. Modern
    # masters measure well above it, so most tracks are turned down.
    DEFAULT_TARGET = -16.0
    # Kept clear of full scale when turning a track up. The peak measured is
    # the sample peak, which can sit a little under where the waveform really
    # peaks between samples, so this leaves room for that too.
    HEADROOM_DB = 1.0
    # mpv caps volume-gain at +12 by default anyway.
    MAX_BOOST_DB = 12.0

    # dB to play a track at, given its { lufs:, peak: } - none for a track
    # that hasn't been measured, or with evening out turned off. A quiet track
    # is only turned up as far as its peak allows, so it never clips.
    def gain(measured, target = self.target)
      return 0.0 unless measured && target

      gain = target - measured[:lufs]
      gain = [gain, [-measured[:peak] - HEADROOM_DB, 0.0].max, MAX_BOOST_DB].min if gain.positive?
      gain.round(1)
    end

    # The gain for a library track, from what a listen measured.
    def for(track, library)
      gain(track[:key] && library&.loudness([track[:key]])&.fetch(track[:key], nil))
    end

    # The target in LUFS, or nil when evening out is off.
    def target(preferences = Segue::Preferences.new)
      setting = preferences[:loudness]
      return DEFAULT_TARGET if setting.nil?

      setting.is_a?(Numeric) ? setting.to_f : nil
    end

    # segue loudness on|off|-14
    def command(value)
      preferences = Segue::Preferences.new
      case value
      when "on" then preferences[:loudness] = nil
      when "off" then preferences[:loudness] = false
      when /\A-?\d+(\.\d+)?\z/ then preferences[:loudness] = -value.to_f.abs
      end
      current = target(preferences)
      puts current ? "evening out loudness to #{current} LUFS" : "playing tracks at the loudness they were mastered at"
    end
  end
end
