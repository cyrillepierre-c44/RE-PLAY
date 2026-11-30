require "test_helper"

class PwaManifestTest < ActionDispatch::IntegrationTest
  # Sentry (semaine du 14/11/2026) : /manifest ouvert comme une page (Accept: text/html)
  # cherchait un gabarit HTML qui n'existe pas → ActionView::MissingTemplate.
  test "le manifeste est servi en JSON même demandé comme une page" do
    get pwa_manifest_path, headers: { "Accept" => "text/html" }
    assert_response :success
    assert_equal "application/json", response.media_type
    assert JSON.parse(response.body)["name"].present?
  end
end
