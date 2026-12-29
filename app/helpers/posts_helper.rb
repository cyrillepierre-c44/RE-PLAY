# Ce que les écrans montrent selon le poste tenu.
module PostsHelper
  # Au TRI on prépare des caisses : pas de liste de jouets (demandé par Cyrille le 29/12/2026).
  def toys_menu? = !(user_signed_in? && current_user.at?(:tri))

  # Rappel des non-conformités hors du poste VALO : les jouets refusés que la personne a en
  # charge, le plus ancien d'abord. Quel que soit le poste où le management l'a affectée, elle
  # doit savoir qu'elle a des jouets à reprendre, même si elle ne peut pas le faire tout de
  # suite (au poste VALO et pour le chargé qualité ou l'admin, la liste « À reprendre » suffit).
  def rework_reminder
    return [] unless user_signed_in? && !current_user.can_valorise? && !current_user.lead?

    @rework_reminder ||= Toy.review.held_by(current_user).includes(:quality_checks)
                            .sort_by { |toy| toy.open_check&.created_at || toy.updated_at }
  end
end
