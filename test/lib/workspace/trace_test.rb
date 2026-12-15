require "test_helper"

class Workspace::TraceTest < ActiveSupport::TestCase
  setup do
    @chat = Analyst.start
    @chat.add_message(role: :user, content: "Top merchants?")
  end

  def call(id, name, arguments = {})
    @chat.transaction do
      @chat.add_message(role: :assistant, content: "", tool_calls: [ RubyLLM::ToolCall.new(id: id, name: name, arguments: arguments) ])
    end
  end

  def answer(id, payload)
    @chat.add_message(role: :tool, content: payload.is_a?(String) ? payload : payload.to_json, tool_call_id: id)
  end

  def states(live: false)
    messages = @chat.messages.reload.order(:id).includes(:ruby_llm_tool_calls, :ruby_llm_parent_tool_call).to_a
    Workspace::Trace.assign(messages, live: live).filter_map(&:trace).flat_map(&:steps).map { |step| [ step.name, step.state ] }
  end

  test "a step is done, failed, working or stopped by what its call got back" do
    call("a", "merchants")
    answer("a", returned: 2, rows: [])
    call("b", "aggregate")
    answer("b", error: "unknown metric")
    call("c", "render_surface")
    answer("c", ok: false, errors: [ "no root" ])
    call("d", "loans")

    assert_equal [ [ "merchants", :done ], [ "aggregate", :failed ], [ "render_surface", :failed ], [ "loans", :running ] ], states(live: true)
    assert_equal :stopped, states(live: false).last.last, "a call with no answer in a turn that is over was stopped"
  end

  test "each turn has a trace of its own, on its first message that called a tool" do
    first = call("a", "merchants")
    answer("a", returned: 2, rows: [])
    later = call("b", "loans")
    @chat.add_message(role: :assistant, content: "Done.")
    @chat.add_message(role: :user, content: "And the branches?")
    second = call("c", "branches")

    assert_equal %w[merchants loans], Message.find(first.id).trace.steps.map(&:name)
    assert_nil Message.find(later.id).trace
    assert_equal %w[branches], Message.find(second.id).trace.steps.map(&:name)
    assert_equal first, Workspace::Trace.anchor_of(later)
    assert_predicate Message.find(later.id), :silent?
    assert_not_predicate Message.find(first.id), :silent?
  end

  test "a turn the fast lane opened carries what was decided" do
    opened = call("a", "merchants")
    opened.update_columns(decision: { "screen" => "merchants", "ms" => 104 })
    answer("a", returned: 2, rows: [])
    call("b", "render_surface")
    answer("b", ok: true)
    @chat.add_message(role: :user, content: "And loans?")
    call("c", "loans")

    first, second = Workspace::Trace.assign(@chat.messages.reload.order(:id).to_a).filter_map(&:trace)
    assert_equal({ "screen" => "merchants", "ms" => 104 }, first.decision)
    assert_equal %w[merchants render_surface], first.steps.map(&:name)
    assert_nil second.decision, "the analyst's own turn has none"
  end

  test "a result that is not the JSON a tool here writes is shown as it reads" do
    call("a", "merchants")
    answer("a", "The call did not finish.")
    step = Message.find(@chat.messages.reload.order(:id).second.id).trace.steps.sole

    assert_equal :done, step.state
    assert_nil step.answer
    assert_equal "The call did not finish.", step.result.content
  end

  test "a row that carries a turn's ending is drawn even when it is only a step" do
    call("a", "merchants")
    result = answer("a", returned: 2, rows: [])

    assert_predicate Message.find(result.id), :silent?
    result.update!(note: "Stopped before the analyst answered")
    assert_not_predicate Message.find(result.id), :silent?
  end
end
