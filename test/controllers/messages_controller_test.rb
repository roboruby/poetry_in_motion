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

  test "a streamed frame's row is marked as being written, and the stored row is not" do
    chat = Analyst.start
    message = chat.messages.create!(role: "assistant", content: "Two merchants lead the quarter.")
    row = lambda do |streamed|
      html = ApplicationController.render(partial: "messages/row", locals: { message: message, version: 3, streamed: streamed })
      Nokogiri::HTML5.fragment(html).at_css("##{message.dom_id_for_row}")
    end
    frame = row.call("Two merchants")
    stored = row.call(nil)

    assert frame.key?("data-streaming"), "the transcript reads this mark to speak for the reply"
    assert_equal "off", frame["aria-live"], "no frame is read to a screen reader"
    assert_equal "3", frame["data-version"]
    assert_not stored.key?("data-streaming")
    assert_nil stored["aria-live"]
    assert_includes stored.text, "Two merchants lead the quarter."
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
  test "a thumb on a reply is stored, redrawn from what was stored, and cleared by a second press" do
    chat = Analyst.start
    reply = chat.messages.create!(role: "assistant", content: "Two merchants are late.", finish_reason: "stop")

    patch chat_message_path(chat, reply), params: { feedback: "up" }, as: :turbo_stream

    assert_response :success
    assert_equal "up", reply.reload.feedback
    assert_select "turbo-stream[action=replace][target='#{dom_id(reply, :feedback)}']", 1
    assert_select "template button[aria-pressed=true][aria-label='Good reply']", 1
    assert_select "template button[aria-pressed=false][aria-label='Bad reply']", 1

    patch chat_message_path(chat, reply), params: { feedback: "" }, as: :turbo_stream

    assert_nil reply.reload.feedback

    patch chat_message_path(chat, reply), params: { feedback: "sideways" }

    assert_redirected_to chat_path(chat)
    assert_nil reply.reload.feedback
  end

  test "a thumb is for a reply: the person's own message has none" do
    chat = Analyst.start
    asked = chat.messages.create!(role: "user", content: "Top merchants?")

    patch chat_message_path(chat, asked), params: { feedback: "up" }

    assert_response :not_found
  end
end
