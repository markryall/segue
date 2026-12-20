# frozen_string_literal: true

require_relative "client"
require_relative "now_playing"
require_relative "paths"
require_relative "playlist"
require_relative "screen"

module Segue
  # The player's screen: a client of the daemon that draws what it is sent
  # and sends back the keys that are pressed. Leaving it leaves the music
  # playing; shutting down stops the daemon too.
  class Console
    def initialize(connection, screen: Segue::Screen.new)
      @connection = connection
      @screen = screen
      @playlist = Segue::Playlist.new
      @state = { status: "Connecting" }
    end

    # No sleep in here - waiting for a key is the wait, so a keypress is acted
    # on when it happens rather than at the end of the next nap.
    def run
      @screen.start
      loop do
        @state = latest_state || @state
        return :lost if @connection.closed?

        @screen.render(panes, artwork: @state[:artwork])
        return :left if press(@screen.key(wake: [@connection.socket]).to_s) == :leave
      end
    ensure
      @screen.finish
      @connection.close
    end

    private

    def press(key)
      return :leave if key == Segue::QUIT_KEY
      return shut_down if key == Segue::SHUTDOWN_KEY

      @connection.send_message(command: Segue::KEYS[key]) if Segue::KEYS.key?(key)
      @playlist.send(Segue::PLAYLIST_KEYS[key]) if Segue::PLAYLIST_KEYS.key?(key)
    end

    def shut_down
      @connection.send_message(command: "shutdown")
      :leave
    end

    # Only the newest state matters - anything older has already been
    # superseded by the time the screen gets to draw it.
    def latest_state
      @connection.receive.reverse.find { |message| message[:type] == "state" }
    end

    def panes
      first_start = @state[:next_start] && Time.at(@state[:next_start])
      list = @playlist.lines(@screen.list_rows, first_start: first_start, overlap: @state[:overlap].to_i)
      { top: Segue::NowPlaying.lines(@state), list: list, footer: Segue.footer }
    end
  end
end
