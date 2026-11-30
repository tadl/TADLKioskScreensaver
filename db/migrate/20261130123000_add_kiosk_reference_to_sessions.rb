class AddKioskReferenceToSessions < ActiveRecord::Migration[8.1]
  def up
    add_column :kiosk_sessions, :kiosk_id, :bigint
    add_foreign_key :kiosk_sessions, :kiosks, on_delete: :nullify, validate: false

    # Previous application versions insert only kiosk_code. Bind those writes
    # when they arrive during a rolling upgrade or application rollback. New
    # releases supply the ID themselves, including on clean schema.rb installs.
    execute <<~SQL
      CREATE FUNCTION assign_legacy_kiosk_session_id() RETURNS trigger
      LANGUAGE plpgsql AS $$
      BEGIN
        SELECT id INTO NEW.kiosk_id FROM kiosks
        WHERE slug = NEW.kiosk_code AND created_at <= NEW.started_at;
        RETURN NEW;
      END;
      $$;

      CREATE TRIGGER assign_legacy_kiosk_session_id
      BEFORE INSERT ON kiosk_sessions FOR EACH ROW WHEN (NEW.kiosk_id IS NULL)
      EXECUTE FUNCTION assign_legacy_kiosk_session_id();
    SQL
  end

  def down
    execute "DROP TRIGGER IF EXISTS assign_legacy_kiosk_session_id ON kiosk_sessions"
    execute "DROP FUNCTION IF EXISTS assign_legacy_kiosk_session_id()"
    remove_reference :kiosk_sessions, :kiosk, foreign_key: true, index: false
  end
end
