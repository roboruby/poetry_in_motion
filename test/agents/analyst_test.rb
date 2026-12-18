require "test_helper"

# The request options that decide whether a large screen arrives whole. The
# model's thinking is counted against the reply's output limit: with 16,000
# tokens and thinking left to the model, a screen it worked out row by row
# spent 15,000 of them thinking and its tool call was cut off before the
# JSON closed.
class AnalystTest < ActiveSupport::TestCase
  setup do
    @analyst = Analyst.find(Analyst.start.id).to_llm
  end

  test "a reply has room for a large screen beside the thinking" do
    assert_equal 32_000, @analyst.max_output_tokens
  end

  test "the analyst is asked to think lightly" do
    assert_equal({ effort: :low }, @analyst.thinking)
  end

  test "the analyst and the decision model use the adapter that keeps connections open" do
    assert_equal KeptOpenAdapter, RubyLLM.config.faraday_adapter
    assert_equal KeptOpenAdapter, Workspace::FastLane.quick.config.faraday_adapter
  end

  # Half a minute passes between two requests, longer than the five seconds
  # the adapter keeps an idle connection for when it is left alone.
  test "a connection outlives the pause between two questions" do
    server = TCPServer.new("127.0.0.1", 0)
    opened = 0
    listener = Thread.new do
      loop do
        client = server.accept
        opened += 1
        Thread.new(client) do |socket|
          while socket.gets
            nil while (line = socket.gets) && line != "\r\n"
            socket.write("HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: keep-alive\r\n\r\nok")
          end
        rescue IOError, SystemCallError
          nil
        end
      end
    end
    connection = Faraday.new("http://127.0.0.1:#{server.addr[1]}") { |faraday| faraday.adapter RubyLLM.config.faraday_adapter }

    assert_equal "ok", connection.get("/").body
    travel 30.seconds
    assert_equal "ok", connection.get("/").body
    assert_equal 1, opened
  ensure
    listener&.kill
    connection&.close
    server&.close
  end
end
