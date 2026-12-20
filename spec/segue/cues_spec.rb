# frozen_string_literal: true

RSpec.describe Segue::Cues do
  describe "with no marks" do
    subject(:cues) { described_class.new(200) }

    it "plays the whole file" do
      expect([cues.start, cues.finish, cues.length]).to eq([0.0, 200.0, 200.0])
    end

    it "hands over the overlap before the end, as segue always has" do
      expect(cues.handover(5)).to eq(195.0)
    end

    it "hands over at the end when nothing overlaps" do
      expect(cues.handover(0)).to eq(200.0)
    end

    it "has nothing to count down to" do
      expect(cues.until(:intro, 0)).to be_nil
    end
  end

  describe "with marks" do
    subject(:cues) { described_class.new(200, cue_in: 2.5, intro: 14, segue: 186, outro: 170, cue_out: 192) }

    it "plays from cue in to cue out" do
      expect([cues.start, cues.finish, cues.length]).to eq([2.5, 192, 189.5])
    end

    it "hands over at the start-next mark" do
      expect(cues.handover(5)).to eq(186)
      expect(cues.air(5)).to eq(183.5)
    end

    it "still plays to the end when crossfading is off" do
      expect(cues.handover(0)).to eq(192)
    end

    it "counts down to a mark that is still to come" do
      expect(cues.until(:intro, 10)).to eq(4)
    end

    it "stops counting once the mark has passed" do
      expect(cues.until(:intro, 15)).to be_nil
    end

    it "keeps a start-next mark inside the part that plays" do
      expect(described_class.new(200, cue_out: 150, segue: 180).handover(5)).to eq(150)
    end

    it "reads marks whether their names are symbols or strings" do
      expect(described_class.new(200, "cue_in" => 3).start).to eq(3.0)
    end
  end

  describe "#cut?" do
    it "cuts when the next track starts as this one stops" do
      expect(described_class.new(200, segue: 200).cut?).to be(true)
    end

    it "cuts when the start-next mark is within a second of cue out, since tag lengths are whole seconds" do
      expect(described_class.new(200, cue_out: 180.4, segue: 179.6).cut?).to be(true)
    end

    it "crossfades when the start-next mark is earlier, over a fade" do
      expect(described_class.new(200, segue: 190).cut?).to be(false)
    end

    it "crossfades a track with no start-next mark, as segue always has" do
      expect(described_class.new(200).cut?).to be(false)
    end

    it "hands over at the end for a cut, crossfading or not" do
      expect(described_class.new(200, segue: 200).handover(5)).to eq(200)
    end
  end

  describe ".parse" do
    it "reads seconds, minutes and fractions" do
      expect(%w[14 14.5 1:02 1:02.5].map { |text| described_class.parse(text) }).to eq([14.0, 14.5, 62.0, 62.5])
    end

    it "refuses anything else" do
      expect(%w[soon 1:2:3 -4].map { |text| described_class.parse(text) }).to all(be_nil)
    end
  end

  describe ".name_for" do
    it "knows the short names and the long ones" do
      expect(%w[in next out cue_in segue].map { |text| described_class.name_for(text) })
        .to eq(%i[cue_in segue cue_out cue_in segue])
    end
  end

  it "shows a tenth that floating point would otherwise lose" do
    expect(described_class.clock(1.2)).to eq("0:01.2")
  end

  it "shows a mark to the tenth of a second" do
    expect(described_class.clock(62.57)).to eq("1:02.5")
  end
end
