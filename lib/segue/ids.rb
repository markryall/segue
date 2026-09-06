# frozen_string_literal: true

module Segue
  # Library ids are shown in base 36, so even a six figure collection has ids
  # short enough to read off the screen and type back in.
  #
  # A range can be abbreviated to the part that differs - 4f0-4 is 4f0 to 4f4 -
  # which is what makes queueing a whole album off a search result bearable.
  module Ids
    # A mistyped range would otherwise expand to millions of ids and take the
    # process down with it
    MAX_RANGE = 500

    module_function

    def label(id)
      id.to_i.to_s(36)
    end

    # Ids are rendered lower case but read either way, so case can't be what
    # separates one id from the next.
    def expand(text)
      text.to_s.downcase.split(/[^0-9a-z-]+/).flat_map { |term| expand_term(term) }
    end

    def expand_term(term)
      words = term.split("-")
      return [] if words.empty?

      range(words.first, words.last)
    end

    def range(from, to)
      first = from.to_i(36)
      last = to.to_i(36)
      last = abbreviated(from, to) if last < first
      return [] if last < first || last - first >= MAX_RANGE

      (first..last).to_a
    end

    # The end of a range only has to carry the digits that differ from its
    # start - the rest are taken from where the range began.
    def abbreviated(from, to)
      "#{from.slice(0, from.length - to.length)}#{to}".to_i(36)
    end
  end
end
