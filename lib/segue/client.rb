# frozen_string_literal: true

require "json"
require "rbconfig"
require "socket"
require_relative "connection"
require_relative "daemon"
require_relative "paths"

module Segue
  # The screen's end of the socket. Connecting starts a daemon when none is
  # running, detached from this terminal so that closing it, or quitting the
  # screen, leaves the music playing.
  module Client
    module_function

    EXECUTABLE = File.expand_path("../../exe/segue", __dir__)
    STARTUP_SECONDS = 10
    POLL_SECONDS = 0.1

    def connect(path = Segue::Paths.daemon_socket, start: true)
      start_daemon(path) if start && !Segue::Daemon.running?(path)
      Segue::Connection.new(UNIXSocket.new(path))
    rescue Errno::ENOENT, Errno::ECONNREFUSED
      nil
    end

    # Sends one command to a running daemon and hangs up, answering whether
    # there was one to send it to.
    def command(name, path = Segue::Paths.daemon_socket, **details)
      socket = UNIXSocket.new(path)
      socket.write("#{JSON.generate(command: name, **details)}\n")
      socket.close
      true
    rescue Errno::ENOENT, Errno::ECONNREFUSED, Errno::ENOTSOCK, Errno::EPIPE
      false
    end

    # A process group of its own is what keeps the terminal's hangup and
    # ctrl-c away from it. Whatever it prints goes to the log.
    def start_daemon(path)
      log = Segue::Paths.daemon_log
      pid = Process.spawn(RbConfig.ruby, EXECUTABLE, "daemon",
                          pgroup: true, in: File::NULL, out: [log, "a"], err: [log, "a"])
      Process.detach(pid)
      deadline = Time.now + STARTUP_SECONDS
      sleep POLL_SECONDS until Segue::Daemon.running?(path) || Time.now > deadline
    end
  end
end
