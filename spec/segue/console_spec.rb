# frozen_string_literal: true

RSpec.describe Segue::Console, :sandboxed do
  let(:sent) { [] }
  let(:connection) do
    messages = sent
    Class.new do
      define_method(:send_message) { |message| messages << message }
    end.new
  end
  let(:console) { described_class.new(connection, screen: instance_double(Segue::Screen)) }

  def press(*keys)
    keys.each { |key| console.send(:handle, key) }
  end

  def playing(markable: true)
    console.instance_variable_set(:@state, { status: "Now Playing", markable: markable })
  end

  def footer
    console.send(:footer).map(&:last).join
  end

  it "marks the playing track with m and the key for the mark" do
    playing
    press("m", "t")

    expect(sent).to eq([{ command: :mark, cue: :intro }])
  end

  it "clears a mark with M and the key for the mark" do
    playing
    press("M", "u")

    expect(sent).to eq([{ command: :unmark, cue: :cue_out }])
  end

  it "reads the key after m as a mark rather than as what it usually does" do
    playing
    press("m", "n")

    expect(sent).to eq([{ command: :mark, cue: :segue }])
  end

  it "keeps marking when the daemon wakes the screen with news rather than a key" do
    playing
    press("m", "", "", "t")

    expect(sent).to eq([{ command: :mark, cue: :intro }])
  end

  it "gives up marking on any other key" do
    playing
    press("m", "\e", "n")

    expect(sent).to eq([{ command: :skip }])
  end

  it "does not start marking a track that cannot carry marks" do
    playing(markable: false)
    press("m", "t")

    expect(sent).to be_empty
  end

  it "shows which key is which mark while marking" do
    playing
    press("m")

    expect(footer).to start_with("mark").and(include("i in  t intro  n next  o outro  u out  esc cancel"))
  end

  it "goes back to the usual keys once a mark is chosen" do
    playing
    press("m", "i")

    expect(footer).to include("space pause")
  end

  it "fires a cart with its digit" do
    playing
    press("3", "0")

    expect(sent).to eq([{ command: "cart", key: "3" }, { command: "cart", key: "0" }])
  end

  it "moves between cart sets with the brackets" do
    playing
    press("[", "]")

    expect(sent).to eq([{ command: "cart_set", step: -1 }, { command: "cart_set", step: 1 }])
  end
end
