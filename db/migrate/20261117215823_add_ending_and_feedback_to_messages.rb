class AddEndingAndFeedbackToMessages < ActiveRecord::Migration[8.1]
  def change
    add_column :messages, :note, :string
    add_column :messages, :failure, :boolean
    add_column :messages, :feedback, :string
  end
end
