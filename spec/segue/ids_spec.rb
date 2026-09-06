# frozen_string_literal: true

RSpec.describe Segue::Ids do
  describe ".label" do
    it "renders an id in base 36 so it stays short enough to type" do
      expect(described_class.label(1371)).to eq("123")
      expect(described_class.label(100_000)).to eq("255s")
    end
  end

  describe ".expand" do
    it "expands a single id" do
      expect(described_class.expand("123")).to eq([1371])
    end

    it "expands ids separated by anything that is not part of one" do
      expect(described_class.expand("123 \t 456  , 789 ")).to eq([1371, 5370, 9369])
    end

    it "expands a fully specified range" do
      expect(described_class.expand(" 456-45i ")).to eq((5370..5382).to_a)
    end

    it "expands a range whose end only carries the digits that differ" do
      expect(described_class.expand(" 456-i ")).to eq((5370..5382).to_a)
    end

    it "keeps repeats, so the same track can be queued twice" do
      expect(described_class.expand("7 7")).to eq([7, 7])
    end

    it "keeps the order the ids were given in" do
      expect(described_class.expand("9 3 5")).to eq([9, 3, 5])
    end

    # ids are rendered lower case, but reading only lower case would quietly
    # split 3F2 into two ids rather than rejecting it
    it "reads ids in either case" do
      expect(described_class.expand("3F2")).to eq(described_class.expand("3f2"))
    end

    it "has nothing to expand in empty or punctuation-only input" do
      expect(described_class.expand("")).to be_empty
      expect(described_class.expand("  -  ")).to be_empty
      expect(described_class.expand(nil)).to be_empty
    end

    it "ignores a range that runs backwards" do
      expect(described_class.expand("z-a")).to be_empty
    end

    # a mistyped range would otherwise expand to millions of ids
    it "refuses a range longer than it could plausibly have meant" do
      expect(described_class.expand("1-zzzzz")).to be_empty
      expect(described_class.expand("1-dw").length).to eq(described_class::MAX_RANGE)
    end
  end
end
