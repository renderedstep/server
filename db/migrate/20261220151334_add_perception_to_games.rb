class AddPerceptionToGames < ActiveRecord::Migration[8.1]
  # Nullable and inert. Never initialize an existing game's stance or profile.
  def change
    add_column :stories, :perception_profile, :string
    add_column :stories, :starting_stance, :json
    add_column :playthroughs, :perception_profile, :string
    add_column :playthroughs, :perception_state, :json
  end
end
