# frozen_string_literal: true

require "open3"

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
    # Below this is silence in a track of ordinary loudness. A quiet recording
    # gets a floor this far under its body instead, or its fade would count
    # as silence long before it had finished.
    SILENCE_DB = -50.0
    QUIET_RANGE_DB = 30.0
    # Anything above this counts towards working out how loud the body is -
    # it leaves out digital silence and nothing else.
    AUDIBLE_DB = -90.0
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

    # The same decode, split: one side thinned out for the level curve, the
    # other left at full quality for EBU R128 loudness, which weights the high
    # end the thinned side has thrown away. ebur128 prints its summary to
    # stderr when it finishes. Sample peak rather than true peak: true peak
    # oversamples, which made the whole listen about four times slower.
    GRAPH = "[0:a]asplit[curve][r128];[curve]#{FILTER}[levels];[r128]ebur128=peak=sample[loudness]".freeze

    # Quieter than this is ebur128 finding nothing to measure - silence.
    LOUDNESS_FLOOR = -70.0

    # [seconds, decibels] for every window, silence as -infinity.
    def levels(location)
      listen(location)[:levels]
    end

    # The level curve, and the integrated loudness (LUFS) and sample peak
    # (dBFS) of the whole track - loudness is nil when there was nothing to
    # measure.
    def listen(location)
      command = ["ffmpeg", "-nostdin", "-hide_banner", "-nostats", "-i", location, "-filter_complex", GRAPH,
                 "-map", "[levels]", "-f", "null", "-", "-map", "[loudness]", "-f", "null", "-"]
      out, err, = Open3.capture3(*command)
      { levels: parse(text(out)), loudness: loudness(text(err)) }
    end

    # ffmpeg echoes a file's tags as they are, and older ones are often in
    # Latin-1 rather than UTF-8 - which would make any regex over the output
    # raise. Only the ASCII ffmpeg writes itself is read, so the rest can go.
    def text(output)
      output.dup.force_encoding(Encoding::UTF_8).scrub("?")
    end

    def loudness(summary)
      summary = summary[/Summary:.*/m] or return
      lufs = summary[/^\s*I:\s*(-?[\d.]+) LUFS/, 1]&.to_f
      peak = summary[/^\s*Peak:\s*(-?[\d.]+) dBFS/, 1]&.to_f
      return unless lufs && peak && lufs > LOUDNESS_FLOOR

      { lufs: lufs, peak: peak }
    end

    def parse(output)
      output.scan(/pts_time:([\d.]+)\s+lavfi\.astats\.Overall\.RMS_level=(\S+)/).map do |time, level|
        [time.to_f, level.include?("inf") ? -Float::INFINITY : level.to_f]
      end
    end

    # Marks for whatever the curve shows: cue in past leading silence, cue out
    # before trailing silence, and start next where the ending fades below
    # the body of the track - or, when it doesn't fade, right at the end, which
    # makes the handover a cut. A trim that would make no difference is left
    # out.
    def cues(levels)
      body = body(levels)
      return {} unless body

      floor = [SILENCE_DB, body - QUIET_RANGE_DB].min
      sound = levels.select { |_, level| level >= floor }

      first = sound.first.first
      last = sound.last.first + WINDOW
      length = levels.last.first + WINDOW
      marks = {}
      marks[:cue_in] = first if first >= MIN_TRIM
      marks[:cue_out] = last if length - last >= MIN_TRIM
      # No fade is a hard ending, and the next track starts as this one stops.
      marks[:segue] = fade_start(sound, last, body - FADE_DB) || last
      marks.transform_values { |seconds| seconds.round(2) }
    end

    # How loud the track is for most of it: the median of every window that
    # isn't digital silence.
    def body(levels)
      audible = levels.map(&:last).select { |level| level > AUDIBLE_DB }.sort
      audible[audible.length / 2] unless audible.empty?
    end

    # Walking back from the end, the fade starts after the last window still
    # near the body.
    def fade_start(sound, last, threshold)
      loud = sound.reverse.find { |_, level| level >= threshold }
      return unless loud

      start = loud.first + WINDOW
      return if last - start < MIN_FADE

      [start, last - MAX_FADE].max
    end
  end
end
