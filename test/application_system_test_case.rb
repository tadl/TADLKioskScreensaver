require "test_helper"
require "capybara/selenium/driver_specializations/chrome_driver"

# Capybara 3.40 asks Chrome to clear storage for "*", which Chrome 158 rejects.
# Keep the usual reset lifecycle and clear cookies across domains plus storage
# for the local test app. See teamcapybara/capybara#2865.
module ChromeTestStorageReset
  private

  def execute_cdp(command, params = {})
    return super unless command == "Storage.clearDataForOrigin" && params[:origin] == "*"

    types = params.fetch(:storageTypes).split(",")
    super("Network.clearBrowserCookies") if types.delete("cookies")
    return if types.empty?

    super(command, params.merge(origin: Capybara.current_session.server.base_url, storageTypes: types.join(",")))
  end
end

Capybara::Selenium::Driver::ChromeDriver.prepend(ChromeTestStorageReset)

class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  # Use Capybara's port and threads without loading deployment-specific Puma settings.
  Capybara.server = :puma, { config_files: ["-"] }

  driven_by :selenium, using: :chrome, screen_size: [1400, 1400]
end
