# frozen_string_literal: true

class Admin::DashboardController < Admin::BaseController
  def index
    authorize! :read, :dashboard
    @report = Admin::UsageReport.new(user: current_user, params: params, helpers: helpers)
    if turbo_frame_request_id == "overview-usage-report"
      return render partial: "admin/dashboard/stats"
    end
    @status_snapshot = status_snapshot
    @active_tab = params[:tab] == "stats" ? "stats" : "status"

    respond_to do |format|
      format.html
      format.json { render json: @status_snapshot }
    end
  end

  private

  def status_snapshot
    now = Time.current
    kiosks = current_user.accessible_kiosks
    statuses = KioskStatus.current_per_host.includes(kiosk: :kiosk_group)
      .where(kiosk_id: kiosks.select(:id)).order(:host).to_a
    unless current_user.admin?
      diagnostic_hosts = Host.assigned_to(kiosks).where(name: statuses.map(&:host)).pluck(:name).to_set
    end
    groups = statuses.group_by(&:kiosk)
      .sort_by { |kiosk, _| [kiosk.kiosk_group&.name.to_s, kiosk.name] }

    {
      updated_at: now.iso8601,
      metrics: { kiosks: kiosks.count, in_use: statuses.count(&:opac?),
        screensaver: statuses.count(&:screensaver?), usage_sessions: @report.session_count },
      fallback_missing: Slide.fallbacks.with_image.active_on(Date.current).none?,
      kiosks: groups.map do |kiosk, hosts|
        { name: kiosk.name, group: kiosk.kiosk_group&.name || "No group",
          hosts: hosts.map do |status|
            { id: status.id, host: status.host, state: status.state,
              duration: status.state_duration_label(now),
              url: (admin_diagnostic_path(hostname: status.host) if current_user.admin? || diagnostic_hosts.include?(status.host)) }
          end }
      end
    }
  end
end
