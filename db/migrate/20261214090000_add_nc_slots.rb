# Étagère des non-conformités (mise en place le 15/12/2026) : au refus du 1er
# tour, le contrôle qualité choisit l'emplacement où il pose le jouet (NC 1, NC 2…)
# et l'opérateur le lit sur le bandeau « CQ refusé ». L'emplacement est porté par
# le contrôle refusé : il se libère de lui-même quand le jouet est retraité.
# Le nombre d'emplacements se règle au tableau de bord, avec les objectifs.
class AddNcSlots < ActiveRecord::Migration[8.1]
  def change
    add_column :quality_settings, :nc_slots, :integer, null: false, default: 14
    add_column :quality_checks, :nc_slot, :integer
  end
end
