class RemoveTrackableColumnsFromUsers < ActiveRecord::Migration[8.1]
  def change
    remove_column :users, :sign_in_count, :integer, default: 0
    remove_column :users, :current_sign_in_at, :datetime, precision: nil
    remove_column :users, :last_sign_in_at, :datetime, precision: nil
    remove_column :users, :current_sign_in_ip, :string, limit: 255
    remove_column :users, :last_sign_in_ip, :string, limit: 255
  end
end
