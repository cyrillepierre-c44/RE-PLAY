require "test_helper"
require "rake"

# Cartes QR code imprimées avant la mise en production : leurs empreintes sont chargées après.
class QrLoadTest < ActiveSupport::TestCase
  setup do
    Rails.application.load_tasks unless Rake::Task.task_defined?("qr:load")
    Rake::Task["qr:load"].reenable
    @zoe = create_user(email: "zoe.martin@example.com")
    @admin = create_user(email: "chef@example.com", admin: true)
    @token = SecureRandom.urlsafe_base64(32)
    ENV["QR_DIGESTS"] = { "empreintes" => { @zoe.email => User.qr_digest(@token), @admin.email => User.qr_digest("x"),
                                            "inconnu@example.com" => User.qr_digest("y") } }.to_json
  end

  teardown { ENV.delete("QR_DIGESTS") }

  test "la carte imprimée à l'avance connecte la personne ; admin et inconnu sont ignorés" do
    assert_output(/1 carte\(s\) chargée\(s\) sur 3/) { Rake::Task["qr:load"].invoke }
    assert_equal @zoe, User.find_by_qr_token(@token)
    assert_not @admin.reload.qr_code?

    # relancée : la personne a déjà son QR code, rien ne change
    Rake::Task["qr:load"].reenable
    assert_output(/a déjà un QR code/) { Rake::Task["qr:load"].invoke }
  end

  test "essai à blanc : rien n'est écrit" do
    ENV["DRY"] = "1"
    assert_output(/essai : rien n'a été écrit/) { Rake::Task["qr:load"].invoke }
    assert_not @zoe.reload.qr_code?
  ensure
    ENV.delete("DRY")
  end
end
