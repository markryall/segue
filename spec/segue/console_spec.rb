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

    expect(footer).to eq("? keys   q leave")
  end

  describe "the key help" do
    def help
      console.send(:help).map(&:last).join
    end

    def showing_help?
      console.instance_variable_get(:@help) ? true : false
    end

    it "keeps the footer short, with just the key that shows the rest" do
      expect(footer).to eq("? keys   q leave")
    end

    it "shows every key over the playlist with ?, and hides it with ? again" do
      press("?")
      expect(showing_help?).to be(true)
      expect(footer).to start_with("? hide keys")
      expect(help).to include("space pause").and(include("l loudness")).and(include("then  i in"))

      press("?")
      expect(showing_help?).to be(false)
    end

    it "hides it with escape" do
      press("?", "\e")

      expect(showing_help?).to be(false)
    end

    it "lets keys be tried with it up" do
      playing
      press("?", "d")

      expect(sent).to eq([{ command: :duck }])
      expect(showing_help?).to be(true)
    end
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
