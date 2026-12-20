# frozen_string_literal: true

require "socket"

RSpec.describe Segue::Daemon do
  # Unix socket paths are short - a hundred or so bytes - which the default
  # temp directory on macOS comes close to on its own.
  around do |example|
    Dir.mktmpdir("sg", "/tmp") { |dir| @path = File.join(dir, "player.sock") and example.run }
  end

  let(:controller) do
    Class.new do
      attr_reader :commands, :ticks

      def initialize
        @commands = []
        @ticks = 0
        @cleaned = false
      end

      def next = @ticks += 1
      def state = { status: "Now Playing", remaining: 42 }
      def command(name, **details) = @commands << (details.empty? ? name : [name, details])
      def cleanup = @cleaned = true
      def cleaned? = @cleaned
    end.new
  end

  let(:carts) do
    Class.new do
      attr_reader :fired, :switched

      def initialize
        @fired = []
        @switched = []
      end

      def state = { cart_set: "Friday" }
      def fire(key) = @fired << key
      def switch(step) = @switched << step
      def cleanup = nil
    end.new
  end

  def eventually(seconds = 2)
    deadline = Time.now + seconds
    until (result = yield)
      raise "timed out" if Time.now > deadline

      sleep 0.02
    end
    result
  end

  def start
    @daemon = described_class.new(controller: controller, path: @path, carts: carts)
    @thread = Thread.new { @daemon.run(signals: false) }
    eventually { described_class.running?(@path) }
  end

  def client
    Segue::Connection.new(UNIXSocket.new(@path))
  end

  def next_state(connection)
    eventually { connection.receive.last }
  end

  after do
    @daemon&.stop
    @thread&.join(2)
  end

  it "sends every client the player's state" do
    start

    expect(next_state(client)).to eq(type: "state", status: "Now Playing", remaining: 42, cart_set: "Friday")
  end

  it "comes round sooner than a tick when a handover is due before then" do
    controller.define_singleton_method(:wake_in) { 0.02 }
    start
    sleep 0.5

    expect(controller.ticks).to be > 15
  end

  it "keeps going when a tick goes wrong, and says so once in the log" do
    ticks = 0
    controller.define_singleton_method(:next) do
      ticks += 1
      raise Segue::Mpv::Error, "loadfile: invalid parameter"
    end

    expect do
      start
      sleep 0.6
    end.to output(/Segue::Mpv::Error: loadfile: invalid parameter/).to_stderr

    expect(ticks).to be > 2
    expect(described_class.running?(@path)).to be(true)
  end

  it "keeps the controller ticking with nobody connected" do
    start

    expect(eventually { controller.ticks > 2 }).to be(true)
  end

  it "hands commands from a client to the controller" do
    start
    connection = client
    connection.send_message(command: "skip")

    expect(eventually { controller.commands.first }).to eq("skip")
  end

  it "fires a cart and moves between cart sets for a client" do
    start
    connection = client
    connection.send_message(command: "cart", key: "3")
    connection.send_message(command: "cart_set", step: -1)

    expect(eventually { carts.fired.first }).to eq("3")
    expect(eventually { carts.switched.first }).to eq(-1)
  end

  it "keeps playing when a client goes away" do
    start
    client.close
    connection = client

    expect(next_state(connection)).to include(status: "Now Playing")
    expect(controller.cleaned?).to be(false)
  end

  it "stops when a client asks it to shut down, cleaning up the player and its socket" do
    start
    client.send_message(command: "shutdown")

    expect(@thread.join(2)).to be_truthy
    expect(controller.cleaned?).to be(true)
    expect(File.exist?(@path)).to be(false)
  end

  it "refuses to start when another daemon is already listening" do
    start
    second = described_class.new(controller: controller, path: @path, carts: carts)

    expect { second.run(signals: false) }.to raise_error(described_class::AlreadyRunning)
    expect(described_class.running?(@path)).to be(true)
  end

  it "clears away the socket a crashed daemon left behind" do
    UNIXServer.new(@path).close
    start

    expect(next_state(client)).to include(status: "Now Playing")
  end

  describe "Segue::Client.command" do
    it "hands a command straight to a running daemon" do
      start

      expect(Segue::Client.command(:skip, @path)).to be(true)
      expect(eventually { controller.commands.first }).to eq("skip")
    end

    it "carries the details of a command along with it" do
      start

      Segue::Client.command(:mark, @path, cue: :intro)

      expect(eventually { controller.commands.first }).to eq(["mark", { cue: "intro" }])
    end

    it "says so when there is no daemon to send it to" do
      expect(Segue::Client.command(:skip, @path)).to be(false)
    end
  end

  describe ".running?" do
    it "is false with no socket at all" do
      expect(described_class.running?(@path)).to be(false)
    end

    it "is false for a socket nothing is listening on" do
      UNIXServer.new(@path).close

      expect(described_class.running?(@path)).to be(false)
    end
  end
end
