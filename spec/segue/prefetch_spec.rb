# frozen_string_literal: true

require "socket"

# Stands in for whatever is serving the collection - records what was asked
# for, and answers with a few bytes so the request completes.
class FakeServer
  attr_reader :requests

  def initialize
    @server = TCPServer.new("127.0.0.1", 0)
    @requests = []
    @thread = Thread.new { serve }
  end

  def base
    "http://127.0.0.1:#{@server.addr[1]}"
  end

  def stop
    @thread&.kill
    @server.close unless @server.closed?
  end

  private

  def serve
    loop do
      client = @server.accept
      @requests << read_request(client)
      body = "audio bytes"
      client.print "HTTP/1.1 206 Partial Content\r\nContent-Length: #{body.bytesize}\r\n\r\n#{body}"
      client.close
    end
  end

  def read_request(client)
    target = client.gets.to_s.split[1]
    headers = {}
    while (line = client.gets) && line != "\r\n"
      name, value = line.split(":", 2)
      headers[name.to_s.downcase] = value.to_s.strip
    end
    [target, headers]
  end
end

RSpec.describe Segue::Prefetch, :sandboxed do
  let(:server) { FakeServer.new }

  after { server.stop }

  describe ".fetch" do
    it "asks for the start of the track rather than the whole of it" do
      described_class.fetch("#{server.base}/aphex/xtal.flac")
      target, headers = server.requests.first

      expect(target).to eq("/aphex/xtal.flac")
      expect(headers["range"]).to eq("bytes=0-#{described_class::READ_LIMIT - 1}")
    end

    it "asks for the escaped url, so a track with spaces in its name arrives" do
      described_class.fetch("#{server.base}/The%20xx/01%20Intro.mp3")

      expect(server.requests.first.first).to eq("/The%20xx/01%20Intro.mp3")
    end
  end

  describe ".call" do
    it "has nothing to warm at the end of the queue" do
      expect(described_class.call(nil)).to be_nil
    end

    it "warms a remote track" do
      Segue::Preferences.new[:remote] = server.base
      described_class.call(key: "aphex/xtal.flac", path: "/gone/xtal.flac").join

      expect(server.requests.map(&:first)).to include("/aphex/xtal.flac")
    end

    it "does not go near the network for a track that is already local" do
      described_class.call(path: __FILE__).join

      expect(server.requests).to be_empty
    end

    # a track that has gone, a server that is down - neither is worth taking
    # playback down with it, since the load that follows will report it anyway
    it "swallows a warm-up that fails" do
      Segue::Preferences.new[:remote] = "http://127.0.0.1:1"

      expect { described_class.call(key: "a.flac", path: "/gone/a.flac").join }.not_to raise_error
    end
  end
end
