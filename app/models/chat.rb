# A chat is a workspace: the conversation with the analyst agent plus the
# surfaces the agent composed while talking. Surfaces are not stored as HTML;
# the chat keeps the A2UI message log (ui_events) and replays it.
class Chat < ApplicationRecord
  acts_as_chat

  has_many :ui_events, dependent: :destroy

  after_initialize { self.assume_model_exists = true }

  scope :recent, -> { order(updated_at: :desc) }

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
