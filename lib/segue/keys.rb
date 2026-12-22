# frozen_string_literal: true

# The player's keys, in one place so the help line is drawn from the same
# tables the screen dispatches from.
module Segue
  KEYS = {
    " " => :pause, "n" => :skip, "p" => :play, "s" => :stop, "d" => :duck, "a" => :autoplay, "l" => :loudness
  }.freeze
  # Keys that act on the playlist pane rather than on what is playing. The
  # arrows arrive as the escape sequences a terminal sends for them.
  PLAYLIST_KEYS = {
    "k" => :up, "\e[A" => :up, "j" => :down, "\e[B" => :down,
    "K" => :move_up, "J" => :move_down, "x" => :remove
  }.freeze
  PLAYLIST_SHORTCUTS = [["j/k", "select"], ["J/K", "move"], ["x", "remove"]].freeze
  QUIT_KEY = "q"
  SHUTDOWN_KEY = "Q"
  # Shows every key over the playlist, and hides it again.
  HELP_KEY = "?"
  # Each followed by one of CUE_KEYS, to set or clear that mark on the
  # playing track where it has got to.
  MARK_KEY = "m"
  UNMARK_KEY = "M"
  # Fire the cart on that key in the current set, and move between sets.
  CART_KEYS = %w[1 2 3 4 5 6 7 8 9 0].freeze
  CART_SET_KEYS = { "[" => -1, "]" => 1 }.freeze
  CUE_KEYS = { "i" => :cue_in, "t" => :intro, "n" => :segue, "o" => :outro, "u" => :cue_out }.freeze

  # Every key, grouped by what it acts on, for the help the help key shows.
  # The playing keys are derived from KEYS so the help can't drift away from
  # what the loop actually dispatches.
  def self.key_groups
    [
      ["playing", KEYS.map { |key, action| [key == " " ? "space" : key, action.to_s] }],
      ["playlist", PLAYLIST_SHORTCUTS],
      ["carts", [["1-0", "fire"], ["[/]", "change set"]]],
      ["marks", [[MARK_KEY, "mark"], [UNMARK_KEY, "unmark"], ["then", nil]] + CUE_KEYS.map { |key, cue| [key, cue] }],
      ["screen", [[HELP_KEY, "hide keys"], [QUIT_KEY, "leave"], [SHUTDOWN_KEY, "shut down"]]]
    ]
  end
end
