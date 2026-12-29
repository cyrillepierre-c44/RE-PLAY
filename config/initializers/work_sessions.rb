# Heure de connexion gardée dans la session (y compris pour une connexion par « se souvenir
# de moi »), pour la déconnexion automatique de 13h00 et 17h00 ; à la déconnexion, la session
# de travail en cours est fermée.
Warden::Manager.after_set_user except: :fetch do |_user, auth, opts|
  auth.raw_session["signed_in_at"] = Time.current.to_i if opts[:scope] == :user
end

Warden::Manager.before_logout do |user, auth, opts|
  next unless opts[:scope] == :user

  auth.raw_session.delete("signed_in_at")
  WorkSession.close_all!(user) if user
end
