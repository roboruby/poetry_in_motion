class ChatsController < ApplicationController
  before_action :set_chat, only: %i[show destroy stop]

  def index
    @chats = Chat.recent.limit(30).to_a
    @surface_counts = Chat.surface_counts(@chats)
  end

  # A new workspace, optionally opened with a first question.
  def create
    chat = Analyst.start
    prompt = params[:prompt].to_s.strip
    if prompt.present?
      chat.update!(title: prompt.truncate(60))
      chat.add_message(role: :user, content: prompt)
      chat.begin_turn!
      ChatResponseJob.perform_later(chat.id)
    end
    redirect_to chat
  end

  def show
    @tiles = @chat.tiles
    @messages = Workspace::Trace.assign(@chat.messages.visible.includes(:ruby_llm_tool_calls, :ruby_llm_parent_tool_call).order(:id).to_a,
                                        live: @chat.responding?)
  end

  def destroy
    @chat.destroy!
    redirect_to root_path, notice: "Workspace deleted.", status: :see_other
  end

  # Stop. RubyLLM persists the request, and the job, in whatever process it
  # runs, raises at its next checkpoint. Pressed with nothing running it
  # only answers with the slot as it stands, which is how a composer left
  # on Stop by a missed broadcast recovers.
  def stop
    @chat.cancel if @chat.responding?
    streamer = Workspace::Streamer.new(@chat)
    streamer.composer_action
    render body: streamer.composer_action_stream, content_type: "text/vnd.turbo-stream.html"
  end

  private

  def set_chat
    @chat = Chat.find(params[:id])
  end
end
