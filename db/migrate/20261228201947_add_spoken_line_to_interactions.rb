class AddSpokenLineToInteractions < ActiveRecord::Migration[8.1]
  def change
    add_column :interactions, :spoken_line, :text
  end
end
