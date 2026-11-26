require "test_helper"
require "capybara/selenium/driver"

# Chrome 158 (nov. 2026) refuse « * » comme origine dans la commande
# Storage.clearDataForOrigin que Capybara 3.40.0 (dernière version) envoie à la
# fin de chaque test : « invalid argument: * is not a valid URL ». Quand Chrome
# refuse, on vide les cookies du navigateur et le stockage de l'origine de
# l'appli testée, ce qui revient au même pour nos tests. À retirer quand
# Capybara sera corrigé.
module ChromeClearStorageFallback
  private

  def execute_cdp(cmd, params = {})
    super
  rescue Selenium::WebDriver::Error::InvalidArgumentError
    raise unless cmd == "Storage.clearDataForOrigin" && params[:origin] == "*"

    super("Network.clearBrowserCookies")
    origin = Capybara.app_host || Capybara.current_session.server&.base_url
    super(cmd, params.merge(origin: origin)) if origin
  end
end
Capybara::Selenium::Driver::ChromeDriver.prepend(ChromeClearStorageFallback)

class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  driven_by :selenium, using: :headless_chrome, screen_size: [ 1400, 1400 ]
end
