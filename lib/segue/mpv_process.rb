# frozen_string_literal: true

require "fileutils"
require_relative "mpv"
require_relative "paths"

module Segue
  # One mpv running headless with a socket to drive it by - started, and
  # stopped again, apart from what is played on it.
  class MpvProcess
    QUIT_TIMEOUT = 2

    def initialize(executable, name, volume)
      @socket_path = Segue::Paths.socket(name)
      FileUtils.rm_f @socket_path
      @pid = Process.spawn(
        executable,
        "--idle=yes",
        "--no-video",
        # Defaults are tuned for a local file. A track arriving over a network
        # needs something buffered ahead of it, and a stalled connection has to
        # give up rather than hold the fade open.
        "--cache=yes",
        "--cache-secs=30",
        "--network-timeout=10",
        "--no-terminal",
        "--volume=#{volume}",
        "--input-ipc-server=#{@socket_path}",
        %i[out err] => File::NULL
      )
    end

    def connect
      Segue::Mpv.new(@socket_path).connect
    end

    # Given a moment to quit by itself - the player has already asked it to -
    # before it is told to.
    def terminate
      deadline = Time.now + QUIT_TIMEOUT
      while Time.now < deadline
        return remove_socket if Process.waitpid(@pid, Process::WNOHANG)

        sleep Segue::Mpv::POLL_INTERVAL
      end
      Process.kill "TERM", @pid
      Process.waitpid @pid
      remove_socket
    rescue Errno::ECHILD, Errno::ESRCH
      remove_socket
    end

    private

    def remove_socket
      FileUtils.rm_f @socket_path
    end
  end
end
