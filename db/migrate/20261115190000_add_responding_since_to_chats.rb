# When the turn in progress was accepted; nil while the analyst is idle.
# It is the one fact a fresh page needs to draw the composer's Send or Stop.
class AddRespondingSinceToChats < ActiveRecord::Migration[8.1]
  def change
    add_column :chats, :responding_since, :datetime
  end
end
