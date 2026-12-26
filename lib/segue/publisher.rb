# frozen_string_literal: true

require "digest"
require "fileutils"
require "json"
require "sqlite3"
require "time"
require "tmpdir"
require "zlib"
require_relative "library"
require_relative "paths"
require_relative "preferences"

module Segue
  # Puts the library and covers beside the music, for a player elsewhere to
  # fetch - the phone.
  #
  # They go in a hidden directory of the collection itself, so mirroring the
  # drive to a bucket takes them along, where files only ever uploaded would be
  # deleted by the next sync. Each is named after what is in it, and the
  # manifest naming them is written last, so whoever reads it never gets half
  # of one version and half of another.
  class Publisher
    DIRECTORY = ".segue"
    MANIFEST = "manifest.json"
    VERSION = 1
    JUNK = ["--exclude", ".DS_Store"].freeze

    class Failure < StandardError; end

    # Remembers where to upload to, so it only has to be given once.
    def self.command(remote)
      preferences = Segue::Preferences.new
      preferences[:publish] = remote == "off" ? nil : remote if remote
      new.publish(preferences[:publish])
    rescue Failure => e
      abort e.message
    end

    def initialize(library = Segue::Library.new, out: $stdout)
      @library = library
      @out = out
    end

    def publish(remote = nil)
      root = @library.root
      raise Failure, "the collection isn't at #{root || "any known place"}" unless root && File.directory?(root)

      @directory = File.join(root, DIRECTORY).tap { |path| FileUtils.mkdir_p path }
      files = { library: store(Segue::Paths.library, compress: true) }
      files[:covers] = store(Segue::Paths.covers) if File.exist?(Segue::Paths.covers)
      write_manifest(files)
      sweep(files)
      @out.puts "#{@library.count} tracks published to #{@directory}"
      remote ? upload(remote) : @out.puts("they will go to the bucket with the next sync")
    end

    private

    # Compressed without a header, which is the form iOS can read. Covers are
    # jpegs, and no smaller for it.
    def store(database, compress: false)
      data = snapshot(database)
      digest = Digest::SHA256.hexdigest(data)
      name = "#{File.basename(database, ".db")}-#{digest[0, 16]}.#{compress ? "deflate" : "db"}"
      path = File.join(@directory, name)
      unless File.exist?(path)
        File.binwrite("#{path}.part", compress ? deflate(data) : data)
        FileUtils.mv("#{path}.part", path)
      end
      { name: name, sha256: digest, bytes: File.size(path), compressed: compress }
    end

    # Rather than a copy of the file, which could be missing changes still in
    # its log.
    def snapshot(database)
      Dir.mktmpdir("segue-publish") do |directory|
        copy = File.join(directory, "snapshot.db")
        db = SQLite3::Database.new(database)
        db.busy_timeout = 5000
        db.execute("VACUUM INTO ?", [copy])
        db.close
        File.binread(copy)
      end
    end

    def deflate(data)
      deflater = Zlib::Deflate.new(Zlib::BEST_COMPRESSION, -Zlib::MAX_WBITS)
      deflater.deflate(data, Zlib::FINISH)
    ensure
      deflater&.close
    end

    def write_manifest(files)
      manifest = { version: VERSION, published: Time.now.utc.iso8601, tracks: @library.count, files: files }
      path = File.join(@directory, MANIFEST)
      File.write("#{path}.part", JSON.pretty_generate(manifest))
      FileUtils.mv("#{path}.part", path)
    end

    # Only what this put there, whatever else turns up in the directory.
    def sweep(files)
      keep = files.values.map { |file| file[:name] }
      Dir.glob("{library,covers}-*.{db,deflate,part}", base: @directory).each do |name|
        FileUtils.rm File.join(@directory, name) unless keep.include?(name)
      end
    end

    # The files, then the manifest that names them, and only then is anything
    # old taken away.
    def upload(remote)
      there = "#{remote.chomp("/")}/#{DIRECTORY}"
      rclone "copy", @directory, there, "--exclude", MANIFEST, *JUNK
      rclone "copyto", File.join(@directory, MANIFEST), "#{there}/#{MANIFEST}"
      rclone "sync", @directory, there, *JUNK
      @out.puts "uploaded to #{there}"
    end

    def rclone(*arguments)
      return if system("rclone", *arguments)

      raise Failure, "rclone couldn't #{arguments.first} to #{arguments[2]}"
    rescue Errno::ENOENT
      raise Failure, "uploading needs rclone"
    end
  end
end
