# frozen_string_literal: true

require_relative "duration"
require_relative "track"

module Segue
  # The top pane, drawn from the state the daemon sends: the clock, what the
  # player is doing, which preferences are on, and the playing track.
  module NowPlaying
    module_function

    def lines(state, now = Time.now)
      [
        [0, Segue::Duration.time_of_day(now)],
        [0, "\n"],
        [0, state[:status].to_s],
        [0, "\n"],
        [8, preferences(state)],
        [0, "\n"]
      ] + track_lines(state[:track], state[:remaining])
    end

    def preferences(state)
      %i[autoplay crossfade scrobble].map { |name| "#{state[name] ? "+" : "-"}#{name}" }.join(" ")
    end

    # Artist and album are left out entirely when the file had no such tag,
    # rather than rendering a dangling "by" or "from".
    def track_lines(track, remaining)
      return [] unless track

      remaining = remaining.to_i
      lines = [[2, Segue::Track.title(track)], [0, "\n"]]
      lines += [[0, "by "], [11, track[:artist]], [0, "\n"]] if Segue::Track.present?(track[:artist])
      lines += [[0, "from "], [6, track[:album]], [0, "\n"]] if Segue::Track.present?(track[:album])
      lines + [
        [remaining < 30 ? 9 : 5, Segue::Duration.clock(remaining)],
        [0, " of "],
        [0, Segue::Duration.clock(track[:length])],
        [0, " remaining\n"]
      ]
    end
  end
end
