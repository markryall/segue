# frozen_string_literal: true

require "digest"
require "fileutils"
require "tmpdir"

module Segue
  # Everything segue writes to disk lives under a single directory so that it
  # can run alongside other players without fighting over state.
  module Paths
    module_function

    # The smaller of the macOS and Linux limits, less the terminating null.
    SOCKET_PATH_LIMIT = 103

    def home
      File.expand_path(ENV.fetch("SEGUE_HOME", "~/.segue")).tap do |path|
        FileUtils.mkdir_p path
      end
    end

    # Extracted cover art, named after a digest of the track path so the same
    # file is only ever read once.
    def artwork
      File.join(home, "artwork").tap { |path| FileUtils.mkdir_p path }
    end

    def preferences
      File.join(home, "preferences.yml")
    end

    # The index of the whole collection, which outlives any one drive being
    # plugged in - so it belongs beside the preferences rather than the queue.
    def library
      File.join(home, "library.db")
    end

    # A small cover for each album in the library.
    def covers
      File.join(home, "covers.db")
    end

    # What background listens found in files queued from disk, which have
    # no place in the library.
    def file_analysis
      File.join(home, "files.db")
    end

    def history
      File.join(home, "history")
    end

    # Where the daemon listens for clients. It lives with the rest of the
    # state rather than in the temp directory, so a second SEGUE_HOME gets a
    # second daemon of its own.
    #
    # A unix socket's path has to fit in about a hundred bytes - 104 on macOS,
    # 108 on Linux - so a home deep enough to push it past that gets its
    # socket in the temp directory instead, named after the home so it is
    # still one daemon per home.
    def daemon_socket(home = self.home)
      path = File.join(home, "player.sock")
      return path if path.bytesize <= SOCKET_PATH_LIMIT

      File.join(Dir.tmpdir, "segue-#{Digest::SHA256.hexdigest(home)[0, 16]}.sock")
    end

    # The daemon has no terminal, so whatever it has to say goes here.
    def daemon_log
      File.join(home, "player.log")
    end

    # Cart sets, one yaml file each.
    def carts
      File.join(home, "carts").tap { |path| FileUtils.mkdir_p path }
    end

    def queue
      File.join(home, "queue").tap { |path| FileUtils.mkdir_p path }
    end

    # Sockets are scoped to the running player so a crashed one can't leave a
    # stale path behind that the next player would try to talk to.
    def socket(name)
      File.join(Dir.tmpdir, "segue-#{name}-#{Process.pid}.sock")
    end
  end
end
