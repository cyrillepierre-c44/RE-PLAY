# Catalogue des causes de non-conformité, unifié avec Enjoué le 16/11/2026
# (tableur « Jouets à revaloriser » du client + critères historiques de l'appli
# + consignes du TRI). Les clés sont stockées en base : ne pas les renommer.
#
# - CQ : problèmes détectés au contrôle qualité (refus → revalorisation, ou rebut).
#   `retired: true` = cause qui n'est plus proposée à la saisie (« Prix » et
#   « Catégorie », retirées le 11/12/2026 à la demande du client) mais qui reste
#   lisible dans l'historique et le tableau de bord : CQ_OFFERED est la liste à cocher.
#   Les six critères du jouet (Propre, Complet…) ne sont plus modifiés par un refus :
#   ils gardent ce que l'opérateur a saisi, les causes disent ce que le contrôle a vu.
# - DISCARD : causes du jet à l'entrée de la VALO. `tri: true` = le TRI aurait dû
#   écarter le jouet (affiche « Objets non acceptés au TRI ») : compte contre le
#   Bon du 1er coup du TRI. `tri: false` = découvert à la VALO, le TRI ne le
#   vérifie pas (complétude, propreté, langue…).
class QualityCause
  Cause = Struct.new(:key, :label, :icon, :help, :tri, :retired, keyword_init: true)

  CQ = [
    { key: "completude",  label: "Complétude", icon: "fa-list-check",
      help: "Il manque des pièces, la règle ou un élément du jeu." },
    { key: "abime",       label: "Abîmé / déchiré", icon: "fa-heart-crack", help: "Jouet ou boîte abîmé, déchiré, décollé." },
    { key: "nettoyage",   label: "Nettoyage", icon: "fa-soap",
      help: "Le jouet ou la boîte est encore sale." },
    { key: "panne",       label: "Ne fonctionne pas", icon: "fa-gamepad",
      help: "Le jouet ne marche pas ou n'est pas jouable." },
    { key: "incoherence", label: "Incohérence",       icon: "fa-shuffle",
      help: "Le lot mélange des éléments qui ne vont pas ensemble." },
    { key: "photo",       label: "Impression photo",  icon: "fa-camera",
      help: "La photo imprimée qui sert à l'utilisateur (par exemple le modèle d'un puzzle) manque ou n'est pas bonne." },
    { key: "prix",        retired: true, label: "Prix", icon: "fa-euro-sign", help: "Le prix ne correspond pas au jouet." },
    { key: "securite",    label: "Sécurité", icon: "fa-triangle-exclamation",
      help: "Danger pour l'enfant : coupant, petites pièces, rouille." },
    { key: "categorie",   retired: true, label: "Catégorie", icon: "fa-tag",
      help: "Le jouet n'est pas dans la bonne catégorie." },
    { key: "ce",          label: "CE / marque", icon: "fa-award",
      help: "Pas de marquage CE ni de marque connue." },
    { key: "langue",      label: "Pas en français", icon: "fa-flag",
      help: "Le jeu ou le livre n'est pas en français." }
  ].map { |attrs| Cause.new(**attrs) }.freeze

  DISCARD = [
    { key: "sans_ce",        tri: true,  label: "Sans CE",           icon: "fa-award", help: "Pas de marquage CE." },
    { key: "publicitaire",   tri: true,  label: "Publicitaire",      icon: "fa-bullhorn",
      help: "Jouet publicitaire ou promotionnel (McDonald's, Quick…)." },
    { key: "trop_abime",     tri: true,  label: "Trop abîmé",        icon: "fa-heart-crack",
      help: "Cassé, recollé, mordu ; peluche déchirée ; livre abîmé." },
    { key: "dangereux",      tri: true,  label: "Dangereux",         icon: "fa-triangle-exclamation",
      help: "Plastique coupant, peinture écaillée, rouille." },
    { key: "personnalise",   tri: true,  label: "Personnalisé",      icon: "fa-signature",
      help: "Prénom gravé, étiquette cousue, ou jouet fait maison." },
    { key: "electronique",   tri: true,  label: "Électronique HS",   icon: "fa-battery-empty",
      help: "Ne s'allume plus, ou piles qui ont coulé." },
    { key: "puzzle",         tri: true,  label: "Puzzle refusé",     icon: "fa-puzzle-piece",
      help: "Plus de 60 pièces (65 pour les grosses pièces type Djeco), ou sans boîte." },
    { key: "livre",          tri: true,  label: "Livre refusé",      icon: "fa-book",
      help: "Pas pour l'âge visé, ou contenu inapproprié." },
    { key: "hors_perimetre", tri: true,  label: "Pas un jouet",      icon: "fa-ban",
      help: "Sac, décoration, puériculture, trop volumineux, CD ou DVD." },
    { key: "incomplet",      tri: false, label: "Incomplet",         icon: "fa-list-check",
      help: "Il manque trop de pièces pour le vendre." },
    { key: "sale",           tri: false, label: "Trop sale",         icon: "fa-soap", help: "Impossible à nettoyer." },
    { key: "pas_francais",   tri: false, label: "Pas en français",   icon: "fa-flag",
      help: "Le jeu ou le livre n'est pas en français." },
    { key: "en_panne",       tri: false, label: "Ne fonctionne pas", icon: "fa-gamepad",
      help: "Jouet non électronique qui ne marche pas." }
  ].map { |attrs| Cause.new(**attrs) }.freeze

  # Refus sans cause : n'existe que dans l'historique reconstruit (avant le suivi
  # qualité, on pouvait refuser sans rien cocher). Jamais proposé à la saisie.
  UNKNOWN = Cause.new(key: "inconnue", label: "Cause non renseignée", icon: "fa-circle-question",
                      help: "Refus d'avant le suivi qualité, sans cause enregistrée.").freeze

  CQ_KEYS = CQ.map(&:key).freeze
  # Causes proposées à la saisie (sans celles qui ont été retirées).
  CQ_OFFERED = CQ.reject(&:retired).freeze
  DISCARD_KEYS = DISCARD.map(&:key).freeze
  TRI_KEYS = DISCARD.select(&:tri).map(&:key).freeze

  def self.discard(key) = DISCARD.find { |c| c.key == key }

  # Vérifications du TRI à cocher à la création d'une caisse : le pendant positif
  # des neuf raisons d'écarter que le TRI doit éviter (mêmes clés, mêmes pictogrammes).
  TRI_CHECKS = {
    "sans_ce" => ["Marquage CE", "Chaque jouet porte le marquage CE."],
    "publicitaire" => ["Pas de pub", "Aucun jouet publicitaire ou promotionnel."],
    "trop_abime" => ["Bon état", "Rien de cassé, recollé, mordu, déchiré."],
    "dangereux" => ["Sans danger", "Rien de coupant, d'écaillé ou de rouillé."],
    "personnalise" => ["Pas personnalisé", "Pas de prénom gravé, pas de fait maison."],
    "electronique" => ["Électronique OK", "Les jouets à piles fonctionnent, piles saines."],
    "puzzle" => ["Puzzles OK", "60 pièces au plus (65 pour les grosses pièces type Djeco), avec leur boîte."],
    "livre" => ["Livres OK", "Pour l'âge visé, propres, non abîmés."],
    "hors_perimetre" => ["Que des jouets", "Pas de sac, déco, puériculture, CD ou DVD."]
  }.map { |key, (label, help)| Cause.new(key: key, label: label, help: help, icon: discard(key).icon, tri: true) }.freeze
  TRI_CHECK_KEYS = TRI_CHECKS.map(&:key).freeze

  def self.cq(key) = CQ.find { |c| c.key == key }
  def self.cq_labels(keys) = Array(keys).filter_map { |k| cq(k)&.label }
  def self.discard_labels(keys) = Array(keys).filter_map { |k| discard(k)&.label }
end
