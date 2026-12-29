# Postes, matrice de compétences et droits — chantier lancé le 29/12/2026

Demandé par Cyrille le 29/12/2026. Référence des droits : diapositive 21 de
`Enjoue_Point_de_decision_4_decembre_2026 rev5.pptx` (dossier `Réunions et points d'étape`).
But : donner à chacun les seuls écrans de son poste, et compter le temps de travail par poste
pour un dénominateur de productivité plus juste.

**Rien n'est déployé** : Cyrille déploie à la rentrée de janvier 2027, après avoir prévenu
l'équipe. Quatre migrations (`CreateSkills`, `CreateWorkSessions`, `AddPricingStep`, `AddQrLoginToUsers`) : hors des
heures de travail.

**Ordre de fusion** (état au 29/12/2026 au soir, tout est ouvert, rien n'est fusionné) : #148
(cinq gems signalées par l'audit, qui remet `scan_ruby` au vert) d'abord, puis #140 à #147
dans l'ordre (lots 1, 2, 3, 4, 6, 5, cartes QR code, reprise), puis #149 (pas de QR code pour
le chargé qualité, tâche `qr:load`).

**Le jour du déploiement**, dans cet ordre : déployer ; `bin/rails skills:seed DRY=1`, montrer
la liste à Cyrille, puis sans `DRY` ; `qr:load` pour les cartes du lancement (voir en bas).

Les cinq comptes inutiles (manag_qual, centaurbike.gestion, employe, le doublon
zeina.hijazi@enjou.org, partenariat@enjoue.org) ont été supprimés en production le 29/12/2026
avec l'accord de Cyrille : aucun n'avait de trace. Le site compte 52 comptes.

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
Les anciens admins qui ne restent pas admin, et Sarah, **perdent la case « Admin »** dans la
même transaction que leurs cases cochées (`test/lib/skills_seed_test.rb`).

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
- **« Les NC avant tout »** ne bloque qu'au poste VALO. **Aux autres postes, un bandeau sous
  la barre du haut rappelle ses jouets refusés** (numéro, emplacement NC, rouge s'il y a du
  retard ; `ApplicationHelper#rework_reminder`, `shared/_rework_banner`) : quel que soit le
  poste où le management l'a affectée, la personne doit savoir qu'elle a des NC, sans pouvoir
  les reprendre ailleurs qu'à la VALO ni bouton pour changer de poste (avis demandé par
  Cyrille le 29/12/2026 « en responsable de production », puis validé). **Au TRI, pas de
  liste de jouets** : le menu « Jouets » disparaît et `toys#index` renvoie aux caisses.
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
- Dans le Bon du 1er coup et les causes de refus, les refus du PRIX sont comptés avec ceux
  du contrôle ; ils ne sont séparés que dans la carte des volumes par poste (lot 4).

## Lot 4 — Temps payé par poste et volumes par heure (branche `productivite-par-poste`)

Décisions de Cyrille (29/12/2026), codées dans `Productivity` (règles en tête du fichier) :

