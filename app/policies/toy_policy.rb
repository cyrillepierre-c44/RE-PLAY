# Droits sur les jouets : ils suivent le poste tenu (User#at?, diapositive 21 du point de
# décision du 04/12/2026) et, au contrôle qualité et au prix, les catégories cochées dans
# la matrice de compétences.
class ToyPolicy < ApplicationPolicy
  class Scope < ApplicationPolicy::Scope
    def resolve
      if user.lead?
        scope.all
      elsif user.at?(:cq, :prix)
        # Les jouets des catégories non cochées sont cachés.
        ids = user.category_ids_for
        ids.nil? ? scope.all : scope.where(category_id: ids)
      else
        # ses jouets (il a agi dessus) + ceux qu'on lui a confiés
        scope.where(id: Action.where(actionable_type: "Toy", user: user).select(:actionable_id))
             .or(scope.where(assignee_id: user.id))
      end
    end
  end

  def index?
    true
  end

  def show?
    user.lead? || involved? || desk_access?
  end

  # Sortir un jouet d'une caisse : poste VALO (la catégorie de la caisse est vérifiée
  # par le contrôleur, Box#open_to?).
  def new?
    user.can_valorise?
  end

  def create?
    user.can_valorise?
  end

  def quick_discard?
    user.can_valorise?
  end

  def edit?
    update?
  end

  # Valoriser ou reprendre son jouet : poste VALO. L'admin corrige n'importe quelle fiche.
  def update?
    user.chief? || (user.can_valorise? && involved?)
  end

  # Mettre un jouet à la corbeille : l'admin, ou le valoriste pour un jouet à lui (comme
  # avant les postes). Vider la corbeille pour de bon reste réservé à l'admin (purge_deleted?).
  def destroy?
    user.chief? || (user.can_valorise? && involved?)
  end

  def restore?
    user.lead? || control_access? || (user.can_valorise? && involved?)
  end

  def toggle_sold?
    user.lead? || involved?
  end

  # Contrôler : poste CONTROLE QUALITE, pour un jouet en attente d'une catégorie cochée,
  # et jamais un jouet qu'on a valorisé soi-même. Chargé qualité et admin contrôlent
  # tout, arbitrent, et rectifient un jouet déjà en vente.
  def verify?
    return false if record.pricing? # accepté : la suite se joue au poste PRIX
    return true if user.lead?

    user.at?(:cq) && record.pending? && user.open_category?(record.category) && !own_work?
  end

  def confirm_verify?
    verify?
  end

  # Fixer le prix : poste PRIX, pour un jouet accepté au contrôle (ou déjà en vente et
  # pas encore vendu, pour corriger) d'une catégorie cochée.
  def price?
    return false unless record.pricing? || (record.market? && !record.sold?)

    user.lead? || (user.at?(:prix) && user.open_category?(record.category))
  end

  def confirm_price?
    price?
  end

  # Confier le jouet à un autre opérateur (opérateur absent).
  def reassign?
    user.lead?
  end

  # Corriger ou annuler un refus du contrôle qualité pas encore retraité.
  def edit_refusal? = control_access?
  def update_refusal? = control_access?
  def cancel_refusal? = control_access?

  def purge_deleted?
    user.chief?
  end

  def refresh_price?
    user.chief? || (user.at?(:prix) && user.open_category?(record.category))
  end

  def refresh_missing_prices?
    user.chief?
  end

  def refresh_prices_status?
    user.chief?
  end

  def cancel_price_refresh?
    user.chief?
  end

  private

  # L'utilisateur a agi sur le jouet, ou on le lui a confié.
  def involved?
    record.assignee_id == user.id || record.actions.where(user: user).any?
  end

  # Le jouet qu'on a valorisé soi-même.
  def own_work?
    record.operator_id == user.id
  end

  # Au poste CONTROLE QUALITE ou PRIX : les jouets de ses catégories.
  def desk_access?
    user.at?(:cq, :prix) && user.open_category?(record.category)
  end

  # Corriger ou annuler un refus : au poste où il a été prononcé.
  def control_access?
    return true if user.lead?

    stage = record.open_check&.stage || "cq"
    user.at?(stage) && user.open_category?(record.category)
  end
end
