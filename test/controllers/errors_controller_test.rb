require "test_helper"

class ErrorsControllerTest < ActionDispatch::IntegrationTest
  # Production dispatches exceptions directly to the router, bypassing public/500.html.
  def app = Rails.application.routes

  test "the public error page shows a request identifier and generic error text" do
    error = StandardError.new("synthetic internal detail")
    error.set_backtrace(caller)
    get "/500", env: { "action_dispatch.exception" => error, "action_dispatch.request_id" => "example-request" }
    assert_response :internal_server_error
    assert_select "title", /Internal Server Error/
    assert_includes response.body, "example-request"
    assert_not_includes response.body, "synthetic internal detail"
  end
end
