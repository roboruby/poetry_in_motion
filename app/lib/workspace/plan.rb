module Workspace
  # What Triage decided, read into the plan for a prepared screen: which
  # screen, over which measure, split and period, and how it is laid out.
  # A question gets a plan only when the decision is one a screen can
  # answer and the model was sure of it; without one the analyst answers.
  #
  # The thresholds here were set against test/evals (`bin/rails
  # triage:eval`), and they lean one way: a question handed to the analyst
  # that a screen could have answered costs seconds, a screen put up for a
  # question it does not answer costs the person's trust.
  class Plan
    SCREENS = %w[overview breakdown merchants loans].freeze
    # How sure the model must be of an answer the figures depend on. Layout
    # answers are taken as they come: a doubtful chart is still a chart.
    SURE = 0.7
    # Wanting to see figures only has to be likelier than every other
    # intent together: the answers after it turn away what no screen fits.
    LIKELY = 0.5
    # How likely a named filter may be before a screen of the whole bank is
    # the wrong screen. Questions of the whole bank come in at 0.2 or under
    # ("the riskiest large loans"; a year can raise one to 0.4), questions
    # that hold the rows to a place, a person or an amount at 0.5 or over
    # ("top merchants in London" is 0.87).
    FILTERED = 0.45
    RANKED = %w[merchants loans].freeze
    YEARS = ("2019".."2025").to_a.freeze

    ATTRIBUTES = %i[screen metric group_by period order chart table totals rows].freeze
    attr_reader(*ATTRIBUTES)

    # @param judgment [RubyLLM::Judgment, #[]] the answers to Triage's questions
    # @return [Plan, nil] nil when the question is the analyst's
    def self.from(judgment)
      plan = new(judgment)
      plan if plan.screen
    end

    def initialize(judgment)
      @judgment = judgment
      return unless choice("intent") == "show" && confidence("intent") >= LIKELY

      @metric = sure("metric")
      @group_by = sure("group_by")
      @order = sure("loan_order").presence_in(%w[largest highest_rate risky newest]) || "largest"
      screen = decided_screen
      return unless screen && whole_bank?(screen)

      @period = sure("period")
      # The newest loans are the last year's whatever year the model heard.
      @period = "all" if screen == "loans" && @order == "newest"
      return unless @period == "all" || YEARS.include?(@period) # another span, or one the model was not sure of

      @period = nil if @period == "all"
      @chart = choice("chart")
      @table = likely?("table")
      @totals = likely?("totals")
      @rows = choice("rows").to_i.nonzero?
      @screen = screen
    end

    # @return [Hash] the plan as plain values, nil ones left out
    def to_h
      ATTRIBUTES.to_h { |name| [ name, public_send(name) ] }.compact
    end

    private

    # The screen the model was sure of. A sure measure with a sure split
    # other than by merchant is a breakdown wherever it was filed:
    # "merchant cities by volume" is half a breakdown and half merchants to
    # the model, and the same screen either way. A breakdown without both
    # is no screen.
    def decided_screen
      name = sure("screen")
      name = "breakdown" if split? && (name == "merchants" || likelihood("screen", "breakdown", "merchants") >= SURE)
      return name.presence_in(SCREENS) unless name == "breakdown"

      name if measured?(metric) && measured?(group_by)
    end

    def split?
      measured?(metric) && measured?(group_by) && group_by != "merchant"
    end

    def measured?(answer)
      answer.present? && answer != "none"
    end

    # The prepared screens show the whole bank, so a question that names a
    # filter is not theirs. Beyond that a split must be sure it covers
    # everything; a ranked list shows the first rows of everything, which
    # reads as a part of it as easily ("the riskiest large loans"), so a
    # list is only turned away by a part the model was sure of.
    def whole_bank?(screen)
      return false if @judgment["filter"].probability.to_f >= FILTERED
      return sure("scope") == "everything" unless RANKED.include?(screen)

      choice("scope") == "everything" || confidence("scope") < SURE
    end

    def choice(name)
      @judgment[name]&.choice&.to_s
    end

    def confidence(name)
      @judgment[name]&.confidence.to_f
    end

    # The choice, when the model was sure of it.
    def sure(name)
      answer = @judgment[name]
      answer.choice.to_s if answer && answer.confidence.to_f >= SURE
    end

    # The probability the model gave these choices together.
    def likelihood(name, *choices)
      probabilities = @judgment[name]&.probabilities.to_h.transform_keys(&:to_s)
      choices.sum { |choice| probabilities[choice].to_f }
    end

    def likely?(name)
      @judgment[name].probability.to_f >= LIKELY
    end
  end
end
