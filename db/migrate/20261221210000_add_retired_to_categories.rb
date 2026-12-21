# Nouvelles catégories de construction demandées par Enjoué le 21/12/2026 : Playmobil,
# Petites briques LEGO, Briques : Mega Bloks, Abrick, Briques : Duplo, Autres jeux de
# construction. On ne supprime jamais une catégorie (ses caisses partiraient avec elle) :
# « Jeux de construction » est renommée, « Lego & Playmobil » est retirée de la saisie
# (`retired`) et garde ses jouets déjà partis. Les jouets en stock sont reclassés à part.
class AddRetiredToCategories < ActiveRecord::Migration[8.1]
  NEW = { "Playmobil" => "fa-person", "Petites briques LEGO" => "fa-cubes",
          "Briques : Mega Bloks, Abrick" => "fa-cubes-stacked", "Briques : Duplo" => "fa-cube" }.freeze

  def up
    add_column :categories, :retired, :boolean, default: false, null: false
    Category.reset_column_information
    old = Category.find_by(name: "Lego & Playmobil")
    return unless old # base sans ces catégories (démonstration, tests) : rien à convertir

    old.update_columns(retired: true)
    Category.where(name: "Jeux de construction").update_all(name: "Autres jeux de construction")
    NEW.each { |name, icon| Category.find_or_create_by!(name: name) { |category| category.icon = icon } }
    Category.fill_provisional_gammes!
  end

  def down
    Category.where(name: "Autres jeux de construction").update_all(name: "Jeux de construction")
    remove_column :categories, :retired
  end
end
