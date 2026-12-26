# frozen_string_literal: true

module Segue
  # Works through a list on several threads, handing each result back on the
  # calling one - which is then the only one to touch the database.
  module Pool
    module_function

    # Work that raises hands the error back as its result, rather than leaving
    # the caller waiting on a thread that has died.
    def each(items, workers:, work:)
      jobs = Thread::Queue.new(items).tap(&:close)
      results = Thread::Queue.new
      threads = Array.new([workers, items.length].min) do
        Thread.new do
          while (item = jobs.pop)
            results << [item, attempt(work, item)]
          end
        end
      end
      items.length.times { yield(*results.pop) }
    ensure
      threads&.each(&:kill)
    end

    def attempt(work, item)
      work.call(item)
    rescue StandardError => e
      e
    end
  end
end
