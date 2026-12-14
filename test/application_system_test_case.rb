require "test_helper"
require "capybara/selenium/driver"

Capybara.enable_aria_label = true

# Chrome 158 and later refuse the wildcard origin that Capybara 3.40 names
# when it clears storage between tests ("* is not a valid URL"): every system
# test passed and then errored in its teardown. Until Capybara names an
# origin itself, the wildcard call is answered here: the browser's cookies
# are cleared, and the storage of the server under test.
module ClearStorageWithoutWildcard
  private

  def execute_cdp(cmd, params = {})
    return super unless cmd == "Storage.clearDataForOrigin" && params[:origin] == "*"

    super("Network.clearBrowserCookies")
    origin = Capybara.current_session.server&.base_url
    super(cmd, params.merge(origin: origin)) if origin
  end
end
Capybara::Selenium::Driver::ChromeDriver.prepend(ClearStorageWithoutWildcard)

class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  driven_by :selenium, using: :headless_chrome, screen_size: [ 1400, 1400 ]
end
