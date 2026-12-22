# frozen_string_literal: true

require "yaml"
require_relative "analysis"
require_relative "file_analysis"
require_relative "queue"

module Segue
  # Listens, in the daemon, to tracks queued from files rather than from the
  # library, so they get cues and loudness too: the playing track first, then
  # the queue in order. A listen takes about a second against minutes of
  # playing time, so everything queued is done long before its turn - and
  # even the playing track has its ending and loudness in time, since those
  # are only needed later. Only its cue in comes too late to use.
  #
  # One listen at a time on a thread of its own, so it never competes with
  # playback. Library tracks are left to segue analyse, and files that aren't
  # on this machine are never read.
  class BackgroundAnalysis
    IDLE_SECONDS = 5

    def initialize(store: nil, upcoming: -> { self.class.upcoming })
      @store = store
      @upcoming = upcoming
      @wake = Thread::Queue.new
      @failed = {}
    end

    # The tracks still to come, read straight from the queue - an entry can be
    # handed out while it is being read, which just leaves it out.
    def self.upcoming
      Segue::Queue.entries.filter_map do |entry|
        YAML.load_file(entry)
      rescue SystemCallError
        nil
      end
    end

    # The playing track comes from the controller, asked afresh each time.
    def start(playing)
      @playing = playing
      @thread ||= Thread.new { loop { work } }
      self
    end

    # A new track has started, or something has been queued: look now rather
    # than at the end of the current nap.
    def poke
      @wake << true
    end

    def stop
      @thread&.kill
      @thread = nil
    end

    # Listens to the next track that needs it, or naps until poked.
    def work
      track = due
      track ? listen(track) : @wake.pop(timeout: IDLE_SECONDS)
    rescue StandardError
      sleep IDLE_SECONDS
    end

    def due
      [@playing&.call, *@upcoming.call].compact.find { |track| wanted?(track) }
    end

    private

    def store
      @store ||= Segue::FileAnalysis.new
    end

    def wanted?(track)
      path = track[:path]
      !track[:key] && path && !@failed[path] && File.file?(path) && !store.analysed?(path)
    end

    # A file that went away mid-listen is left alone; one that can't be read
    # is not tried again by this daemon.
    def listen(track)
      path = track[:path]
      heard = Segue::Analysis.listen(path)
      return if heard[:levels].empty? && !File.file?(path)

      store.record(path, Segue::Analysis.cues(heard[:levels]), heard[:loudness])
    rescue StandardError
      @failed[path] = true
    end
  end
end
