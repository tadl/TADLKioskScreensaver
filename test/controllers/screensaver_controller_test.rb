require "test_helper"

class ScreensaverControllerTest < ActionDispatch::IntegrationTest
  test "home redirects without resetting usage or state" do
    kiosk = kiosks(:one)
    status = KioskStatus.mark!(kiosk: kiosk, host: "home-test-host", state: :opac)
    usage = KioskSession.create!(kiosk_code: kiosk.slug, host: "home-test-host", started_at: 10.minutes.ago)
    changed_at = status.state_changed_at

    assert_no_difference "KioskSession.count" do
      get home_screensaver_path, params: { kiosk: kiosk.slug, host: "home-test-host" }
    end
    assert_redirected_to kiosk.catalog_url
    assert_nil usage.reload.ended_at
    assert_equal changed_at, status.reload.state_changed_at
  end

  test "root without kiosk renders landing page" do
    get root_url

    assert_response :success
    assert_includes response.body, "Please supply a kiosk code"
  end

  test "unknown kiosk renders empty state with bad request" do
    get root_url, params: { kiosk: "missing-kiosk", host: "untrusted-host" }

    assert_response :bad_request
    assert_includes response.body, "Unknown kiosk code"
    assert_not Host.exists?(name: "untrusted-host")
  end

  test "exit does not record sessions for unknown kiosks" do
    get exit_screensaver_url, params: { kiosk: "missing-kiosk", host: "untrusted-host" }

    assert_redirected_to root_path
    assert_not Host.exists?(name: "untrusted-host")
    assert_not KioskSession.exists?(host: "untrusted-host")
  end

  test "rejects invalid host identifiers" do
    get root_url, params: { kiosk: kiosks(:one).slug, host: "bad host<script>" }

    assert_response :bad_request
    assert_not Host.exists?(name: "bad host<script>")
  end

  test "index with kiosk and host closes an open session and marks screensaver state" do
    kiosk = kiosks(:one)
    host = "kiosk-host-01"
    slide = create_slide_with_image!(
      title: "Open Hours",
      display_seconds: 12,
      start_date: Date.current - 1,
      end_date: Date.current + 1
    )
    kiosk.slides << slide
    session = KioskSession.create!(kiosk_code: kiosk.slug, host: host, started_at: 5.minutes.ago)

    get root_url, params: { kiosk: kiosk.slug, host: host }

    assert_response :success
    assert_predicate Host.find_by(name: host), :present?
    assert_not_nil session.reload.ended_at

    status = KioskStatus.find_by!(kiosk: kiosk, host: host)
    assert_equal "screensaver", status.state
    assert_includes response.body, 'window.kioskCode = "east-bay"'
    assert_includes response.body, 'window.kioskHost = "kiosk-host-01"'
    assert_includes response.body, 'window.location.replace(stickyUrl("/exit"))'
    assert_includes response.body, "Open Hours"
  end

  test "index caps an abandoned session before closing current sessions" do
    kiosk = kiosks(:one)
    host = "stale-screensaver-host"
    stale = KioskSession.create!(
      kiosk_code: kiosk.slug,
      host: host,
      started_at: 2.days.ago
    )

    get root_url, params: { kiosk: kiosk.slug, host: host }

    assert_response :success
    assert_equal stale.started_at + 12.hours, stale.reload.ended_at
  end

  test "slides json falls back when kiosk has no active slides" do
    kiosk = kiosks(:two)
    fallback = create_slide_with_image!(
      title: "Fallback Slide",
      display_seconds: 20,
      fallback: true,
      start_date: Date.current - 10,
      end_date: Date.current + 10
    )
    expired = create_slide_with_image!(
      title: "Expired Slide",
      display_seconds: 7,
      start_date: Date.current - 10,
      end_date: Date.current - 1
    )
    kiosk.slides << expired

    get "/slides.json", params: { kiosk: kiosk.slug }

    assert_response :success
    json = JSON.parse(response.body)
    assert_equal [fallback.title], json.fetch("slides").map { |s| s.fetch("title") }
  end

  test "exit creates a session when needed and redirects to the kiosk catalog" do
    kiosk = kiosks(:one)
    host = "catalog-host-02"

    get exit_screensaver_url, params: { kiosk: kiosk.slug, host: host }

    assert_redirected_to kiosk.catalog_url

    session = KioskSession.find_by!(kiosk_code: kiosk.slug, host: host, ended_at: nil)
    assert_predicate session.started_at, :present?

    get exit_screensaver_url, params: { kiosk: kiosk.slug, host: host }
    assert_equal 1, KioskSession.where(kiosk_code: kiosk.slug, host: host, ended_at: nil).count

    status = KioskStatus.find_by!(kiosk: kiosk, host: host)
    assert_equal "opac", status.state
  end

  test "assigned and fallback decks preload everything needed to build their public payload" do
    kiosk = kiosks(:two)
    fallback = create_slide_with_image!(title: "Fallback", fallback: true)
    assigned = create_slide_with_image!(title: "Assigned")
    [fallback, assigned].each do |expected|
      kiosk.slides << assigned if expected == assigned
      slides = ScreensaverSlideDeck.new(kiosk: kiosk).slides.load
      assert_no_queries do
        assert_equal [expected.title], Slide.screensaver_payload(slides, "https://example.org").pluck(:title)
      end
    end
  end

  test "fallback slides respect their display dates" do
    active = create_slide_with_image!(title: "Active Fallback", fallback: true)
    create_slide_with_image!(
      title: "Expired Fallback", fallback: true,
      start_date: Date.current - 10, end_date: Date.current - 1
    )
    create_slide_with_image!(title: "Future Fallback", fallback: true, start_date: Date.current + 1)

    get "/slides.json", params: { kiosk: kiosks(:two).slug }

    assert_response :success
    assert_equal [active.title], response.parsed_body.fetch("slides").map { |slide| slide.fetch("title") }
  end

  test "exit replaces an abandoned open session" do
    kiosk = kiosks(:one)
    host = "stale-catalog-host"
    stale = KioskSession.create!(
      kiosk_code: kiosk.slug,
      host: host,
      started_at: 2.days.ago
    )

    get exit_screensaver_url, params: { kiosk: kiosk.slug, host: host }

    assert_redirected_to kiosk.catalog_url
    assert_equal stale.started_at + 12.hours, stale.reload.ended_at
    current = KioskSession.find_by!(kiosk_code: kiosk.slug, host: host, ended_at: nil)
    assert_operator current.started_at, :>, 1.minute.ago
  end

  test "renames and slug reuse keep open sessions separate for the same host" do
    original = kiosks(:one)
    old_slug = original.slug
    host = "shared-host.example.com"
    get exit_screensaver_path, params: { kiosk: old_slug, host: host }
    assert_redirected_to original.catalog_url
    first_session = KioskSession.find_by!(kiosk: original, host: host)

    original.update!(slug: "renamed-kiosk")
    get exit_screensaver_path, params: { kiosk: original.slug, host: host }
    assert_redirected_to original.catalog_url
    assert_equal 1, KioskSession.where(kiosk: original, host: host, ended_at: nil).count
    replacement = Kiosk.create!(name: "Replacement", slug: old_slug, catalog_url: "https://example.com/replacement")
    get exit_screensaver_path, params: { kiosk: replacement.slug, host: host }
    assert_redirected_to replacement.catalog_url
    second_session = KioskSession.find_by!(kiosk: replacement, host: host)

    get root_path, params: { kiosk: original.slug, host: host }
    assert_response :success
    assert first_session.reload.ended_at
    assert_equal old_slug, first_session.kiosk_code
    assert_nil second_session.reload.ended_at
  end

end
