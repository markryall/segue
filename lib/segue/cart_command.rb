# frozen_string_literal: true

require_relative "cart_sets"
require_relative "client"
require_relative "paths"
require_relative "preferences"

module Segue
  # segue cart: fire a cart, move between sets, or see what is in one.
  #
  #   segue cart         list the current set
  #   segue cart 3       fire (or stop) the cart on 3
  #   segue cart next    the next set (prev for the one before)
  module CartCommand
    STEPS = { "next" => 1, "prev" => -1, "previous" => -1 }.freeze

    module_function

    def call(args, output: $stdout)
      arg = args.first.to_s
      return list(output) if arg.empty?
      return send_command(output, :cart, key: arg) if Segue::CartSets::KEYS.include?(arg)
      return send_command(output, :cart_set, step: STEPS[arg]) if STEPS.key?(arg)

      output.puts "a cart is fired by its key, 1 to 0 - or next and prev move between sets"
    end

    def send_command(output, command, **details)
      output.puts "the player is not running" unless Segue::Client.command(command, **details)
    end

    def list(output)
      sets = Segue::CartSets.load
      return output.puts("no cart sets - add one to #{Segue::Paths.carts}") if sets.empty?

      set = sets.find { |candidate| candidate.name == Segue::Preferences.new[:cart_set] } || sets.first
      output.puts "#{set.name} (#{sets.index(set) + 1} of #{sets.length})"
      Segue::CartSets::KEYS.filter_map { |key| set.carts[key] }.each { |cart| output.puts line(cart) }
    end

    def line(cart)
      notes = [("loops" if cart.loop), ("missing #{cart.file}" unless cart.available?)].compact
      "  #{cart.key}  #{cart.label}#{"  (#{notes.join(", ")})" unless notes.empty?}"
    end
  end
end
