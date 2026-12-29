# Reprise de la matrice de compétences (décidée avec Cyrille le 29/12/2026). Peut être
# relancée : elle n'ajoute que ce qui manque et ne décoche jamais rien.
# Les anciens admins qui ne restent pas admin (ils l'étaient pour contrôler et fixer les prix)
# reçoivent CONTROLE QUALITE et PRIX, puis perdent la case « Admin » — dans la même
# transaction, pour qu'aucun ne se retrouve sans admin ni postes.
#   bin/rails skills:seed          → écrit, une ligne par personne
#   bin/rails skills:seed DRY=1    → montre sans écrire
namespace :skills do
  desc "Coche la matrice de départ : VALO et TRI pour tous, CQ et PRIX pour les anciens admins, qui ne sont plus admin"
  task seed: :environment do
    kept_admins = %w[gilles.malandrin@enjoue.org elea.moimeaux@enjoue.org sandrine.velours@enjoue.org
                     jeanne.pizot@enjoue.org cyrille.pierre@gmail.com marc.thomas5608@gmail.com]
    quality_managers = %w[sarah.benhommane@enjoue.org]
    dry = ENV["DRY"].present?
    categories = Skill.categories
    User.where(disabled: false).order(:email).each do |user|
      if quality_managers.include?(user.email)
        was_admin = user.admin?
        user.update!(quality_manager: true, admin: false) unless dry
        puts "[Matrice] #{user.email} : chargé qualité (tous les postes)#{' — n\'est plus admin' if was_admin}"
        next
      end
      if kept_admins.include?(user.email)
        puts "[Matrice] #{user.email} : reste admin (tous les postes)"
        next
      end

      was_admin = user.admin?
      posts = was_admin ? %w[tri valo cq prix] : %w[tri valo]
      existing = user.skills.pluck(:category_id, :post).to_set
      added = 0
      User.transaction do
        posts.each do |post|
          categories.each do |category|
            next unless Skill.offered?(category, post)
            next if existing.include?([category.id, post])

            user.skills.create!(category: category, post: post) unless dry
            added += 1
          end
        end
        user.update!(admin: false) if was_admin && !dry
      end
      puts "[Matrice] #{user.email} : #{posts.map { |post| Skill.label(post) }.join(', ')} — #{added} case(s) ajoutée(s)" \
           "#{' — n\'est plus admin' if was_admin}"
    end
    puts dry ? "Essai : rien n'a été écrit." : "Terminé."
  end
end
