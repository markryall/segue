# frozen_string_literal: true

RSpec.describe Segue::CartWall do
  let(:sent) { [] }
  let(:connection) do
    messages = sent
    Class.new do
      define_method(:send_message) { |message| messages << message }
    end.new
  end
  let(:screen) { instance_double(Segue::Screen, width: 80) }
  let(:wall) { described_class.new(connection, screen: screen) }

  def handle(key)
    wall.send(:handle, key)
  end

  it "fires carts and moves between sets" do
    %w[1 0 \[ \]].each { |key| handle(key) }

    expect(sent).to eq([{ command: "cart", key: "1" }, { command: "cart", key: "0" },
                        { command: "cart_set", step: -1 }, { command: "cart_set", step: 1 }])
  end

  it "leaves on q" do
    expect(handle("q")).to eq(:leave)
  end

  it "ignores the player's keys, so nothing pressed here touches what's on air" do
    %w[n s p Q m x].push(" ").each { |key| handle(key) }

    expect(sent).to be_empty
  end

  it "draws the wall over the whole screen, with its keys in the footer" do
    panes = wall.send(:panes)

    expect(panes.keys).to eq(%i[body footer])
    expect(panes[:footer].map(&:last).join).to eq("1-0 fire/stop   [/] carts   q leave")
  end
end
