# frozen_string_literal: true

require_relative "cues"
require_relative "file_analysis"
require_relative "handover"
require_relative "library"
require_relative "paths"

module Segue
  # Where a track's marks come from: the library for a library track, and
  # for one queued from a file, what a background listen found. Included in
  # PlayerController.
  #
  # The playing track may not have been listened to when it starts - the
  # first one queued never has - so its marks and loudness are picked up
  # whenever they arrive: its gain changes there and then, and its ending
  # follows the marks from then on.
  module FileTracks
    private

    # Looked up as each track starts rather than when it was queued, so a cue
    # set while a track waits in the queue still counts.
    def cues_for(track)
      marks = track[:key] ? library&.cues([track[:key]])&.fetch(track[:key], nil) : file_marks(track)
      Segue::Cues.new(track[:length], marks)
    end

    # Only an index that already exists is read - with nothing scanned there
    # are no cues, and no reason to leave an empty database lying about.
    def library
      @library ||= Segue::Library.new if File.exist?(Segue::Paths.library)
    end

    # Not memoised until there is one, since the daemon's listener makes it
    # after the controller first looks.
    def files
      @files ||= Segue::FileAnalysis.existing
    end

    def file_marks(track)
      files&.marks(track[:path]) unless track[:key]
    end

    def await_analysis
      @awaiting = !@track[:key] && !files&.analysed?(@track[:path])
      @analysis&.poke
    end

    def pick_up_analysis
      return unless @awaiting && files&.analysed?(@track[:path])

      @awaiting = false
      @cues = cues_for(@track)
      @handover = Segue::Handover.new(@cues, @clock)
      @player.finish_at(@cues.marks[:cue_out])
      regain
    end
  end
end
