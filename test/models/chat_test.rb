require "test_helper"

class ChatTest < ActiveSupport::TestCase
  test "a new workspace binds the analyst model without a registry lookup" do
    chat = Analyst.start
    assert_equal Analyst::MODEL, chat.model_id
    assert_equal "openrouter", chat.provider
    assert_equal "New workspace", chat.display_title
  end

  test "surfaces replay from the event log in creation order" do
    chat = Analyst.start
    compose_filter_surface(chat)
    Workspace::Composer.new(chat).render(surface_id: "second", title: "Second",
                                         components: [ { "id" => "root", "component" => "Text", "text" => "hi" } ])
    assert_equal %w[customer-filter second], chat.surface_ids
    assert_equal [ "Filter customers", "Second" ], chat.tiles.map(&:heading)
    assert_equal "", chat.surface_session.surface("customer-filter").data["city"]
  end

  test "the surface counts agree with the replay, without one" do
    busy = Analyst.start
    compose_filter_surface(busy)
    composer = Workspace::Composer.new(busy)
    text = [ { "id" => "root", "component" => "Text", "text" => "hi" } ]
    composer.render(surface_id: "second", title: "Second", components: text)
    composer.render(surface_id: "second", title: "Second again", components: text)
    composer.render(surface_id: "third", title: "Third", components: text)
    composer.remove("third")
    empty = Analyst.start

    counts = Chat.surface_counts([ busy, empty ])
    assert_equal busy.surface_ids.size, counts[busy.id]
    assert_equal 2, counts[busy.id]
    assert_equal 0, counts[empty.id]
  end

  test "deleting a chat removes its events" do
    chat = Analyst.start
    compose_filter_surface(chat)
    assert_difference("UiEvent.count", -1) { chat.destroy! }
  end
  test "the composer's status follows the turn" do
    chat = Analyst.start
    assert_equal :idle, chat.composer_status

    # RubyLLM records a stop only for a run, or for a message waiting for one.
    chat.add_message(role: :user, content: "Top merchants?")
    chat.begin_turn!
    assert_predicate chat, :responding?
    assert_equal :running, chat.composer_status

    chat.cancel
    assert_equal :stopping, chat.composer_status

    chat.end_turn!
    assert_equal :idle, chat.composer_status
  end

  test "the turn is claimed by one caller at a time" do
    chat = Analyst.start
    chat.update_columns(cancelled: true)
    other_tab = Chat.find(chat.id)

    assert chat.claim_turn
    assert_predicate chat, :responding?
    assert_not chat.cancelled, "a stop left over from the turn before is cleared"
    assert_not other_tab.claim_turn, "it read the chat before the turn began, as a second request would"
    assert_not chat.claim_turn

    chat.end_turn!
    assert other_tab.claim_turn
  end

  test "a turn that never reported back can be claimed after the ceiling" do
    chat = Analyst.start
    chat.update_columns(responding_since: (Chat::TURN_CEILING + 1.minute).ago)

    assert chat.claim_turn
    assert_operator chat.responding_since, :>, 1.minute.ago
  end

  test "a turn that never reported back stops counting after the ceiling" do
    chat = Analyst.start
    chat.update_columns(responding_since: (Chat::TURN_CEILING + 1.minute).ago)

    assert_not_predicate chat, :responding?
    assert_equal :idle, chat.composer_status
  end
end
