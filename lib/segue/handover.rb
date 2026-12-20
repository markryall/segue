# frozen_string_literal: true

module Segue
  # When the playing track crossfades into the next one, going by the clock
  # as well as the position mpv reports.
  #
  # mpv stops reporting a new position once it has decoded to the end, with
  # the last quarter second or so still in the audio buffer - so a position
  # never reaches a mark in those last moments. While the position moves, it
  # says when the mark will come round; once it stops, that time still
  # stands. (A handover right at the end is a cut, which mpv does itself.)
  class Handover
    # How far short of the mark a position can stop and still be the end of
    # the track rather than a stall - a network one, say - part way through.
    FROZEN_SECONDS = 1.0

    def initialize(cues, clock)
      @cues = cues
      @clock = clock
    end

    def due?(position, overlap)
      now = @clock.call
      target = @cues.handover(overlap)
      if position != @last_position
        @last_position = position
        @due_at = now + (target - position)
      end
      return true if position >= target

      now >= @due_at && target - position <= FROZEN_SECONDS
    end

    # Seconds until it is due.
    def due_in(position, overlap)
      due?(position, overlap)
      [@due_at - @clock.call, 0].max
    end

    # A pause stops the position as surely as the end of a track does, so
    # when it is due is worked out afresh once the track plays again.
    def reset
      @last_position = @due_at = nil
    end
  end
end
