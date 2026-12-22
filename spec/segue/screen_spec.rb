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
      screen.render({ top: [[0, "Now Playing"]] })

      expect(written).to start_with("\e[1;5H")
    end

    it "puts each line on its own row at the same margin" do
      screen.render({ top: [[0, "one"], [0, "\n"], [0, "two"]] })

      expect(written).to include("one\e[0m\e[89X\e[2;5H\e[0mtwo")
    end

    it "renders colour zero as a reset, since that was curses' default pair" do
      screen.render({ top: [[0, "plain"]] })

      expect(written).to include("\e[0mplain")
    end

    it "renders a colour as a 256 colour foreground" do
      screen.render({ top: [[11, "Scabz"]] })

      expect(written).to include("\e[38;5;11mScabz")
    end

    it "erases every row of a pane so a shorter panel leaves nothing behind" do
      screen.render({ top: [[0, "short"]] })

      expect(written).to include("short\e[0m\e[87X").and(include("\e[2;5H\e[0m\e[92X"))
    end

    it "never clears to the end of the screen, which would cut through the art" do
      screen.render({ top: [[0, "short"]] })

      expect(written).not_to include("\e[J")
    end

    it "draws the list pane below the top pane, starting where the art ends" do
      screen.render({ top: [[0, "playing"]], list: [[0, "Playlist"]] })

      expect(written).to include("\e[10;5H\e[0mPlaylist")
    end

    it "draws the footer on the last row" do
      screen.render({ footer: [[6, "q"], [8, " quit"]] })

      expect(written).to include("\e[24;5H\e[38;5;6mq\e[38;5;8m quit")
    end

    it "drops list lines that would run past the list pane into the footer" do
      lines = Array.new(30) { |index| [[0, "track-#{index}"], [0, "\n"]] }.flatten(1)
      screen.render({ list: lines })

      expect(written).to include("track-13")
      expect(written).not_to include("track-14")
    end

    it "erases the rows of a pane it was given nothing for" do
      screen.render({ top: [[0, "playing"]] })

      expect(written).to include("\e[24;5H\e[0m\e[92X")
    end

    it "clips a line to the terminal rather than letting it wrap" do
      screen(columns: 20).render({ top: [[0, "a" * 40]] })

      expect(written).to include("a" * 16)
      expect(written).not_to include("a" * 17)
    end

    it "clips a line to the left of the art when there is art beside it" do
      screen.render({ top: [[0, "a" * 80]] }, artwork: cover)

      expect(written).to include("a" * 74)
      expect(written).not_to include("a" * 75)
    end

    it "starts a fresh row at the margin even when the row before was clipped" do
      screen(columns: 20).render({ top: [[0, "a" * 40], [0, "\n"], [0, "next"]] })

      expect(written).to include("\e[2;3H\e[0mnext")
    end

    it "keeps the full width for text when there is no art" do
      screen(columns: 20).render({ top: [[0, "a" * 40]] })

      expect(written).to include("a" * 16)
    end
  end

  describe "#render with artwork" do
    it "sends the image with a placement sized in cells" do
      screen.render({ top: [[0, "playing"]] }, artwork: cover)

      expect(written).to include("\e_Ga=T,f=100,i=1,c=16,r=8,C=1,q=2,m=0;")
    end

    it "keeps the margin wider on a wider terminal, up to a point" do
      screen(columns: 200).render({ top: [[0, "Now Playing"]] })

      expect(written).to start_with("\e[1;9H")
    end

    it "puts the image against the right margin" do
      screen.render({ top: [[0, "playing"]] }, artwork: cover)

      expect(written).to include("\e[2;81H\e_Ga=T")
    end

    it "does not send the image again on the next frame" do
      panel = screen
      panel.render({ top: [[0, "playing"]] }, artwork: cover)
      output.truncate(output.rewind)
      panel.render({ top: [[0, "playing"]] }, artwork: cover)

      expect(written).not_to include("\e_G")
    end

    it "sends the new image when the track changes" do
      panel = screen
      panel.render({ top: [[0, "playing"]] }, artwork: cover)
      output.truncate(output.rewind)
      panel.render({ top: [[0, "playing"]] }, artwork: another_cover)

      expect(written).to include("a=T,f=100")
    end

    it "deletes the image when the next track has no art" do
      panel = screen
      panel.render({ top: [[0, "playing"]] }, artwork: cover)
      output.truncate(output.rewind)
      panel.render({ top: [[0, "waiting"]] })

      expect(written).to include("\e_Ga=d,d=i,i=1,q=2\e\\")
      expect(written).not_to include("a=T")
    end

    it "erases only as far as the text on a row, leaving the cells the art sits in alone" do
      panel = screen
      panel.render({ top: [[0, "playing"], [0, "\n"], [0, "queued"]] }, artwork: cover)
      output.truncate(output.rewind)
      panel.render({ top: [[0, "playing"], [0, "\n"], [0, "queued"]] }, artwork: cover)

      expect(written).not_to include("\e[K")
    end

    it "erases the rows beside the art only as far as the art, and below it at full width" do
      panel = screen
      panel.render({ top: [[0, "playing"]] }, artwork: cover)
      output.truncate(output.rewind)
      panel.render({ top: [[0, "playing"]] }, artwork: cover)

      expect(written).to include("\e[9;5H\e[0m\e[74X").and(include("\e[10;5H\e[0m\e[92X"))
    end

    it "wipes the screen on the frame that sends the art, since the text has moved over" do
      screen.render({ top: [[0, "playing"]] }, artwork: cover)

      expect(written).to start_with("\e[2J")
    end

    it "leaves the screen alone on a frame that sends no art" do
      panel = screen
      panel.render({ top: [[0, "playing"]] }, artwork: cover)
      output.truncate(output.rewind)
      panel.render({ top: [[0, "playing"]] }, artwork: cover)

      expect(written).not_to include("\e[2J")
    end

    it "leaves the art out of a terminal too narrow to hold it" do
      screen(columns: 50).render({ top: [[0, "playing"]] }, artwork: cover)

      expect(written).not_to include("a=T")
    end

    it "sends the image again when the terminal is resized, since cells have moved" do
      panel = screen
      panel.render({ top: [[0, "playing"]] }, artwork: cover)
      wider = described_class.new(output: output, input: terminal, size: [24, 120])

      output.truncate(output.rewind)
      wider.render({ top: [[0, "playing"]] }, artwork: cover)

      expect(written).to include("a=T,f=100")
    end

    it "splits an image too big for one escape into chunks" do
      # A flat colour would compress to well under one chunk, so this needs a
      # picture with some detail in it.
      big = File.join(@directory, "big.png")
      system("ffmpeg", "-v", "error", "-y", "-f", "lavfi", "-i", "mandelbrot=s=320x320",
             "-frames:v", "1", big, out: File::NULL, err: File::NULL)
      screen.render({ top: [[0, "playing"]] }, artwork: big)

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

    it "hands back the whole escape sequence an arrow key sends" do
      input = instance_double(IO, getc: "\e")
      allow(input).to receive(:wait_readable).and_return(true)
      allow(input).to receive(:read_nonblock).with(8, exception: false).and_return("[A")

      expect(described_class.new(output: output, input: input).key).to eq("\e[A")
    end

    it "hands back a lone escape when nothing follows it" do
      input = instance_double(IO, getc: "\e")
      allow(input).to receive(:wait_readable).with(0.2).and_return(true)
      allow(input).to receive(:wait_readable).with(0).and_return(nil)

      expect(described_class.new(output: output, input: input).key).to eq("\e")
    end

    it "stops waiting without a key when something it was told to wake for has news" do
      keyboard, = IO.pipe
      news, sender = IO.pipe
      sender.write("x")
      started = Time.now

      expect(described_class.new(output: output, input: keyboard).key(wake: [news])).to be_nil
      expect(Time.now - started).to be < 0.1
    end

    it "still hands back a key when it is also watching something else" do
      keyboard, typist = IO.pipe
      news, = IO.pipe
      typist.write("n")

      expect(described_class.new(output: output, input: keyboard).key(wake: [news])).to eq("n")
    end

    it "waits only as long as a frame" do
      input = instance_double(IO)
      allow(input).to receive(:wait_readable).and_return(nil)

      described_class.new(output: output, input: input).key

      expect(input).to have_received(:wait_readable).with(0.2)
    end
  end

  describe "#list_rows" do
    it "is every row between the art and the footer" do
      expect(screen.list_rows).to eq(14)
    end

    it "is none in a terminal too short to have a list" do
      expect(described_class.new(output: output, input: terminal, size: [8, 80]).list_rows).to eq(0)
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

  describe "a screen with no art" do
    it "gives the whole screen above the footer to the body" do
      screen = described_class.new(output: StringIO.new, size: [10, 40])
      output = screen.instance_variable_get(:@output)
      screen.render({ body: [[0, "one\n"], [0, "two\n"]], footer: [[0, "keys"]] })

      expect(output.string).to include("\e[1;3H\e[0mone").and(include("\e[2;3H\e[0mtwo"))
                                                         .and(include("\e[10;3H\e[0mkeys"))
    end
  end
end
