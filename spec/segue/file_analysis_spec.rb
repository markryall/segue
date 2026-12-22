# frozen_string_literal: true

RSpec.describe Segue::FileAnalysis, :sandboxed do
  let(:store) { described_class.new }
  let(:path) { File.join(ENV.fetch("SEGUE_HOME"), "song.mp3").tap { |file| File.write(file, "audio") } }

  it "gives back the marks and loudness recorded for a file" do
    store.record(path, { cue_in: 1.5, segue: 180.0 }, { lufs: -12.0, peak: -0.5 })

    expect(store.marks(path)).to eq(cue_in: 1.5, segue: 180.0)
    expect(store.loudness(path)).to eq(lufs: -12.0, peak: -0.5)
    expect(store.analysed?(path)).to be(true)
  end

  it "keeps a file with nothing to measure as listened to" do
    store.record(path, {}, nil)

    expect(store.analysed?(path)).to be(true)
    expect(store.loudness(path)).to be_nil
  end

  it "forgets a file that has changed since" do
    store.record(path, { cue_in: 1.5 }, nil)
    File.write(path, "different audio")

    expect(store.analysed?(path)).to be(false)
  end

  it "forgets a file listened to by an older analysis" do
    store.record(path, { cue_in: 1.5 }, nil)
    stub_const("Segue::Analyser::VERSION", Segue::Analyser::VERSION + 1)

    expect(store.marks(path)).to be_nil
  end

  it "knows nothing of a file that isn't there" do
    expect(store.analysed?("/nowhere/song.mp3")).to be(false)
  end
end
