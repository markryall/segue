# frozen_string_literal: true

require "socket"

RSpec.describe Segue::Connection do
  let(:pair) { UNIXSocket.pair }
  let(:near) { described_class.new(pair.first) }
  let(:far) { described_class.new(pair.last) }

  after { pair.each { |socket| socket.close unless socket.closed? } }

  it "carries a message from one end to the other" do
    near.send_message(command: "skip")

    expect(far.receive).to eq([{ command: "skip" }])
  end

  it "hands back every message that has arrived, in order" do
    near.send_message(command: "pause")
    near.send_message(command: "play")

    expect(far.receive).to eq([{ command: "pause" }, { command: "play" }])
  end

  it "hands back nothing when nothing has arrived, without waiting" do
    expect(far.receive).to eq([])
  end

  it "holds on to a line until the rest of it arrives" do
    pair.first.write('{"command":')
    expect(far.receive).to eq([])

    pair.first.write("\"skip\"}\n")
    expect(far.receive).to eq([{ command: "skip" }])
  end

  it "skips a line that is not json rather than giving up on the connection" do
    pair.first.write("nonsense\n")

    expect(far.receive).to eq([])
    expect(far).not_to be_closed
  end

  it "knows when the other end has gone" do
    pair.first.close
    far.receive

    expect(far).to be_closed
  end

  it "lets go of a peer that stops reading rather than buffering without end" do
    payload = { data: "x" * 65_536 }
    40.times { near.send_message(payload) }

    expect(near).to be_closed
  end
end
