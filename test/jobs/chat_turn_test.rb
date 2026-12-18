require "test_helper"
require "ruby_llm/test_helper"
require "turbo/broadcastable/test_helper"

# Whole turns of ChatResponseJob through RubyLLM itself, with no network:
# RubyLLM's test helper scripts what the model answers, and everything
# after that is real: the conversation loop, the tools, the rows, the
# stream. ChatResponseJobTest replaces chat.complete, so it shows what the
# job does with RubyLLM's results; these show what RubyLLM does with the
# job, which is what an upgrade changes: how a stop is noticed, when the
# blank row a reply begins as is removed, how a tool's call reaches a tool.
class ChatTurnTest < ActiveJob::TestCase
  include RubyLLM::TestHelper
  include Turbo::Broadcastable::TestHelper

  setup do
    @chat = Analyst.start
    @chat.add_message(role: :user, content: "Which merchants take the most money?")
    @asked = @chat.messages.order(:id).last
    @chat.begin_turn!
  end

  # Runs the turn and returns what the chat's pages were sent. RubyLLM
  # looks for a stop at most once a second; a scripted reply is over
  # sooner, so the turn runs with that interval at zero.
  def run_turn
    stub_const(RubyLLM::ActiveRecord::ChatMethods, :CANCELLATION_POLL_INTERVAL, 0) do
      capture_turbo_stream_broadcasts(@chat) { ChatResponseJob.perform_now(@chat.id) }
    end
  end

  def replies
    @chat.messages.where(role: "assistant").order(:id)
  end

  test "a reply is stored whole, paragraph breaks included, and the turn ends" do
    stub_replies "Two merchants\n\nare **late**."
    streams = run_turn
    reply = replies.sole

    assert_equal "Two merchants\n\nare **late**.", reply.content
    assert_nil reply.note
    assert_not_predicate @chat.reload, :responding?
    assert streams.any? { |stream| stream["action"] == "vreplace" && stream.to_html.include?("<strong>late</strong>") }
  end

  test "a question a prepared screen answers has its screen before the model is asked, and the model is asked once" do
    Workspace::FastLane.enabled = true
    stub_replies "Babbage Books takes the most."
    streams = Triage.stub(:judge, judgment) { run_turn }
    html = streams.map(&:to_html).join

    assert_equal [ "top-merchants" ], @chat.reload.surface_ids
    assert_equal %w[user assistant tool assistant tool assistant], @chat.messages.order(:id).map(&:role)
    assert_equal %w[merchants render_surface], @chat.messages.order(:id).flat_map { |message| message.tool_calls.values.map(&:name) }
    assert_equal "Babbage Books takes the most.", replies.last.content
    assert_not_predicate @chat, :responding?
    assert streams.any? { |stream| stream["action"] == "append" && stream["target"] == "surfaces" }
    assert_includes html, "Chose a prepared screen · Merchants"
    assert_operator html.index("Deciding"), :<, html.index("Summing up"), "the status follows the lane, then the reply"
  end

  test "a question no screen answers is the analyst's, as with the lane off" do
    Workspace::FastLane.enabled = true
    stub_replies "February has 28 days."
    streams = Triage.stub(:judge, judgment(intent: "explain")) { run_turn }

    assert_equal %w[user assistant], @chat.messages.order(:id).map(&:role)
    assert_empty @chat.reload.surface_ids
    assert_includes streams.map(&:to_html).join, "Thinking"
  end

  test "a turn with tools runs them, puts the surface up and replies" do
    stub_replies tool_call(:merchants, limit: 2),
                 tool_call(:render_surface, surface_id: "top-merchants", title: "Top merchants",
                                            components: [ { "id" => "root", "component" => "Table", "rows" => { "@path" => "/rows" },
                                                            "columns" => [ { "key" => "name", "label" => "Merchant" } ] } ],
                                            data: { "rows" => { "fromTool" => "merchants", "key" => "rows" } }),
                 "The top two are on the workspace."
    streams = run_turn

    assert_equal [ "top-merchants" ], @chat.reload.surface_ids
    assert_equal 2, @chat.surface_session.surface("top-merchants").data["rows"].size, "the rows came from the tool's result"
    assert_equal "The top two are on the workspace.", replies.last.content
    assert_equal %w[merchants render_surface], @chat.messages.order(:id).flat_map { |message| message.tool_calls.values.map(&:name) }
    assert streams.any? { |stream| stream["action"] == "append" && stream["target"] == "surfaces" }
    assert_not_predicate @chat.reload, :responding?
  end

  test "a turn's tool calls are drawn as one trace, on the row of the first message that called one" do
    stub_replies tool_call(:merchants, limit: 2), tool_call(:loans, limit: 1), "Both are in."
    streams = run_turn
    anchor, second = @chat.messages.order(:id).select(&:tool_call?)
    drawn = streams.select { |stream| stream["action"] == "vreplace" && stream["target"] == anchor.dom_id_for_row }.map(&:to_html)

    assert_includes drawn.first, "Ranking merchants", "the step is drawn as working when its call lands"
    assert_includes drawn.first, %(data-status="running")
    trace = Nokogiri::HTML5.fragment(drawn.last).css("[data-slot=trace-line]").map { |line| line.text.squish }
    assert_equal [ "Ranked merchants2 rows", "Listed loans1 row" ], trace
    assert_not_includes drawn.last, "data-status"

    rest = streams.reverse.find { |stream| stream["action"] == "vreplace" && stream["target"] == second.dom_id_for_row }.to_html
    assert_no_match(/data-slot="trace"/, rest, "a later call of the turn joins the first one's trace")
    assert_match(/class="[^"]*\bhidden\b/, rest)
    assert_operator Nokogiri::HTML5.fragment(drawn.last).at_css("[data-version]")["data-version"].to_i, :>,
                    Nokogiri::HTML5.fragment(drawn.first).at_css("[data-version]")["data-version"].to_i
  end

  # The reply streams a word at a time with a pause between words, and
  # Stop is pressed from another thread while it does, as a person would.
  test "Stop keeps what was written, closed where it stopped, and the line is stored on it" do
    words = Array.new(40) { |index| "word#{index}" }.join(" ")
    stub_replies "**Ships #{words}** from Reno.", interval: 0.03
    # Pressed once the reply is on the page, however long the turn took to
    # begin: a fixed wait can end before the first word is written.
    presser = Thread.new do
      Timeout.timeout(10) { sleep 0.01 until capture_turbo_stream_broadcasts(@chat).any? { |stream| stream.to_html.include?("Ships") } }
      Chat.find(@chat.id).cancel
    end
    streams = run_turn
    presser.join
    kept = replies.sole

    assert kept.content.start_with?("**Ships"), kept.content
    assert kept.content.end_with?("**"), "the bold phrase the stop cut open is closed: #{kept.content}"
    assert_not_includes kept.content, "Reno"
    assert_equal "Stopped", kept.note
    assert_not kept.failure
    assert_nil @asked.reload.note
    assert_not_predicate @chat.reload, :responding?
    assert streams.any? { |stream| stream.to_html.include?("Stopped") }
    assert_operator kept.settled_version, :>=, Workspace::Streamer::SETTLED_VERSION
  end

  test "Stop before any text stores the line on the message that went unanswered" do
    stub_replies "never shown"
    Chat.find(@chat.id).cancel
    run_turn

    assert_empty replies
    assert_equal "Stopped before the analyst answered", @asked.reload.note
    assert_not_predicate @chat.reload, :responding?
  end

  test "a failure is stored as one, on the row the turn had reached, and leaves no blank reply" do
    stub_replies RuntimeError.new("a bug of our own")
    streams = run_turn

    assert_empty replies.where(content: [ nil, "" ]), "the blank row the reply began as is gone"
    noted = @chat.messages.where.not(note: nil).sole

    assert noted.failure
    assert_includes noted.note, "a bug of our own"
    assert_not_predicate @chat.reload, :responding?
    assert streams.any? { |stream| stream.to_html.include?("The analyst hit an error") }
  end

  test "a provider that fails once is asked again and the reply is stored" do
    stub_replies RubyLLM::ServerError.new("upstream down"), "Back again."
    run_turn

    assert_equal "Back again.", replies.sole.content
    assert_nil @chat.messages.where.not(note: nil).first
  end

  # A reply's sources are the model's to give, so this one is stored as
  # RubyLLM stores any message and the row is read from what the page is sent.
  test "a reply that cites its sources stores them and the row marks and lists them" do
    text = "Orders ship within two days."
    citation = { url: "https://example.com/fulfilment", title: "Fulfilment guide",
                 cited_text: "Orders ship within two working days of payment.", start_index: 0, end_index: text.length }
    streams = capture_turbo_stream_broadcasts(@chat) do
      @chat.add_message(role: :assistant, content: text, citations: [ citation ])
    end
    reply = replies.sole
    row = streams.sole.to_html

    assert_equal "https://example.com/fulfilment", reply.citations.sole.url
    assert_includes row, %(data-component="citation")
    assert_includes row, %(data-component="sources")
    assert_includes row, "Fulfilment guide"
  end

  test "a row changed after it settled outranks the render the page holds" do
    stub_replies "Done."
    run_turn
    reply = replies.sole
    settled = reply.settled_version
    travel 2.seconds do
      streams = capture_turbo_stream_broadcasts(@chat) { reply.update!(feedback: "up") }

      assert_operator reply.settled_version, :>, settled
      assert_includes streams.sole.to_html, %(data-version="#{reply.settled_version}")
    end
  end
end
