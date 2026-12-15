module Workspace
  # The steps of one turn: every tool the analyst called between one
  # question and the next, each with what came back. The transcript draws a
  # turn's steps as one Poetry trace, on the row of the first message of the
  # turn that called a tool (the trace's anchor). The turn's other rows that
  # only carry calls or results draw nothing of their own.
  class Trace
    # One tool call and its result.
    Step = Struct.new(:name, :arguments, :result, :live, keyword_init: true) do
      # @return [Hash, nil] the tool's answer, when it is the JSON a tool of this app writes
      def answer
        return @answer if defined?(@answer)

        parsed = result && JSON.parse(result.content.to_s)
        @answer = parsed.is_a?(Hash) ? parsed : nil
      rescue JSON::ParserError
        @answer = nil
      end

      # :running while the tool works, :failed when the tool said so,
      # :stopped when the turn ended before it answered, otherwise :done.
      #
      # @return [Symbol]
      def state
        if result.nil? then live ? :running : :stopped
        elsif answer && (answer["error"].present? || answer["ok"] == false) then :failed
        else :done
        end
      end
    end

    # @return [Array<Step>]
    attr_reader :steps
    # @return [Hash, nil] what the fast lane decided, when it opened the turn
    attr_reader :decision

    class << self
      # Sets the trace of each of these messages without asking the database
      # again: a page's whole transcript, loaded and in order.
      #
      # @param messages [Array<Message>] with their tool calls loaded
      # @param live [Boolean] whether the last turn is still running
      # @return [Array<Message>] the same messages
      def assign(messages, live: false)
        turns = messages.slice_before(&:user?).to_a
        turns.each_with_index do |turn, index|
          anchor = anchor_in(turn)
          trace = new(turn, live: live && index == turns.size - 1) if anchor
          turn.each { |message| message.trace = message.equal?(anchor) ? trace : nil }
        end
        messages
      end

      # The trace a message's row draws: its turn's, when it is the anchor.
      #
      # @return [Trace, nil]
      def for(message)
        return nil unless message.assistant?

        turn, last = turn_of(message)
        new(turn, live: last && message.chat.responding?) if anchor_in(turn)&.id == message.id
      end

      # The message whose row carries the trace of this message's turn.
      #
      # @return [Message, nil]
      def anchor_of(message)
        anchor_in(turn_of(message).first)
      end

      private

      def anchor_in(turn)
        turn.find { |message| message.assistant? && message.ruby_llm_tool_calls.any? }
      end

      # The messages after the question that opened this message's turn, up
      # to the next question, and whether the turn is the chat's last.
      def turn_of(message)
        messages = Message.where(chat_id: message.chat_id)
        opened = messages.where(role: "user", id: ..message.id).maximum(:id) || 0
        closed = messages.where(role: "user", id: (message.id + 1)..).minimum(:id)
        turn = messages.where(id: (opened + 1)..)
        turn = turn.where(id: ...closed) if closed
        [ turn.order(:id).includes(:ruby_llm_tool_calls, :ruby_llm_parent_tool_call).to_a, closed.nil? ]
      end
    end

    # @param turn [Array<Message>] one turn's messages in order
    # @param live [Boolean] whether the turn is still running
    def initialize(turn, live: false)
      @decision = turn.find { |message| message.decision.present? }&.decision
      results = turn.select(&:tool_result?).index_by { |message| message.ruby_llm_parent_tool_call&.tool_call_id }
      @steps = turn.flat_map { |message| message.ruby_llm_tool_calls.sort_by(&:id) }.map do |call|
        Step.new(name: call.name.to_s, arguments: call.arguments.is_a?(Hash) ? call.arguments : {},
                 result: results[call.tool_call_id], live: live)
      end
    end
  end
end
