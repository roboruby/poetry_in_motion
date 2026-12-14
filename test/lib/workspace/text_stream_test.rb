require "test_helper"

class Workspace::TextStreamTest < ActiveSupport::TestCase
  # A chunk of streamed text, as RubyLLM hands it over.
  Chunk = Struct.new(:content, :tool_calls)

  # A streamer that records the frames and broadcasts nothing.
  class Quiet
    attr_reader :frames

    def initialize = @frames = []
    def status(*) = nil
    def replace_row(message, version:, streamed:) = @frames << [ message.id, version, streamed ]
  end

  setup do
    @chat = Analyst.start
    @chat.messages.create!(role: "assistant", content: "")
    @stream = Workspace::TextStream.new(@chat, Quiet.new)
  end

  # What RubyLLM leaves when a stop cuts a reply short: the text the stream
  # had shown, on a reply marked cancelled.
  def cancelled_reply(text)
    @chat.messages.create!(role: "assistant", content: text, finish_reason: "cancelled")
  end

  test "a stopped reply is stored with what it left open closed" do
    reply = cancelled_reply("Concentration is the **real kil")

    assert_no_difference("Message.count") { assert_equal reply, @stream.keep_partial }
    assert_equal "Concentration is the **real kil**", reply.reload.content
  end

  test "a stopped reply cut inside a link keeps the label" do
    cancelled_reply("See [the risk policy](https://example.com/ris")

    assert_equal "See the risk policy", @stream.keep_partial.content
  end

  test "a stop before any text keeps nothing" do
    assert_no_difference("Message.count") { assert_nil @stream.keep_partial }
  end

  test "a reply that finished is not taken for a stopped one" do
    finished = @chat.messages.create!(role: "assistant", content: "Done **already", finish_reason: "stop")

    assert_nil @stream.keep_partial
    assert_equal "Done **already", finished.reload.content
  end

  test "a stopped reply from the turn before is left alone" do
    earlier = cancelled_reply("Cut **short")
    @chat.messages.create!(role: "user", content: "And the loans?")

    assert_nil @stream.keep_partial
    assert_equal "Cut **short", earlier.reload.content
  end
end
