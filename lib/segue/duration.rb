# frozen_string_literal: true

module Segue
  # Every time segue prints - player panel, queue listing, history - comes
  # from here so the whole app speaks one dialect. Durations are mm:ss,
  # widening to h:mm:ss for anything an hour or longer, and times of day are
  # a 24 hour clock. Both are fixed width, so columns of them line up instead
  # of jittering per track.
  module Duration
    module_function

    def clock(seconds)
      seconds = seconds.to_i
      hours = seconds / 3600
      minutes = (seconds % 3600) / 60
      return format("%<h>d:%<m>02d:%<s>02d", h: hours, m: minutes, s: seconds % 60) if hours.positive?

      format("%<m>02d:%<s>02d", m: minutes, s: seconds % 60)
    end

    def time_of_day(time)
      time.strftime("%H:%M:%S")
    end
  end
end
