# frozen_string_literal: true

require_relative "cart_grid"
require_relative "keys"
require_relative "screen_client"

module Segue
  # segue carts: the whole cart wall on a screen of its own, beside the
  # player in another pane or on another monitor. Only the cart keys work
  # here, so nothing pressed at the wall can touch what's on air.
  class CartWall < Segue::ScreenClient
    private

    def press(key)
      return :leave if key == Segue::QUIT_KEY

      message = cart_command(key)
      @connection.send_message(message) if message
    end

    def panes
      footer = keys([["1-0", "fire/stop"], ["[/]", "carts"], [Segue::QUIT_KEY, "leave"]])
      { body: Segue::CartGrid.lines(@state, @screen.width), footer: footer }
    end
  end
end
