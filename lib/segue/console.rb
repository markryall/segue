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
      Segue::MARK_KEY => :start_marking, Segue::UNMARK_KEY => :start_unmarking,
      Segue::HELP_KEY => :toggle_help
    }.freeze
    # Below each group's name in the help, so the keys line up.
    GROUP_WIDTH = 10

    def initialize(connection, screen: Segue::Screen.new)
      super
      @playlist = Segue::Playlist.new
    end

    private

    # The help stays up while keys are pressed, so they can be tried with it
    # in view; the help key or escape puts the playlist back.
    def press(key)
      return choose_cue(key) if @mode
      return @help = false if @help && key == "\e"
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
      return keys([[Segue::HELP_KEY, @help ? "hide keys" : "keys"], [Segue::QUIT_KEY, "leave"]]) unless @mode

      labels = Segue::CUE_KEYS.map { |key, cue| [key, Segue::CueCommand::LABELS[cue]] }
      [[11, @mode.to_s], [8, "   "]] + keys(labels + [%w[esc cancel]], gap: "  ")
    end

    def toggle_help
      @help = !@help
    end

    # Every key, a group to a line, over where the playlist goes.
    def help
      Segue.key_groups.flat_map do |name, pairs|
        [[11, name.ljust(GROUP_WIDTH)]] + help_keys(pairs) + [[0, "\n"]]
      end
    end

    # A pair with no label is a word joining the keys either side of it, and
    # a mark is named as segue cue names it.
    def help_keys(pairs)
      pairs.each_with_index.flat_map do |(key, label), index|
        gap = index.zero? ? [] : [[8, "  "]]
        next gap + [[8, key]] unless label

        gap + [[6, key], [8, " #{label.is_a?(Symbol) ? Segue::CueCommand::LABELS[label] : label}"]]
      end
    end

    def shut_down
      @connection.send_message(command: "shutdown")
      :leave
    end

    def panes
      first_start = @state[:next_start] && Time.at(@state[:next_start])
      below = help if @help
      below ||= @playlist.lines(@screen.list_rows - 1, first_start: first_start, overlap: @state[:overlap].to_i)
      list = Segue::CartStrip.lines(@state) + below
      { top: Segue::NowPlaying.lines(@state), list: list, footer: footer }
    end
  end
end
