# frozen_string_literal: true

RSpec.describe Segue::Analysis do
  # A curve built from [seconds, level] runs, one window per tenth.
  def curve(*runs)
    levels = runs.flat_map { |seconds, level| [level] * (seconds * 10).round }
    levels.each_with_index.map { |level, index| [(index / 10.0).round(1), level] }
  end

  silent = -Float::INFINITY

  describe ".loudness" do
    def summary(lufs, peak)
      "[Parsed_ebur128_5 @ 0x1] Summary:\n\n  Integrated loudness:\n    I:         #{lufs} LUFS\n    " \
        "Threshold: -27.6 LUFS\n\n  Sample peak:\n    Peak:       #{peak} dBFS\n"
    end

    it "reads the integrated loudness and peak from ebur128's summary" do
      expect(described_class.loudness(summary("-17.5", "-0.3"))).to eq(lufs: -17.5, peak: -0.3)
    end

    it "reads past tags ffmpeg echoes that aren't UTF-8" do
      output = "title : Caf\xE9 del Mar\n".b + summary("-17.5", "-0.3").b

      expect(described_class.loudness(described_class.text(output))).to eq(lufs: -17.5, peak: -0.3)
    end

    it "measures nothing in silence" do
      expect(described_class.loudness(summary("-70.0", "-inf"))).to be_nil
    end

    it "measures nothing when ffmpeg never got to the summary" do
      expect(described_class.loudness("Invalid data found when processing input")).to be_nil
    end
  end

  describe ".cues" do
    it "starts the next track as a hard ending stops, so the handover is a cut" do
      expect(described_class.cues(curve([180, -20]))).to eq(segue: 180.0)
    end

    it "cues in past leading silence" do
      expect(described_class.cues(curve([1.5, silent], [180, -20]))).to include(cue_in: 1.5)
    end

    it "cues out before trailing silence" do
      expect(described_class.cues(curve([180, -20], [3, silent]))).to eq(cue_out: 180.0, segue: 180.0)
    end

    it "leaves out a trim too short to matter" do
      expect(described_class.cues(curve([0.1, silent], [180, -20], [0.1, silent])).keys).to eq([:segue])
    end

    it "counts encoder hiss below the silence floor as silence" do
      expect(described_class.cues(curve([2, -70], [180, -20]))).to include(cue_in: 2.0)
    end

    it "starts the next track where the ending fades below the body" do
      marks = described_class.cues(curve([180, -20], [2, -28], [3, -40], [1, silent]))

      expect(marks).to eq(segue: 182.0, cue_out: 185.0)
    end

    it "starts the next track no more than the longest fade before the end" do
      marks = described_class.cues(curve([120, -20], [60, -40]))

      expect(marks[:segue]).to eq(170.0)
    end

    it "takes a tail too short to fade over as a hard ending" do
      expect(described_class.cues(curve([180, -20], [0.5, -40]))).to eq(segue: 180.5)
    end

    it "keeps a quiet recording's fade out of the silence it ends in" do
      marks = described_class.cues(curve([180, -42], [2, -48], [2, -56], [1, -65], [2, silent]))

      expect(marks).to eq(segue: 182.0, cue_out: 185.0)
    end

    it "still treats hiss as silence in a track of ordinary loudness" do
      expect(described_class.cues(curve([2, -60], [180, -20]))).to include(cue_in: 2.0)
    end

    it "marks nothing for a track that is silent throughout" do
      expect(described_class.cues(curve([30, silent]))).to eq({})
    end
  end

  describe ".parse" do
    it "reads each window's time and level, silence included" do
      output = <<~TEXT
        frame:0    pts:0       pts_time:0
        lavfi.astats.Overall.RMS_level=-inf
        frame:1    pts:800     pts_time:0.1
        lavfi.astats.Overall.RMS_level=-27.477787
      TEXT

      expect(described_class.parse(output)).to eq([[0.0, -Float::INFINITY], [0.1, -27.477787]])
    end
  end

  describe ".levels", :sandboxed do
    it "measures a real file" do
      path = File.join(ENV.fetch("SEGUE_HOME"), "shaped.mp3")
      system("ffmpeg", "-v", "error", "-y", "-f", "lavfi", "-i", "anullsrc=r=44100:cl=mono:d=1",
             "-f", "lavfi", "-i", "sine=f=440:d=3:sample_rate=44100",
             "-filter_complex", "[0][1]concat=n=2:v=0:a=1", path)

      marks = described_class.cues(described_class.levels(path))

      expect(marks[:cue_in]).to be_within(0.15).of(1.0)
    end
  end
end
