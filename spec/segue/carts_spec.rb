# frozen_string_literal: true

RSpec.describe Segue::Carts, :sandboxed do
  # Stands in for a cart's mpv: remembers what it was told and plays until
  # the spec says it has finished.
  let(:fake_mpv) do
    Class.new do
      attr_reader :loaded, :properties, :commands
      attr_accessor :finished

      def initialize
        @properties = {}
        @commands = []
        @finished = true
      end

      def set(name, value) = @properties[name] = value
      def command(*args) = @commands << args

      def load(path, **)
        @loaded = path
        @finished = false
      end

      def get(name)
        { "idle-active" => @finished, "duration" => 10.0, "time-pos" => 3.2 }[name]
      end

      def close = nil
    end
  end

  let(:spawned) { [] }
  let(:spawner) do
    lambda do |name|
      mpv = fake_mpv.new
      spawned << [name, mpv]
      [mpv, instance_double(Segue::MpvProcess, terminate: nil)]
    end
  end

  let(:cart_file) { File.join(Segue::Paths.home, "id.mp3").tap { |path| FileUtils.touch(path) } }

  def cart(key, label, loop: false, file: cart_file)
    Segue::CartSets::Cart.new(key: key, label: label, file: file, loop: loop)
  end

  let(:sets) do
    [
      Segue::CartSets::Set.new(name: "Friday", carts: { "1" => cart("1", "ID"), "0" => cart("0", "Bed", loop: true) }),
      Segue::CartSets::Set.new(name: "Saturday", carts: { "1" => cart("1", "Other") })
    ]
  end

  let(:carts) { described_class.new(loader: -> { sets }, spawner: spawner) }

  it "starts no mpv until a cart is fired" do
    carts

    expect(spawned).to be_empty
  end

  it "plays a cart at full volume on an mpv of its own" do
    carts.fire("1")

    expect(spawned.length).to eq(1)
    expect(spawned.first.last).to have_attributes(loaded: cart_file, properties: include("volume" => 100))
  end

  it "loops a cart set to loop" do
    carts.fire("0")

    expect(spawned.first.last.properties["loop-file"]).to eq("inf")
  end

  it "plays carts over each other on separate mpvs" do
    carts.fire("1")
    carts.fire("0")

    expect(spawned.length).to eq(2)
    expect(carts.state[:playing].map { |playing| playing[:key] }).to eq(%w[1 0])
  end

  it "stops a playing cart when its key is pressed again" do
    carts.fire("1")
    carts.fire("1")
    sleep 0.5

    expect(carts.state[:playing]).to be_empty
    expect(spawned.first.last.commands).to include(["stop"])
  end

  it "reuses an mpv whose cart has finished" do
    carts.fire("1")
    spawned.first.last.finished = true
    carts.fire("1")

    expect(spawned.length).to eq(1)
  end

  it "gives the oldest cart's mpv to a new one when the pool is full" do
    four = Segue::CartSets::Set.new(name: "Four", carts: %w[1 2 3 4 5].to_h { |key| [key, cart(key, key)] })
    full = described_class.new(loader: -> { [four] }, spawner: spawner)
    %w[1 2 3 4 5].each { |key| full.fire(key) }

    expect(spawned.length).to eq(4)
    expect(full.state[:playing].map { |playing| playing[:key] }).to eq(%w[2 3 4 5])
  end

  it "says how long each playing cart has left, and that a loop has no end" do
    carts.fire("1")
    carts.fire("0")

    expect(carts.state[:playing]).to eq([{ key: "1", label: "ID", loop: false, remaining: 7 },
                                         { key: "0", label: "Bed", loop: true, remaining: nil }])
  end

  it "does nothing for a key with no cart, or a cart whose file is missing" do
    sets.first.carts["2"] = cart("2", "Gone", file: "/nowhere.mp3")
    carts.fire("5")
    carts.fire("2")

    expect(spawned).to be_empty
  end

  it "moves between sets, round the ends, and remembers which by name" do
    carts.switch(1)
    expect(carts.state).to include(cart_set: "Saturday", cart_set_number: 2, cart_sets: 2)

    carts.switch(1)
    expect(carts.state[:cart_set]).to eq("Friday")
    expect(Segue::Preferences.new[:cart_set]).to eq("Friday")
  end

  it "fires the carts of the set it is on" do
    carts.switch(1)
    carts.fire("1")

    expect(carts.state[:playing].first[:label]).to eq("Other")
  end

  it "lists the current set's carts for a screen to show" do
    expect(carts.state[:carts]).to include(include(key: "1", label: "ID", available: true))
  end

  it "says there is no set when there are none" do
    empty = described_class.new(loader: -> { [] }, spawner: spawner)

    expect(empty.state).to include(cart_set: nil, cart_sets: 0, playing: [])
  end
end
