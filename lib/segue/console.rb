# frozen_string_literal: true

require_relative "cart_strip"
require_relative "client"
require_relative "cue_command"
require_relative "now_playing"
require_relative "paths"
require_relative "playlist"
require_relative "screen"
require_relative "screen_client"

module Segue
  # The player's screen: a client of the daemon that draws what it is sent
  # and sends back the keys that are pressed. Leaving it leaves the music
  # playing; shutting down stops the daemon too.
  class Console < Segue::ScreenClient
    SPECIAL = {
      Segue::QUIT_KEY => :leave, Segue::SHUTDOWN_KEY => :shut_down,
      Segue::MARK_KEY => :start_marking, Segue::UNMARK_KEY => :start_unmarking
    }.freeze

    def initialize(connection, screen: Segue::Screen.new)
      super
      @playlist = Segue::Playlist.new
    end

    private

    def press(key)
      return choose_cue(key) if @mode
      return send(SPECIAL[key]) if SPECIAL.key?(key)
      return @playlist.send(Segue::PLAYLIST_KEYS[key]) if Segue::PLAYLIST_KEYS.key?(key)

      message = command_for(key)
      @connection.send_message(message) if message
    end

    # What a key asks of the daemon, if anything.
    def command_for(key)
      cart_command(key) || ({ command: Segue::KEYS[key] } if Segue::KEYS.key?(key))
    end

    def artwork
      @state[:artwork]
    end

    def leave
      :leave
    end

    # Only a track in the library can carry marks, so there is nothing to
    # choose for anything else.
    def start_marking
      @mode = :mark if @state[:markable]
    end

    def start_unmarking
      @mode = :unmark if @state[:markable]
    end

    # The key after m or M says which mark. Anything else - escape, say -
    # leaves it be.
    def choose_cue(key)
      cue = Segue::CUE_KEYS[key]
      @connection.send_message(command: @mode, cue: cue) if cue
      @mode = nil
    end

    # What the keys do, the key itself picked out so it reads at a glance -
    # or, part way through marking, which key is which mark.
    def footer
      return keys(Segue.shortcuts) unless @mode

      labels = Segue::CUE_KEYS.map { |key, cue| [key, Segue::CueCommand::LABELS[cue]] }
      [[11, @mode.to_s], [8, "   "]] + keys(labels + [%w[esc cancel]], gap: "  ")
    end

    def shut_down
      @connection.send_message(command: "shutdown")
      :leave
    end

    def panes
      first_start = @state[:next_start] && Time.at(@state[:next_start])
      list = Segue::CartStrip.lines(@state) +
             @playlist.lines(@screen.list_rows - 1, first_start: first_start, overlap: @state[:overlap].to_i)
      { top: Segue::NowPlaying.lines(@state), list: list, footer: footer }
    end
  end
end
