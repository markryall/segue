# frozen_string_literal: true

require_relative "duration"

module Segue
  # The cart wall drawn as boxes: two rows of five, laid out like the number
  # row on a keyboard so a cart's place says which key fires it. Each box has
  # the key and label, the cart's length, and - while it plays - a countdown,
  # in a colour that stands out.
  module CartGrid
    ROWS = [%w[1 2 3 4 5], %w[6 7 8 9 0]].freeze
    GAP = 1
    MIN_CELL = 8
    PLAYING = 10
    IDLE = 8
    MISSING = 9

    module_function

    def lines(state, width)
      cell = [((width - (GAP * 4)) / 5), MIN_CELL].max
      carts = (state[:carts] || []).to_h { |cart| [cart[:key], cart] }
      playing = (state[:playing] || []).to_h { |cart| [cart[:key], cart] }
      header(state) + ROWS.flat_map do |keys|
        row(keys.map { |key| box(key, carts[key], playing[key], cell) })
      end
    end

    def header(state)
      return [[8, "no cart sets - add one in ~/.segue/carts"], [0, "\n\n"]] unless state[:cart_set]

      count = state[:cart_sets].to_i
      position = count > 1 ? "  #{state[:cart_set_number]} of #{count}" : ""
      [[6, state[:cart_set].to_s], [8, position], [0, "\n\n"]]
    end

    # Lays the boxes side by side, a line of each at a time.
    def row(boxes)
      boxes.first.length.times.flat_map do |line|
        parts = boxes.each_with_index.flat_map do |box, index|
          (index.zero? ? [] : [[0, " " * GAP]]) + box[line]
        end
        parts + [[0, "\n"]]
      end
    end

    # Four lines of [colour, text] parts, every one exactly as wide as a cell.
    def box(key, cart, playing, width)
      inner = width - 2
      colour = colour(cart, playing)
      [
        [[colour, "┌#{"─" * inner}┐"]],
        side(colour, [[6, key], [0, " "], [colour == IDLE ? 0 : colour, cart ? cart[:label].to_s : ""]], inner),
        side(colour, [[colour, status(cart, playing)]], inner),
        [[colour, "└#{"─" * inner}┘"]]
      ]
    end

    def colour(cart, playing)
      return PLAYING if playing
      return MISSING if cart && !cart[:available]

      IDLE
    end

    def status(cart, playing)
      return "" unless cart
      return "missing" unless cart[:available]
      return (playing[:loop] ? "▶ loop" : "▶ #{Segue::Duration.clock(playing[:remaining].to_i)}") if playing

      cart[:loop] ? "loop" : Segue::Duration.clock(cart[:length].to_i)
    end

    # Text clipped and padded to the inside of the box, between its sides.
    def side(colour, parts, inner)
      room = inner - 1
      fitted = parts.filter_map do |part_colour, text|
        text = text[0, [room, 0].max].to_s
        room -= text.length
        [part_colour, text] unless text.empty?
      end
      [[colour, "│ "]] + fitted + [[0, " " * [room, 0].max], [colour, "│"]]
    end
  end
end
