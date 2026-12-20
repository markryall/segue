# frozen_string_literal: true

RSpec.describe Segue::CartGrid do
  let(:state) do
    {
      cart_set: "Friday night", cart_set_number: 1, cart_sets: 2,
      carts: [{ key: "1", label: "Station ID", length: 5, available: true },
              { key: "2", label: "Sting", length: 3, available: true },
              { key: "9", label: "Gone", available: false },
              { key: "0", label: "Talk bed", loop: true, length: 2, available: true }],
      playing: [{ key: "2", label: "Sting", remaining: 2 }]
    }
  end

  def lines(width = 80)
    described_class.lines(state, width).map(&:last).join.split("\n")
  end

  def parts_for(text)
    described_class.lines(state, 80).find { |_, part| part.include?(text) }
  end

  it "heads the wall with the set and where it is among them" do
    expect(lines.first).to eq("Friday night  1 of 2")
  end

  it "lays the keys out like the number row, two rows of five boxes" do
    keys = lines.grep(/│ \d /).map { |line| line.scan(/│ (\d) /).flatten }

    expect(keys).to eq([%w[1 2 3 4 5], %w[6 7 8 9 0]])
  end

  it "makes every line of the wall the same width, filling the screen" do
    widths = lines.drop(2).map(&:length).uniq

    expect(widths).to eq([79])
  end

  it "shows each cart's label and length, and a loop as a loop" do
    expect(lines.join).to include("1 Station ID").and(include("00:05")).and(include("0 Talk bed")).and(include("loop"))
  end

  it "counts down a playing cart and lights it up" do
    expect(lines.join).to include("▶ 00:02")
    expect(parts_for("▶ 00:02").first).to eq(described_class::PLAYING)
  end

  it "marks a cart whose file is missing" do
    expect(parts_for("missing").first).to eq(described_class::MISSING)
  end

  it "clips a long label to its box" do
    state[:carts].first[:label] = "A very long station identification"

    expect(lines(60).drop(2).map(&:length).uniq).to eq([59])
  end

  it "says where to add a set when there are none" do
    expect(described_class.lines({}, 80).map(&:last).join).to include("no cart sets")
  end
end
