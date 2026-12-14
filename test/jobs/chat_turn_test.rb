require "test_helper"
require "turbo/broadcastable/test_helper"

# Whole turns of ChatResponseJob through RubyLLM itself, with no network:
# a provider that answers from a script. ChatResponseJobTest replaces
# chat.complete, so it shows what the job does with RubyLLM's results;
# these show what RubyLLM does with the job, which is what an upgrade
# changes: how a stop is noticed, when the blank row a reply begins as is
# removed, what a provider is asked.
class ChatTurnTest < ActiveJob::TestCase
  include Turbo::Broadcastable::TestHelper

  # Each String is a chunk of the reply, a callable runs between two
  # chunks (the person pressing Stop), and an exception is the provider
  # failing. A provider answers through a protocol, the wire format it
  # speaks; this one has no wire, so its protocol answers from the script.
  # It overrides the one method a chat's request ends in; if a RubyLLM
  # upgrade changes it, this double is what to fix.
  class ScriptedProtocol < RubyLLM::Protocol
    def complete(_messages, **, &block)
      written = +""
      provider.class.script.each do |step|
        raise step if step.is_a?(Exception)
        next step.call unless step.is_a?(String)

        written << step
        block&.call(RubyLLM::Chunk.new(role: :assistant, content: step))
      end
      RubyLLM::Message.new(role: :assistant, content: written, citations: Array(provider.class.citations))
    end
  end

  class ScriptedProvider < RubyLLM::Provider
    class << self
      attr_accessor :script, :citations

      def configuration_requirements = []
      def local? = true
      def assume_models_exist? = true
    end

    protocol :scripted, ScriptedProtocol

    def api_base = "http://scripted.invalid"
  end
  RubyLLM::Provider.register :scripted, ScriptedProvider

  setup do
    # With no model stored, RubyLLM loads its whole catalog into the table
    # for each test, which takes a second each time.
    RubyLLM::ActiveRecord::Model.find_or_create_by!(model_id: "scripted-1", provider: "scripted") do |model|
      model.name = "Scripted"
    end
    @chat = Chat.create!(model: "scripted-1", provider: "scripted", assume_model_exists: true)
    @chat.add_message(role: :user, content: "Which merchants are late?")
    @asked = @chat.messages.order(:id).last
    @chat.begin_turn!
    ScriptedProvider.citations = nil
  end

  # Runs the turn and returns what the chat's pages were sent. RubyLLM
  # looks for a stop at most once a second; a scripted reply is over
  # sooner, so the turn runs with that interval at zero.
  def run_turn(*script)
    ScriptedProvider.script = script
    stub_const(RubyLLM::ActiveRecord::ChatMethods, :CANCELLATION_POLL_INTERVAL, 0) do
      capture_turbo_stream_broadcasts(@chat) { ChatResponseJob.perform_now(@chat.id) }
    end
  end

  def replies
    @chat.messages.where(role: "assistant").order(:id)
  end

  def press_stop
    -> { Chat.find(@chat.id).cancel }
  end

  test "a reply is stored whole, spaces and paragraph breaks included, and the turn ends" do
    streams = run_turn("Two", " ", "merchants", "\n\n", "are **late**.")
    reply = replies.sole

    assert_equal "Two merchants\n\nare **late**.", reply.content
    assert_nil reply.note
    assert_not_predicate @chat.reload, :responding?
    assert streams.any? { |stream| stream["action"] == "vreplace" && stream.to_html.include?("<strong>late</strong>") }
  end

  test "Stop keeps what was written, closed where it stopped, and the line is stored on it" do
    streams = run_turn("Ships **tomorr", press_stop, "ow** from Reno.")
    kept = replies.sole

    assert_equal "Ships **tomorr**", kept.content
    assert_equal "Stopped", kept.note
    assert_not kept.failure
    assert_nil @asked.reload.note
    assert_not_predicate @chat.reload, :responding?
    assert streams.any? { |stream| stream.to_html.include?("Stopped") }
    assert_operator kept.settled_version, :>=, Workspace::Streamer::SETTLED_VERSION
  end

  test "Stop before any text stores the line on the message that went unanswered" do
    run_turn(press_stop, "never shown")

    assert_empty replies
    assert_equal "Stopped before the analyst answered", @asked.reload.note
    assert_not_predicate @chat.reload, :responding?
  end

  test "a failure is stored as one, on the row the turn had reached, and leaves no blank reply" do
    streams = run_turn("Half a ", RuntimeError.new("a bug of our own"))

    assert_empty replies.where(content: [ nil, "" ]), "the blank row the reply began as is gone"
    noted = @chat.messages.where.not(note: nil).sole

    assert noted.failure
    assert_includes noted.note, "a bug of our own"
    assert_not_predicate @chat.reload, :responding?
    assert streams.any? { |stream| stream.to_html.include?("The analyst hit an error") }
  end

  test "a reply that cites its sources stores them and the row marks and lists them" do
    text = "Orders ship within two days."
    ScriptedProvider.citations = [ { url: "https://example.com/fulfilment", title: "Fulfilment guide",
                                     cited_text: "Orders ship within two working days of payment.",
                                     start_index: 0, end_index: text.length } ]
    streams = run_turn(text)
    reply = replies.sole
    row = streams.reverse.find { |stream| stream["action"] == "vreplace" && stream["target"] == reply.dom_id_for_row }.to_html

    assert_equal "https://example.com/fulfilment", reply.citations.sole.url
    assert_includes row, %(data-component="citation")
    assert_includes row, %(data-component="sources")
    assert_includes row, "Fulfilment guide"
  end

  test "a row changed after it settled outranks the render the page holds" do
    run_turn("Done.")
    reply = replies.sole
    settled = reply.settled_version
    travel 2.seconds do
      streams = capture_turbo_stream_broadcasts(@chat) { reply.update!(feedback: "up") }

      assert_operator reply.settled_version, :>, settled
      assert_includes streams.sole.to_html, %(data-version="#{reply.settled_version}")
    end
  end
end
