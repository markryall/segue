# frozen_string_literal: true

require "rainbow"
require_relative "cues"
require_relative "ids"
require_relative "library"

module Segue
  # segue cue: show a track's cue points, or set or clear one by hand.
  #
  #   segue cue 4f0              show them
  #   segue cue 4f0 intro 0:14   set one
  #   segue cue 4f0 intro off    clear a hand-set one
  class CueCommand
    LABELS = { cue_in: "in", intro: "intro", segue: "next", outro: "outro", cue_out: "out" }.freeze

    def initialize(library = Segue::Library.new, output: $stdout)
      @library = library
      @output = output
    end

    def call(args)
      id, name, value = args
      track = @library.fetch(Segue::Ids.expand(id.to_s).first(1)).first
      return say("no track has the id #{id.inspect}") unless track
      return show(track) unless name

      change(track, name, value) && show(track)
    end

    private

    def change(track, text, value)
      name = Segue::Cues.name_for(text)
      return say("cues are #{LABELS.values.join(", ")} - not #{text.inspect}") unless name
      return @library.clear_cue(track[:key], name) || true if value.to_s.downcase == "off"

      seconds = Segue::Cues.parse(value.to_s)
      return say("a time looks like 1:02.5 or 62.5 - not #{value.inspect}") unless seconds
      return say("#{track[:title]} is only #{Segue::Cues.clock(track[:length])} long") if past_end?(track, seconds)

      @library.set_cue(track[:key], name, seconds)
    end

    def past_end?(track, seconds)
      track[:length].to_i.positive? && seconds > track[:length]
    end

    def show(track)
      say Segue.list_line(track, Segue::Ids.label(track[:id]), nil)
      marks = @library.cue_sources(track[:key])
      return say("  no cues - it plays from the top to the end") if marks.empty?

      marks.each do |mark|
        time = Segue::Cues.clock(mark[:seconds]).rjust(9)
        say "  #{LABELS[mark[:name]].ljust(6)}#{time}  #{Rainbow(mark[:source]).faint}"
      end
    end

    def say(text)
      @output.puts text
      nil
    end
  end
end
