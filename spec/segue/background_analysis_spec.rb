# frozen_string_literal: true

RSpec.describe Segue::BackgroundAnalysis, :sandboxed do
  let(:store) { Segue::FileAnalysis.new }
  let(:queued) { [] }
  let(:listener) { described_class.new(store: store, upcoming: -> { queued }) }
  let(:playing) { [nil] }

  # A second of silence, then tone.
  def file(name)
    path = File.join(ENV.fetch("SEGUE_HOME"), name)
    system("ffmpeg", "-v", "error", "-y", "-f", "lavfi", "-i", "anullsrc=r=44100:cl=mono:d=1",
           "-f", "lavfi", "-i", "sine=f=440:d=2:sample_rate=44100",
           "-filter_complex", "[0][1]concat=n=2:v=0:a=1", path)
    { path: path, title: name, length: 3 }
  end

  before { listener.instance_variable_set(:@playing, -> { playing.first }) }

  it "listens to the playing track before anything queued" do
    playing[0] = file("playing.mp3")
    queued << file("queued.mp3")

    expect(listener.due).to eq(playing.first)
  end

  it "then works through the queue in order" do
    queued.push(file("one.mp3"), file("two.mp3"))
    listener.work

    expect(listener.due[:title]).to eq("two.mp3")
  end

  it "records the marks and loudness it hears" do
    track = file("one.mp3")
    queued << track
    listener.work

    expect(store.marks(track[:path])).to include(cue_in: be_within(0.15).of(1.0))
    expect(store.loudness(track[:path])).to include(:lufs, :peak)
  end

  it "leaves library tracks to segue analyse" do
    queued << file("one.mp3").merge(key: "A/one.mp3")

    expect(listener.due).to be_nil
  end

  it "leaves a file that isn't there, or that it has already heard" do
    track = file("one.mp3")
    store.record(track[:path], {}, nil)
    queued.push(track, { path: "/nowhere/song.mp3", length: 3 })

    expect(listener.due).to be_nil
  end

  it "does not try a file it couldn't read again" do
    path = File.join(ENV.fetch("SEGUE_HOME"), "broken.mp3")
    File.write(path, "not audio")
    queued << { path: path, length: 3 }
    allow(Segue::Analysis).to receive(:listen).and_raise(IOError)
    listener.work

    expect(listener.due).to be_nil
  end

  it "naps when there is nothing to do, until poked" do
    listener.poke
    started = Time.now
    listener.work

    expect(Time.now - started).to be < 1
  end
end
