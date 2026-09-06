# frozen_string_literal: true

require "erb"
require_relative "preferences"

module Segue
  # Where a track's bytes actually come from.
  #
  # The library keys every track by its path relative to the root it was
  # scanned from, which is also what an object store holds it under - so
  # pointing segue at a url serving that same tree is the whole of what it
  # takes to play a collection that isn't on this machine. mpv loads a url
  # exactly as it loads a path, so nothing below this knows the difference.
  #
  # A track with no key - queued from a file rather than found in the library -
  # is always played from where it sits.
  module Source
    module_function

    def base
      value = Segue::Preferences.new[:remote].to_s
      value unless value.empty?
    end

    def location(track, remote = base)
      key = track[:key]
      return track[:path].to_s unless remote && key

      "#{remote.chomp("/")}/#{escape(key)}"
    end

    def local?(location)
      !location.to_s.start_with?("http://", "https://")
    end

    # Whether a remote track is really there can't be known without asking for
    # it, so it is taken on trust. mpv failing to load one costs a few seconds
    # of silence; asking ahead would cost a request per queued track, every
    # time the queue is read.
    def available?(track, remote = base)
      where = location(track, remote)
      !local?(where) || File.exist?(where)
    end

    # Track names are full of spaces, hashes, ampersands and question marks,
    # any of which would end the url early or start a fragment. Escaping runs
    # per segment so the separators between them survive it.
    def escape(key)
      key.split("/").map { |segment| ERB::Util.url_encode(segment) }.join("/")
    end
  end
end
