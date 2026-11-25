class ProjetLevier < ApplicationRecord
  # [heures, budget HT] de chaque levier, par module (levier n° = rang + 1).
  # Mêmes chiffres que dans la vue pages/projet et dans recap_controller.js.
  BAREME = {
    "A" => [[20, 1800], [25, 2250], [45, 4050], [25, 2250], [43, 3870]],
    "B" => [[25, 2250], [35, 3150], [55, 4950], [38, 3420], [40, 3600]],
    "C" => [[15, 1350], [20, 1800], [35, 3150], [20, 1800], [19, 1710]]
  }.freeze

  # Devis figés (/projet/:devis) : une sélection de leviers arrêtée une fois
  # pour toutes, sans suivi ni interrupteurs, indépendante de l'état en base.
  DEVIS_FIGES = {
    "industrie-31950" => {
      nom: "Projet Industrie 31950",
      numero: "2026-RPV2-02",
      date: "25/11/2026",
      periode: "2027",
      periodes: { "A" => "T1 2027", "B" => "T2 – T3 2027", "C" => "T4 2027" },
      # Module D (formation, 2 500 € HT) absent : la prestation doit totaliser 31 950 € HT.
      leviers: { "A" => [3, 5], "B" => [1, 2, 3, 4, 5], "C" => [3, 4, 5], "D" => [] }
    }
  }.freeze

  validates :module_code, presence: true, inclusion: { in: %w[A B C D] }
  validates :numero, presence: true, inclusion: { in: 1..5 }
  validates :progression, numericality: { in: 0..100 }
  validates :module_code, uniqueness: { scope: :numero }

  # Leviers d'un devis figé, non enregistrés : { ["A", 3] => levier, … }
  def self.figes(devis)
    { "A" => 1..5, "B" => 1..5, "C" => 1..5, "D" => 1..2 }.flat_map do |mod, nums|
      nums.map { |num| [[mod, num], new(module_code: mod, numero: num, actif: devis[:leviers][mod].include?(num))] }
    end.to_h
  end

  # Heures et budget des leviers actifs : { "A" => [88, 7920], … }
  def self.totaux(leviers)
    BAREME.to_h do |mod, lignes|
      actifs = lignes.each_with_index.select { |_, i| leviers[[mod, i + 1]]&.actif }.map(&:first)
      [mod, [actifs.sum(&:first), actifs.sum(&:last)]]
    end
  end
end
