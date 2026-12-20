# frozen_string_literal: true

require_relative "cart_sets"
require_relative "ffmpeg"
require_relative "mpv_process"
require_relative "preferences"

module Segue
  # Plays carts for the daemon, over the top of whatever is on air and apart
  # from the two decks: a small pool of mpv instances of their own, started
  # the first time a cart is fired, so several can overlap.
  #
  # A cart's key starts it, and the same key again stops it - which is how a
  # looping bed ends.
  class Carts
    POOL = 4
    FADE_STEPS = 5
    FADE_STEP_SECONDS = 0.06
    # How often the sets are read again from disk, so an edit to one shows up
    # without restarting anything.
    RELOAD_SECONDS = 2

    # The spawner starts one more mpv for the pool when called with a name,
    # handing back something to drive it by and something to stop it with.
    def initialize(preferences: Segue::Preferences.new, loader: -> { Segue::CartSets.load },
                   spawner: method(:spawn_mpv))
      @spawner = spawner
      @preferences = preferences
      @loader = loader
      @pool = []
      @playing = {}
      reload
    end

    def fire(key)
      reload
      return stop(key) if @playing[key]

      cart = current&.carts&.[](key)
      start(cart) if cart&.available?
    end

    def switch(step)
      reload
      return if @sets.empty?

      @index = (@index + step) % @sets.length
      @preferences[:cart_set] = current.name
    end

    def state
      reload if Time.now - @loaded > RELOAD_SECONDS
      reap
      set_state.merge(playing: @playing.map { |key, playing| playing_state(key, playing) })
    end

    # Closing asks each instance to quit, so by the time it is waited on it
    # has usually gone.
    def cleanup
      @pool.each do |instance|
        instance[:mpv].close
        instance[:process].terminate
      end
      @pool = []
    end

    private

    def set_state
      return { cart_set: nil, cart_set_number: 0, cart_sets: 0, carts: [] } unless current

      {
        cart_set: current.name, cart_set_number: @index + 1, cart_sets: @sets.length,
        carts: current.carts.values.map { |cart| cart_state(cart) }
      }
    end

    def cart_state(cart)
      available = cart.available?
      cart.to_h.except(:file).merge(available: available, length: available ? length(cart.file) : nil)
    end

    # Read from the file once and kept while the file is unchanged - the
    # wall wants it on every tick.
    def length(file)
      @lengths ||= {}
      key = [file, File.mtime(file)]
      @lengths[key] ||= Segue::Ffmpeg.new(file).time
    end

    def current
      @sets[@index]
    end

    # The set in use is remembered by name, so it survives the daemon
    # restarting and the sets being reordered.
    def reload
      @sets = @loader.call
      @loaded = Time.now
      @index = @sets.index { |set| set.name == @preferences[:cart_set] } || 0
    end

    def start(cart)
      mpv = free_mpv
      mpv.set("volume", 100)
      mpv.set("loop-file", cart.loop ? "inf" : "no")
      mpv.load(cart.file)
      @playing[cart.key] = { cart: cart, mpv: mpv, started: Time.now }
    end

    # The first idle instance, or a new one while the pool has room - and
    # when it's full, the one playing the oldest cart gives way.
    def free_mpv
      reap
      busy = @playing.values.map { |playing| playing[:mpv] }
      idle = @pool.map { |instance| instance[:mpv] }.find { |mpv| !busy.include?(mpv) }
      return idle if idle
      return spawn if @pool.length < POOL

      key, oldest = @playing.min_by { |_, playing| playing[:started] }
      @playing.delete(key)
      oldest[:mpv]
    end

    def spawn
      mpv, process = @spawner.call("cart#{@pool.length}")
      @pool << { process: process, mpv: mpv }
      mpv
    end

    def spawn_mpv(name)
      process = Segue::MpvProcess.new(ENV.fetch("SEGUE_MPV", "mpv"), name, 100)
      [process.connect, process]
    end

    # A quick fade rather than a click, on a thread of its own so the daemon
    # carries on while it happens.
    def stop(key)
      mpv = @playing.delete(key)[:mpv]
      Thread.new do
        (1..FADE_STEPS).each do |step|
          mpv.set("volume", 100 - (100 * step / FADE_STEPS))
          sleep FADE_STEP_SECONDS
        end
        mpv.command("stop")
      end
    end

    # Carts that have played to the end are done with.
    def reap
      @playing.delete_if { |_, playing| playing[:mpv].get("idle-active") }
    end

    def playing_state(key, playing)
      mpv = playing[:mpv]
      remaining = playing[:cart].loop ? nil : ((mpv.get("duration") || 0) - (mpv.get("time-pos") || 0)).ceil
      { key: key, label: playing[:cart].label, loop: playing[:cart].loop, remaining: remaining }
    end
  end
end
