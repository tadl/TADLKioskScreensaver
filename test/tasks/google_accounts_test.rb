require "test_helper"

class GoogleAccountsTest < ActiveSupport::TestCase
  test "verified mappings link existing accounts atomically and can be repeated" do
    admin = users(:one)
    admin.update!(google_uid: nil)
    input = "email,google_uid\n#{admin.email},synthetic-verified-admin\n"

    assert_raises(ArgumentError) { import(input + "absent@example.com,synthetic-absent\n") }
    assert_nil admin.reload.google_uid
    assert_raises(ArgumentError) { import(input + "#{users(:two).email},synthetic-verified-admin\n") }
    assert_nil admin.reload.google_uid

    2.times { import(input) }
    assert_equal "synthetic-verified-admin", admin.reload.google_uid
    assert_predicate admin, :admin?
    assert_raises(ArgumentError) { import(input.sub("synthetic-verified-admin", "synthetic-different")) }
    assert_equal "synthetic-verified-admin", admin.reload.google_uid
  end

  private

  def import(contents)
    original_input = $stdin
    $stdin = StringIO.new(contents)
    load_rake_task("users:link_google_accounts", "google_accounts")
    capture_io { Rake::Task["users:link_google_accounts"].invoke }
  ensure
    $stdin = original_input
  end
end
