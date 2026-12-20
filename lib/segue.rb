# frozen_string_literal: true

require "rainbow"
require_relative "segue/version"
require_relative "segue/analyser"
require_relative "segue/analysis"
require_relative "segue/artwork"
require_relative "segue/duration"
require_relative "segue/ids"
require_relative "segue/paths"
require_relative "segue/track"
require_relative "segue/player"
require_relative "segue/player_controller"
require_relative "segue/client"
require_relative "segue/console"
require_relative "segue/connection"
require_relative "segue/cue_command"
require_relative "segue/cues"
require_relative "segue/daemon"
require_relative "segue/now_playing"
require_relative "segue/playlist"
require_relative "segue/library"
require_relative "segue/preferences"
require_relative "segue/queue"
require_relative "segue/scanner"
require_relative "segue/source"
require_relative "segue/screen"
require_relative "segue/notifiers"
require_relative "segue/scrobbler"

module Segue
  KEYS = { " " => :pause, "n" => :skip, "p" => :play, "s" => :stop }.freeze
  # Keys that act on the playlist pane rather than on what is playing. The
  # arrows arrive as the escape sequences a terminal sends for them.
  PLAYLIST_KEYS = {
    "k" => :up, "\e[A" => :up, "j" => :down, "\e[B" => :down,
    "K" => :move_up, "J" => :move_down, "x" => :remove
  }.freeze
  PLAYLIST_SHORTCUTS = [["j/k", "select"], ["J/K", "move"], ["x", "remove"]].freeze
  QUIT_KEY = "q"
  SHUTDOWN_KEY = "Q"
  OFF = %w[off none local].freeze

  # Derived from KEYS so the help line in the player can't drift away from what
  # the loop actually dispatches.
  def self.shortcuts
    KEYS.map { |key, action| [key == " " ? "space" : key, action.to_s] } +
      PLAYLIST_SHORTCUTS + [[QUIT_KEY, "leave"], [SHUTDOWN_KEY, "shut down"]]
  end

  # The footer reminding you what the keys do, with the key itself picked out
  # so it reads at a glance.
  def self.footer
    Segue.shortcuts.flat_map { |key, label| [[8, "   "], [6, key], [8, " #{label}"]] }.drop(1)
  end

  def self.autoplay(value)
    Segue::Preferences.new[:autoplay] = value == "on"
  end

  def self.clear
    Segue::Queue.clear
  end

  def self.crossfade(value)
    Segue::Preferences.new[:crossfade] = value == "on"
  end

  def self.history
    path = Segue::Paths.history
    return unless File.exist?(path)

    puts File.read(path)
  end

  def self.list
    started = Segue::Preferences.new[:started]
    offset = 0
    Segue::Queue.to_enum(:each).each_with_index do |track, index|
      puts list_line(track, index, started && Time.at(started + offset))
      offset += track[:length].to_i
    end
  end

  # The handle is whatever refers to this line elsewhere - a position in the
  # queue when listing it, a library id when searching.
  def self.list_line(track, handle, start_time)
    parts = [Rainbow(handle.to_s).magenta]
    parts << Segue::Duration.time_of_day(start_time) if start_time
    parts << Rainbow(Segue::Track.title(track)).green
    parts += ["by", Rainbow(track[:artist]).yellow] if Segue::Track.present?(track[:artist])
    parts += ["from", Rainbow(track[:album]).cyan] if Segue::Track.present?(track[:album])
    parts << "(#{Segue::Duration.clock(track[:length])})" if track[:length]
    parts.join(" ")
  end

  def self.pause
    transport(:pause)
  end

  def self.play
    transport(:play)
  end

  # A screen on the daemon, which is started if it isn't running.
  def self.player
    connection = Segue::Client.connect
    abort "could not start the player - see #{Segue::Paths.daemon_log}" unless connection

    outcome = Segue::Console.new(connection).run
    puts "the player has gone away - see #{Segue::Paths.daemon_log}" if outcome == :lost
  end

  # The player with no screen, in the foreground - segue player starts one of
  # these in the background by itself, so this is mostly for seeing what it
  # says while it runs.
  def self.analyse(args)
    Segue::Analyser.command(args)
  end

  def self.cue(args)
    Segue::CueCommand.new.call(args)
  end

  def self.daemon
    Segue::Daemon.new.run
  rescue Segue::Daemon::AlreadyRunning => e
    abort e.message
  end

  def self.shutdown
    connection = Segue::Client.connect(start: false)
    return puts "the player is not running" unless connection

    connection.send_message(command: "shutdown")
    connection.close
  end

  # Where the collection is served from, for a library that is somewhere other
  # than this machine. Tracks queued from a file rather than found in the
  # library are unaffected - they are always played from where they sit.
  # Straight to the daemon when one is running, so it is acted on at once.
  # Otherwise it is left as a flag for whichever player starts next, which is
  # what these did before there was a daemon to talk to.
  def self.transport(command)
    Segue::Preferences.new[command] = true unless Segue::Client.command(command)
  end

  def self.remote(value)
    preferences = Segue::Preferences.new
    preferences[:remote] = OFF.include?(value.to_s.downcase) ? nil : value if value
    base = preferences[:remote]
    puts base ? "playing the library from #{base}" : "playing the library from local files"
  end

  def self.remove(index)
    Segue::Queue.remove(index) { list }
  end

  def self.queue(paths)
    paths.each do |path|
      if File.file?(path)
        Segue::Queue.add(path)
      else
        Dir.glob("#{path}/**/*.*").each { |child_path| Segue::Queue.add(child_path) }
      end
    end
  end

  def self.scan(path)
    Segue::Scanner.new.scan(path)
  end

  def self.search(terms)
    limit = Segue::Library::LIMIT
    tracks = Segue::Library.new.search(terms.join(" "))
    tracks.take(limit).each { |track| puts list_line(track, Segue::Ids.label(track[:id]), nil) }
    puts "more than #{limit} matches - add a word to narrow it down" if tracks.length > limit
  end

  # The library already holds the tags, so queueing from it is a copy rather
  # than another run of ffmpeg over the file - which matters when the file is
  # on a drive that is slow, or not plugged in at all.
  def self.add(args)
    ids = Segue::Ids.expand(args.join(" "))
    tracks = Segue::Library.new.fetch(ids)
    tracks.each { |track| Segue::Queue.enqueue(track.slice(:key, :path, :title, :artist, :album, :length)) }
    missed = ids.uniq.length - tracks.map { |track| track[:id] }.uniq.length
    puts "#{missed} of the ids given matched no track" if missed.positive?
    list
  end

  def self.scrobble(value)
    preferences = Segue::Preferences.new
    preferences[:scrobble] = value == "on"
    scrobbler = Segue::Scrobbler.load if preferences.scrobble?
    preferences[:scrobble] = false unless scrobbler
  end

  def self.skip
    transport(:skip)
  end

  def self.stop
    transport(:stop)
  end

  def self.swap(args)
    a, b = *args
    Segue::Queue.swap(a, b) { list }
  end
end
