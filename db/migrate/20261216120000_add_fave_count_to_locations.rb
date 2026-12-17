class AddFaveCountToLocations < ActiveRecord::Migration[8.1]
  def up
    execute <<~SQL
      DELETE FROM user_fave_locations a
      USING user_fave_locations b
      WHERE a.user_id = b.user_id AND a.location_id = b.location_id AND a.id > b.id
    SQL

    remove_index :user_fave_locations, %i[user_id location_id]
    add_index :user_fave_locations, %i[user_id location_id], unique: true

    add_column :locations, :fave_count, :integer, default: 0, null: false

    execute <<~SQL
      UPDATE locations SET fave_count = counts.n
      FROM (SELECT location_id, COUNT(*) AS n FROM user_fave_locations GROUP BY location_id) counts
      WHERE locations.id = counts.location_id
    SQL
  end

  def down
    remove_column :locations, :fave_count
    remove_index :user_fave_locations, %i[user_id location_id]
    add_index :user_fave_locations, %i[user_id location_id]
  end
end
