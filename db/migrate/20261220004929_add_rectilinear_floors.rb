class AddRectilinearFloors < ActiveRecord::Migration[8.1]
  # No default, backfill or rewriting of existing rooms. The profile opts only
  # newly laid-out places into the engine's versioned shape catalog.
  def up
    add_column :locations, :floor_shape, :json
    add_column :stories, :layout_profile, :string
  end

  def down
    if select_value("SELECT 1 FROM locations WHERE floor_shape IS NOT NULL LIMIT 1")
      raise ActiveRecord::IrreversibleMigration, "Shaped floors exist; removing their outlines would change the world."
    end

    remove_column :stories, :layout_profile
    remove_column :locations, :floor_shape
  end
end
