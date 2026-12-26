# frozen_string_literal: true

require "rainbow"
require_relative "segue/version"
require_relative "segue/analyser"
require_relative "segue/analysis"
require_relative "segue/artwork"
require_relative "segue/duration"
require_relative "segue/ids"
require_relative "segue/keys"
require_relative "segue/paths"
require_relative "segue/track"
require_relative "segue/player"
require_relative "segue/player_controller"
require_relative "segue/cart_command"
require_relative "segue/cart_wall"
require_relative "segue/client"
require_relative "segue/console"
require_relative "segue/connection"
require_relative "segue/covers"
require_relative "segue/cue_command"
require_relative "segue/cues"
require_relative "segue/daemon"
require_relative "segue/now_playing"
require_relative "segue/playlist"
require_relative "segue/library"
require_relative "segue/loudness"
require_relative "segue/preferences"
require_relative "segue/publisher"
require_relative "segue/quality"
require_relative "segue/quality_command"
require_relative "segue/queue"
require_relative "segue/scanner"
require_relative "segue/source"
require_relative "segue/screen"
require_relative "segue/syncer"
require_relative "segue/notifiers"
require_relative "segue/scrobbler"

module Segue
  OFF = %w[off none local].freeze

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

  # A screen on the daemon - the player, or the cart wall - which starts the
  # daemon if it isn't running.
  def self.player(screen = Segue::Console)
    connection = Segue::Client.connect
    abort "could not start the player - see #{Segue::Paths.daemon_log}" unless connection

    outcome = screen.new(connection).run
    puts "the player has gone away - see #{Segue::Paths.daemon_log}" if outcome == :lost
  end

  def self.carts
    player(Segue::CartWall)
  end

  # Marks the playing track where it has got to, through the daemon.
  def self.mark(name, command = :mark)
    cue = Segue::Cues.name_for(name)
    return puts("cues are #{Segue::CueCommand::LABELS.values.join(", ")}") unless cue
    return if Segue::Client.command(command, cue: cue)

    puts "the player is not running"
  end

  def self.unmark(name)
    mark(name, :unmark)
  end

  # The player with no screen, in the foreground - segue player starts one of
  # these in the background by itself, so this is mostly for seeing what it
  # says while it runs.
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

  # Toggles talk-over. Only the daemon can duck, so there is nothing to
  # leave for later when it isn't running.
  def self.duck
    puts "the player is not running" unless Segue::Client.command(:duck)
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
    library = Segue::Library.new
    tracks = library.search(terms.join(" "))
    quality = library.quality(tracks.map { |track| track[:key] })
    tracks.take(limit).each do |track|
      line = list_line(track, Segue::Ids.label(track[:id]), nil)
      puts [line, Segue::Quality.coloured(quality[track[:key]])].compact.join(" ")
    end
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
