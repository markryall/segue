# frozen_string_literal: true

require "rainbow"
require_relative "artwork"
require_relative "duration"
require_relative "paths"
require_relative "track"
require_relative "preferences"
require_relative "scrobbler"

module Segue
  class Notifiers
    def initialize
      @preferences = Segue::Preferences.new
      @history = Segue::Paths.history
    end

    def track_suspended
      @preferences[:started] = nil
    end

    def track_resumed(track, elapsed)
      return unless track

      track[:start_time] = Time.now - elapsed
      @preferences[:started] = track[:start_time].to_i
    end

    def track_started(track)
      return unless track

      track[:start_time] = Time.now
      @preferences[:started] = track[:start_time].to_i
      scrobbler&.now_playing(track[:artist], track[:title])
      terminal_notify(
        message: notification_message(track),
        title: "Now Playing",
        image: Segue::Artwork.for(track)
      )

      File.open(@history, "a") { |file| file.puts history_line(track) }
    end

    def track_finished(track)
      @preferences[:started] = nil

      return unless track

      scrobbler&.scrobble(track[:artist], track[:title], timestamp: track[:start_time].to_i)
    end

    private

    def notification_message(track)
      title = Segue::Track.title(track)
      Segue::Track.present?(track[:artist]) ? "#{title} by #{track[:artist]}" : title
    end

    def history_line(track)
      parts = [display_time(track[:start_time]), Rainbow(Segue::Track.title(track)).green]
      parts += ["by", Rainbow(track[:artist]).yellow] if Segue::Track.present?(track[:artist])
      parts += ["from", Rainbow(track[:album]).cyan] if Segue::Track.present?(track[:album])
      parts << "(#{Segue::Duration.clock(track[:length])})"
      parts.join(" ")
    end

    # History is read back days later, so unlike the other places segue shows
    # a time, each line carries the date as well - nothing about "09:15:00"
    # says which day the track was played on.
    def display_time(time)
      "#{time.strftime("%Y-%m-%d")} #{Segue::Duration.time_of_day(time)}"
    end

    def terminal_notify(message:, title:, image: nil)
      return if `which terminal-notifier`.empty?

      arguments = ["-group", "segue", "-message", message, "-title", title]
      arguments += ["-contentImage", image] if image
      system("terminal-notifier", *arguments, out: File::NULL, err: File::NULL)
    end

    def scrobbler
      Segue::Scrobbler.load if @preferences.scrobble?
    end
  end
end
