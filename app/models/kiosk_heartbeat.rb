# frozen_string_literal: true

class KioskHeartbeat < ApplicationRecord
  validates :kiosk_id, presence: true, uniqueness: true
  validates :last_seen_at, presence: true

  # The database compares timestamps while holding the host's unique-index lock.
  # Older rows can be future-dated. Cap their event time at receipt (updated_at)
  # so a corrected clock can recover without letting delayed reports win.
  # Older agents sometimes omit the process count, so retain its last known value.
  def self.record!(attributes)
    upsert(attributes, unique_by: :kiosk_id, on_duplicate: Arel.sql(<<~SQL.squish))
      last_seen_at = EXCLUDED.last_seen_at,
      uptime_seconds = EXCLUDED.uptime_seconds,
      kiosk_service = EXCLUDED.kiosk_service,
      chromium_pids = COALESCE(EXCLUDED.chromium_pids, kiosk_heartbeats.chromium_pids),
      chromium_devtools_ok = EXCLUDED.chromium_devtools_ok,
      chromium_devtools_http = EXCLUDED.chromium_devtools_http,
      chromium_devtools_ms = EXCLUDED.chromium_devtools_ms,
      raw_payload = EXCLUDED.raw_payload,
      updated_at = EXCLUDED.updated_at
      WHERE EXCLUDED.last_seen_at >= LEAST(kiosk_heartbeats.last_seen_at, kiosk_heartbeats.updated_at)
    SQL
  end
end
