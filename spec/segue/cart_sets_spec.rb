# frozen_string_literal: true

RSpec.describe Segue::CartSets, :sandboxed do
  let(:dir) { Segue::Paths.carts }

  def write(name, yaml)
    File.write(File.join(dir, name), yaml)
  end

  it "reads each set's name and carts by key" do
    write("a.yml", <<~YAML)
      name: Friday night
      carts:
        "1": { file: /jingles/id.mp3, label: Station ID }
        "0": { file: /beds/talk.mp3, label: Talk bed, loop: true }
    YAML

    set = described_class.load.first

    expect(set.name).to eq("Friday night")
    expect(set.carts["1"]).to have_attributes(label: "Station ID", file: "/jingles/id.mp3", loop: false)
    expect(set.carts["0"]).to have_attributes(loop: true)
  end

  it "keeps the sets in the order of their file names" do
    write("b.yml", "name: Second\n")
    write("a.yml", "name: First\n")

    expect(described_class.load.map(&:name)).to eq(%w[First Second])
  end

  it "finds a cart's file relative to the set" do
    write("a.yml", "carts:\n  \"1\": { file: ids/id.mp3 }\n")

    expect(described_class.load.first.carts["1"].file).to eq(File.join(dir, "ids/id.mp3"))
  end

  it "takes a bare file name as the cart, labelled after the file" do
    write("a.yml", "carts:\n  \"2\": /jingles/sting.mp3\n")

    expect(described_class.load.first.carts["2"]).to have_attributes(label: "sting", file: "/jingles/sting.mp3")
  end

  it "names a set without a name after its file" do
    write("friday.yml", "carts: {}\n")

    expect(described_class.load.first.name).to eq("friday")
  end

  it "ignores keys that are not cart keys" do
    write("a.yml", "carts:\n  \"x\": /a.mp3\n  \"11\": /b.mp3\n")

    expect(described_class.load.first.carts).to be_empty
  end

  it "leaves out a set it cannot read rather than losing the rest" do
    write("a.yml", "carts: [unclosed\n")
    write("b.yml", "name: Fine\n")

    expect { expect(described_class.load.map(&:name)).to eq(["Fine"]) }.to output(/skipping cart set/).to_stderr
  end
end
