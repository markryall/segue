# frozen_string_literal: true

RSpec.describe Segue::Player do
  # Stands in for one mpv instance, keeping every volume it was set to.
  let(:fake_mpv) do
    Class.new do
      attr_reader :volumes, :loaded

      def initialize
        @volumes = []
      end

      def set(name, value)
        @volumes << value if name == "volume"
      end

      def get(name)
        { "volume" => @volumes.last }[name]
      end

      def load(path, **)
        @loaded = path
      end

      def command(*) = nil
      def close = nil
    end
  end

  let(:decks) { [fake_mpv.new, fake_mpv.new] }
  let(:player) do
    stub_const("Segue::Player::FADE_STEP_SECONDS", 0.001)
    allow(Segue::MpvProcess).to receive(:new).and_return(
      instance_double(Segue::MpvProcess, connect: decks[0], terminate: nil),
      instance_double(Segue::MpvProcess, connect: decks[1], terminate: nil)
    )
    described_class.new
  end

  def ducked(level = 63)
    player.play("one.mp3")
    player.duck(level, 0.01)
    player.await_fade
  end

  it "ramps the playing deck down to the duck level and holds it there" do
    ducked

    expect(decks[0].volumes.first).to eq(100)
    expect(decks[0].volumes.last).to eq(63)
    expect(decks[0].volumes).to eq(decks[0].volumes.sort.reverse)
  end

  it "brings the music back up to full" do
    ducked
    player.duck(100, 0.01)
    player.await_fade

    expect(decks[0].volumes.last).to eq(100)
  end

  it "brings the incoming track of a crossfade up to the ducked level, not to full" do
    ducked
    player.crossfade("two.mp3")
    player.await_fade

    expect(decks[1].volumes.max).to eq(63)
    expect(decks[1].volumes.last).to eq(63)
    expect(decks[0].volumes.last).to eq(0)
  end

  it "starts a track played while ducked at the ducked level" do
    ducked
    player.play("two.mp3")

    expect(decks[0].volumes.last).to eq(63)
  end

  it "bends a fade already under way to a duck that comes part way through it" do
    stub_const("Segue::Player::FADE_STEP_SECONDS", 0.02)
    player.play("one.mp3")
    player.crossfade("two.mp3")
    sleep 0.05
    player.duck(63, 0.01)
    player.await_fade

    expect(decks[1].volumes.last).to eq(63)
  end
end
