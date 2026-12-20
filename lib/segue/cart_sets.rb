# frozen_string_literal: true

require "yaml"
require_relative "paths"

module Segue
  # The cart sets: one yaml file each in SEGUE_HOME/carts, in the order of
  # their file names, each giving up to ten short sounds a key apiece.
  #
  #   name: Friday night
  #   carts:
  #     "1": { file: ids/station-id.mp3, label: Station ID }
  #     "0": { file: beds/talk.mp3, label: Talk bed, loop: true }
  #
  # A file is found relative to the set's own file unless it is absolute.
  module CartSets
    KEYS = %w[1 2 3 4 5 6 7 8 9 0].freeze

    Cart = Struct.new(:key, :label, :file, :loop, keyword_init: true) do
      def available?
        File.file?(file)
      end
    end

    Set = Struct.new(:name, :carts, keyword_init: true)

    module_function

    def load(dir = Segue::Paths.carts)
      Dir[File.join(dir, "*.{yml,yaml}")].filter_map { |path| read(path) }
    end

    # A set that can't be read is left out rather than taking the others
    # down with it - whatever is wrong with it goes in the daemon's log.
    def read(path)
      yaml = YAML.safe_load_file(path) || {}
      carts = (yaml["carts"] || {}).to_h { |key, cart| [key.to_s, cart] }.slice(*KEYS)
      Set.new(name: (yaml["name"] || File.basename(path, ".*")).to_s,
              carts: carts.to_h { |key, cart| [key, cart(key, cart, File.dirname(path))] })
    rescue Psych::Exception, NoMethodError, TypeError => e
      warn "skipping cart set #{path}: #{e.message}"
      nil
    end

    def cart(key, details, dir)
      details = { "file" => details } unless details.is_a?(Hash)
      file = File.expand_path(details["file"].to_s, dir)
      Cart.new(key: key, label: (details["label"] || File.basename(file, ".*")).to_s,
               file: file, loop: details["loop"] ? true : false)
    end
  end
end
