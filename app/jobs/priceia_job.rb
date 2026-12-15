class PriceiaJob < ApplicationJob
  queue_as :default

  MODEL = "claude-haiku-5-5".freeze
  # Tarif Claude Haiku 5.5 (prompts ≤ 100K jetons), en $ par million de jetons : sert
  # uniquement à afficher le coût estimé de chaque calcul dans les logs.
  INPUT_PRICE_PER_MTOK = 0.10
  OUTPUT_PRICE_PER_MTOK = 0.50

  # Le modèle a refusé de répondre (stop_reason « refusal ») : traité comme une image refusée.
  class PricingRefused < StandardError; end

  # On exécute les jobs de pricing un par un pour rester sous les limites
  # de débit de l'API Claude
  limits_concurrency to: 1, key: "priceia"

  # et on retente avec un délai croissant si l'API rate-limite quand même
  retry_on Anthropic::Errors::RateLimitError, wait: :polynomially_longer, attempts: 8

  # Les pannes passagères de l'API (500, 529 « overloaded », coupures réseau, délais dépassés) sont
  # déjà retentées 2 fois par la gem anthropic, mais à quelques secondes d'écart : on laisse au
  # fournisseur le temps de revenir avant de lever une vraie erreur pour Sentry.
  # (APITimeoutError hérite d'APIConnectionError.)
  retry_on Anthropic::Errors::InternalServerError, Anthropic::Errors::APIConnectionError,
           wait: :polynomially_longer, attempts: 5

  # Une image refusée par l'API (400 : image illisible ou introuvable, contenu refusé) le sera à
  # chaque essai : on ne réessaie pas, on le dit à l'opérateur sur la fiche du jouet et on prévient
  # Sentry en simple avertissement — ce n'est pas une panne, c'est un jouet à tarifer à la main.
  # Même traitement quand le modèle refuse de répondre (stop_reason « refusal », voir #perform).
  discard_on Anthropic::Errors::BadRequestError, PricingRefused do |job, error|
    toy_id = job.arguments.first
    Toy.find_by(id: toy_id)&.mark_pricing_blocked!
    Rails.logger.warn("PriceiaJob : estimation refusée pour le jouet #{toy_id} — #{error.message}")
    if defined?(Sentry) && Sentry.initialized?
      Sentry.capture_message("PriceiaJob : image refusée par le fournisseur (jouet #{toy_id}) — #{error.message.to_s.first(300)}",
                             level: :warning)
    end
  end

  # Client de l'API Claude (clé lue dans ENV["ANTHROPIC_API_KEY"]) ; redéfini dans les tests.
  def self.client
    @client ||= Anthropic::Client.new
  end

  # La photo part en lien quand elle est hébergée (Cloudinary, en production) : l'API la télécharge.
  # Sur le disque local (développement, tests), elle n'a pas d'adresse publique : on envoie le fichier.
  # Comparaison sur le nom de la classe : en production, Rails ne charge que le service configuré
  # (Cloudinary) et la constante ActiveStorage::Service::DiskService n'existe pas (NameError le 07/12/2026).
  def self.photo_by_url?(photo)
    photo.service.class.name != "ActiveStorage::Service::DiskService"
  end

  def perform(toy_id, french:, ce_mark:, safe:, clean:, complete:, playable:)
    toy = Toy.find(toy_id)
    # Jouet enregistré sans photo : rien à montrer à l'IA. Avant le 30/11/2026 l'appel partait
    # avec une adresse vide → 400, et la fiche annonçait à tort une « image refusée »
    # (32 avertissements Sentry en un mois). Le prix sera calculé quand la photo sera ajoutée.
    unless toy.photo.attached?
      Rails.logger.info("PriceiaJob : J#{toy_id} sans photo, pas de calcul")
      return
    end

    message = self.class.client.messages.create(
      model: MODEL,
      # la réflexion du modèle compte dans max_tokens : on laisse de la marge pour un prix d'un mot
      max_tokens: 2048,
      # effort bas : tâche courte, on limite la réflexion (et donc le coût)
      output_config: { effort: :low },
      messages: [{
        role: "user",
        content: [
          { type: "image", source: photo_source(toy.photo) },
          { type: "text", text: system_prompt(french, ce_mark, safe, clean, complete, playable, toy.operator_note) }
        ]
      }]
    )
    raise PricingRefused, "refus du modèle (#{message.stop_details&.category || 'sans catégorie'})" if message.stop_reason == :refusal

    # la réponse peut commencer par des blocs de réflexion : on ne lit que le texte
    answer = message.content.select { |block| block.type == :text }.map(&:text).join
    price = answer[/\d+/]
    criteria = criteria_summary(french, ce_mark, safe, clean, complete, playable)
    if price
      toy.update(price: price.to_i)
      toy.clear_pricing_blocked!
      Rails.logger.info("PriceiaJob : J#{toy_id} → #{price.to_i} € (#{criteria}) — #{usage_summary(message.usage)}")
    else
      # L'IA a répondu sans chiffre (par exemple « ce n'est pas un jouet », J1612 le 15/12/2026) :
      # la relancer redonnerait la même réponse. La fiche passe « prix à saisir », comme pour
      # une image refusée, et sort du bandeau violet des prix manquants.
      toy.mark_pricing_blocked!
      Rails.logger.warn("PriceiaJob : J#{toy_id} réponse sans prix (#{criteria}) — #{answer.first(200).inspect} — " \
                        "#{usage_summary(message.usage)}")
    end
  end

  private

  def photo_source(photo)
    return { type: "url", url: photo.url } if self.class.photo_by_url?(photo)

    { type: "base64", media_type: photo.content_type, data: Base64.strict_encode64(photo.download) }
  end

  # Critères qui font baisser le prix, pour lire les logs d'un coup d'œil ; « parfait état » sinon.
  def criteria_summary(french, ce_mark, safe, clean, complete, playable)
    maluses = { "pas en français" => french, "sans CE ni marque" => ce_mark, "sécurité non vérifiée" => safe,
                "sale" => clean, "incomplet" => complete, "non jouable" => playable }
              .reject { |_label, ok| ok }.keys
    maluses.any? ? maluses.join(", ") : "parfait état"
  end

  # Jetons consommés (réflexion du modèle incluse dans la sortie) et coût estimé.
  def usage_summary(usage)
    return "consommation inconnue" unless usage

    cost = ((usage.input_tokens * INPUT_PRICE_PER_MTOK) + (usage.output_tokens * OUTPUT_PRICE_PER_MTOK)) / 1_000_000
    "#{usage.input_tokens} + #{usage.output_tokens} jetons, ≈#{format('%.5f', cost)} $"
  end

  def system_prompt(french, ce_mark, safe, clean, complete, playable, operator_note = nil)
    note_part = operator_note.present? ? "\n    Note de l'opérateur (à prendre en compte pour ajuster le prix) : \"#{operator_note}\"." : ""

    "Tu es un expert en reconditionnement et revente de jouets d'occasion pour des ateliers français solidaires.
    On te demande d'estimer un prix de revente pour un jouet d'occasion reconditionné.

    Méthode de calcul à suivre dans cet ordre de priorité :
    1. Si le prix neuf est disponible pour ce jouet, divise-le par 2 pour obtenir le prix de base.
    2. Sinon, aligne-toi sur le prix du marché de l'occasion (leboncoin, vinted, ebay fr) pour un jouet similaire en bon état.
    3. Ajuste ensuite ce prix de base selon les critères d'état et la note de l'opérateur ci-dessous.

    Critères d'état du jouet :
    - Jeu en français : #{french ? 'oui' : 'non'} #{'(malus : moins attractif pour le marché français)' unless french}
    - Marquage CE ou marque connue : #{ce_mark ? 'oui' : 'non'} #{'(malus : moins rassurant pour les parents)' unless ce_mark}
    - Sécurité vérifiée : #{safe ? 'oui' : 'non'} #{'(malus significatif : risque perçu élevé)' unless safe}
    - Propreté : #{clean ? 'propre' : 'sale'} #{'(malus : doit être nettoyé)' unless clean}
    - Complétude : #{complete ? 'complet' : 'incomplet'} #{'(malus fort : pièces manquantes, beaucoup moins vendable)' unless complete}
    - Jouabilité : #{playable ? 'jouable' : 'non jouable'} #{'(malus fort : jouet inutilisable)' unless playable}#{note_part}

    Réponds uniquement avec un nombre entier en euros, sans texte ni symbole. Exemple : 8"
  end
end
