# Postes, matrice de compétences et droits — chantier lancé le 29/12/2026

Demandé par Cyrille le 29/12/2026. Référence des droits : diapositive 21 de
`Enjoue_Point_de_decision_4_decembre_2026 rev5.pptx` (dossier `Réunions et points d'étape`).
But : donner à chacun les seuls écrans de son poste, et compter le temps de travail par poste
pour un dénominateur de productivité plus juste.

**Rien n'est déployé** : Cyrille déploie à la rentrée de janvier 2027, après avoir prévenu
l'équipe. Trois migrations (`CreateSkills`, `CreateWorkSessions`, `AddPricingStep`) : hors des
heures de travail. Après le déploiement : `bin/rails skills:seed DRY=1`, puis sans `DRY`, puis
supprimer les quatre comptes inutiles (manag_qual, centaurbike.gestion, employe, le doublon
zeina.hijazi@enjou.org) après les avoir montrés à Cyrille.

## Vocabulaire

- **Postes** (`Skill::POSTS`) : `tri`, `valo`, `cq` (CONTROLE QUALITE), `prix`. Deux rôles sans
  catégorie s'y ajoutent à la connexion (`WorkSession::POSTS`) : `charge_qualite`, `admin`.
  Les clés sont en base : ne pas les renommer.
- **Rôle** ≠ **poste**. `users.admin` et `users.quality_manager` sont des rôles : ils disent
  quels postes la personne peut choisir (tous) et que toutes les catégories lui sont ouvertes.
  Les droits, eux, suivent le poste tenu.
- ADMIN : Gilles Malandrin, Elea Moimeaux, Sandrine Velours, Jeanne Pizot, Cyrille, Marc Thomas.
  CHARGE QUALITE : Sarah Benhommane. Les autres anciens admins l'étaient pour contrôler et
  fixer les prix.

## Lot 1 — Matrice de compétences (pull request #140)

