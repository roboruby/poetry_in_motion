module Workspace
  # The quick way to a screen. Before the analyst is asked anything, the
  # decision model is: Triage answers typed questions about the message in
  # about a fifth of a second, Plan reads the answers, and when they name a
  # prepared screen the lane asks the data tools itself and puts the screen
  # up through render_surface. A question that took a text model ten
  # seconds to answer with a screen has its screen in under one.
  #
  # The lane plays the analyst's opening rounds and writes them into the
  # conversation as the analyst would have: tool calls, their results, the
  # surface. The analyst then answers from that transcript, so it writes
  # the short reply, and a later turn knows what is on the workspace and
  # where its figures came from. Whatever the lane does not take, and
  # whatever goes wrong in it, is the analyst's as before: the lane writes
  # nothing until it has every answer it needs.
  class FastLane
    # A judgment that takes this many seconds gives way to the analyst.
    PATIENCE = 3
    FAILURES = [ RubyLLM::Error, Faraday::Error, Timeout::Error, JSON::ParserError, KeyError ].freeze

    # POETRY_IN_MOTION_FAST_LANE=off sends every question to the analyst.
    cattr_accessor :enabled, default: ENV.fetch("POETRY_IN_MOTION_FAST_LANE", "on") != "off"

    # One data tool's call and what it answered.
    Answer = Struct.new(:name, :arguments, :content) do
      def id = @id ||= "lane_#{SecureRandom.hex(10)}"
      def call = RubyLLM::ToolCall.new(id: id, name: name, arguments: arguments)
    end

    attr_reader :chat, :streamer

    # The decision model's own settings: no retries and a short wait.
    def self.quick
      @quick ||= RubyLLM.context do |config|
        config.request_timeout = PATIENCE
        config.max_retries = 0
      end
    end

    def initialize(chat, streamer = Streamer.new(chat))
      @chat = chat
      @streamer = streamer
    end

    # Puts a prepared screen up for the message the chat is waiting on,
    # when the decision model places it.
    #
    # @return [Boolean] whether a screen went up
    def take
      question = chat.messages.order(:id).last
      return false unless self.class.enabled && question&.user? && !question.action?

      streamer.status("Deciding")
      started = clock
      judgment = Triage.judge({ question: question.content.to_s }, context: self.class.quick)
      decided_in = ((clock - started) * 1000).round
      plan = Plan.from(judgment)
      return false unless plan

      screen = Screen.for(plan)
      answers = screen.calls.map { |name, arguments| ask(name, arguments.compact.deep_stringify_keys) }
      results = answers.to_h { |answer| [ answer.name, JSON.parse(answer.content) ] }
      return false if results.each_value.any? { |result| result["error"] }

      surface = screen.surface(results).deep_stringify_keys
      record(answers, "screen" => plan.screen, "plan" => plan.to_h, "ms" => decided_in, "model" => judgment.model)
      compose(surface)
    rescue *FAILURES => error
      Rails.logger.warn("FastLane #{chat.id}: #{error.class}: #{error.message} (#{error.backtrace&.first})")
      false
    end

    private

    # The analyst's own tools, bound to this chat when the agent loaded it.
    def tool(name)
      chat.to_llm.tools.fetch(name.to_sym)
    end

    # A tool answers with the JSON it writes; arguments it will not take
    # come back from RubyLLM as a Hash, written the same way here.
    def ask(name, arguments)
      result = tool(name).call(**arguments.symbolize_keys)
      Answer.new(name, arguments, result.is_a?(String) ? result : result.to_json)
    end

    # The data round, as the analyst's: one message that calls the tools,
    # then each result. The decision is kept on the message.
    def record(answers, decision)
      add(role: :assistant, content: "", tool_calls: answers.map(&:call)) { |message| message.update_columns(decision: decision) }
      answers.each { |answer| add(role: :tool, content: answer.content, tool_call_id: answer.id) }
    end

    # The surface round. The tool validates, persists and streams the
    # surface as it does for the analyst, and its result is recorded
    # whatever it is: a surface it turned away is the analyst's to mend,
    # with the figures already in the conversation.
    #
    # @return [Boolean] whether the surface went up
    def compose(surface)
      answer = ask("render_surface", surface)
      add(role: :assistant, content: "", tool_calls: [ answer.call ])
      add(role: :tool, content: answer.content, tool_call_id: answer.id)
      JSON.parse(answer.content)["ok"] == true
    end

    # A row is drawn when its message commits, and RubyLLM ties a message
    # to its tool calls, and a result to its call, after it has created
    # it: inside a transaction the row is drawn with them, so a step that
    # has its answer is drawn done.
    def add(attributes)
      chat.transaction do
        message = chat.add_message(attributes)
        yield message if block_given?
        message
      end
    end

    def clock
      Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end
  end
end
