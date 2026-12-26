# frozen_string_literal: true

require "json"
require "open3"
require_relative "library"
require_relative "preferences"

module Segue
  # Makes a bucket match the collection, deletions and all - so the danger is
  # a collection that isn't really there, which would look like one with
  # everything deleted. A drive that has gone leaves no directory, or an empty
  # one where it was mounted, and either stops this before it starts.
  #
  # What would be deleted is worked out first and has to be agreed to, and no
  # more than that can go even if the drive disappears part way through.
  class Syncer
    class Failure < StandardError; end

    SAMPLE = 200
    # How much of the sample has to be there. Not all of it, since clearing
    # things out is what a sync is for.
    PRESENT = 0.8
    SHOWN = 20
    OPTIONS = ["--fast-list", "--transfers", "8", "--exclude", ".DS_Store", "--exclude", ".Spotlight-V100/**",
               "--exclude", ".fseventsd/**", "--exclude", ".Trashes/**", "--exclude", "._*"].freeze

    # Shares where it goes with publish, which puts the library in the same place.
    def self.command(remote)
      preferences = Segue::Preferences.new
      preferences[:publish] = remote if remote
      new.sync(preferences[:publish])
    rescue Failure => e
      abort e.message
    end

    def initialize(library = Segue::Library.new, out: $stdout, input: $stdin)
      @library = library
      @out = out
      @input = input
    end

    def sync(remote)
      raise Failure, "say where to: segue sync b2:my-music" unless remote

      root = check(@library.root)
      deletions = deletions(root, remote)
      return @out.puts("nothing was changed") unless agreed?(deletions)

      done = system("rclone", "sync", root, remote, *OPTIONS, "--max-delete", deletions.length.to_s, "--progress")
      raise Failure, "rclone didn't finish - run it again to carry on" unless done

      @out.puts "#{remote} matches #{root}"
    end

    private

    def check(root)
      raise Failure, "the collection isn't at #{root || "any known place"} - is the drive connected?" unless
        root && File.directory?(root)

      sample = @library.tracks.sample(SAMPLE)
      raise Failure, "nothing has been scanned, so there's no telling if the drive is really there" if sample.empty?

      there = sample.count { |track| File.file?(track[:path]) }
      return root if there >= sample.length * PRESENT

      raise Failure, "only #{there} of #{sample.length} tracks looked for are at #{root}, so nothing was synced - " \
                     "if you meant to clear out that much, run segue scan first"
    end

    def deletions(root, remote)
      _, log, status = Open3.capture3("rclone", "sync", root, remote, *OPTIONS, "--dry-run", "--use-json-log")
      raise Failure, "rclone couldn't compare them: #{log.lines.last}" unless status.success?

      log.lines.filter_map do |line|
        entry = JSON.parse(line)
        entry["object"] if entry["skipped"] == "delete"
      rescue JSON::ParserError
        nil
      end
    rescue Errno::ENOENT
      raise Failure, "syncing needs rclone"
    end

    def agreed?(deletions)
      return true if deletions.empty?

      @out.puts "no longer on the drive, and to be deleted from the bucket for good:"
      deletions.sort.first(SHOWN).each { |name| @out.puts "  #{name}" }
      @out.puts "  and #{deletions.length - SHOWN} more" if deletions.length > SHOWN
      @out.print "delete #{deletions.length} files? [y/N] "
      @input.gets.to_s.strip.casecmp?("y")
    end
  end
end
