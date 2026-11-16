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

  test "a stopped reply is stored with what it left open closed" do
    @stream.push(Chunk.new("Concentration is the **real kil", nil))
    kept = @stream.keep_partial

    assert_equal "Concentration is the **real kil**", kept.content
    assert_equal "assistant", kept.role
  end

  test "a stopped reply cut inside a link keeps the label" do
    @stream.push(Chunk.new("See [the risk policy](https://example.com/ris", nil))

    assert_equal "See the risk policy", @stream.keep_partial.content
  end

  test "a stop before any text keeps nothing" do
    assert_no_difference("Message.count") { @stream.keep_partial }
  end
end