`Skill` = une case cochée : personne × catégorie × poste (`granted_by` = qui l'a cochée). Une
case cochée dans la colonne d'un poste donne droit au poste (`User#posts`). Écrans : `/users`
(pastilles des postes) et `/users/:id/skills` (matrice ; « Grosses pièces » seulement au TRI,
catégories retirées absentes, âges rangés dans l'ordre des nombres). Chargé qualité et admin
cochent la matrice et gèrent les comptes ; nommer un admin ou un chargé qualité reste à
l'admin. Cocher écrit dans le journal Rails, **pas** dans `actions` (toute action compte comme
une demi-journée payée dans `Productivity`). Reprise : `bin/rails skills:seed` (TRI et VALO
pour tous, CQ et PRIX pour les anciens admins, Sarah chargée qualité ; ne décoche jamais).

## Lot 2 — Choix du poste et déconnexion automatique (pull request #141)

Après la connexion, `ApplicationController#require_post` envoie sur `/poste`
(`work_sessions#new`, gros boutons colorés) toute personne qui a plusieurs postes
(`User#login_posts`) ; un seul poste : pris d'office ; aucune case cochée : rien n'est demandé
(et la personne ne peut rien faire d'autre que regarder ses jouets). La pastille de la barre du
haut rouvre le choix ; changer de poste ferme la session précédente. `WorkSession` : personne,
poste, début, fin — lue en base (`WorkSession.current_for`), pas dans le cookie.
**Déconnexion automatique à 13h00 et 17h00** (`QualitySetting#am_cutoff` / `#pm_cutoff`,
`enforce_auto_logout`, heure de connexion posée par `config/initializers/work_sessions.rb`) :
seulement sur une page qu'on ouvre ; un formulaire envoyé à 13h01 est encore enregistré, avec
le poste de la session du jour (`WorkSession.last_open_for`). Une session oubliée ouverte ne
dure jamais au-delà de la déconnexion suivante (`WorkSession#ends_at`).

## Lot 3 — Les droits suivent le poste (branche `droits-par-poste`)

`User#current_post` est posé à chaque requête. Prédicats (`app/models/user.rb`) :

- `lead?` — poste admin ou chargé qualité : voit tous les jouets, tableau de bord complet,
  comptes et matrice, arbitrage, confier un jouet, contrôler n'importe quel jouet.
- `chief?` — poste admin : corriger n'importe quelle fiche, vider la corbeille, export CSV,
  réglages (objectifs, productivité), devis, recalcul des prix IA en masse, nommer un admin.
- `can_sort?` (tri, chargé qualité, admin) : créer une caisse. Marquer une caisse vide reste
  ouvert à tous.
- `can_valorise?` (valo, admin) : sortir un jouet, le jeter à la sortie de la caisse, le
  valoriser, le reprendre, mettre son propre jouet à la corbeille.
- `can_control?` (cq, chargé qualité, admin) ; `can_price?` (prix, chargé qualité, admin).

Décisions de Cyrille (29/12/2026) :

- **Un admin ou un chargé qualité à un poste d'atelier n'a que les écrans de ce poste.**
- **Blocage par catégorie** (`User#category_ids_for`, `#open_category?`) : TRI — la caisse ne
  se crée que pour une catégorie cochée (liste du formulaire limitée, refus dit dans le
  formulaire) ; VALO — les caisses des catégories non cochées n'apparaissent pas
  (`Box.open_to`, `BoxPolicy::Scope`), sauf celles qui ne donnent pas de catégorie au jouet
  (« Grosses pièces », catégorie retirée, construction d'avant le découpage), où le
  formulaire du jouet ne propose que ses catégories ; CQ et PRIX — les jouets des autres
  catégories sont cachés (`ToyPolicy::Scope`).
- **On ne contrôle pas un jouet qu'on a valorisé** (`operator_id`), sauf chargé qualité et
  admin : il n'est ni proposé ni contrôlable.
- **« Les NC avant tout »** ne bloque qu'au poste VALO ; aux autres postes, la liste « À
  reprendre » rappelle de passer au poste VALO.
- **Étape PRIX séparée**, même pour une personne qui a les deux postes (elle change de
  poste). Le contrôle accepte → statut `pricing` (« Prix à fixer », onglet violet) ; le poste
  PRIX (`toys#price`, `#confirm_price`, même écran que le contrôle, `QualityControl#price`)
  saisit `real_price` → `market`, et garde qui et quand (`toys.priced_by`, `priced_at`,
  ligne `[PRIX]` dans le journal). Il peut corriger le prix d'un jouet en vente pas encore
  vendu. Il ne jette pas. **Un refus au PRIX** = `QualityCheck` `refused` avec
  `stage: "prix"` : mêmes causes, même étagère des NC, le jouet retourne chez le valoriste et
  le refus lui est compté ; l'historique du tour dit « refusé au PRIX » ; le poste PRIX peut
  corriger ou annuler son propre refus (le jouet redevient « Prix à fixer »). L'arbitrage
  « vendre en l'état » mène lui aussi à « Prix à fixer ».
- **Tableau de bord** : complet pour le chargé qualité et l'admin ; les autres voient « Mes
  résultats » (`pages#my_results`, même adresse `/dashboard`) : Bon du 1er coup, refus reçus,
  à reprendre, saturation, graphique de saturation et liste de leurs refus. La fenêtre de
  détail (`quality_detail`) est forcée sur eux-mêmes. Réglages et export : admin seulement.

Choix faits sans le client, à lui confirmer :

- Le valoriste met toujours son propre jouet à la corbeille (comme avant) alors que la
  diapositive 21 réserve « supprimer un jouet » à l'admin ; vider la corbeille pour de bon
  reste à l'admin.
- Le chargé qualité peut fixer un prix et créer une caisse depuis son poste.
- Le tableau de bord complet ne distingue pas encore les refus du PRIX de ceux du contrôle
  (ils sont comptés ensemble) ; « Mes résultats » ne montre que la valorisation, pas encore
  de chiffres propres au TRI, au contrôle ou au prix (lot 4).

## Suite

- Lot 4 : temps payé par poste (`work_sessions`) dans `Productivity`, premiers indicateurs
  du TRI, du contrôle et du prix.
- Lot 5 : procédures et captures (`bin/procedures-captures` ; la base fictive a déjà une
  contrôleuse, julie, et un poste PRIX, hugo).
- Lot 6 : connexion par QR code **en plus** du mot de passe (jeton personnel indépendant du
  mot de passe ; seul un admin le refait).
