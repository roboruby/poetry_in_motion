# A chat is a workspace: the conversation with the analyst agent plus the
# surfaces the agent composed while talking. Surfaces are not stored as HTML;
# the chat keeps the A2UI message log (ui_events) and replays it.
class Chat < ApplicationRecord
  acts_as_chat

  has_many :ui_events, dependent: :destroy

  after_initialize { self.assume_model_exists = true }

  scope :recent, -> { order(updated_at: :desc) }

  # How many surfaces each of these chats holds, from one statement over the
  # event log: a surface is live when the last word on it is a create. A list
  # of workspaces asks this for every row, where a replay of each log would
  # build thirty sessions to print thirty numbers.
  #
  # @param chats [Enumerable<Chat>]
  # @return [Hash{Integer => Integer}] zero for a chat with none
  def self.surface_counts(chats)
    live = Hash.new { |hash, chat_id| hash[chat_id] = Set.new }
    UiEvent.where(chat_id: chats.map(&:id), kind: %w[createSurface deleteSurface]).in_order.pluck(:chat_id, :surface_id, :kind)
           .each { |chat_id, surface_id, kind| kind == "createSurface" ? live[chat_id].add(surface_id) : live[chat_id].delete(surface_id) }
    Hash.new(0).merge!(live.transform_values(&:size))
  end

  def display_title
    title.presence || first_prompt&.truncate(60) || "New workspace"
  end

  def first_prompt
    messages.where(role: "user").order(:id).pick(:content)
  end

  # The A2UI session rebuilt from the event log.
  #
  # @return [Poetry::Agent::A2UI::Session]
  def surface_session
    Workspace::Catalog.session.tap { |session| session.apply_all(ui_events.in_order.map(&:payload)) }
  end

  # Live surfaces in creation order, with the title the agent gave each one.
  #
  # @return [Array<Workspace::Tile>]
  def tiles(session = surface_session)
    titles = ui_events.where.not(title: nil).in_order.to_h { |event| [ event.surface_id, event.title ] }
    session.surfaces.values.map { |surface| Workspace::Tile.new(surface: surface, title: titles[surface.id]) }
  end

  # A turn that never reported back (its process died) stops counting as
  # running after this long, so the composer cannot stay on Stop for ever.
  TURN_CEILING = 10.minutes

  # Whether the analyst is answering: a turn was accepted and has not ended.
  def responding?
    responding_since.present? && responding_since > TURN_CEILING.ago
  end

  # A turn is accepted. A cancellation left over from the turn before would
  # cancel this one at its first checkpoint, so it is cleared here.
  def begin_turn!
    update_columns(responding_since: Time.current, cancelled: false)
  end

  # Takes the turn when no turn holds the chat, in one statement: of two
  # messages sent at the same moment (two tabs, a double press), one is
  # accepted and the other refused. Asking responding? and then beginning
  # the turn lets both through, and two jobs then answer in one chat.
  #
  # @return [Boolean] whether the caller now holds the turn
  def claim_turn
    free = self.class.where(id: id).merge(self.class.where(responding_since: nil).or(self.class.where(responding_since: ..TURN_CEILING.ago)))
    return false unless free.update_all(responding_since: Time.current, cancelled: false) == 1

    reload
    true
  end

  def end_turn!
    update_columns(responding_since: nil)
  end

  # What the composer's action slot draws: Send (:idle), Stop (:running),
  # or Stop busy (:stopping) once Stop was pressed and the turn has not
  # ended yet. Read fresh: the job and the Stop request are other processes.
  #
  # @return [Symbol]
  def composer_status
    return :idle unless responding?

    self.class.uncached { self.class.where(id: id).pick(:cancelled) } ? :stopping : :running
  end

  def surface_ids
    surface_session.surfaces.keys
  end
end
