require "test_helper"

class SessionsControllerTest < ActionDispatch::IntegrationTest
  test "OAuth failures return to login" do
    get "/auth/failure"

    assert_redirected_to login_path
    assert_equal "Authentication failed, please try again.", flash[:alert]
  end

end

class SessionsControllerCallbackTest < ActionController::TestCase
  tests SessionsController

  test "a successful staff callback preserves the existing admin account" do
    stub_const(Object, :GOOGLE_DOMAIN, "example.com") do
      @request.env["omniauth.auth"] = OmniAuth::AuthHash.new(
        provider: "google_oauth2",
        uid: "synthetic-admin-id",
        info: { email: "admin@example.com", name: "Admin User" }
      )

      get :create, params: { provider: "google_oauth2" }

      assert_redirected_to admin_root_path
      assert_equal users(:one).id, session[:user_id]
      assert_predicate users(:one).reload, :admin?
    end
  end

  test "a callback from another domain cannot keep an authenticated session" do
    stub_const(Object, :GOOGLE_DOMAIN, "example.com") do
      @request.session[:user_id] = users(:one).id
      @request.env["omniauth.auth"] = OmniAuth::AuthHash.new(
        provider: "google_oauth2",
        uid: "synthetic-outsider-id",
        info: { email: "outsider@example.net", name: "Outside User" }
      )

      assert_no_difference "User.count" do
        get :create, params: { provider: "google_oauth2" }
      end

      assert_redirected_to root_path
      assert_nil session[:user_id]
    end
  end

  test "new Google accounts get a staff role and keep the same user after an email change" do
    assert_difference "User.count", 1 do
      callback("synthetic-new-id", "new@example.com")
    end
    assert_redirected_to admin_root_path
    user = User.find(session[:user_id])
    assert_equal ["staff"], user.permissions.pluck(:name)
    assert_not user.admin?
    user.user_permissions.first.kiosks << kiosks(:one)

    assert_no_difference "User.count" do
      callback("synthetic-new-id", "renamed@example.com")
    end
    assert_equal user.id, session[:user_id]
    assert_equal "renamed@example.com", user.reload.email
    assert_equal [kiosks(:one).id], user.accessible_kiosk_ids
  end

  test "a matching email cannot claim a legacy, bound or different existing account" do
    admin = users(:one)
    [nil, "synthetic-original-id"].each do |original_uid|
      admin.update!(google_uid: original_uid)
      @request.session[:user_id] = admin.id
      assert_no_difference "User.count" do
        callback("synthetic-replacement-id", admin.email)
      end
      assert_redirected_to login_path
      assert_nil session[:user_id]
      assert_match(/verify its Google identity/, flash[:alert])
      assert_equal [original_uid], User.where(id: admin.id).pluck(:google_uid)
    end

    callback(users(:two).google_uid, admin.email)
    assert_redirected_to login_path
    assert_nil session[:user_id]
    assert_equal "staff@example.com", users(:two).reload.email
  end

  test "an unrelated provider or missing subject cannot establish a session" do
    callback(users(:one).google_uid, users(:one).email, provider: "unrelated")
    assert_nil session[:user_id]
    callback("", users(:one).email)
    assert_nil session[:user_id]
  end

  test "callbacks without authentication data return to login" do
    @request.env.delete("omniauth.auth")
    get :create, params: { provider: "google_oauth2" }

    assert_redirected_to login_path
    assert_equal "Authentication failed, please try again.", flash[:alert]
  end

  private

  def callback(uid, email, provider: "google_oauth2")
    @request.env["omniauth.auth"] = OmniAuth::AuthHash.new(provider: provider, uid: uid, info: { email: email })
    stub_const(Object, :GOOGLE_DOMAIN, "example.com") { get :create, params: { provider: provider } }
  end
end
