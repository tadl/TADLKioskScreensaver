class RestoreDefaultStaffPermission < ActiveRecord::Migration[8.1]
  def up
    execute <<~SQL
      INSERT INTO permissions (name, description, created_at, updated_at)
      VALUES ('staff', 'Basic staff access', CURRENT_TIMESTAMP, CURRENT_TIMESTAMP)
      ON CONFLICT (name) DO NOTHING
    SQL

    execute <<~SQL
      INSERT INTO user_permissions (user_id, permission_id, created_at, updated_at)
      SELECT users.id, permissions.id, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP
      FROM users CROSS JOIN permissions
      WHERE permissions.name = 'staff'
        AND NOT EXISTS (SELECT 1 FROM user_permissions WHERE user_id = users.id)
      ON CONFLICT (user_id, permission_id) DO NOTHING
    SQL
  end

  def down
    # These grants are indistinguishable from staff permissions created normally.
  end
end
