# Runs one analyst turn: the user message is already persisted, so the job
# completes the conversation, streaming assistant text into its row and
# letting the tools stream surfaces onto the workspace as they run.
#
# A turn that dies on the provider's side (an error mid-stream, an overload,
# a tool call cut off before its JSON closed, which RubyLLM raises as a
# ToolCallParseError carrying the finish reason) is retried in place, with a
# note to the model when the cut came from its own output size.
#
# A question a prepared screen answers has its screen first (see
# Workspace::FastLane), and the analyst then only writes the reply.
#
# The composer follows the turn: every open tab draws Stop when the job
# starts and Send when it ends, however it ends. Stop (chat.cancel) raises
# RubyLLM::CancelledError here at the next chunk or before the next tool;
# what was written so far is kept and nothing is reported as an error.
class ChatResponseJob < ApplicationJob
  queue_as :default
  discard_on ActiveRecord::RecordNotFound

  # What the analyst is told when the fast lane has already put the screen
  # up: the calls in the conversation are not its own, and a model that
  # finds a screen it did not write tends to touch it up.
  SCREEN_IS_UP = "The screen for the last question is already on the workspace: the tool calls above fetched its figures and " \
                 "rendered it, and it looks as intended. Leave it as it is. Reply now, in one to three sentences, with the headline " \
                 "finding in the figures; call a tool only when the question asks for something the screen does not show.".freeze

  RETRIES = 2
  BACKOFF = [ 2, 6 ].freeze
  RETRYABLE = [ RubyLLM::ToolCallParseError, RubyLLM::ServerError, RubyLLM::ServiceUnavailableError,
                RubyLLM::OverloadedError, RubyLLM::RateLimitError ].freeze

  def perform(chat_id)
    # The agent loads the chat with its instructions, tools and request
    # options applied: they live in memory, so each job starts from them.
    chat = Analyst.find(chat_id)
    streamer = Workspace::Streamer.new(chat)
    stream = Workspace::TextStream.new(chat, streamer)

    streamer.composer_action
    chat.before_message { stream.begin_message }
    chat.after_message { stream.end_message }
    chat.before_tool_call { |tool_call| streamer.status(status_for(tool_call)) }
    chat.after_tool_result { streamer.status("Composing") }

    # The fast lane first: when the decision model places the question on
    # a prepared screen, the screen is up before the analyst is asked, and
    # the analyst answers from a conversation that already holds it.
    decided = Workspace::FastLane.new(chat, streamer).take
    chat.with_instructions(SCREEN_IS_UP, append: true, persist: false) if decided

    attempt = 0
    begin
      streamer.status(attempt.positive? ? "Retrying" : decided ? "Summing up" : "Thinking")
      reply = chat.complete { |chunk| stream.push(chunk) }
      # OpenRouter reports a provider failure mid-stream as the finish
      # reason of the last chunk; the stream ends cleanly, so nothing raised.
      raise RubyLLM::ServerError, "the provider failed mid-stream" if reply.respond_to?(:finish_reason) && reply.finish_reason == :error
    rescue *RETRYABLE => error
      Rails.logger.warn("ChatResponseJob #{chat_id}: attempt #{attempt + 1} #{error.class}: #{error.message}")
      discard_placeholder(chat)
      raise if attempt >= RETRIES

      chat.with_instructions(cut_off_note(error), append: true, persist: false) if error.is_a?(RubyLLM::ToolCallParseError)
      sleep(BACKOFF[attempt]) unless Rails.env.test?
      attempt += 1
      stream.end_message
      retry
    end
  rescue RubyLLM::CancelledError
    kept = stream&.keep_partial
    # The line is stored on the last row: the partial reply when there is
    # one, otherwise whatever the turn had reached.
    streamer&.note(kept ? "Stopped" : "Stopped before the analyst answered")
  rescue StandardError => error
    Rails.logger.error("ChatResponseJob #{chat_id}: #{error.class}: #{error.message}")
    discard_placeholder(chat)
    streamer&.error(describe(error))
  ensure
    streamer&.clear_status
    chat&.end_turn!
    streamer&.composer_action
  end

  private

  def status_for(tool_call)
    case tool_call.name.to_s
    when "render_surface", "update_surface", "remove_surface" then "Composing the workspace"
    else "Querying #{tool_call.name.to_s.humanize.downcase}"
    end
  end

  # RubyLLM removes its empty assistant row on provider errors; anything
  # else (a cut-off tool call, a failed finish) leaves it behind.
  def discard_placeholder(chat)
    last = chat&.messages&.reload&.last
    last.destroy if last&.assistant? && last.content.blank? && !last.tool_call?
  end

  # What the model hears before the retry: keep the surface small.
  def cut_off_note(error)
    "Your previous tool call was cut off before its JSON closed and never ran" \
    "#{" because the reply hit its output limit" if error.finish_reason == :max_tokens}. Send it again, smaller: " \
    "point data at tool results with { fromTool, key } instead of retyping rows, keep the component list short, " \
    "and split a large screen into two surfaces."
  end

  def describe(error)
    case error
    when RubyLLM::ToolCallParseError
      "A tool call was cut off before it completed; the retries did not get through either. Ask again, or ask for less at once."
    when RubyLLM::Error then error.message
    else "#{error.class.name.demodulize.underscore.humanize}: #{error.message}".truncate(200)
    end
  end
end
