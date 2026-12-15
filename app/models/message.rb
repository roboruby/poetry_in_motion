# A turn in the conversation. Every row is rendered by one partial
# (messages/_item) inside the chat's message scroller; rows are appended when
# they are created and morphed in place while the assistant streams.
class Message < ApplicationRecord
  acts_as_message

  # The prefix a surface action's user message carries, so the row renders
  # as an activity line and the agent knows the turn came from the UI.
  ACTION_PREFIX = "[ui action]".freeze

  after_create_commit :broadcast_appended
  after_update_commit :broadcast_settled
  after_destroy_commit :broadcast_removed

  scope :visible, -> { where.not(role: "system") }

  def dom_id_for_row
    "row-#{id}"
  end

  def user?
    role.to_s == "user"
  end

  def assistant?
    role.to_s == "assistant"
  end

  def tool_result?
    role.to_s == "tool"
  end

  def action?
    user? && content.to_s.start_with?(ACTION_PREFIX)
  end

  # An assistant row that has neither text nor tool calls nor a finish
  # reason yet: the agent is still working on it (or it failed and is about
  # to be destroyed).
  def pending?
    assistant? && content.blank? && finish_reason.nil? && !tool_call?
  end

  # The turn's steps as a trace, when this is the row that draws them (see
  # Workspace::Trace). A page sets it for every row at once; a single row
  # asks for its own.
  attr_writer :trace

  # @return [Workspace::Trace, nil]
  def trace
    return @trace if defined?(@trace)

    @trace = Workspace::Trace.for(self)
  end

  # A row that is only a step of its turn's trace: tool calls with no words
  # of their own, or a tool's result.
  def step?
    tool_result? || (assistant? && content.blank? && tool_call?)
  end

  # Whether the row has nothing of its own to draw.
  def silent?
    note.blank? && (pending? || (step? && trace.nil?))
  end

  # The version stamped on the row for the client's versioned replace: the
  # settled render always outranks any streamed frame.
  #
  # A stored row can change after it settled (a turn's ending is noted on
  # it, a thumb is pressed), and the client only takes a render that
  # outranks the one it holds, so the settled version grows with each
  # update: the row's age at its last change, in microseconds, since the
  # steps of a prepared screen land within a millisecond of each other.
  def settled_version
    changed = updated_at && created_at ? ((updated_at - created_at) * 1_000_000).round : 0
    Workspace::Streamer::SETTLED_VERSION + [ changed, 0 ].max
  end

  private

  def broadcast_appended
    return if role.to_s == "system"

    forget_trace
    Workspace::Streamer.new(chat).append_row(self)
    refresh_trace
  end

  def broadcast_settled
    return if role.to_s == "system"

    forget_trace
    Workspace::Streamer.new(chat).replace_row(self, version: settled_version)
    refresh_trace
  end

  # RubyLLM writes a reply into one record from its blank beginning to its
  # end, so the trace this record was drawn with a moment ago is not the
  # trace it has now.
  def forget_trace
    remove_instance_variable(:@trace) if defined?(@trace)
  end

  def broadcast_removed
    Workspace::Streamer.new(chat).remove_row(self)
    refresh_trace unless destroyed_by_association
  end

  # A step that lands, changes or goes is drawn on another row, the one
  # that carries its turn's trace. Touching that row sends its settled
  # render again, at a version that outranks the one the page holds.
  def refresh_trace
    return unless tool_result? || tool_call?

    anchor = Workspace::Trace.anchor_of(self)
    anchor.touch if anchor && anchor.id != id
  end
end
