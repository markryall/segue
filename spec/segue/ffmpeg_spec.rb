# frozen_string_literal: true

RSpec.describe Segue::Ffmpeg do
  describe ".decoded" do
    # Serge Gainsbourg's "69, Année Erotique" holds its title in latin-1, and
    # matching a pattern against those bytes raised rather than not matching -
    # which took a scan of the whole collection down with it.
    it "reads a line ffmpeg printed in latin-1" do
      line = +"    title           : 69, Ann\xE9e Erotique"
      line.force_encoding Encoding::UTF_8

      expect(described_class.decoded(line)).to eq("    title           : 69, Année Erotique")
    end

    it "hands back utf-8 whatever went in" do
      line = +"    artist          : Bj\xF6rk"
      line.force_encoding Encoding::UTF_8

      expect(described_class.decoded(line).encoding).to eq(Encoding::UTF_8)
    end

    it "leaves a line that is already utf-8 alone" do
      expect(described_class.decoded("    artist          : Björk")).to eq("    artist          : Björk")
    end

    it "does not turn accents in a utf-8 line into mojibake" do
      expect(described_class.decoded("    album           : Homogénic")).not_to include("Ã")
    end
  end
end