- **La demi-journée payée reste entière** (quelle que soit l'heure de connexion) **et se
  partage entre les postes tenus**, au prorata du temps des sessions ; seule la part VALO va
  au dénominateur de la saturation. 2 h au TRI puis 1 h à la VALO un matin de 4 h payées :
  1 h 20 pour la VALO.
- Une demi-journée où un poste a été choisi compte **même sans rien enregistrer** ; une
  demi-journée sans poste choisi ne compte pas. Un jour sans aucune session (avant la mise
  en place des postes) garde l'ancienne règle : demi-journée entière dès qu'il y a une action.
- **TRI, contrôle qualité, PRIX : volumes par heure, sans cible** (`Productivity#post_rows`,
  carte `pages/_post_volumes` sous la saturation, tuiles de « Mes résultats ») — caisses
  créées et jouets annoncés ; jouets contrôlés et refusés ; prix fixés et refus au PRIX
  (c'est là que le tableau de bord distingue les refus du PRIX). Temps au poste inconnu
  (« – ») pour les jours sans session ; le « par heure » de l'ensemble ne compte alors que
  les lignes dont le temps est connu.
- Limite : un admin qui valorise depuis le poste ADMIN produit sans temps payé à la VALO.

## Lot 6 — Connexion par QR code, en plus du mot de passe (branche `connexion-qr-code`)

Décisions de Cyrille (29/12/2026) : le client veut que chacun choisisse entre mot de passe et
QR code ; le QR code ne change pas quand le mot de passe change.

- **Jeton personnel** sans rapport avec le mot de passe (`User#create_qr_token!`). Seule son
  empreinte SHA-256 est en base (`users.qr_token_digest`, `qr_created_at`) : le QR code n'est
  **affiché qu'une fois**, à sa création ; le refaire annule l'ancien.
- **Lecture avec l'appareil photo du téléphone** : le QR code contient
  `https://…/qr#<jeton>`. Le jeton est après le « # » : il ne part pas dans l'adresse
  demandée au serveur (ni journal Heroku, ni historique) ; la page `/qr`
  (`qr_sessions#new`, Stimulus `qr-login`) le lit, l'efface de l'adresse et l'envoie en POST
  (`qr_sessions#create`, 10 essais par minute). Un téléphone déjà connecté sous un autre
  compte change de personne. Ensuite : choix du poste, comme après un mot de passe.
- **Pas de QR code pour un compte ADMIN ni pour le chargé qualité** (une carte perdue
  donnerait tous les droits ; chargé qualité ajouté par Cyrille le 29/12/2026 au soir,
  `User#qr_allowed?`) : refusé à la création et à la connexion, et effacé quand la personne
  devient admin ou chargé qualité. Un
  compte désactivé ou verrouillé ne se connecte pas non plus.
- **Créé, imprimé, refait ou supprimé par le chargé qualité ou l'admin** (`UserPolicy`) :
  page `/users/:id/qr_code`, badge `users/qr_badges` (formulaire sans Turbo : la réponse est
  la page à imprimer), bouton « Créer et imprimer les N cartes QR code manquantes » sur
  `/users` pour le lancement, lien « Tout refaire et réimprimer » (`all=1`, annule tous les
  anciens). **Cartes à plastifier et découper** (demandé par Cyrille le 29/12/2026, qui les
  imprime lui-même pour que le client les remette) : page A4 en portrait, 24 cartes par page
  (`User::QR_CARDS_PER_PAGE`, 4 × 6 cartes de 48,5 × 46,6 mm, pointillés de coupe), une carte
  seule au même format ; la planche ne contient ni admin ni chargé qualité. Les cas (lancement, nouvel employé, carte perdue, départ) sont dans la
  procédure « Me connecter ». Trace dans le journal Rails, pas dans `actions`.
- Dessin : gem `rqrcode_core` (aucune dépendance), SVG fait par `ApplicationHelper#qr_svg`.
- Correctif du lot 2 dans la même branche : après une déconnexion automatique, l'heure de
  connexion est retirée de la session (sinon boucle de déconnexion sur un serveur lancé
  avant l'ajout de `config/initializers/work_sessions.rb`).

## Lot 5 — Procédures (branche `procedures-postes`)

Décisions de Cyrille (29/12/2026) : six procédures (`PagesController::PROCEDURES`).

- **« Me connecter »** (`connexion`, pour tous, en tête) : mot de passe ou QR code, choix du
  poste, pastille, déconnexion automatique, catégories cochées ; une dernière partie sur la
  matrice et les QR codes n'est affichée qu'au chargé qualité et à l'admin.
- **« Prix »** (`prix`), à part de celle du contrôle qualité, qui ne parle plus de prix.
- **Qui lit quoi** (`readable_procedure?`) : une procédure de poste se lit dès que le poste
  est coché dans la matrice, quel que soit le poste du moment ; chargé qualité et admin
  lisent tout ; le tableau de bord est pour eux seuls. Tant que `skills:seed` n'a pas tourné,
  une personne sans case cochée ne voit que « Me connecter ».
- Captures : `cx-*`, `prix-*`, `tb-postes` ajoutées ; dans `lib/demo/captures.mjs`,
  `user: null` = personne n'est connecté, `post: false` = ne pas choisir de poste. La base
  fictive a une contrôleuse (julie), un poste PRIX (hugo), theo à deux postes, un jouet
  « Prix à fixer » et une matinée à plusieurs postes. Les connexions des captures créent
  elles-mêmes des sessions de travail : les heures de la carte `tb-postes` en dépendent.
- Non vérifié : l'impression PDF, dont l'affiche VALO d'une page A4 (une étape ajoutée).

## Suite

- Temps de gamme et cibles pour le TRI, le contrôle et le prix : après chronométrage.
- Note des nouveautés pour Enjoué : écrite le 29/12/2026 (`Application RE-PLAY/RE-PLAY -
  Nouveautés de janvier 2027.pdf` dans le dossier de Cyrille, source HTML à côté) ; il reste
  à y poser la date exacte de mise en service.

## Cartes du lancement, imprimées avant la mise en production

Le 29/12/2026, à la demande de Cyrille, les 45 cartes du lancement ont été faites hors du
site (jetons tirés en local, lien `https://www.re-play.team/qr#…`, planche rendue par
`users/qr_badges`) : tout le monde sauf les six admins, Sarah et le compte générique
`partenariat@enjoue.org`. Seules les empreintes sont gardées, dans le dossier de Cyrille
`Production & Qualité/Cartes QR code (29-12-2026)`. **Après le déploiement et `skills:seed`**,
les charger avec `qr:load` (`QR_DIGESTS` = contenu du fichier, `DRY=1` pour un essai) : la
tâche ignore qui a déjà un QR code, les admins et le chargé qualité. Tant que ce n'est pas
fait, les cartes ne connectent personne. Ne pas utiliser « Tout refaire » ensuite : cela
annulerait les cartes plastifiées.
