require "test_helper"

class ChatsControllerTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  test "the chat's header names the model that chat runs on" do
    chat = Chat.create!(model: "anthropic/claude-haiku-5.5", provider: Analyst::PROVIDER, assume_model_exists: true)

    get chat_path(chat)

    assert_select "#chat-title + [data-slot=badge]", text: "claude-haiku-5.5"
  end

  test "index lists workspaces in rows keyed by the record" do
    chat = Analyst.start(title: "Loans review")
    get root_path
    assert_response :success
    assert_select "tr#chat_#{chat.id} a", text: "Loans review"
  end

  test "create opens a workspace and asks the first question" do
    assert_enqueued_with(job: ChatResponseJob) do
      post chats_path, params: { prompt: "Overview please" }
    end
    chat = Chat.last
    assert_redirected_to chat
    assert_equal "Overview please", chat.messages.last.content
    assert_equal "Overview please", chat.display_title
    assert_predicate chat, :responding?, "the turn has begun, so the page draws Stop"
  end

  test "show draws Poetry's composer from the chat's state: Send while idle, Stop mid-turn" do
    chat = Analyst.start
    get chat_path(chat)
    assert_select "#chat[data-component=composer] form[action='#{chat_messages_path(chat)}'] textarea[name='message[content]']"
    assert_select "#chat-action:not([data-running]) button[type=submit][data-slot=composer-send]"
    assert_select "form#chat-stop[action='#{stop_chat_path(chat)}']"
    assert_select "#chat textarea[autofocus]", 1, "an empty conversation opens with the caret in the field"
    assert_select "button[data-slot=composer-prompt][data-poetry--core--composer-prompt-composer-value=chat]", 4
    assert_select "button[data-poetry--core--composer-prompt-text-value='Show me our riskiest large loans']"

    chat.begin_turn!
    get chat_path(chat)
    assert_select "#chat-action[data-running] button[form=chat-stop][data-slot=composer-stop]"
    assert_select "#chat-action [data-slot=composer-send]", count: 0
  end

  test "the chat is Poetry's chat block: a named panel, the transcript the server appends to, and a welcome that leaves" do
    chat = Analyst.start
    get chat_path(chat)

    assert_select "h1.sr-only", text: chat.display_title
    assert_select "section[aria-labelledby=chat-title] h2#chat-title", text: "Analyst"
    assert_select "section.group\\/chat #chat-thread-messages[role=log]", 1, "rows are appended here"
    assert_select "#chat-thread-messages [data-slot=message-scroller-item]", 0
    assert_select "section.group\\/chat h3", text: "What do you want to see?"
    welcome = css_select("section.group\\/chat h3").first.ancestors("div.absolute").first
    assert_includes welcome["class"], "group-has-data-[slot=message-scroller-item]/chat:hidden",
                    "the welcome lies over an empty transcript and leaves with the first row"
    assert_select welcome, "button[data-slot=composer-prompt]", 4

    chat.messages.create!(role: "user", content: "Top merchants?")
    get chat_path(chat)
    assert_select "#chat-thread-messages [data-slot=message-scroller-item]", 1
    assert_select "#chat textarea[autofocus]", 0
  end

  test "a stored turn shows its tool calls as one trace and none of them as a row of its own" do
    chat = Analyst.start
    chat.add_message(role: :user, content: "Top merchants?")
    chat.transaction do
      chat.add_message(role: :assistant, content: "", tool_calls: [ RubyLLM::ToolCall.new(id: "call_a", name: "merchants", arguments: { "limit" => 2 }) ])
    end
    chat.add_message(role: :tool, content: { returned: 2, rows: [] }.to_json, tool_call_id: "call_a")
    chat.transaction do
      chat.add_message(role: :assistant, content: "", tool_calls: [ RubyLLM::ToolCall.new(id: "call_b", name: "render_surface", arguments: { "title" => "Top merchants" }) ])
    end
    chat.add_message(role: :tool, content: { ok: false, errors: [ "unknown component Nope" ] }.to_json, tool_call_id: "call_b")
    chat.add_message(role: :assistant, content: "Two merchants lead.")

    get chat_path(chat)

    assert_response :success
    assert_select "[data-slot=trace]", 1
    assert_select "[data-slot=trace-line]", 2
    assert_select "[data-slot=trace-line]:not([data-status])", text: /Ranked merchants\s*2 rows/
    assert_select "[data-slot=trace-line][data-status=error]", text: /Composing a surface failed · Top merchants\s*unknown component Nope/
    assert_select "#chat-thread-messages div.hidden[id^=row-]", 3, "the two results and the second call draw nothing"
  end

  test "stop cancels a running turn and answers with the slot stopping" do
    chat = Analyst.start
    chat.add_message(role: :user, content: "Top merchants?")
    chat.begin_turn!
    post stop_chat_path(chat), as: :turbo_stream

    assert_response :success
    assert chat.reload.cancelled
    assert_equal :stopping, chat.composer_status
    assert_match(/turbo-stream action="vreplace" target="chat-action"/, response.body)
    assert_includes response.body, "data-stopping"
  end

  test "stop with nothing running cancels nothing and answers with Send" do
    chat = Analyst.start
    post stop_chat_path(chat), as: :turbo_stream

    assert_response :success
    assert_not chat.reload.cancelled, "a stale cancellation would cancel the next turn"
    assert_includes response.body, 'data-slot="composer-send"'
  end

