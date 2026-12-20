# frozen_string_literal: true

require_relative "cues"

module Segue
  # Setting and clearing the playing track's cue points as it plays, for the
  # controller that includes it. The position comes from mpv as the command
  # arrives rather than from whatever a screen last saw, which can be a tick
  # out of date by the time the key is pressed.
  #
  # A mark is set by hand, so it wins over one a listen found, and it takes
  # effect at once: the countdowns, the handover, and where mpv stops the
  # track all follow it.
  module LiveCues
    # Whether the playing track can carry marks - it has to be in the library.
    def markable?
      !!(@track && @track[:key] && library)
    end

    def mark(name)
      return unless markable? && (name = Segue::Cues::NAMES.find { |known| known.to_s == name.to_s })

      library.set_cue(@track[:key], name, @player.position.round(2))
      refresh_cues
    end

    def unmark(name)
      return unless markable? && (name = Segue::Cues::NAMES.find { |known| known.to_s == name.to_s })

      library.clear_cue(@track[:key], name)
      refresh_cues
    end

    private

    # mpv will stop a track at a new cue out without reloading it - its end
    # option takes effect on the file already playing.
    def refresh_cues
      @cues = cues_for(@track)
      @handover = Segue::Handover.new(@cues, @clock)
      @player.finish_at(@cues.marks[:cue_out])
    end
  end
end
