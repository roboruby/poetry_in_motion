# A user turn: the message persists at once (its row streams to every open
# tab) and the analyst answers from a background job. One turn at a time: a
# message that arrives while the analyst is answering is refused, and the
# composer keeps its text. Either way the answer is the composer's action
# slot as it stands, stamped, so it can cross the job's broadcasts safely.
class MessagesController < ApplicationController
  before_action :set_chat

  def create
    content = params.dig(:message, :content).to_s.strip
    accepted = content.present? && !@chat.responding?
    if accepted
      @chat.update!(title: content.truncate(60)) if @chat.title.blank?
      @chat.add_message(role: :user, content: content)
      @chat.begin_turn!
      ChatResponseJob.perform_later(@chat.id)
    end

    respond_to do |format|
      format.turbo_stream do
        render body: Workspace::Streamer.new(@chat).composer_action_stream, content_type: "text/vnd.turbo-stream.html",
               status: refusal(content, accepted)
      end
      format.html { redirect_to @chat }
    end
  end

  private

  # Accepted answers 200, which is what tells the composer to clear its
  # field. A blank message and one sent mid-turn leave the draft alone.
  def refusal(content, accepted)
    return :ok if accepted

    content.blank? ? :unprocessable_content : :conflict
  end

  def set_chat
    @chat = Chat.find(params[:chat_id])
  end
end
