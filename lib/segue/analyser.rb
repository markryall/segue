# frozen_string_literal: true

require "etc"
require_relative "analysis"
require_relative "ids"
require_relative "library"

module Segue
  # segue analyse: listens to tracks and records the cue points it finds.
  #
  # Every track has to be decoded from end to end, so this is slow - a
  # collection takes hours - and runs a few ffmpegs at once to get through it.
  # It reads the collection only from where it was scanned, never over the
  # network, and does nothing when that isn't there.
  # Each result is written as it arrives, so stopping part way loses nothing
  # already done, and the next run carries on from there.
  class Analyser
    # Bump this when the analysis changes, and every track is due again.
    # 2: a hard ending is marked to start the next track as it stops.
    # 3: loudness is measured too.
    VERSION = 3
    PROGRESS_SECONDS = 10

    # Every track not yet listened to, or just the ids given, listened to
    # again whatever was found last time.
    def self.command(args)
      library = Segue::Library.new
      analyser = new(library)
      args.empty? ? analyser.run : analyser.run(library.fetch(Segue::Ids.expand(args.join(" "))))
    rescue Interrupt
      puts "stopped - run it again to carry on"
    end

    def initialize(library = Segue::Library.new, out: $stdout, workers: Etc.nprocessors)
      @library = library
      @out = out
      @workers = workers
    end

    # The tracks given, or every track not yet analysed as it is now.
    def run(tracks = nil)
      return @out.puts(unplugged) unless collection?

      tracks ||= @library.unanalysed(VERSION)
      return @out.puts("nothing to analyse") if tracks.empty?

      start(tracks.length)
      results = analyse_all(tracks)
      tracks.length.times { record(*results.pop) }
    ensure
      @threads&.each(&:kill)
      report if @started
    end

    private

    def start(total)
      @total = total
      @done = @marked = @measured = @missing = @failed = 0
      @started = @reported = Time.now
    end

    def analyse_all(tracks)
      jobs = Thread::Queue.new(tracks).tap(&:close)
      results = Thread::Queue.new
      @threads = Array.new([@workers, tracks.length].min) do
        Thread.new do
          while (track = jobs.pop)
            results << [track, analyse(track)]
          end
        end
      end
      results
    end

    # Only ever the collection where it was scanned, never the remote one
    # playback might be using - listening means reading every byte, which
    # over the network is the whole collection downloaded, and a connection
    # that has gone away would look like a file that can't be read.
    def collection?
      root = @library.root
      root && File.directory?(root)
    end

    def unplugged
      root = @library.root
      return "nothing has been scanned yet - run segue scan first" unless root

      "the collection isn't at #{root} - plug the drive in and run it again"
    end

    # Whatever goes wrong with one track stays with that track: it is left for
    # another run and counted, rather than taking down the worker - a worker
    # gone would leave the run waiting forever for a result it will never send.
    def analyse(track)
      listen(track)
    rescue StandardError => e
      @out.puts "#{track[:key]}: #{e.message}"
      :failed
    end

    # A track that isn't there is left for another run. One ffmpeg can't read
    # is recorded with no marks, so it isn't tried again on every run - unless
    # the file went away while it was being read, which is a drive coming
    # unplugged rather than a file that can't be read.
    def listen(track)
      path = track[:path]
      return :missing unless File.file?(path)

      heard = Segue::Analysis.listen(path)
      return :missing if heard[:levels].empty? && !File.file?(path)

      [Segue::Analysis.cues(heard[:levels]), heard[:loudness]]
    end

    def record(track, heard)
      @done += 1
      if heard == :missing
        @missing += 1
      elsif heard == :failed
        @failed += 1
      else
        marks, loudness = heard
        @library.record_analysis(track, marks, VERSION, loudness: loudness)
        @marked += 1 unless marks.empty?
        @measured += 1 if loudness
      end
      report if Time.now - @reported >= PROGRESS_SECONDS
    end

    def report
      @reported = Time.now
      elapsed = @reported - @started
      rate = elapsed.positive? ? @done / elapsed : 0
      line = "#{@done}/#{@total} analysed in #{elapsed.round}s (#{rate.round(1)}/s), " \
             "#{@marked} with cues, #{@measured} with loudness"
      line += ", #{@missing} not found" if @missing.positive?
      line += ", #{@failed} failed" if @failed.positive?
      line += ", about #{eta(rate)} to go" if rate.positive? && @done < @total
      @out.puts line
    end

    def eta(rate)
      seconds = ((@total - @done) / rate).round
      seconds >= 3600 ? "#{seconds / 3600}h#{(seconds % 3600) / 60}m" : "#{(seconds / 60.0).ceil}m"
    end
  end
end
