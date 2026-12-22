# frozen_string_literal: true

module Segue
  # The marks that say how a track is played on air, and what follows from
  # them: where it starts and stops, when the next track takes over, and how
  # far off the intro and outro are.
  #
  # Every mark is optional. A track with none plays from the top to the end of
  # the file and hands over the crossfade's length before it ends, which is
  # how segue played everything before there were cues.
  class Cues
    # In the order they fall in a track.
    NAMES = %i[cue_in intro segue outro cue_out].freeze

    # What each is called on the command line, where the long names would be
    # a chore to type.
    ALIASES = { "in" => :cue_in, "intro" => :intro, "next" => :segue, "segue" => :segue,
                "outro" => :outro, "out" => :cue_out }.freeze

    # A start-next mark this close to the end means the next track starts as
    # this one stops. Tag lengths are whole seconds and a listen measures to
    # the tenth, so the two never quite agree on where the end is.
    CUT_WITHIN = 1.0

    attr_reader :marks

    def self.name_for(text)
      ALIASES[text.to_s.downcase] || NAMES.find { |name| name.to_s == text.to_s.downcase }
    end

    # "1:02.5", "62.5" or "62" - minutes are optional, and so are fractions.
    def self.parse(text)
      return unless text.to_s.match?(/\A(\d+:)?\d+(\.\d+)?\z/)

      minutes, seconds = text.include?(":") ? text.split(":") : [0, text]
      (minutes.to_i * 60) + seconds.to_f
    end

    # Tenths of a second are worth showing for a mark, since a cue lands on a
    # beat rather than on a second.
    def self.clock(seconds)
      tenths = ((seconds.to_f * 10) + 1e-6).floor
      format("%<m>d:%<s>02d.%<t>d", m: tenths / 600, s: (tenths / 10) % 60, t: tenths % 10)
    end

    def initialize(length, marks = {})
      @length = length.to_f
      @marks = (marks || {}).transform_keys(&:to_sym).slice(*NAMES)
    end

    def start
      @marks[:cue_in].to_f
    end

    def finish
      [@marks[:cue_out] || @length, start].max
    end

    # How long the track plays for, from cue in to cue out.
    def length
      finish - start
    end

    def intro
      @marks[:intro]
    end

    def outro
      @marks[:outro]
    end

    # Where in the track the next one starts. With no overlap - crossfading is
    # off - that is the end, wherever the start-next mark is; otherwise it is
    # the mark, or the overlap's length before the end.
    def handover(overlap)
      return finish if overlap.zero?

      (@marks[:segue] || (finish - overlap)).clamp(start, finish)
    end

    # Whether this track fades out by itself before it ends - a start-next
    # mark short of the end - so the next one can come straight in over the
    # tail rather than being faded up underneath it.
    def fades_out?
      segue = @marks[:segue]
      segue ? !cut? && segue < finish : false
    end

    # Whether the next track cuts in rather than fading up: when it starts as
    # this one stops - a hard ending, with nothing to fade over.
    def cut?
      segue = @marks[:segue]
      segue ? segue >= finish - CUT_WITHIN : false
    end

    # How long the track is on air before the next one takes over.
    def air(overlap)
      handover(overlap) - start
    end

    # Seconds until a mark from a position in the track, or nil once it has
    # passed or when there is no such mark.
    def until(name, position)
      mark = @marks[name]
      return unless mark && position < mark

      mark - position
    end
  end
end
