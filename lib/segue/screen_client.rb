# frozen_string_literal: true

require_relative "screen"

module Segue
  # A screen on the daemon: draws the state it is sent and turns keys into
  # commands. Leaving one leaves the daemon - and the music - running.
  #
  # Subclasses say what to draw (panes) and what a key does (press, which
  # answers :leave to go).
  class ScreenClient
    def initialize(connection, screen: Segue::Screen.new)
      @connection = connection
      @screen = screen
      @state = { status: "Connecting" }
    end

    # No sleep in here - waiting for a key is the wait, so a keypress is acted
    # on when it happens rather than at the end of the next nap. News from the
    # daemon ends the wait too, so what it sends is drawn straight away.
    def run
      @screen.start
      loop do
        @state = latest_state || @state
        return :lost if @connection.closed?

        @screen.render(panes, artwork: artwork)
        return :left if handle(@screen.key(wake: [@connection.socket]).to_s) == :leave
      end
    ensure
      @screen.finish
      @connection.close
    end

    private

    # No key at all is the daemon waking the screen with news, which mustn't
    # be taken for a key - part way through marking, it would cancel it.
    def handle(key)
      press(key) unless key.empty?
    end

    def artwork
      nil
    end

    # Only the newest state matters - anything older has already been
    # superseded by the time the screen gets to draw it.
    def latest_state
      @connection.receive.reverse.find { |message| message[:type] == "state" }
    end

    def cart_command(key)
      return { command: "cart", key: key } if Segue::CART_KEYS.include?(key)

      { command: "cart_set", step: Segue::CART_SET_KEYS[key] } if Segue::CART_SET_KEYS.key?(key)
    end

    # The key itself picked out so it reads at a glance.
    def keys(pairs, gap: "   ")
      pairs.flat_map { |key, label| [[8, gap], [6, key], [8, " #{label}"]] }.drop(1)
    end
  end
end
