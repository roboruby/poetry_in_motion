require "test_helper"

class MessagesControllerTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  def slot(body)
    Nokogiri::HTML5.fragment(body).at_css(%(turbo-stream[action="vreplace"][target="composer-action"] template))
  end

  test "a message persists at once, queues the analyst and answers with Stop" do
    chat = Analyst.start
    assert_enqueued_with(job: ChatResponseJob, args: [ chat.id ]) do
      post chat_messages_path(chat), params: { message: { content: "Top merchants?" } }, as: :turbo_stream
    end
    assert_response :success
    assert_equal "Top merchants?", chat.messages.last.content
    assert_equal "Top merchants?", chat.reload.title
    assert_predicate chat, :responding?

    action = slot(response.body).inner_html
    assert_includes action, 'id="composer-action"'
    assert_includes action, "data-running"
    assert_includes action, 'form="composer-stop"', "the Stop button names the Stop form"
    assert_match(/data-version="\d{13}"/, action, "the slot is stamped with the clock")
    assert_no_match(/turbo-stream action="replace" target="composer"/, response.body, "the form is never replaced")
  end

  test "blank messages queue nothing and leave the draft alone" do
    chat = Analyst.start
    assert_no_enqueued_jobs do
      post chat_messages_path(chat), params: { message: { content: "  " } }, as: :turbo_stream
    end
    assert_response :unprocessable_content
    assert_not_predicate chat.reload, :responding?
  end

  test "a message sent while the analyst answers is refused, and the answer is still Stop" do
    chat = Analyst.start
    chat.begin_turn!
    assert_no_enqueued_jobs do
      post chat_messages_path(chat), params: { message: { content: "And another thing" } }, as: :turbo_stream
    end
    assert_response :conflict
    assert_empty chat.messages
    assert_includes slot(response.body).inner_html, "data-running"
  end

  test "accepting a turn clears a cancellation left over from the one before" do
    chat = Analyst.start
    chat.update_columns(cancelled: true)
    post chat_messages_path(chat), params: { message: { content: "Next question" } }, as: :turbo_stream

    assert_not chat.reload.cancelled
    assert_equal :running, chat.composer_status
  end
end
