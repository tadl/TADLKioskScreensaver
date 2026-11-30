require "test_helper"

class Admin::KioskHostsControllerTest < ActionController::TestCase
  tests Admin::KioskHostsController

  setup do
    @user = User.create!(email: "host-viewer@example.com", name: "Host Viewer")
    permission = Permission.find_or_create_by!(name: "manage_slides")
    user_permission = UserPermission.create!(user: @user, permission: permission)
    user_permission.kiosks << kiosks(:one)
    @request.session[:user_id] = @user.id
  end

  test "allows host details for an accessible kiosk" do
    Host.create!(name: "allowed-host", kiosk: kiosks(:one))

    get :show, params: { host: "allowed-host", format: :json }

    assert_response :success
    assert_equal "allowed-host", response.parsed_body["host"]
  end

  test "denies host details for an inaccessible kiosk" do
    Host.create!(name: "hidden-host", kiosk: kiosks(:two))
    KioskStatus.mark!(kiosk: kiosks(:one), host: "hidden-host", state: :screensaver)

    get :show, params: { host: "hidden-host", format: :json }

    assert_response :forbidden
  end

  test "only administrators can read diagnostics for an unassigned host" do
    host = Host.create!(name: "unassigned-host")
    KioskStatus.mark!(kiosk: kiosks(:one), host: host.name, state: :screensaver)

    get :show, params: { host: host.name, format: :json }
    assert_response :forbidden

    @request.session[:user_id] = users(:one).id
    get :show, params: { host: host.name, format: :json }
    assert_response :success
  end
end

class Admin::DiagnosticsAccessTest < ActionController::TestCase
  tests Admin::DiagnosticsController

  test "HTML diagnostics follow the inventory assignment when a host moves" do
    actor = users(:two)
    actor.user_permissions.first.kiosks << kiosks(:one)
    @request.session[:user_id] = actor.id
    host = Host.create!(name: "moving-host", kiosk: kiosks(:one))

    get :show, params: { hostname: host.name }
    assert_response :success

    host.update!(kiosk: kiosks(:two))
    get :show, params: { hostname: host.name }
    assert_response :forbidden
  end
end

class Admin::KioskHostRoutesTest < ActionDispatch::IntegrationTest
  test "routes dotted hostnames to the authenticated host-details endpoint" do
    path = "/admin/kiosk_hosts/demo.example.com.json"
    route = Rails.application.routes.recognize_path(path)

    assert_equal "admin/kiosk_hosts", route[:controller]
    assert_equal "demo.example.com", route[:host]
    assert_equal "json", route[:format].to_s

    get path
    assert_response :unauthorized

    route = Rails.application.routes.recognize_path("/admin/kiosk_hosts/demo.example.com")
    assert_equal "demo.example.com", route[:host]
  end
end
