class BackfillKioskSessionReferences < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  class Session < ActiveRecord::Base
    self.table_name = "kiosk_sessions"
  end

  def up
    Session.where(kiosk_id: nil).in_batches(of: 5_000, use_ranges: true) do |batch|
      execute <<~SQL
        UPDATE kiosk_sessions SET kiosk_id = kiosks.id
        FROM kiosks
        WHERE kiosk_sessions.id IN (#{batch.select(:id).to_sql})
          AND kiosk_sessions.kiosk_id IS NULL
          AND kiosk_sessions.kiosk_code = kiosks.slug
          AND kiosks.created_at <= kiosk_sessions.started_at
      SQL
    end
    validate_foreign_key :kiosk_sessions, :kiosks
    ensure_index %i[kiosk_id started_at], name: :index_kiosk_sessions_on_kiosk_and_start
    ensure_index %i[kiosk_id host], name: :index_kiosk_sessions_on_open_kiosk_host,
      unique: true, where: "ended_at IS NULL AND kiosk_id IS NOT NULL AND host IS NOT NULL"
    remove_index :kiosk_sessions, name: :index_kiosk_sessions_on_open_host, algorithm: :concurrently, if_exists: true
  end

  def down
    # Restore the older invariant before removing its replacement. If multiple
    # kiosks have since used the same slug and host, PostgreSQL will reject it.
    ensure_index %i[kiosk_code host], name: :index_kiosk_sessions_on_open_host,
      unique: true, where: "ended_at IS NULL AND host IS NOT NULL"
    remove_index :kiosk_sessions, name: :index_kiosk_sessions_on_open_kiosk_host, algorithm: :concurrently, if_exists: true
    remove_index :kiosk_sessions, name: :index_kiosk_sessions_on_kiosk_and_start, algorithm: :concurrently, if_exists: true
  end

  private

  def ensure_index(columns, name:, **options)
    return if index_exists?(:kiosk_sessions, columns, name: name, valid: true)

    # An interrupted concurrent build can leave an invalid index behind.
    remove_index :kiosk_sessions, name: name, algorithm: :concurrently, if_exists: true
    add_index :kiosk_sessions, columns, name: name, algorithm: :concurrently, **options
  end
end