test "show tells you to add the model key when the analyst is not configured" do
  require "minitest/mock"
  chat = Analyst.start
  Analyst.stub(:configured?, false) { get chat_path(chat) }
  assert_response :success
  assert_select "[data-slot=alert-title]", text: "No model key"
  assert_select "[data-slot=alert]", text: /Put OPENROUTER_API_KEY in \.env/
end

  test "show renders the hero state on an empty workspace and docks once surfaces exist" do
    chat = Analyst.start
    get chat_path(chat)
    assert_response :success
    assert_select "[data-state=hero]"
    assert_select "#surfaces"

    compose_filter_surface(chat)
    get chat_path(chat)
    assert_select "[data-state=docked]"
    assert_select "[data-surface-tile=customer-filter]"
    assert_select "button[name='a2ui[action]'][value=go]"
  end

  test "destroy removes the workspace" do
    chat = Analyst.start
    delete chat_path(chat)
    assert_redirected_to root_path
    assert_nil Chat.find_by(id: chat.id)
  end
  test "a reload shows how a turn ended, a reply's sources and its thumbs" do
    chat = Analyst.start
    chat.messages.create!(role: "user", content: "Top merchants?", note: "Stopped before the analyst answered")
    text = "Orders ship within two days."
    cited = chat.messages.create!(
      role: "assistant", content: text, finish_reason: "stop", feedback: "down",
      citations: [ { url: "https://example.com/fulfilment", title: "Fulfilment guide",
                     cited_text: "Orders ship within two working days.", start_index: 0, end_index: text.length } ]
    )
    failed = chat.messages.create!(role: "user", content: "And refunds?", note: "upstream down", failure: true)

    get chat_path(chat)

    assert_response :success
    assert_select "[data-slot=marker]", text: /Stopped before the analyst answered/
    assert_select "##{failed.dom_id_for_row}", text: /The analyst hit an error: upstream down/
    assert_select "##{cited.dom_id_for_row} [data-component=citation][href='https://example.com/fulfilment']", 1
    assert_select "##{cited.dom_id_for_row} [data-component=sources]", 1
    assert_select "##{dom_id(cited, :feedback)} button[aria-pressed=true][aria-label='Bad reply']", 1
    assert_select "##{cited.dom_id_for_row}[data-version='#{cited.settled_version}']", 1
  end
end
