# Charge les empreintes de cartes QR code imprimées avant la mise en production (les cartes du
# lancement ont été faites le 29/12/2026 hors du site, avec l'adresse du site ; seule leur
# empreinte est gardée, dans un fichier de Cyrille).
#   QR_DIGESTS='{"prenom.nom@enjoue.org":"<sha256>"}' bin/rails qr:load          → écrit
#   QR_DIGESTS='…' DRY=1 bin/rails qr:load                                         → montre sans écrire
# Ne touche pas une personne qui a déjà un QR code, ni un admin ou un chargé qualité.
namespace :qr do
  desc "Charge les empreintes des cartes QR code imprimées à l'avance (QR_DIGESTS = JSON e-mail → empreinte)"
  task load: :environment do
    digests = JSON.parse(ENV.fetch("QR_DIGESTS"))
    digests = digests.fetch("empreintes") if digests.key?("empreintes")
    dry = ENV["DRY"].present?
    done = 0
    digests.each do |email, digest|
      user = User.find_by(email: email)
      reason = if user.nil? then "compte introuvable"
               elsif !user.qr_allowed? then "admin ou chargé qualité"
               elsif user.disabled? then "compte désactivé"
               elsif user.qr_code? then "a déjà un QR code"
               elsif !digest.match?(/\A\h{64}\z/) then "empreinte invalide"
               end
      if reason
        puts "[QR code] #{email} : ignoré (#{reason})"
        next
      end
      user.update!(qr_token_digest: digest, qr_created_at: Time.current) unless dry
      done += 1
    end
    puts "[QR code] #{done} carte(s) #{dry ? 'à charger (essai : rien n\'a été écrit)' : 'chargée(s)'} sur #{digests.size}"
  end
end
