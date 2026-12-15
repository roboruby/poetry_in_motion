require "test_helper"

# What the decision model answered, read into a plan or turned away. The
# judgments are scripted (see #judgment in the test helper); how the real
# model answers real questions is `bin/rails triage:eval`.
class Workspace::PlanTest < ActiveSupport::TestCase
  def plan(**answers)
    Workspace::Plan.from(judgment(**answers))
  end

  test "a sure decision for a prepared screen is a plan" do
    assert_equal({ screen: "merchants", metric: "none", group_by: "none", order: "largest", chart: "bar", table: true, totals: true },
                 plan.to_h)
  end

  test "the question has to want to see figures, likelier than not" do
    assert_nil plan(intent: "explain")
    assert_nil plan(intent: [ "show", 0.45 ])
    assert plan(intent: [ "show", 0.55 ])
  end

  test "the screen has to be a prepared one the model was sure of" do
    assert_nil plan(screen: "customers")
    assert_nil plan(screen: "other")
    assert_nil plan(screen: [ "loans", 0.6 ])
    assert_equal "loans", plan(screen: [ "loans", 0.75 ]).screen
  end

  test "a breakdown needs a measure and a split the model was sure of" do
    assert_nil plan(screen: "breakdown")
    assert_nil plan(screen: "breakdown", metric: "loan_exposure")
    assert_nil plan(screen: "breakdown", metric: [ "loan_exposure", 0.5 ], group_by: "credit_band")
    assert_nil plan(screen: "breakdown", metric: "loan_exposure", group_by: [ "credit_band", 0.5 ])

    sure = plan(screen: "breakdown", metric: "loan_exposure", group_by: "credit_band")
    assert_equal %w[breakdown loan_exposure credit_band], [ sure.screen, sure.metric, sure.group_by ]
  end

  test "a split or an overview must be sure it covers the whole bank" do
    split = { screen: "breakdown", metric: "account_balance", group_by: "account_type" }
    assert plan(**split)
    assert_nil plan(**split, scope: "a_part")
    assert_nil plan(**split, scope: [ "everything", 0.6 ])
    assert_nil plan(screen: "overview", scope: "one_thing")
  end

  test "a question that names a filter is not a whole-bank screen's" do
    assert plan(filter: 0.2), "the riskiest large loans"
    assert_nil plan(filter: 0.52), "top merchants in London"
    assert_nil plan(screen: "loans", filter: 0.9)
    assert_nil plan(screen: "overview", filter: 0.5)
    assert_nil plan(screen: "breakdown", metric: "loan_exposure", group_by: "credit_band", filter: 0.94)
  end

  test "a ranked list is otherwise only turned away by a part the model was sure of" do
    assert plan(screen: "merchants", scope: [ "a_part", 0.6 ]), "the first rows of everything read as a part of it"
    assert plan(screen: "loans", loan_order: "risky", scope: [ "a_part", 0.3 ])
    assert_nil plan(screen: "merchants", scope: [ "a_part", 0.9 ])
    assert_nil plan(screen: "loans", scope: [ "one_thing", 0.8 ])
  end

  test "the period is the whole of the data or one year of it" do
    assert_nil plan.period
    assert_equal "2024", plan(period: "2024").period
    assert_nil plan(period: "other"), "a quarter or a range is the analyst's"
    assert_nil plan(period: [ "2024", 0.5 ]), "figures do not rest on a year the model guessed"
    assert_nil plan(period: "2031")
  end

  test "the newest loans are the newest whatever period was heard" do
    newest = plan(screen: "loans", loan_order: "newest", period: [ "2025", 0.4 ])
    assert_equal [ "loans", "newest", nil ], [ newest.screen, newest.order, newest.period ]
    assert_nil plan(screen: "loans", loan_order: "largest", period: [ "2025", 0.4 ])
  end

  test "an order the model was not sure of is the largest first" do
    assert_equal "risky", plan(screen: "loans", loan_order: "risky").order
    assert_equal "largest", plan(screen: "loans", loan_order: [ "risky", 0.4 ]).order
    assert_equal "largest", plan(screen: "loans", loan_order: "none").order
  end

  test "merchants split by something else is a breakdown" do
    cities = plan(screen: "merchants", metric: "transaction_volume", group_by: "merchant_city", rows: "5")
    assert_equal %w[breakdown transaction_volume merchant_city], [ cities.screen, cities.metric, cities.group_by ]
    assert_equal 5, cities.rows

    assert_equal "merchants", plan(screen: "merchants", metric: "transaction_volume", group_by: "merchant").screen
    assert_equal "merchants", plan(screen: "merchants", group_by: [ "merchant_city", 0.5 ]).screen, "an unsure split leaves the ranking"
    assert_equal "merchants", plan(screen: "merchants", group_by: "merchant_city").screen, "a split with no measure leaves the ranking"
  end

  test "a sure measure and split is a breakdown when the model was torn between that and merchants" do
    torn = { metric: "transaction_volume", group_by: "merchant_city" }
    assert_equal "breakdown", plan(**torn, screen: { merchants: 0.46, breakdown: 0.35, other: 0.19 }).screen
    assert_nil plan(**torn, screen: { merchants: 0.3, breakdown: 0.3, customers: 0.4 }), "the two together have to be sure"
    assert_nil plan(screen: { merchants: 0.46, breakdown: 0.35, other: 0.19 }), "and without the split there is nothing to go on"
    assert_nil plan(**torn, screen: { merchants: 0.46, breakdown: 0.35, other: 0.19 }, scope: [ "everything", 0.5 ]),
               "a breakdown must be sure it covers the whole bank"
  end

  test "the layout is taken as it comes" do
    laid_out = plan(chart: [ "donut", 0.4 ], table: 0.2, totals: 0.55, rows: "5")
    assert_equal [ "donut", false, true, 5 ], [ laid_out.chart, laid_out.table, laid_out.totals, laid_out.rows ]
    assert_nil plan(rows: "unsaid").rows
    assert_equal "none", plan(chart: "none").chart
  end
end
