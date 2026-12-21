# Productivité (saturation = temps de gamme produit ÷ temps payé) : horaires payés, pause,
# cible et temps de gamme, réglables par un admin comme les objectifs. Heures en minutes
# depuis minuit. Les temps de gamme des catégories sont préremplis avec des valeurs
# provisoires (Category::PROVISIONAL_GAMMES), à remplacer par les temps chronométrés.
class AddProductivitySettings < ActiveRecord::Migration[8.1]
  def up
    add_column :quality_settings, :target_saturation, :integer, default: 80, null: false
    add_column :quality_settings, :am_start, :integer, default: 510, null: false   # 8h30
    add_column :quality_settings, :am_end, :integer, default: 765, null: false     # 12h45
    add_column :quality_settings, :am_cutoff, :integer, default: 780, null: false  # 13h00, déconnexion automatique
    add_column :quality_settings, :pm_start, :integer, default: 810, null: false   # 13h30
    add_column :quality_settings, :pm_end, :integer, default: 1005, null: false    # 16h45
    add_column :quality_settings, :pm_cutoff, :integer, default: 1020, null: false # 17h00
    add_column :quality_settings, :break_minutes, :integer, default: 15, null: false
    add_column :quality_settings, :rework_percent, :integer, default: 50, null: false
    add_column :quality_settings, :discard_minutes, :decimal, precision: 5, scale: 1, default: "5.0", null: false
    add_column :categories, :gamme_minutes, :decimal, precision: 5, scale: 1

    Category.reset_column_information
    Category.fill_provisional_gammes!
  end

  def down
    remove_column :categories, :gamme_minutes
    %i[target_saturation am_start am_end am_cutoff pm_start pm_end pm_cutoff break_minutes rework_percent discard_minutes].each do |column|
      remove_column :quality_settings, column
    end
  end
end
