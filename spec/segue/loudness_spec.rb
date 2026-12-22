# frozen_string_literal: true

RSpec.describe Segue::Loudness, :sandboxed do
  describe ".gain" do
    it "turns a loud track down to the target" do
      expect(described_class.gain({ lufs: -8.0, peak: 0.0 }, -16.0)).to eq(-8.0)
    end

    it "turns a quiet track up to the target when it has the headroom" do
      expect(described_class.gain({ lufs: -22.0, peak: -9.0 }, -16.0)).to eq(6.0)
    end

    it "only turns a quiet track up as far as its peak allows" do
      expect(described_class.gain({ lufs: -20.0, peak: -2.5 }, -16.0)).to eq(1.5)
    end

    it "does not turn down a quiet track whose peak is already at full scale" do
      expect(described_class.gain({ lufs: -20.0, peak: 0.0 }, -16.0)).to eq(0.0)
    end

    it "turns nothing up by more than 12dB" do
      expect(described_class.gain({ lufs: -40.0, peak: -30.0 }, -16.0)).to eq(12.0)
    end

    it "leaves a track that hasn't been measured alone" do
      expect(described_class.gain(nil, -16.0)).to eq(0.0)
    end

    it "leaves every track alone when evening out is off" do
      expect(described_class.gain({ lufs: -8.0, peak: 0.0 }, nil)).to eq(0.0)
    end
  end

  describe ".command" do
    before { allow($stdout).to receive(:puts) }

    it "evens out to -16 LUFS unless told otherwise" do
      expect(described_class.target).to eq(-16.0)
    end

    it "can be turned off and back on" do
      described_class.command("off")
      expect(described_class.target).to be_nil

      described_class.command("on")
      expect(described_class.target).to eq(-16.0)
    end

    it "keeps its target through being turned off and on" do
      described_class.command("-14")
      described_class.command("off")
      described_class.command("on")

      expect(described_class.target).to eq(-14.0)
    end

    it "takes a target, with or without its minus sign" do
      described_class.command("14")
      expect(described_class.target).to eq(-14.0)

      described_class.command("-18.5")
      expect(described_class.target).to eq(-18.5)
    end
  end
end
