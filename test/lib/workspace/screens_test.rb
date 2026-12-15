require "test_helper"

# The prepared screens: which tools each asks, and what it assembles from
# their answers for the layout the plan carries. The answers here are made
# up in the tools' shapes; FastLaneTest puts every screen up through the
# real tools and the composer.
class Workspace::ScreensTest < ActiveSupport::TestCase
  def screen(**answers)
    Workspace::Screen.for(Workspace::Plan.from(judgment(**answers)))
  end

  def groups(count)
    { "groups" => count, "rows" => Array.new(count) { |index| { "key" => "Group #{index + 1}", "value" => 100.0 * (count - index) } } }
  end

  def merchants(count)
    { "rows" => Array.new(count) do |index|
      { "name" => "Merchant #{index + 1}", "city" => "London", "transactions" => 50 - index, "volume" => 1_000_000.0 - index }
    end }
  end

  def loans(count)
    { "summary" => { "count" => 30_000, "total" => 4_513_099_925.0, "average" => 150_437.0, "average_rate" => 8.54 },
      "rows" => Array.new(count) do |index|
        { "id" => "L#{index}", "customer" => "Ada", "credit_score" => 700, "amount" => 299_000.0, "interest_rate" => 15.0, "started" => "2024-01-01" }
      end }
  end

  def kinds(surface)
    surface[:components].map { |component| component["component"] }
  end

  def find(surface, id)
    surface[:components].find { |component| component["id"] == id }
  end

  test "a value for a Stat is short" do
    assert_equal "$7.49B", Workspace::Blocks.compact(7_494_138_743, "currency")
    assert_equal "$713.34M", Workspace::Blocks.compact(713_340_000, "currency")
    assert_equal "$250K", Workspace::Blocks.compact(250_000, "currency")
    assert_equal "$150.4K", Workspace::Blocks.compact(150_437, "currency")
    assert_equal "$512.40", Workspace::Blocks.compact(512.4, "currency")
    assert_equal "8.54%", Workspace::Blocks.compact(8.5412, "percent")
    assert_equal "50,000", Workspace::Blocks.compact(50_000, "integer")
    assert_equal "575.1", Workspace::Blocks.compact(575.1, "number")
  end

  test "a breakdown asks for its measure and split, over the year when one was named" do
    by_band = screen(screen: "breakdown", metric: "loan_exposure", group_by: "credit_band")
    assert_equal [ [ "aggregate", { metric: "loan_exposure", group_by: "credit_band", limit: 12 } ] ], by_band.calls

    by_month = screen(screen: "breakdown", metric: "transaction_volume", group_by: "month", period: "2025")
    assert_equal [ [ "aggregate", { metric: "transaction_volume", group_by: "month", limit: 12, from: "2025-01-01", to: "2025-12-31" } ] ],
                 by_month.calls
    assert_equal 100, screen(screen: "breakdown", metric: "transaction_volume", group_by: "month").calls.dig(0, 1, :limit),
                 "every month of the data"
    assert_equal 10, screen(screen: "breakdown", metric: "customer_count", group_by: "customer_city").calls.dig(0, 1, :limit)
    assert_equal 5, screen(screen: "breakdown", metric: "customer_count", group_by: "customer_city", rows: "5").calls.dig(0, 1, :limit)
  end

  test "a breakdown is totals, a chart and a table, bound to the tool's rows" do
    surface = screen(screen: "breakdown", metric: "loan_exposure", group_by: "credit_band").surface("aggregate" => groups(5))

    assert_equal "loan-exposure-by-credit-band", surface[:surface_id]
    assert_equal "Loan exposure by credit band", surface[:title]
    assert_equal({ "rows" => { "fromTool" => "aggregate", "key" => "rows" } }, surface[:data])
    assert_equal %w[totals chart-card table-card], find(surface, "root")["children"]
    assert_equal [ "Total", "Highest", "Lowest" ], surface[:components].select { |c| c["component"] == "Stat" }.map { |c| c["label"] }
    assert_equal "$1,500.00", find(surface, "stat-1")["value"]
    assert_equal "bar", find(surface, "chart")["kind"]
    assert_equal [ { "key" => "value", "label" => "Loan exposure" } ], find(surface, "chart")["series"]
    assert_equal "currency", find(surface, "table")["columns"].last["format"]
  end

  test "a measure over time is drawn as the chart that was chosen" do
    over_time = { screen: "breakdown", metric: "transaction_volume", group_by: "month", period: "2025" }
    assert_equal "area", find(screen(**over_time, chart: "area").surface("aggregate" => groups(12)), "chart")["kind"]
    assert_equal "line", find(screen(**over_time, chart: "line").surface("aggregate" => groups(12)), "chart")["kind"]
    assert_equal "Transaction volume by month, 2025", screen(**over_time).surface("aggregate" => groups(12))[:title]
  end

  test "a donut stands beside its table, and one with too many slices is bars" do
    split = { screen: "breakdown", metric: "account_balance", group_by: "account_type", chart: "donut" }
    donut = screen(**split).surface("aggregate" => groups(3))
    assert_equal "donut", find(donut, "chart")["kind"]
    assert_equal %w[key value], find(donut, "chart").values_at("nameKey", "valueKey")
    assert_equal %w[totals row-2], find(donut, "root")["children"]
    assert_equal %w[chart-card table-card], find(donut, "row-2")["children"]

    pie = screen(**split, chart: "pie").surface("aggregate" => groups(3))
    assert_equal [ "pie", "key", "value" ], find(pie, "chart").values_at("kind", "nameKey", "valueKey"), "a pie when a pie was asked for"
    assert_equal %w[chart-card table-card], find(pie, "row-2")["children"]

    alone = screen(**split, table: 0.1).surface("aggregate" => groups(3))
    assert_equal %w[totals chart-card], find(alone, "root")["children"]

    many = screen(**split, group_by: "customer_city", metric: "customer_count").surface("aggregate" => groups(10))
    assert_equal [ "bar", true ], find(many, "chart").values_at("kind", "horizontal"), "ten slices are ten bars, lying down"
  end

  test "a breakdown's totals claim no more than its rows carry" do
    shown = screen(screen: "breakdown", metric: "customer_count", group_by: "customer_city").surface("aggregate" => groups(10).merge("groups" => 25_112))
    assert_equal [ "Top 10 together", "Highest", "Lowest shown" ], shown[:components].select { |c| c["component"] == "Stat" }.map { |c| c["label"] }
    assert_equal "of 25,112 cities", find(shown, "stat-1")["description"]

    averages = screen(screen: "breakdown", metric: "average_balance", group_by: "account_type").surface("aggregate" => groups(3))
    assert_equal %w[Highest Lowest], averages[:components].select { |c| c["component"] == "Stat" }.map { |c| c["label"] },
                 "averages are not added up"
  end

  test "with the chart and the table both turned away the table stays" do
    surface = screen(screen: "breakdown", metric: "loan_exposure", group_by: "credit_band", chart: "none", table: 0.1, totals: 0.1)
              .surface("aggregate" => groups(5))
    assert_equal %w[table-card], find(surface, "root")["children"]
  end

  test "merchants are ranked by money, or by transactions when those were asked for" do
    by_money = screen
    assert_equal [ [ "merchants", { order: "volume", limit: 10 } ] ], by_money.calls
    surface = by_money.surface("merchants" => merchants(10))
    assert_equal "top-merchants", surface[:surface_id]
    assert_equal [ "bar", true, "name" ], find(surface, "chart").values_at("kind", "horizontal", "x")
    assert_equal [ { "key" => "volume", "label" => "Volume" } ], find(surface, "chart")["series"]
    assert_equal [ "Top merchant", "Number 10", "Top 10 together" ], surface[:components].select { |c| c["component"] == "Stat" }.map { |c| c["label"] }

    by_count = screen(metric: "transaction_count", period: "2024", rows: "5")
    assert_equal [ [ "merchants", { order: "count", limit: 5, from: "2024-01-01", to: "2024-12-31" } ] ], by_count.calls
    counted = by_count.surface("merchants" => merchants(5))
    assert_equal "top-merchants-by-count-2024", counted[:surface_id]
    assert_equal "Top merchants by transactions, 2024", counted[:title]
    assert_equal "transactions", find(counted, "chart").dig("series", 0, "key")
  end

  test "a few merchants can be a donut" do
    donut = screen(chart: "donut", rows: "5", table: 0.1).surface("merchants" => merchants(5))
    assert_equal [ "donut", "name", "volume" ], find(donut, "chart").values_at("kind", "nameKey", "valueKey")
    assert_equal "bar", find(screen(chart: "donut", rows: "15").surface("merchants" => merchants(15)), "chart")["kind"]
  end

  test "a merchants table beside a round chart keeps the name and the measure" do
    keys = ->(surface) { find(surface, "table")["columns"].map { |column| column["key"] } }
    assert_equal %w[name city transactions volume], keys.(screen(rows: "5", table: 0.9).surface("merchants" => merchants(5)))
    assert_equal %w[name volume], keys.(screen(chart: "donut", rows: "5", table: 0.9).surface("merchants" => merchants(5)))
    assert_equal %w[name transactions],
                 keys.(screen(chart: "pie", metric: "transaction_count", rows: "5", table: 0.9).surface("merchants" => merchants(5)))
    assert_equal %w[name city transactions volume],
                 keys.(screen(chart: "donut", rows: "15", table: 0.9).surface("merchants" => merchants(15)))
  end

  test "loans come in the order asked for, the riskiest being large loans at the highest rates" do
    assert_equal [ [ "loans", { order: "largest", limit: 25 } ] ], screen(screen: "loans").calls
    assert_equal [ [ "loans", { order: "highest_rate", min_amount: 250_000, limit: 25 } ] ], screen(screen: "loans", loan_order: "risky").calls
    assert_equal [ [ "loans", { order: "newest", limit: 50 } ] ], screen(screen: "loans", loan_order: "newest", rows: "50").calls

    risky = screen(screen: "loans", loan_order: "risky", chart: "none").surface("loans" => loans(25))
    assert_equal [ "loans-risky", "Riskiest large loans" ], risky.values_at(:surface_id, :title)
    assert_equal %w[totals table-card], find(risky, "root")["children"]
    assert_equal [ "30,000", "$4.51B", "$150.4K", "8.54%" ], risky[:components].select { |c| c["component"] == "Stat" }.map { |c| c["value"] }
    assert_equal "of $250K or more", find(risky, "stat-1")["description"]
    assert_equal "25 riskiest large loans", find(risky, "table")["caption"]
    assert_equal "percent", find(risky, "table")["columns"].find { |column| column["key"] == "interest_rate" }["format"]

    charted = screen(screen: "loans", loan_order: "highest_rate", chart: "bar", totals: 0.1).surface("loans" => loans(5))
    assert_equal %w[chart-card table-card], find(charted, "root")["children"]
    assert_equal "interest_rate", find(charted, "chart").dig("series", 0, "key")
  end

  test "the overview is totals, two charts side by side and the accounts" do
    bank = { "customers" => { "count" => 50_000, "average_credit_score" => 575.1 },
             "accounts" => { "count" => 75_000, "total_balance" => 7_494_138_743.0 },
             "loans" => { "count" => 30_000, "exposure" => 4_513_099_925.0, "average_rate" => 8.54 },
             "transactions" => { "count" => 1_000_000, "volume" => 5_000_000_000.0 } }
    overview = screen(screen: "overview", chart: "none")
    assert_equal [ [ "bank_overview", {} ] ], overview.calls

    surface = overview.surface("bank_overview" => bank)
    assert_equal %w[totals row-2 accounts-card], find(surface, "root")["children"]
    assert_equal %w[volume-card bands-card], find(surface, "row-2")["children"]
    assert_equal [ "50,000", "$7.49B", "$4.51B", "$5.00B" ], surface[:components].select { |c| c["component"] == "Stat" }.map { |c| c["value"] }
    assert_equal({ "monthly" => { "fromTool" => "bank_overview", "key" => "monthly_volume_2025" },
                   "bands" => { "fromTool" => "bank_overview", "key" => "credit_bands" },
                   "accounts" => { "fromTool" => "bank_overview", "key" => "accounts.by_type" } }, surface[:data])
    assert_equal %w[area bar], [ find(surface, "volume")["kind"], find(surface, "bands")["kind"] ]

    bare = screen(screen: "overview", table: 0.1, totals: 0.1).surface("bank_overview" => bank)
    assert_equal %w[totals row-2], find(bare, "root")["children"], "an overview without its table keeps its totals"
  end
end
