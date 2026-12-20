# frozen_string_literal: true

require "fileutils"
require "socket"
require_relative "connection"
require_relative "paths"

module Segue
  # The player with no screen: it owns the decks and the controller, ticks
  # them over, and listens on a unix socket for clients. Clients send
  # commands and are sent the player's state on every tick, so any number of
  # screens can watch it, come and go, or crash, and the music carries on.
  class Daemon
    TICK = 0.2
    MIN_WAIT = 0.01
    STOP_SIGNALS = %w[TERM INT].freeze

    class AlreadyRunning < StandardError; end

    # Something answering on the socket is a running daemon. A socket file
    # with nothing behind it is what a crashed one leaves.
    def self.running?(path = Segue::Paths.daemon_socket)
      UNIXSocket.new(path).close
      true
    rescue Errno::ENOENT, Errno::ECONNREFUSED, Errno::ENOTSOCK
      false
    end

    def initialize(controller: nil, path: Segue::Paths.daemon_socket)
      @controller = controller
      @path = path
      @clients = []
      @stopping = false
    end

    # The controller is made after the socket is claimed, so a second daemon
    # gives up before it has started a pair of mpv instances of its own.
    #
    # Signals are only trapped when asked, since a trap is process wide and
    # a daemon run on a thread has no business taking them over.
    def run(signals: true)
      listen
      @controller ||= Segue::PlayerController.new
      trap_signals if signals
      tick until @stopping
    ensure
      shut_down
    end

    def stop
      @stopping = true
    end

    private

    def listen
      raise AlreadyRunning, "a player is already running on #{@path}" if self.class.running?(@path)

      FileUtils.rm_f @path
      @server = UNIXServer.new(@path)
    end

    # A hangup is ignored, since the daemon has no terminal to lose - it is
    # only signals that ask it to stop that stop it.
    def trap_signals
      STOP_SIGNALS.each { |signal| Signal.trap(signal) { stop } }
      Signal.trap("HUP", "IGNORE")
    end

    # A command is acted on as soon as it arrives rather than on the next
    # tick: the wait ends when a client has something to say, and the loop
    # comes straight back round to the controller.
    def tick
      @controller.next
      broadcast
      wait
    end

    def broadcast
      message = { type: "state" }.merge(@controller.state)
      @clients.each { |client| client.send_message(message) }
      @clients.reject!(&:closed?)
    end

    def wait
      readable, = IO.select([@server, *@clients.map(&:socket)], nil, nil, timeout)
      (readable || []).each { |io| io == @server ? accept : hear(io) }
      @clients.reject!(&:closed?)
    end

    # A tick, or sooner when a handover is due before then.
    def timeout
      wake = @controller.respond_to?(:wake_in) ? @controller.wake_in : nil
      wake ? wake.clamp(MIN_WAIT, TICK) : TICK
    end

    def accept
      socket = @server.accept_nonblock(exception: false)
      return if socket == :wait_readable

      @clients << Segue::Connection.new(socket)
    end

    def hear(socket)
      client = @clients.find { |candidate| candidate.socket == socket }
      client&.receive&.each { |message| obey(message) }
    end

    def obey(message)
      command = message[:command].to_s
      return stop if command == "shutdown"

      message[:cue] ? @controller.command(command, cue: message[:cue]) : @controller.command(command)
    end

    def shut_down
      @clients.each(&:close)
      @server&.close
      FileUtils.rm_f @path if @server
      @controller&.cleanup
    end
  end
end
