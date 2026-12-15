require "test_helper"
require "turbo/broadcastable/test_helper"

# The fast lane with the decision scripted and everything after it real:
# the data tools over the fixtures, the composer, the rows it writes. What
# it must never do is leave half a turn behind: a question it does not
# take leaves the conversation as the analyst would find it anyway.
class Workspace::FastLaneTest < ActiveSupport::TestCase
  include Turbo::Broadcastable::TestHelper

  setup do
    Workspace::FastLane.enabled = true
    @chat = Analyst.start
  end

  # Asks the question and lets the lane take it. The decision is the
  # scripted judgment, or whatever the block given as `judge` does.
  def take(question = "Which merchants take the most money?", judge: nil, **answers)
    @chat.add_message(role: :user, content: question)
    judge ||= lambda do |input, **options|
      @judged = [ input, options ]
      judgment(**answers)
    end
    Triage.stub(:judge, judge) { Workspace::FastLane.new(Analyst.find(@chat.id)).take }
  end

  def messages
    @chat.messages.reload.order(:id).to_a
  end

  def calls
    messages.flat_map { |message| message.tool_calls.values.map(&:name) }
  end

  test "a question a screen answers has its screen, written as the analyst's own rounds" do
    assert take

    assert_equal %w[user assistant tool assistant tool], messages.map(&:role)
    assert_equal %w[merchants render_surface], calls
    assert_equal %w[merchants render_surface], messages.select(&:tool_result?).map { |message| message.parent_tool_call.name }
    assert_equal({ "order" => "volume", "limit" => 10 }, messages.second.tool_calls.values.sole.arguments)
    assert_equal [ "top-merchants" ], @chat.reload.surface_ids
    assert_equal Merchant.count, @chat.surface_session.surface("top-merchants").data["rows"].size, "the rows are the tool's own"
    assert_equal true, JSON.parse(messages.last.content)["ok"]
  end

  test "the decision model is asked the question alone, briefly and once" do
    take "Top merchants, please"

    assert_equal [ { question: "Top merchants, please" }, { context: Workspace::FastLane.quick } ], @judged
    assert_equal [ Workspace::FastLane::PATIENCE, 0 ], Workspace::FastLane.quick.config.then { |config| [ config.request_timeout, config.max_retries ] }
  end

  test "what was decided is kept on the turn's first message" do
    take rows: "5", chart: "donut"
    decision = messages.second.decision

    assert_equal "merchants", decision["screen"]
    assert_equal({ "screen" => "merchants", "metric" => "none", "group_by" => "none", "order" => "largest", "chart" => "donut",
                   "table" => true, "totals" => true, "rows" => 5 }, decision["plan"])
    assert_equal "typesafe/jev-test", decision["model"]
    assert_kind_of Integer, decision["ms"]
    assert_nil messages.fourth.decision
  end

  test "every prepared screen goes up through the tools and the composer" do
    { "overview" => { screen: "overview", chart: "none" },
      "account-balance-by-account-type" => { screen: "breakdown", metric: "account_balance", group_by: "account_type", chart: "donut" },
      "transaction-volume-by-month-2025" => { screen: "breakdown", metric: "transaction_volume", group_by: "month", period: "2025", chart: "line" },
      "top-merchants-by-count" => { screen: "merchants", metric: "transaction_count", rows: "5" },
      "loans-risky" => { screen: "loans", loan_order: "risky", chart: "none" },
      "loans-largest" => { screen: "loans", chart: "bar" } }.each do |surface_id, answers|
      @chat = Analyst.start
      assert take("Show it", **answers), "#{surface_id}: #{messages.last.content}"
      assert_equal [ surface_id ], @chat.reload.surface_ids
    end
  end

  test "the overview's three sets of rows are the tool's own, the nested one included" do
    assert take("Give me an overview of the bank", screen: "overview", chart: "none")
    data = @chat.reload.surface_session.surface("overview").data

    assert_equal Account.distinct.count(:account_type), data["accounts"].size
    assert_equal 5, data["bands"].size
    assert_kind_of Array, data["monthly"]
  end

  test "a question no screen answers is left for the analyst untouched" do
    assert_not take("Why did volume dip in February?", intent: "explain")
    assert_not take("Loans for customers in Arlington", screen: "loans", filter: 0.92)

    assert_equal %w[user user], messages.map(&:role)
    assert_empty @chat.reload.surface_ids
  end

  test "a decision model that fails or is slow gives way to the analyst" do
    [ RubyLLM::ServerError.new("upstream down"), Faraday::TimeoutError.new("timed out"), Faraday::ConnectionFailed.new("refused") ].each do |error|
      assert_not take(judge: ->(*, **) { raise error })
    end

    assert_equal %w[user user user], messages.map(&:role)
  end

  test "a tool that will not answer leaves nothing behind" do
    assert_not take(screen: "breakdown", metric: "profit", group_by: "credit_band")

    assert_equal %w[user], messages.map(&:role)
  end

  test "a surface the composer turns away is in the conversation for the analyst to mend" do
    broken = Struct.new(:calls) do
      def surface(*) = { surface_id: "broken", title: "Broken", components: [ { "id" => "root", "component" => "Hologram" } ] }
    end.new([ [ "merchants", { limit: 1 } ] ])

    taken = Workspace::Screen.stub(:for, broken) { take }

    assert_not taken, "the analyst is not told a screen is up"
    assert_equal %w[user assistant tool assistant tool], messages.map(&:role)
    assert_match(/unknown/, JSON.parse(messages.last.content)["errors"].first)
    assert_empty @chat.reload.surface_ids
  end

  test "only a question is decided: not a click on a surface, and nothing when the lane is off" do
    never = ->(*, **) { flunk "the decision model was asked" }

    assert_not take("#{Message::ACTION_PREFIX} filter_customers {}", judge: never)

    Workspace::FastLane.enabled = false
    assert_not take(judge: never)
  end

  # The lane's steps land within a millisecond or two of each other, and a
  # page drops a render whose version it has already drawn.
  test "each step that lands redraws the trace with a later version, however fast they land" do
    streams = capture_turbo_stream_broadcasts(@chat) { take }
    renders = streams.select { |stream| stream["action"] == "vreplace" && stream["target"] == messages.second.dom_id_for_row }
    versions = renders.map { |stream| stream.to_html[/data-version="(\d+)"/, 1].to_i }

    assert_operator versions.size, :>=, 3, "the data's answer, the surface's call and the surface's answer"
    assert_equal versions.uniq.sort, versions
    assert_includes renders.last.to_html, "Composed a surface"
  end

  test "the status says a decision is being made" do
    streams = capture_turbo_stream_broadcasts(@chat) { take }

    assert streams.any? { |stream| stream["target"] == Workspace::Streamer::STATUS_TARGET && stream.to_html.include?("Deciding") }
  end
end
