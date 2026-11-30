# frozen_string_literal: true

class Api::KiosksController < ActionController::API
  MAX_BODY_BYTES = 1.megabyte
  MAX_CLOCK_SKEW = 1.day
  MAX_EVENT_AGE = 1.year

  class InvalidPayload < StandardError; end
  class PayloadTooLarge < StandardError; end

  # These endpoints read their own size-limited JSON body. Keep Rails from
  # parsing it again and publishing device payloads to the request log.
  def dispatch(name, request, response)
    request.request_parameters = {}
    super
  end

  before_action :authenticate_psk!

  # POST /api/kiosks/heartbeat
  def heartbeat
    payload = safe_json_payload

    kiosk_id = validated_kiosk_id(payload)

    ts = parse_time(payload["ts"]) || Time.zone.now

    hb = KioskHeartbeat.find_or_initialize_by(kiosk_id: kiosk_id)
    hb.last_seen_at   = ts
    hb.uptime_seconds = payload["uptime_seconds"]
    hb.kiosk_service  = payload["kiosk_service"]

    pid_count = chromium_pid_count(payload)
    hb.chromium_pids = pid_count unless pid_count.nil?

    hb.chromium_devtools_ok   = payload["chromium_devtools_ok"]
    hb.chromium_devtools_http = payload["chromium_devtools_http"].to_s.presence
    hb.chromium_devtools_ms   = payload["chromium_devtools_ms"]

    hb.raw_payload = payload
    hb.save!

    render json: { ok: true }
  rescue JSON::ParserError
    render json: { ok: false, error: "invalid JSON" }, status: :bad_request
  rescue InvalidPayload => e
    render json: { ok: false, error: e.message.presence || "invalid JSON" }, status: :bad_request
  rescue PayloadTooLarge
    render json: { ok: false, error: "payload too large" }, status: :content_too_large
  end

  # POST /api/kiosks/logs
  def logs
    payload = safe_json_payload

    kiosk_id = validated_kiosk_id(payload)

    inserted = KioskLogIngestor.new(
      payload: payload,
      kiosk_id: kiosk_id,
      request_meta: {
        "remote_ip" => request.remote_ip,
        "user_agent" => request.user_agent.to_s.first(1_000)
      }
    ).insert!

    render json: { ok: true, inserted: inserted }
  rescue JSON::ParserError
    render json: { ok: false, error: "invalid JSON" }, status: :bad_request
  rescue InvalidPayload => e
    render json: { ok: false, error: e.message.presence || "invalid JSON" }, status: :bad_request
  rescue PayloadTooLarge
    render json: { ok: false, error: "payload too large" }, status: :content_too_large
  end

  private

  def authenticate_psk!
    expected = ENV["KIOSK_API_PSK"].to_s
    provided = request.headers["X-Kiosk-Key"].to_s

    # Hard fail if misconfigured
    return render(json: { ok: false, error: "server missing KIOSK_API_PSK" }, status: :service_unavailable) if expected.blank?

    unless ActiveSupport::SecurityUtils.secure_compare(provided, expected)
      render json: { ok: false, error: "unauthorized" }, status: :unauthorized
    end
  end

  def safe_json_payload
    body = request.body.read(MAX_BODY_BYTES + 1).to_s
    raise PayloadTooLarge if body.bytesize > MAX_BODY_BYTES

    body = "{}" if body.blank?
    payload = JSON.parse(body)
    raise InvalidPayload, "JSON payload must be an object" unless payload.is_a?(Hash)

    payload
  end

  def validated_kiosk_id(payload)
    body_id = payload["kiosk_id"].to_s.strip
    header_id = request.headers["X-Kiosk-Id"].to_s.strip
    kiosk_id = body_id.presence || header_id

    raise InvalidPayload, "missing kiosk_id" if kiosk_id.blank?
    if body_id.present? && header_id.present? && body_id != header_id
      raise InvalidPayload, "X-Kiosk-Id does not match kiosk_id"
    end
    unless kiosk_id.length <= 253 && Host::NAME_FORMAT.match?(kiosk_id)
      raise InvalidPayload, "invalid kiosk_id"
    end

    kiosk_id
  end

  def parse_time(val)
    return nil if val.blank?

    parsed = Time.zone.parse(val.to_s)
    return nil unless parsed
    return nil if parsed < MAX_EVENT_AGE.ago || parsed > MAX_CLOCK_SKEW.from_now

    parsed
  rescue ArgumentError, TypeError
    nil
  end

  def chromium_pid_count(payload)
    explicit = payload["chromium_pid_count"]
    value = explicit.nil? ? payload["chromium_pids"] : explicit
    return if value.nil?

    # Older clients send a whitespace-separated PID list; newer ones send counts.
    return value.split.length if explicit.nil? && value.is_a?(String)
    return value.length if explicit.nil? && value.is_a?(Array)

    count = case value
    when Integer then value
    when String then Integer(value, 10, exception: false)
    end
    unless count && count.between?(0, 2**31 - 1)
      raise InvalidPayload, "Chromium process count must be a nonnegative 32-bit integer"
    end

    count
  end
end
