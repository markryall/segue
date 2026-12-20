# frozen_string_literal: true

require "fileutils"
require "tmpdir"

module Segue
  # Everything segue writes to disk lives under a single directory so that it
  # can run alongside other players without fighting over state.
  module Paths
    module_function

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

    def history
      File.join(home, "history")
    end

    # Where the daemon listens for clients. It lives with the rest of the
    # state rather than in the temp directory, so a second SEGUE_HOME gets a
    # second daemon of its own.
    def daemon_socket
      File.join(home, "player.sock")
    end

    # The daemon has no terminal, so whatever it has to say goes here.
    def daemon_log
      File.join(home, "player.log")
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
