class AddSummaryToMessages < ActiveRecord::Migration[8.1]
  def change
    add_column :messages, :summary, :text
  end
end
