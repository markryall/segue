# frozen_string_literal: true

require "stringio"

RSpec.describe Segue::Screen do
  let(:output) { StringIO.new }
  let(:terminal) { instance_double(IO, raw!: nil, cooked!: nil) }

  # 100 columns is wide enough for the art, 40 is not.
  def screen(columns: 100)
    described_class.new(output: output, input: terminal, size: [24, columns])
  end

  def written
    output.string
  end

  def another_cover
    File.join(@directory, "other.png").tap { |path| FileUtils.cp(cover, path) }
  end

  def cover
    @cover ||= File.join(@directory, "cover.png").tap do |path|
      system("ffmpeg", "-v", "error", "-y", "-f", "lavfi", "-i", "color=c=red:s=16x16",
             "-frames:v", "1", path, out: File::NULL, err: File::NULL)
    end
  end

  around do |example|
    Dir.mktmpdir("segue-screen") { |dir| @directory = dir and example.run }
  end

  describe "#render" do
    it "places the first line at the top left rather than wherever the cursor was" do
      screen.render([[0, "Now Playing"]])

      expect(written).to start_with("\e[1;2H")
    end

    it "puts each line on its own row at the same margin" do
      screen.render([[0, "one"], [0, "\n"], [0, "two"]])

      expect(written).to include("one\e[96X\e[2;2H\e[0mtwo")
    end

    it "renders colour zero as a reset, since that was curses' default pair" do
      screen.render([[0, "plain"]])

      expect(written).to include("\e[0mplain")
    end

    it "renders a colour as a 256 colour foreground" do
      screen.render([[11, "Scabz"]])

      expect(written).to include("\e[38;5;11mScabz")
    end

    it "clears the rest of the screen so a shorter panel leaves nothing behind" do
      screen.render([[0, "short"]])

      expect(written).to end_with("\e[0m\e[94X\e[2;1H\e[J")
    end

    it "clips a line to the terminal rather than letting it wrap" do
      screen(columns: 20).render([[0, "a" * 40]])

      expect(written).to include("a" * 19)
      expect(written).not_to include("a" * 20)
    end

    it "clips a line to the left of the art when there is art beside it" do
      screen.render([[0, "a" * 80]], artwork: cover)

      expect(written).to include("a" * 44)
      expect(written).not_to include("a" * 45)
    end

    it "starts a fresh row at the margin even when the row before was clipped" do
      screen(columns: 20).render([[0, "a" * 40], [0, "\n"], [0, "next"]])

      expect(written).to include("\e[2;2H\e[0mnext")
    end

    it "keeps the full width for text when there is no art" do
      screen(columns: 20).render([[0, "a" * 40]])

      expect(written).to include("a" * 19)
    end
  end

  describe "#render with artwork" do
    it "sends the image with a placement sized in cells" do
      screen.render([[0, "playing"]], artwork: cover)

      expect(written).to include("\e_Ga=T,f=100,i=1,c=16,r=8,C=1,q=2,m=0;")
    end

    it "puts the image beside the panel" do
      screen.render([[0, "playing"]], artwork: cover)

      expect(written).to include("\e[2;48H\e_Ga=T")
    end

    it "does not send the image again on the next frame" do
      panel = screen
      panel.render([[0, "playing"]], artwork: cover)
      output.truncate(output.rewind)
      panel.render([[0, "playing"]], artwork: cover)

      expect(written).not_to include("\e_G")
    end

    it "sends the new image when the track changes" do
      panel = screen
      panel.render([[0, "playing"]], artwork: cover)
      output.truncate(output.rewind)
      panel.render([[0, "playing"]], artwork: another_cover)

      expect(written).to include("a=T,f=100")
    end

    it "deletes the image when the next track has no art" do
      panel = screen
      panel.render([[0, "playing"]], artwork: cover)
      output.truncate(output.rewind)
      panel.render([[0, "waiting"]])

      expect(written).to include("\e_Ga=d,d=i,i=1,q=2\e\\")
      expect(written).not_to include("a=T")
    end

    it "erases only as far as the text on a row, leaving the cells the art sits in alone" do
      panel = screen
      panel.render([[0, "playing"], [0, "\n"], [0, "queued"]], artwork: cover)
      output.truncate(output.rewind)
      panel.render([[0, "playing"], [0, "\n"], [0, "queued"]], artwork: cover)

      expect(written).not_to include("\e[K")
    end

    it "clears from under the art rather than through it" do
      panel = screen
      panel.render([[0, "playing"]], artwork: cover)
      output.truncate(output.rewind)
      panel.render([[0, "playing"]], artwork: cover)

      expect(written).to include("\e[10;1H\e[J")
    end

    it "wipes the screen on the frame that sends the art, since the text has moved over" do
      screen.render([[0, "playing"]], artwork: cover)

      expect(written).to start_with("\e[2J")
    end

    it "leaves the screen alone on a frame that sends no art" do
      panel = screen
      panel.render([[0, "playing"]], artwork: cover)
      output.truncate(output.rewind)
      panel.render([[0, "playing"]], artwork: cover)

      expect(written).not_to include("\e[2J")
    end

    it "leaves the art out of a terminal too narrow to hold it" do
      screen(columns: 50).render([[0, "playing"]], artwork: cover)

      expect(written).not_to include("a=T")
    end

    it "sends the image again when the terminal is resized, since cells have moved" do
      panel = screen
      panel.render([[0, "playing"]], artwork: cover)
      wider = described_class.new(output: output, input: terminal, size: [24, 120])

      output.truncate(output.rewind)
      wider.render([[0, "playing"]], artwork: cover)

      expect(written).to include("a=T,f=100")
    end

    it "splits an image too big for one escape into chunks" do
      # A flat colour would compress to well under one chunk, so this needs a
      # picture with some detail in it.
      big = File.join(@directory, "big.png")
      system("ffmpeg", "-v", "error", "-y", "-f", "lavfi", "-i", "mandelbrot=s=320x320",
             "-frames:v", "1", big, out: File::NULL, err: File::NULL)
      screen.render([[0, "playing"]], artwork: big)

      expect(written.scan("\e_G").length).to be > 2
      expect(written).to include("m=1;").and(include("m=0;"))
    end
  end

  describe "#key" do
    it "hands back nothing when no key was pressed" do
      input = instance_double(IO, wait_readable: nil)

      expect(described_class.new(output: output, input: input).key).to be_nil
    end

    it "hands back the key that was pressed" do
      input = instance_double(IO, wait_readable: true, getc: "n")

      expect(described_class.new(output: output, input: input).key).to eq("n")
    end

    it "waits only as long as a frame" do
      input = instance_double(IO)
      allow(input).to receive(:wait_readable).and_return(nil)

      described_class.new(output: output, input: input).key

      expect(input).to have_received(:wait_readable).with(0.2)
    end
  end

  describe "#start and #finish" do
    it "takes over the alternate screen and hides the cursor" do
      screen.start

      expect(written).to eq("\e[?1049h\e[?25l")
    end

    it "hands the screen back on the way out" do
      screen.finish

      expect(written).to end_with("\e[0m\e[?1049l\e[?25h")
    end

    it "takes the image with it on the way out" do
      screen.finish

      expect(written).to include("a=d,d=i,i=1")
    end
  end
end
