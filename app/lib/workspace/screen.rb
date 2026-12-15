module Workspace
  # A prepared screen: the data tools it asks and, from their answers, the
  # surface it assembles out of Blocks. The plan says which screen and how
  # it is laid out (which chart, a table or not, totals or not, how many
  # rows); the screen says what each of those means for its own data.
  #
  # A screen is composed the way the analyst composes one: its figures come
  # from the data tools, its rows are references to their results, and it
  # goes up through render_surface. Adding a screen is a subclass here, an
  # option in Triage's screen question and a name in Plan::SCREENS.
  class Screen
    METRICS = {
      "transaction_count" => [ "Transactions", "integer" ], "transaction_volume" => [ "Transaction volume", "currency" ],
      "average_transaction" => [ "Average transaction", "currency" ], "account_count" => [ "Accounts", "integer" ],
      "account_balance" => [ "Account balance", "currency" ], "average_balance" => [ "Average balance", "currency" ],
      "customer_count" => [ "Customers", "integer" ], "average_credit_score" => [ "Average credit score", "number" ],
      "loan_count" => [ "Loans", "integer" ], "loan_exposure" => [ "Loan exposure", "currency" ],
      "average_loan" => [ "Average loan", "currency" ], "average_interest_rate" => [ "Average interest rate", "percent" ],
      "card_count" => [ "Cards", "integer" ]
    }.freeze
    # A donut or a pie with more slices than this is a bar chart.
    SLICES = 8
    ROUND = %w[donut pie].freeze

    attr_reader :plan

    # @param plan [Plan]
    # @return [Screen]
    def self.for(plan)
      Screens.const_get(plan.screen.camelize).new(plan)
    end

    def initialize(plan)
      @plan = plan
    end

    # The data tools to ask, in order.
    #
    # @return [Array<Array(String, Hash)>] each a tool's name and its arguments
    def calls
      raise NotImplementedError
    end

    # @param results [Hash{String => Hash}] each tool's parsed answer by its name
    # @return [Hash] surface_id:, title:, components:, data:
    def surface(results)
      raise NotImplementedError
    end

    private

    def compact(value, format) = Blocks.compact(value, format)

    def delimited(value) = ActiveSupport::NumberHelper.number_to_delimited(value)

    # The year the plan names, as the tools' date window.
    def window
      plan.period ? { from: "#{plan.period}-01-01", to: "#{plan.period}-12-31" } : {}
    end

    def in_period
      plan.period ? ", #{plan.period}" : ""
    end

    # The chart the plan asked for, held to what the rows can carry.
    def chart_kind(rows, default:)
      kind = plan.chart.presence_in(%w[area line bar donut pie]) || default
      round?(kind) && rows.size > SLICES ? "bar" : kind
    end

    # A donut or a pie is narrow: it stands beside its table, where any
    # other chart stands over it.
    def round?(kind)
      ROUND.include?(kind)
    end

    # A screen shows something: with the chart and the table both turned
    # away, the table stays.
    def table?
      plan.table || plan.chart == "none"
    end
  end
end
