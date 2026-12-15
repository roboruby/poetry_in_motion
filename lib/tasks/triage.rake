namespace :triage do
  desc "Ask the decision model every question in test/evals/triage*.yml and compare the plans (live: needs OPENROUTER_API_KEY; FILE= one file, VERBOSE=1 every answer)"
  task eval: :environment do
    files = ENV["FILE"] ? [ ENV["FILE"] ] : Rails.root.glob("test/evals/triage*.yml").sort
    clock = -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }
    times = []
    missed = 0

    files.each do |file|
      cases = YAML.load_file(file).map(&:symbolize_keys)
      wrong = []
      slow = 0
      puts "#{Pathname(file).basename}"
      cases.each do |expected|
        started = clock.call
        judgment = Triage.judge({ question: expected[:question] })
        times << ((clock.call - started) * 1000).round
        plan = Workspace::Plan.from(judgment)&.to_h
        wanted = expected.except(:question, :analyst, :slow)
        right = expected[:analyst] ? plan.nil? : plan && wanted.all? { |key, value| plan[key].to_s == value.to_s }
        # A question the model is known to be unsure of: with the analyst it is slow, and only a wrong screen is a miss.
        slow += 1 if (handed_off = expected[:slow] && plan.nil?)
        wrong << expected unless right || handed_off
        puts format("  %-4s %4d ms  %-58s %s", right ? "ok" : handed_off ? "slow" : "MISS", times.last, expected[:question].truncate(56),
                    plan ? plan.inspect : "analyst")
        next if right && !ENV["VERBOSE"]

        puts "         #{judgment.map { |name, answer| "#{name}=#{answer.respond_to?(:choice) ? "#{answer.choice}@#{answer.confidence}" : answer.probability}" }.join("  ")}"
      end
      missed += wrong.size
      puts "  #{cases.size - wrong.size - slow} of #{cases.size} as expected, #{slow} known to go the slow way; " \
           "#{wrong.count { |expected| expected[:analyst] }} of the analyst's questions taken by a screen"
      puts
    end

    puts "judgment time: median #{times.sort[times.size / 2]} ms, slowest #{times.max} ms"
    abort "#{missed} missed" if missed.positive?
  end
end
