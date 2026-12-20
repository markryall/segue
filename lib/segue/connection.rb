# frozen_string_literal: true

require "json"

module Segue
  # One end of a socket between the daemon and a client, speaking one JSON
  # object per line - the same framing mpv uses on its own socket.
  #
  # Nothing here blocks. Reads take whatever has arrived and hand back the
  # complete messages in it; writes go out as far as the socket will take
  # them and the rest waits for the next flush, so one slow client cannot
  # hold the daemon's loop up.
  class Connection
    CHUNK = 65_536
    # A client this far behind is not reading at all, and is let go rather
    # than left to grow the buffer without end.
    BACKLOG = 1_048_576

    attr_reader :socket

    def initialize(socket)
      @socket = socket
      @incoming = +""
      @outgoing = +""
      @closed = false
      @deaf = false
    end

    def closed?
      @closed
    end

    def send_message(message)
      return if @closed || @deaf

      @outgoing << JSON.generate(message) << "\n"
      return close if @outgoing.bytesize > BACKLOG

      flush
    end

    # A peer that has hung up can still have left something to read - a
    # command sent just before it went - so a failed write only stops the
    # writing. The connection closes when the read finds the end.
    def flush
      until @outgoing.empty? || @closed || @deaf
        written = @socket.write_nonblock(@outgoing, exception: false)
        break if written == :wait_writable

        @outgoing = @outgoing.byteslice(written..)
      end
    rescue Errno::EPIPE, Errno::ECONNRESET
      @deaf = true
      @outgoing.clear
    rescue IOError
      close
    end

    # The messages that have arrived in full. A line still coming stays
    # buffered for the next read.
    def receive
      read
      messages = []
      while (newline = @incoming.index("\n"))
        line = @incoming.slice!(0..newline).strip
        messages << JSON.parse(line, symbolize_names: true) unless line.empty?
      end
      messages
    rescue JSON::ParserError
      messages
    end

    def close
      @closed = true
      @socket.close unless @socket.closed?
    end

    private

    def read
      loop do
        data = @socket.read_nonblock(CHUNK, exception: false)
        return if data == :wait_readable
        return close if data.nil?

        @incoming << data
      end
    rescue Errno::ECONNRESET, IOError
      close
    end
  end
end
