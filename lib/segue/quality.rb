# frozen_string_literal: true

require "open3"
require "rainbow"

module Segue
  # How good a file really sounds, whatever bitrate it claims.
  #
  # An mp3 encoder throws away everything above some frequency, lower the
  # lower its bitrate, which leaves a cliff in the spectrum. Encoding the
  # result again at 320 doesn't bring back what is above it, so the cliff
  # gives away what the file once was. An old recording with nothing up there
  # fades out gently instead, and is taken at its word.
  module Quality
    module_function

    BANDS = [15_000, 15_500, 16_000, 16_500, 17_000, 17_500, 18_000, 18_500, 19_000, 19_500, 20_000, 20_500].freeze
    EXCERPT = 30
    FADE = 0.5
    # How far the level has to fall within a kilohertz to be a cliff. Tried on
    # encodes made for the purpose: gentle recordings reach about 17, and
    # nearly every encode of anything with some treble passes 20.
    CLIFF_DB = 20.0
    SILENCE_DB = -150.0

    # Where LAME's cliff is found for each bitrate - the band it starts to fall in.
    BITRATES = { 16_000 => 128, 17_000 => 160, 18_000 => 192, 19_000 => 256 }.freeze
    LOSSLESS = /\A(flac|alac|pcm_\w+|ape|wavpack)\z/
    # What a lossless file is recorded as: a cd's bitrate.
    LOSSLESS_KBPS = 1411

    # Bands of sound at and above each frequency, measured separately. Faded
    # in and out first: starting part way through a track is a click, and a
    # click has something at every frequency, which fills in what a cliff cut.
    def graph(seconds)
      fades = "afade=t=in:d=#{FADE},afade=t=out:st=#{[seconds - FADE, 0].max}:d=#{FADE}"
      split = "[0:a]aresample=44100,aformat=channel_layouts=mono,#{fades},asplit=#{BANDS.length}"
      bands = BANDS.map do |band|
        "[in#{band}]firequalizer=gain='if(gte(f,#{band}),0,-150)':delay=0.02," \
          "astats=measure_perchannel=none:measure_overall=RMS_level[out#{band}]"
      end
      "#{split}#{BANDS.map { |band| "[in#{band}]" }.join};#{bands.join(";")}"
    end

    # { codec:, bitrate:, cliff:, kbps: } from the middle of a track, or nil
    # for one ffmpeg can't read. kbps is what it sounds like.
    def measure(path, length)
      seconds = length.to_i.positive? ? [length, EXCERPT].min : EXCERPT
      start = [(length.to_f - EXCERPT) / 2, 0].max
      outputs = BANDS.flat_map { |band| ["-map", "[out#{band}]", "-f", "null", "-"] }
      _, log, = Open3.capture3("ffmpeg", "-nostdin", "-hide_banner", "-nostats", "-ss", start.to_s, "-t", seconds.to_s,
                               "-i", path, "-filter_complex", graph(seconds), *outputs)
      parse(log.dup.force_encoding(Encoding::UTF_8).scrub("?"))
    end

    def parse(log)
      stream = log[/^\s*Stream #\S+ Audio: .*/] or return
      codec = stream[/Audio: (\w+)/, 1]
      bitrate = (stream[%r{(\d+) kb/s}, 1] || log[%r{^\s*Duration:.*bitrate: (\d+) kb/s}, 1])&.to_i
      cliff = cliff(levels(log))
      { codec: codec, bitrate: bitrate, cliff: cliff, kbps: kbps(codec, bitrate, cliff) }
    end

    # ffmpeg numbers the filters in the order they appear in the graph, but
    # reports them in whatever order they finish.
    def levels(log)
      found = log.scan(/_astats_(\d+) .*RMS level dB: (\S+)/)
      found.sort_by { |index, _| index.to_i }.map { |_, level| level.include?("inf") ? SILENCE_DB : level.to_f }
    end

    # The band a cliff starts from. The lowest is the one that counts, since a
    # file encoded twice has the second encoder's above it. A fall is noticed
    # a band or two before its steepest part, which is where the cliff is.
    def cliff(levels)
      return unless levels.length == BANDS.length

      drops = levels.each_cons(3).map { |from, _, to| from - to }
      first = drops.index { |drop| drop >= CLIFF_DB } or return
      BANDS[(first..[first + 2, drops.length - 1].min).max_by { |index| drops[index] }]
    end

    def kbps(codec, bitrate, cliff)
      claimed = codec.match?(LOSSLESS) ? LOSSLESS_KBPS : bitrate.to_i
      _, sounds_like = BITRATES.find { |band, _| cliff && cliff <= band }
      [claimed, sounds_like].compact.min
    end

    def label(kbps)
      return unless kbps

      kbps >= LOSSLESS_KBPS ? "lossless" : "#{kbps}k"
    end

    # In red for a track that would let a show down, and yellow for one that might.
    def coloured(quality)
      kbps = quality && quality[:kbps] or return
      label = Rainbow(label(kbps))
      return label.red if kbps < 160

      kbps < 192 ? label.yellow : label.faint
    end
  end
end
