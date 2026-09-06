# frozen_string_literal: true

require "net/http"
require "uri"
require_relative "artwork"
require_relative "source"

module Segue
  # Warms whatever the next track needs before the crossfade asks for it.
  #
  # A crossfade starts the incoming track five seconds before the outgoing one
  # ends. That is ample from a local disk and nothing like enough to open a
  # connection to the other side of the world and buffer from it, so the fade
  # would ramp up silence. Reading the track ahead of time puts it in the cache
  # of whatever is serving it, which turns a latency problem into a bandwidth
  # one - and bandwidth has the whole of the previous track to work with.
  module Prefetch
    # Enough to have something buffered, and enough to make a caching proxy
    # open the file - which is what starts it pulling the rest down.
    READ_LIMIT = 2 * 1024 * 1024
    OPEN_TIMEOUT = 5
    READ_TIMEOUT = 20

    module_function

    def call(track)
      return nil unless track

      Thread.new do
        where = Segue::Source.location(track)
        fetch(where) unless Segue::Source.local?(where)
        Segue::Artwork.for(track)
      rescue StandardError
        # Nothing here is worth interrupting playback for - the load that
        # follows will fail or succeed on its own merits either way.
        nil
      end
    end

    # A ranged request rather than reading and abandoning the whole body, so
    # the connection is finished with rather than dropped mid-response.
    def fetch(location)
      uri = URI.parse(location)
      request = Net::HTTP::Get.new(uri)
      request["Range"] = "bytes=0-#{READ_LIMIT - 1}"
      options = { use_ssl: uri.scheme == "https", open_timeout: OPEN_TIMEOUT, read_timeout: READ_TIMEOUT }
      Net::HTTP.start(uri.host, uri.port, **options) { |http| http.request(request, &:read_body) }
    end
  end
end
