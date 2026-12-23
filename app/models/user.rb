class User < ApplicationRecord
  # Include default devise modules. Others available are:
  # :confirmable, :lockable, :timeoutable, :trackable and :omniauthable
  devise :database_authenticatable, :registerable,
         :recoverable, :rememberable, :validatable,
         :lockable, :timeoutable

  def active_for_authentication?
    super && !disabled?
  end

  def inactive_message
    disabled? ? :disabled : super
  end

  # « Prénom Nom », tiré de l'adresse e-mail attribuée par Enjoué (prenom.nom@…), qui sert
  # d'identifiant : il n'y a pas d'autre champ de nom. Les prénoms composés gardent leur tiret.
  def full_name
    email.to_s.split("@").first.to_s.split(/[._]/).compact_blank
         .map { |part| part.split("-").map(&:capitalize).join("-") }.join(" ")
  end
end
