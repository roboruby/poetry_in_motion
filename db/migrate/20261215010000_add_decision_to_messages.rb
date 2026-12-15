# What the decision model decided for the turn a message opens: the screen,
# the plan and how long the judgment took. Kept on the first message the
# fast lane writes, so the transcript can say that a screen was decided and
# not composed, and how fast.
class AddDecisionToMessages < ActiveRecord::Migration[8.1]
  def change
    add_column :messages, :decision, :json
  end
end
