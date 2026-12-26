# frozen_string_literal: true

require "etc"
require_relative "ids"
require_relative "library"
require_relative "pool"
require_relative "quality"

module Segue
  # segue quality: measures how good each track in the library sounds. Written
  # as it goes, so stopping part way loses nothing.
  class QualityCommand
    PROGRESS_SECONDS = 10

    def self.call(args)
      library = Segue::Library.new
      command = new(library)
      args.empty? ? command.run : command.run(library.fetch(Segue::Ids.expand(args.join(" "))))
    rescue Interrupt
      puts "stopped - run it again to carry on"
    end

    def initialize(library = Segue::Library.new, out: $stdout, workers: Etc.nprocessors)
      @library = library
      @out = out
      @workers = workers
    end

    def run(tracks = nil)
      root = @library.root
      return @out.puts("the collection isn't at #{root || "any known place"}") unless root && File.directory?(root)

      tracks ||= @library.unmeasured
      @done = 0
      @total = tracks.length
      @started = @reported = Time.now
      Segue::Pool.each(tracks, workers: @workers, work: method(:measure)) { |track, found| record(track, found) }
      summarise
    end

    private

    def measure(track)
      return :missing unless File.file?(track[:path])

      found = Segue::Quality.measure(track[:path], track[:length])
      # Nothing found in a file that has gone is a drive unplugged part way.
      found || (File.file?(track[:path]) ? nil : :missing)
    end

    # A file that can't be read is recorded as such, so isn't tried every time.
    def record(track, found)
      @done += 1
      case found
      when StandardError then @out.puts "#{track[:key]}: #{found.message}"
      when :missing then nil
      else @library.record_quality(track, found)
      end
      report if Time.now - @reported >= PROGRESS_SECONDS
    end

    def report
      @reported = Time.now
      rate = @done / (@reported - @started)
      minutes = ((@total - @done) / rate / 60).ceil
      @out.puts "#{@done}/#{@total} measured (#{rate.round(1)}/s), about #{minutes}m to go"
    end

    def summarise
      counts = @library.quality_counts
      total = counts.values.sum
      return @out.puts("nothing measured") if total.zero?

      counts.each do |name, count|
        @out.puts "#{name.ljust(14)} #{count.to_s.rjust(6)}  #{(100.0 * count / total).round(1)}%"
      end
    end
  end
end
