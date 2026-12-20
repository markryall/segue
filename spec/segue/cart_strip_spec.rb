# frozen_string_literal: true

RSpec.describe Segue::CartStrip do
  def text(state)
    described_class.lines(state).map(&:last).join
  end

  it "names the current set and where it is among them" do
    expect(text(cart_set: "Friday", cart_set_number: 1, cart_sets: 3)).to eq("Carts  Friday (1/3)\n")
  end

  it "leaves the count out when there is only one set" do
    expect(text(cart_set: "Friday", cart_set_number: 1, cart_sets: 1)).to eq("Carts  Friday\n")
  end

  it "shows each playing cart with the time it has left" do
    state = { cart_set: "Friday", cart_sets: 1,
              playing: [{ key: "2", label: "Sting", remaining: 3 }, { key: "0", label: "Bed", loop: true }] }

    expect(text(state)).to include("▶ 2 Sting 00:03").and(include("▶ 0 Bed loop"))
  end

  it "says where to put a set when there are none" do
    expect(text({})).to include("none - add a set in")
  end
end
