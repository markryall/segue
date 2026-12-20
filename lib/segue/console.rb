# frozen_string_literal: true

require_relative "cart_strip"
require_relative "client"
require_relative "cue_command"
require_relative "now_playing"
require_relative "paths"
require_relative "playlist"
require_relative "screen"

module Segue
  # The player's screen: a client of the daemon that draws what it is sent
  # and sends back the keys that are pressed. Leaving it leaves the music
  # playing; shutting down stops the daemon too.
  class Console
    SPECIAL = {
      Segue::QUIT_KEY => :leave, Segue::SHUTDOWN_KEY => :shut_down,
      Segue::MARK_KEY => :start_marking, Segue::UNMARK_KEY => :start_unmarking
    }.freeze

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

    # No key at all is the daemon waking the screen with news, which mustn't
    # be taken for a key - part way through marking, it would cancel it.
    def press(key)
      return if key.empty?
      return choose_cue(key) if @mode
      return send(SPECIAL[key]) if SPECIAL.key?(key)
      return @playlist.send(Segue::PLAYLIST_KEYS[key]) if Segue::PLAYLIST_KEYS.key?(key)

      message = command_for(key)
      @connection.send_message(message) if message
    end

    # What a key asks of the daemon, if anything.
    def command_for(key)
      return { command: "cart", key: key } if Segue::CART_KEYS.include?(key)
      return { command: "cart_set", step: Segue::CART_SET_KEYS[key] } if Segue::CART_SET_KEYS.key?(key)

      { command: Segue::KEYS[key] } if Segue::KEYS.key?(key)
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

    def keys(pairs, gap: "   ")
      pairs.flat_map { |key, label| [[8, gap], [6, key], [8, " #{label}"]] }.drop(1)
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
      list = Segue::CartStrip.lines(@state) +
             @playlist.lines(@screen.list_rows - 1, first_start: first_start, overlap: @state[:overlap].to_i)
      { top: Segue::NowPlaying.lines(@state), list: list, footer: footer }
    end
  end
end
