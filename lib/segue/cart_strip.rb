# frozen_string_literal: true

require_relative "duration"
require_relative "paths"

module Segue
  # One line above the playlist: which cart set the digit keys fire, and the
  # carts playing now with how long each has left.
  module CartStrip
    module_function

    def lines(state)
      [[6, "Carts"], [8, "  "]] + set(state) + playing(state) + [[0, "\n"]]
    end

    def set(state)
      return [[8, "none - add a set in #{Segue::Paths.carts}"]] unless state[:cart_set]

      count = state[:cart_sets].to_i
      [[0, state[:cart_set]]] + (count > 1 ? [[8, " (#{state[:cart_set_number]}/#{count})"]] : [])
    end

    def playing(state)
      (state[:playing] || []).flat_map do |cart|
        left = cart[:loop] ? "loop" : Segue::Duration.clock(cart[:remaining].to_i)
        [[8, "   "], [10, "▶ #{cart[:key]} "], [0, cart[:label].to_s], [10, " #{left}"]]
      end
    end
  end
end
