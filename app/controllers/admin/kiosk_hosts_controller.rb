# frozen_string_literal: true

class Admin::KioskHostsController < ApplicationController
  before_action :require_login!
  before_action :authorize_kiosk_host!
  before_action { response.headers["Cache-Control"] = "no-store" }

  # GET /admin/kiosk_hosts/:host.json
  def show
    host = requested_host
    return render json: { ok: false, error: "missing host" }, status: :bad_request if host.blank?

    render json: Admin::KioskHostDetails.new(host)
  end

  private

  def requested_host = params[:host].to_s.strip

  def require_login!
    head :unauthorized unless current_user
  end

  def authorize_kiosk_host!
    return if current_user&.admin?

    host = requested_host
    return head :bad_request if host.blank?

    return if Host.assigned_to(current_user.accessible_kiosks).exists?(name: host)

    head Host.exists?(name: host) ? :forbidden : :not_found
  end
end
