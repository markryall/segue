# frozen_string_literal: true

module Segue
  # Listens to a track - decodes the whole of it, which is what makes this
  # slow and why it is a pass of its own rather than part of a scan - and
  # works out where its cue points fall from how loud it is along the way.
  #
  # ffmpeg measures the level in tenth of a second windows. Everything else
  # is worked out from that curve, so it can learn more about a track (its
  # loudness, say) without decoding it twice.
  module Analysis
    module_function

    WINDOW = 0.1
    # Below this is silence, whatever the track does elsewhere.
    SILENCE_DB = -50.0
    # The ending has started once a track falls this far below its body.
    FADE_DB = 12.0
    # Shorter than these is not worth a mark.
    MIN_TRIM = 0.2
    MIN_FADE = 1.0
    # A long fade still gets the next track in before the end of it, rather
    # than leaving a minute of quiet coda on air.
    MAX_FADE = 10.0

    # Mono at 8kHz is plenty to measure a level from and much less to chew
    # through. Each window's RMS level is printed as metadata on stdout.
    FILTER = [
      "aresample=8000", "asetnsamples=n=800:p=0",
      "astats=metadata=1:reset=1:measure_overall=RMS_level:measure_perchannel=none",
      "ametadata=mode=print:key=lavfi.astats.Overall.RMS_level:file=-"
    ].join(",")

    # [seconds, decibels] for every window, silence as -infinity.
    def levels(location)
      output = IO.popen(["ffmpeg", "-v", "error", "-nostdin", "-i", location, "-af", FILTER, "-f", "null", "-"],
                        err: File::NULL, &:read)
      parse(output)
    end

    def parse(output)
      output.scan(/pts_time:([\d.]+)\s+lavfi\.astats\.Overall\.RMS_level=(\S+)/).map do |time, level|
        [time.to_f, level.include?("inf") ? -Float::INFINITY : level.to_f]
      end
    end

    # Marks for whatever the curve shows: cue in past leading silence, cue out
    # before trailing silence, and start next where the ending fades below
    # the body of the track. A mark that would make no difference is left out.
    def cues(levels)
      sound = levels.select { |_, level| level >= SILENCE_DB }
      return {} if sound.empty?

      first = sound.first.first
      last = sound.last.first + WINDOW
      length = levels.last.first + WINDOW
      marks = {}
      marks[:cue_in] = first if first >= MIN_TRIM
      marks[:cue_out] = last if length - last >= MIN_TRIM
      fade = fade_start(sound, last)
      marks[:segue] = fade if fade
      marks.transform_values { |seconds| seconds.round(2) }
    end

    # The body is the median of the windows with sound in them. Walking back
    # from the end, the fade starts after the last window still near that.
    def fade_start(sound, last)
      levels = sound.map(&:last).sort
      threshold = levels[levels.length / 2] - FADE_DB
      loud = sound.reverse.find { |_, level| level >= threshold }
      return unless loud

      start = loud.first + WINDOW
      return if last - start < MIN_FADE

      [start, last - MAX_FADE].max
    end
  end
end
