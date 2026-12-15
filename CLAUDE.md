# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Commands

```bash
# Development
bin/dev                        # Start development server (Rails + assets)
bin/rails server               # Rails server only
bin/rails console              # Rails console

# Database
bin/rails db:migrate           # Run migrations
bin/rails db:seed              # Seed database
bin/rails db:test:prepare      # Prepare test database

# Testing
bin/rails test                 # Run all unit/integration tests
bin/rails test:system          # Run system tests
bin/rails test test/models/toy_test.rb  # Run a single test file

# Linting & Security
bin/rubocop                    # Lint Ruby code
bin/brakeman --no-pager        # Security static analysis
bin/bundler-audit              # Audit gem vulnerabilities
bin/importmap audit            # Audit JS dependencies
```

## Architecture

Rails 8.1.2 app (Ruby 3.3.14) bootstrapped from the Le Wagon template. PostgreSQL database. Frontend uses Bootstrap 5.3 + Hotwire (Turbo + Stimulus) with importmaps (no Node/webpack).

### Domain Model

The app manages donated/refurbished toy inventory for a French resale operation:

- **Category** — top-level grouping (e.g. puzzle, jeu de société). `mixed` (boolean) flags a box-only category: **« Grosses pièces »** = a 2 m roll mixing bulky toys of different categories. Such a category can be picked for a Box, never for a Toy (`Category.for_toys`, validation on Toy), and a toy created from that box inherits **no** category (`Box#toy_category` → nil, `toys.category_id` is nullable): the operator must choose it in the form; until then badges show « À choisir » (`category_icon` / `category_name` helpers — never call `toy.category.name` directly).
- **Box** — a physical donation box, belongs to a Category, has `nb_toys` (number announced by the TRI operator). **Jauge** (`boxes/_progress`, on the box page and on list cards): toys taken out (all operators, discarded included, drafts excluded) / `nb_toys` — orange while in progress, green + check when exact, **red + warning when more toys came out than announced**. **Vérifications du TRI** : at creation (step 2), the 9 checks of `QualityCause::TRI_CHECKS` (positive counterpart of the 9 TRI discard causes, stored in `boxes.tri_checks`) must all be ticked — red until ticked, green after, like the valorisation criteria; the save button unlocks at 9/9 (Stimulus `tri-checklist`) and `boxes#update` refuses a draft otherwise. **Exigence suspendue provisoirement le 11/12/2026** (`Box::TRI_CHECKS_REQUIRED = false`) : un groupe de travail doit décider quelles vérifications s'appliquent à chaque catégorie ; en attendant les cases sont facultatives (grises au lieu de rouges), un message bleu annonce que la liste dépendra de la catégorie, et la procédure TRI le dit aussi. Remettre la constante à `true` rétablit tout (puis `bin/procedures-captures tri-etiquette`) ; la suite prévue est une liste de vérifications par catégorie. The old « Électronique » toggle was removed from the screens on 16/11/2026 (no longer used; the `boxes.electronic` column remains, unused). Marking a box empty is always manual (`toggle_empty`): by its creator (the TRI operator who gets it back), by whoever created the last toy from it, or by an admin
- **Toy** — individual toy, belongs to a Box and Category. Has condition fields (`clean`, `complete`, `playable`), `location` (defaults to "En attente de validation"), `price` (AI-suggested), `barcode`, and an attached `photo`. **Photo obligatoire** pour enregistrer le formulaire du jouet (`toys#update`, validation `on: :form` — pas une validation générale : brouillons, jouets écartés à l'entrée et anciennes fiches sans photo restent enregistrables ailleurs ; dispense pour un jouet déjà vendu, jeté, vrac ou don). Sans photo, la zone photo passe au rouge avec « La photo est obligatoire ». Décidé avec Cyrille le 30/11/2026 : ~1 jouet par jour était enregistré sans photo, donc sans prix IA (`PriceiaJob` ne fait plus d'appel sans photo). Si l'enregistrement est refusé pour une autre raison, la photo déjà prise est gardée (`keep_uploaded_photo`, champ caché `toy[photo]`).
- **Action** — polymorphic audit log; records every user action on a Box or Toy with a `content` string. Also used to determine ownership for authorization.
- **User** — Devise authentication with an `admin` boolean flag
- **ProjetLevier** — tracks the selection and progression of each levier in the Projet devis. Fields: `module_code` (A/B/C), `numero` (1–5), `actif` (boolean, default true), `progression` (integer 0–100). Unique index on [module_code, numero]. Auto-created on first visit to `/projet`.

### Authorization (Pundit)

All controllers require authentication (`authenticate_user!`). Pundit is enforced globally via `verify_authorized`/`verify_policy_scoped` after actions, with an exception for Devise and pages controllers.

Key authorization rules:
- **Edit/update** on Box or Toy: only the user who originally acted on it (`record.actions.where(user: user).any?`)
- **Destroy Toy / Verify Toy**: admin only (`user.admin?`)
- **Destroy Box**: the creator (via actions)
- **Projet / ProjetLeviers**: admin only (`user.admin?`) — via `PagePolicy#projet?`
- **Mon profil** (`Users::RegistrationsController#update_resource`): only the password can be changed (current password required). The e-mail is assigned by Enjoué and used as the identifier in the action history, so it is not editable and any `email` param is dropped — a change is done in the database by Cyrille. Reason: on 05/11/2026 a colleague on a shared, still-logged-in device replaced another account's e-mail with her own, making that account "disappear" from the list.

### Toy Lifecycle

0. **Brouillon (`status: draft`, concern `Draftable`, jouets *et* caisses)** — the J/C number is reserved as soon as creation starts (`toys#new` saves the toy; `boxes#create` with `new_flow`), because several people label toys/boxes in parallel. The record stays `draft` until the form is saved once (`toys#update` / `boxes#update` → `pending`). A draft counts nowhere (`not_draft` in lists, dashboard, box deletion check, `toggle_empty?`), has no show page (redirects to `edit?new=true`), and is only shown to its creator and admins in the dashed « À terminer » strip (`shared/_drafts`) with resume + trash. For an admin, the operators' drafts are folded into one line (« 34 brouillons des opérateurs », `<details>`), only the admin's own stay visible (`split_drafts`) — decided with Cyrille on 11/12/2026 after 34 photo-less drafts from 10 people piled up in four days (phone back button instead of the in-app arrow). The in-app back arrow of the creation form is a `DELETE` that hard-deletes the draft and its actions (`discard_draft!`, "fausse manip" — the number is lost, gaps in numbering are expected); browser back / closed tab leaves the draft, and `PurgeDraftsJob` (`config/recurring.yml`, daily) removes drafts after **3 working days** (`Draftable::DRAFT_WORKING_DAYS`, Monday–Friday via `WorkingDays.cutoff`; 7 calendar days until 11/12/2026). Decided with Cyrille on 12/11/2026: no confirmation screen on the back arrow — to keep a number, press ✓. Toys/boxes abandoned before that date were left as `pending` (not converted).
1. Once saved, the toy is `pending` with `location: "En attente de validation"` (scope: `Toy.waiting`)
2. After create/update, a `PriceiaJob` calls the Claude API (Haiku 5.5) to suggest a price based on a French prompt + toy photo
3. Admin verifies the toy via `GET /toys/:id/verify` → `PATCH /toys/:id/confirm_verify` (see **Suivi qualité** below), which on acceptance records the real price (`real_price`) and moves it to `Toy.validated` scope (the `location` field is no longer used on that screen since 11/12/2026)
4. Toys index supports `?filter=validated` to toggle between waiting and validated views
5. **Listes paginées** (`toys#index`, `boxes#index`) : 48 cartes par page (`ApplicationController#paginate`, `shared/_pager`). Raison : le 16/11/2026 la liste « Attente » comptait ~1 900 jouets → 5 s de rendu et 3,8 Mo ; paginée, ~0,13 s et 131 Ko. La recherche par numéro et la fiche d'une caisse ne sont pas paginées (`boxes#show` précharge photos et catégories).

### Suivi qualité (CQ) — règles décidées avec Enjoué le 16/11/2026

**En production depuis le 07/12/2026** (Heroku v107, 7h50, avant l'arrivée de l'équipe à 9h00 ; sauvegarde `b138` prise juste avant). Les anciens jouets « CQ refusé » ont été laissés tels quels : ils apparaissent en rouge dans « À reprendre » et les opérateurs les retraitent (décidé avec Cyrille). Une note de deux pages sur les nouveautés a été envoyée à Enjoué le jour même. Restent à voir avec le client : les listes de causes, les 9 vérifications du tri toutes obligatoires, les objectifs 90 % / 95 %, le seuil de 20 jouets.

Vocabulaire du client : **TRI** = atelier qui remplit les caisses (le créateur de la caisse répond de son contenu) ; **VALO** = valorisation d'un jouet par un opérateur ; **CQ** = contrôle qualité par un admin ; **Bon du 1er coup** = l'inverse du taux de non-conformité. Opérateurs et CQ travaillent sur smartphone.

- **`QualityControl`** (PORO) applique chaque décision du CQ et crée un **`QualityCheck`** (une ligne par décision : `round`, `decision`, `causes[]`, `cq_comment`, `operator_comment` figé, `operator`, `checker`, `reworked_at`, `resolved_at`). Un contrôle `refused` est une non-conformité.
- **Tours** : 1er tour → `market`, ou refus → statut `review` (« CQ refusé »). L'opérateur retraite en enregistrant le formulaire (`toys#update`) : le jouet repasse `pending`, `reworked_at` est posé. 2e tour → `market`, ou 2e refus → statut **`arbitrage`** (« À arbitrer ») : la boucle s'arrête, un admin choisit la destination (vendre en l'état ou jeter). Pas de 3e tour.
- **Destinations finales** : `market` (prêt), vendu (`sold`), `suppr` (rebut), **`vrac`** (pièces pour compléter d'autres jouets), **`don`**. Le rebut est décidable dès le 1er tour. **Vrac et don ne se décident plus au contrôle qualité** (boutons retirés le 11/12/2026, `QualityControl::OUTCOMES` les refuse) : ils restent possibles au « jeter directement » de l'opérateur, et les anciens contrôles `vrac` / `don` restent dans l'historique.
- **Commentaire CQ obligatoire** à chaque refus et pour tout ce qui n'est pas une mise en vente au 1er tour (2e tour même validé, arbitrage, rebut). Un refus **ou un rebut** exige au moins une cause (pour le rebut, la règle est dans `QualityControl`, pas dans le modèle : les anciens contrôles `discarded` n'ont pas de cause).
- **Écran de contrôle (`toys/verify`), refonte du 11/12/2026 demandée par le client** : les six critères y sont **figés** (affichés, non cliquables, non transmis) et un refus ne les modifie plus — la fiche montre ce que l'opérateur a saisi (critères) et ce que le contrôleur a vu (causes, en pictogrammes orange dans le cadre gris du tour, `quality-cause-pill--cq`). Les « problèmes détectés » ne sont plus dans la page : **Revaloriser** et **Jeter** ouvrent une fenêtre modale (`#cqDecisionModal`, Stimulus `cq-decision`) avec les causes seulement ; le commentaire reste sur la page (le client ne le veut pas dans la fenêtre) et la confirmation se libère avec une cause cochée + ce commentaire rempli, sinon la fenêtre dit ce qui manque. **Vrai prix du jouet** (`toys.real_price`) à saisir à la place du code-barres, obligatoire pour la mise en vente ; le prix IA (`price`) est affiché à côté, non modifiable. Cartes et fiches affichent `toy_price_label` (vrai prix s'il existe, sinon prix IA). Plus de champ emplacement.
- **Étagère des non-conformités (emplacements NC)**, demandée par Cyrille le 14/12/2026 (étagère installée sur le terrain) : à **chaque refus** (1er tour, et 2e tour → « À arbitrer »), le contrôleur choisit dans la fenêtre des causes l'emplacement où il pose le jouet (`quality[nc_slot]`, liste NC 1 … NC 14) ; obligatoire (`QualityControl`, bouton bloqué par `cq-decision`). Pas demandé au rebut. Stocké sur le contrôle refusé (`quality_checks.nc_slot`). Les NC sont de simples marquages sur l'étagère (plus de boîtes opaques, voulu par Cyrille : on doit voir ce qui traîne) : un emplacement n'est jamais réservé ni libéré, il reçoit plusieurs jouets ; la liste indique seulement « déjà 2 jouets » (`QualityCheck.nc_occupancy`, refus non retraités + jouets à arbitrer). La personne qui a le jouet en charge (opérateur, ou celle à qui il a été confié) le lit dans la pastille blanche à texte marine du bandeau « CQ refusé » / « À arbitrer » — même code visuel que les étiquettes de l'étagère (`cq_banner`) ; toujours écrit avec une espace, « NC 5 » (`QualityCheck#nc_slot_label`), plus lisible — demandé par Cyrille le 14/12/2026 et dans le cadre gris du tour. Nombre d'emplacements réglable avec les objectifs (`QualitySetting#nc_slots`, 14 par défaut). Les refus d'avant n'ont pas d'emplacement. **En production depuis le 14/12/2026 à 18h04** (Heroku v120 = master `0292242`, pull request #107, migration `AddNcSlots`), vérifié par Cyrille le soir même ; expliqué à l'équipe par Sarah (chargée qualité chez Enjoué) le 14/12, accompagnement sur le terrain par Cyrille le 15/12 au matin.
- **Corriger ou annuler un refus** (demandé par Cyrille le 15/12/2026, branche `corriger-refus-cq`) : le contrôleur qui s'est trompé peut, **tant que le jouet n'a pas été retraité** (`QualityCheck#correctable?` : refus en cours d'un jouet « CQ refusé » ou « À arbitrer », sans `reworked_at` ni `resolved_at`), modifier les causes, le commentaire et l'emplacement NC, ou annuler le refus. Entrée : bouton « Corriger ou annuler ce refus » dans le cadre gris du tour (`toys/_quality_history`, admins), écran `toys/edit_refusal` (`GET edit_refusal`, `PATCH update_refusal`, `DELETE cancel_refusal`, `ToyPolicy` = admins, tous — pas seulement l'auteur du refus). Règles dans `QualityControl#amend` (mêmes obligations qu'au refus ; l'emplacement reste facultatif pour un ancien refus sans emplacement ; une ancienne cause retirée déjà cochée reste proposée) et `#cancel_refusal` : le `QualityCheck` est **supprimé** (plus de non-conformité au tableau de bord), le jouet repasse `pending`, la note de l'opérateur vidée au refus revient, et pour un 2e refus annulé le 1er refus est rouvert (`resolved_at` remis à nil) — le jouet revient au 2e tour. La trace reste dans le journal (`[CQ] … a corrigé le refus du jouet` / `a annulé le refus du jouet`). Le rebut n'est pas concerné (il se défait déjà par « Remettre en valorisation »). Décrit dans la procédure Contrôle qualité (capture `cq-corriger`).
- **3e tour — à décider, rien de codé** : aujourd'hui un jouet « À arbitrer » ne peut être que vendu en l'état ou jeté, et ne peut pas être confié à quelqu'un (`toys/_reassign` ne s'affiche pas en `arbitrage`). Cyrille veut pouvoir le confier pour une nouvelle reprise ; il en parle à Sarah le 15/12/2026. À trancher avant de coder, dans une nouvelle branche : (1) un 3e bouton à l'arbitrage « Confier pour une nouvelle reprise » avec choix de la personne ; (2) à qui compte un 3e refus — valorisateur d'origine (`operator_id`, règle actuelle) ou personne à qui le jouet est confié ; (3) où s'arrête la boucle — recommandation faite à Cyrille : un seul tour de plus, puis arbitrage définitif. Touche `QualityCheck::ARBITRATION_ROUND`, `QualityControl#round`, le tableau de bord (délais, NC ouvertes) et les procédures.
- **Causes** : `QualityCause::CQ` (11 causes, unifiées entre le tableur du client et les anciens critères ; « Prix » et « Catégorie » sont `retired` depuis le 11/12/2026 — plus proposées à la saisie, `CQ_OFFERED` = les 9 restantes, mais toujours lisibles dans l'historique et le tableau de bord ; `photo` s'affiche « Impression photo » = la photo imprimée qui sert à l'utilisateur du jouet, par exemple le modèle d'un puzzle — précisé par Cyrille le 11/12/2026 ; avant cette date la même clé voulait dire « photo de la fiche absente ou floue », les anciens refus s'affichent donc avec le nouveau libellé) et `QualityCause::DISCARD` (13 causes du « jeter directement », stockées dans `toys.discard_causes`). `tri: true` = le TRI aurait dû écarter le jouet (affiche « Objets non acceptés au TRI ») → compte contre le Bon du 1er coup du TRI ; `tri: false` (incomplet, sale, langue, panne non électronique) = le TRI ne le vérifie pas. Les clés sont en base : ne pas les renommer. Sélecteur à pictogrammes + légende dépliable : `shared/_cause_chips`.
- **Trois listes à ne pas confondre** : les 6 *critères* du jouet (`french`, `ce_mark`, `safe`, `complete`, `playable`, `clean` — décrivent le jouet et alimentent le prix IA), les 11 causes de refus du CQ, les 13 raisons d'écarter. Jusqu'au 11/12/2026, six causes du CQ décochaient le critère correspondant au refus ; ce lien a été supprimé (critères figés au contrôle, voir ci-dessus). **Codes couleur** : vert / rouge pâle = critères seulement ; cause non cochée = grise ; cochée par le CQ = orange (couleur du « CQ refusé ») ; raison d'écarter cochée = rouge ; choix de destination = marine.
- **Commentaires par tour** : les tours passés s'affichent grisés et en lecture seule (`toys/_quality_history`) ; au refus, `toy.operator_note` est vidé pour libérer la note du tour suivant. Une zone vide en lecture seule affiche « Aucun commentaire », un champ à remplir a un placeholder commençant par « Vide — ».
- **Délais en jours ouvrés** (`WorkingDays`, lundi–vendredi, fériés ignorés). Bandeau « CQ refusé » orange, **rouge** au-delà de `QualitySetting.current.red_after_days` (3 par défaut) : `cq_banner`. Liste « À reprendre » (`/toys?filter=review`) triée du plus ancien refus au plus récent (FIFO) ; un opérateur qui se connecte avec des CQ refusés à sa charge y arrive directement (`after_sign_in_path_for`).
- **Responsable d'un jouet** : `toys.operator_id` = valorisateur (créateur), à qui la non-conformité est comptée ; `toys.assignee_id` = personne à qui un admin a **confié** le jouet (opérateur absent, `PATCH /toys/:id/reassign`, admins seulement) — elle y a alors accès (`ToyPolicy#involved?`) et le voit dans « À reprendre » (`Toy.held_by`).
- **Objectifs** réglables : `QualitySetting` (ligne unique : `target_valo`, `target_tri`, `red_after_days`, `min_sample`). **Seuil de fiabilité** `min_sample` (20) : en dessous de ce nombre de jouets contrôlés, aucun pourcentage n'est affiché (« 9 sur 10 » à la place) — atelier, opérateur, semaine de la courbe. Un jouet est compté à la date de son contrôle, pas de sa valorisation : sur une journée (`QualityDashboard#daily?`), le tableau par opérateur devient un suivi du stock (NC ouvertes, refus reçus, retraités) au lieu d'un taux. Décidé avec Cyrille le 16/11/2026.
- **Tableau de bord** (`/dashboard`, admins) : volet qualité calculé par `QualityDashboard` (définitions des indicateurs en tête du fichier), rendu par `pages/_quality`. Bandeau « En ce moment » indépendant de la période ; Bon du 1er coup VALO et TRI avec objectif ; causes, opérateurs, matrice opérateur × cause, TRI par créateur de caisse. Tout chiffre cliquable charge `GET /dashboard/quality_detail` dans le turbo-frame `quality-detail`, placé dans une fenêtre modale (plein écran sur téléphone) ouverte par le contrôleur Stimulus `quality-detail` — qui charge aussi à la main les liens SVG de la courbe, que Turbo n'intercepte pas. La fenêtre a son bouton « Imprimer cette liste ». Objectifs : `PATCH /quality_setting`. Impression/PDF : `@media print` dans `pages/_dashboard.scss` (sauts de page à affiner avec le client). Périodes (`PagesController::PERIODS`) : `today`, `prev_day` (« Hier » = jour ouvré précédent), `week` (« Cette semaine »), `last_week`, `month` (« Ce mois »), `last_month`, `custom` — « 4 semaines » retiré et « Semaine » / « Mois » dédoublés le 11/12/2026 à la demande de Cyrille (« Semaine » désignait la semaine dernière sans le dire). **Le TRI n'est mesuré que depuis le 07/12/2026** (`QualityDashboard::TRI_MEASURED_SINCE`) : avant, aucune raison d'écarter n'était enregistrée et la carte affichait 100 % à tort (803 sur 803 pour la semaine du 30/11) ; une période antérieure affiche « non mesuré », une période à cheval ne compte que les jouets sortis depuis cette date, et la carte VALO signale que ses contrôles d'avant sont reconstitués (approximatifs).
- **Jouets valorisés par personne** (`QualityDashboard#activity_rows`, carte au-dessus de « VALO par opérateur ») : jouets sortis des caisses par `operator_id` sur la période (date de création de la fiche, brouillons exclus), séparés en valorisés et écartés à l'entrée (`discard_causes`, ou « a jeté directement » dans le journal avant le 16/11/2026). Ajouté le 26/11/2026 : l'ancien tableau de bord comptait des **actions** — valoriser un jouet en écrit deux (« a débuté la création », « a modifié ») — et la cliente avait lu 10 jouets pour une salariée qui en avait valorisé 5. Ne jamais présenter un nombre d'actions comme une production.
- **Procédures** (`/procedures`, menu du compte) : quatre modes d'emploi lisibles dans l'appli et imprimables en PDF — `tri` (poste qui fabrique les caisses et les récupère vides) et `valorisation` (ex-`operateur`, qui redirige ; affiche d'une page A4) pour tous, `controle-qualite` et `tableau-de-bord` pour les admins. Vues dans `pages/procedures/`, styles dans `pages/_onboarding.scss`. Les listes de causes et les seuils y sont lus en direct (`QualityCause`, `QualitySetting`). Les **captures d'écran** (`app/assets/images/procedures/`) montrent des comptes et jouets fictifs : `bin/procedures-captures` recrée la base `re_play_demo` (`procedures:seed_demo`, refusé hors d'une base `_demo`), lance l'appli et un Chrome sans écran (Docker `chromedp/headless-shell`, Node 22+) puis exécute `lib/demo/captures.mjs`. À relancer quand un écran montré change. Impression : page nommée `document` (marges + pied de page), car `_projet.scss` impose `@page { margin: 0 }` à tout le site.
- **Historique** : `bin/rails quality:backfill` (`DRY_RUN=1` pour un essai) reconstruit les `QualityCheck` d'avant le 16/11/2026 depuis le journal des actions — causes approximatives, pas de date de retraitement. **Lancé en production le 07/12/2026** : 3 716 contrôles validés et 125 refusés reconstruits ; sans danger à relancer.
- `admin_comment` ne sert plus au CQ (ancien commentaire affiché seulement si le jouet n'a aucun `QualityCheck`) ; il porte toujours la note « prix IA impossible ».

### AI Pricing

When a toy is created or updated, `PriceiaJob` calls the Claude API (official `anthropic` gem, `PriceiaJob::MODEL` = `claude-haiku-5-5`, `effort: :low`), passing the toy photo (Cloudinary URL as an `image` block with a `url` source) and a French-language prompt describing the toy's condition. The text of the response (a number) is saved as `toy.price` — the response may start with `thinking` blocks, so only `text` blocks are read. API key: `ENV["ANTHROPIC_API_KEY"]` (Anthropic Console key `re-play`, pay-as-you-go — a Claude Code subscription cannot be used; set in `.env` and on Heroku). **The key expires on 31/12/2027** (renewed on 27/11/2026, replacing the one that expired on 30/11/2026; the Console's key-creation dialog now asks where the code runs — pick « Ailleurs » to get an API key): after that every pricing call fails with `Anthropic::Errors::AuthenticationError` (401, raised to Sentry) — create a new key and update `.env` + `heroku config:set` before then. Migrated from Mammouth/ruby_llm (gpt-4.1-mini) on 31/10/2026; measured 31/10/2026 on a real photo: ~2 480 input + ~200–290 output tokens (thinking included) ≈ 0.00035–0.0004 $ per toy, ~2–3 s, vs 0.0006 $ before. Anthropic fetches Cloudinary URLs fine (verified); some hosts (e.g. Wikimedia) refuse its downloader → 400 « Unable to download the file ». In dev and tests, Disk-service photos have localhost URLs the API cannot reach, so `PriceiaJob` sends the file itself instead (`base64` source, `PriceiaJob.photo_by_url?` — added 27/11/2026); production (Cloudinary) still sends a link. `photo_by_url?` compares the **name** of the service class, never the constant: in production Rails only loads the configured storage service, so `ActiveStorage::Service::DiskService` does not exist there — naming it raised `NameError` on every pricing job from the 07/12/2026 deploy (7h50) until the fix (v110, 9h16; one toy affected, J9807, re-run). The test suite cannot see this (the Disk service is loaded in tests): to check a production-only load path, run `SECRET_KEY_BASE_DUMMY=1 RAILS_ENV=production bin/rails runner '...'` locally. Claude Haiku 5.5 rejects `temperature`/`top_p`/`top_k` and assistant prefill — don't add them.

400 errors (image unreadable/refused) and `stop_reason: :refusal` → toy marked « prix à saisir » (`mark_pricing_blocked!`), Sentry warning only, no retry.

**Logs** : chaque calcul écrit une ligne `PriceiaJob : J5491 → 10 € (sale) — 2901 + 150 jetons, ≈0.00037 $` (critères en malus, ou « parfait état » ; coût calculé avec `INPUT_/OUTPUT_PRICE_PER_MTOK`, à mettre à jour si le modèle change). Lire avec `heroku logs -a re-play -n 300 | grep "PriceiaJob :"`.

**Prompt** : chaque critère défavorable porte un malus explicite (« incomplet » ajouté le 31/10/2026). **Variabilité** : sans température réglable, une même photo varie d'environ ±2 € (J5491 : 5/12 € puis 6/10 € en incomplet/complet). À revoir à l'usage début novembre 2026 ; piste en attente : faire choisir le prix dans une grille de prix ronds (2, 3, 5, 8, 10, 12, 15, 20 €…).

**Pannes passagères de l'API (500, 529 « overloaded », coupures réseau, timeouts)** : `PriceiaJob` les retente 5 fois avec un délai croissant (~7 min au total), en plus des 2 essais rapides de la gem. Sentry ne remonte `Anthropic::Errors::InternalServerError` / `APIConnectionError` que si la panne dure plus longtemps ; le jouet reste alors sans prix, à relancer via le bandeau violet. Un seul incident connu (30/09/2026, encore chez Mammouth). Si Sentry le remonte à nouveau, plan prévu (non fait, jugé disproportionné après un seul cas) :
1. Retries épuisés → le jouet passe « en attente de reprise IA » (colonne dédiée, par ex. `pricing_waiting_since`) au lieu d'échouer ; avertissement Sentry seulement.
2. Job récurrent (`config/recurring.yml`, toutes les 10 min) : s'il y a des jouets en attente, il fait **un** vrai mini-appel `messages.create` sur `PriceiaJob::MODEL` (pas un ping `/v1/models` : « upstream connect error » vient d'Envoy, donc la passerelle peut répondre alors que le chat est en panne) ; si ça marche, il relance `PriceiaJob` pour eux ; au-delà de 24 h de panne, erreur Sentry.
3. Fiche jouet : icône « en attente » au lieu du robot qui tourne.
4. En option, un disjoncteur (clé Solid Cache) seulement si beaucoup de jouets sont saisis pendant une panne.
Modèle de secours : si les pannes se répètent, en cas d'erreur passagère, un seul essai sur un autre modèle Claude (par ex. `claude-sonnet-5-5`, plus cher) ; chaque nouveau job réessaie Haiku d'abord. Les prix diffèrent d'un modèle à l'autre (le signaler sur la fiche).

### Routes

```
root → pages#home
/boxes               → BoxesController (index, show, new, create, edit, update, destroy)
/boxes/:id/toys      → ToysController  (new, create — nested)
/toys                → ToysController  (index, show, edit, update, destroy)
/toys/:id/verify         GET   → verify form (admin only)
/toys/:id/confirm_verify PATCH → save verification result (admin only)
/toys/:id/reassign       PATCH → confier le jouet à un autre opérateur (admin only)
/about_us, /onboarding, /enjoue → PagesController (Pundit skipped)
/projet                  GET   → pages#projet (admin only)
/projet_leviers/:id      PATCH → projet_leviers#update (admin only)
```

### Page Projet (devis RE-PLAY V2)

Admin-only page at `/projet` displaying a 7-page consulting quote (devis N° 2026-RPV2-01) with interactive tracking features.

**Structure :**
- `app/views/pages/projet.html.erb` — 7 devis pages (`.devis-page`) inside `.projet-devis-wrapper`
- `app/assets/stylesheets/pages/_projet.scss` — all devis styles, scoped under `.projet-devis-wrapper`
- `app/views/pages/_levier_track.html.erb` — partial rendered in each levier for toggle + progress bar

**Devis figés (`/projet/:devis`) :** même vue, mais sélection de leviers arrêtée dans `ProjetLevier::DEVIS_FIGES` (rien en base, pas d'interrupteurs ni de leviers exclus à l'écran : classe `projet-devis-wrapper--fige`). Couverture et en-têtes de module y sont calculés depuis `ProjetLevier::BAREME` (`ProjetLevier.totaux`) ; le devis de suivi `/projet` garde ses chiffres en dur (460h / 41 400 €). Premier devis figé : `industrie-31950` = « Projet Industrie 31950 » (A3, A5, B1–5, C3–5 → 355h / 31 950 € HT ; tout en 2027 : A au T1, B aux T2–T3, C au T4 ; sans la page du module D, pour que le total fasse 31 950 € ; devis N° 2026-RPV2-02 daté du 25/11/2026), demandé par la cliente le 25/11/2026 pour un financeur. Les boutons en tête de la barre d'outils passent d'un devis à l'autre. Commentaire, conditions de paiement et Gantt restent en `localStorage`, partagés entre les devis.

**Print / paper mode :**
- Toolbar (sticky, `#1a2332`) with 3 buttons: mode papier, imprimer, partager
- `body.paper-mode` class for print-preview look (white backgrounds)
- `@media print`: hides toolbar/navbar, forces A4 layout (`break-after: page`), hides `.levier-track` and `.levier--off`
- Mobile scaling via `transform: scale()` on `.devis-page` elements (IIFE JS at bottom of view)

**Levier tracking (Stimulus) :**
- 15 leviers across pages 3/4/5 (Modules A/B/C, leviers 1–5 each)
- Each levier div: `data-controller="levier-tracker"` with values `id`, `actif`, `module`, `numero`
- Toggle (actif/exclu) + barre de progression (0–100%) persistés via `PATCH /projet_leviers/:id`
- Stimulus controller: `app/javascript/controllers/levier_tracker_controller.js`
  - Dispatches `levier:toggled` on `window` after each toggle
- Leviers exclus (`levier--off`): opacity 0.4 à l'écran, masqués à l'impression

**Recap tables dynamiques (Stimulus) :**
- 4 tableaux : Module A (page 3), Module B (page 4), Module C (page 5), récapitulatif global (page 6)
- Chaque tableau a `data-controller="recap"` ; les 3 tableaux modules ont aussi `data-recap-module-value="X"`
- Lignes de leviers : `data-recap-target="row"` + `data-levier-num`, `data-hours`, `data-budget`
- Totaux : `data-recap-target="totalHours/totalBudget"` (modules) et `grandHours/grandBudget` (global)
- Stimulus controller: `app/javascript/controllers/recap_controller.js`
  - Écoute `levier:toggled` sur `window`, masque/affiche les lignes et recalcule les totaux
  - Totaux initiaux calculés côté serveur (Ruby) dans la vue selon l'état `actif` en base
- Lignes TOTAL MODULE / TOTAL PROJET V2 : fond or `#c9a84c`, texte marine `#1a1a2e`

### File Storage

Active Storage + Cloudinary for toy photos. Requires `CLOUDINARY_URL` in the environment.

- Stored/served size: `config/storage.yml` applies `c_limit,w_1600,h_1600,q_auto` (~88 Ko/photo) — used on the toy page and the verify screen.
- **List cards** (`toys/index`, `boxes/show`) must use `toy_thumb_tag(toy)` (`ApplicationHelper`), never `image_tag toy.photo`: Cloudinary thumbnail 720×400 `c_fill,g_center,q_auto,f_auto` (~24 Ko WebP) + `loading="lazy"`. Falls back to the original photo outside Cloudinary (dev Disk, tests). Reason: on 30/10/2026 bandwidth hit 4.2 Go/day (23 Go in October, ~29 Cloudinary credits with storage + transformations) because lists load every waiting toy at 1600 px and the admin returns to the full list after each `confirm_verify`. Check the Cloudinary bandwidth curve after the v99 deploy (31/10/2026).

- **No Active Storage variants**: `config.active_storage.variant_processor = :disabled` and no `image_processing` / `ruby-vips` / `mini_magick` gems (removed on 07/12/2026: unused, and `image_processing` 1.14.0 carried two critical advisories). Image analysis is off too (`analyzers = []`). If a variant is ever needed, add `image_processing` + `ruby-vips` back and set the processor to `:vips`.

### Stylesheets

SCSS structured as `config/` (variables, Bootstrap overrides), `components/`, and `pages/`. Bootstrap variables are customized in `app/assets/stylesheets/config/_bootstrap_variables.scss`.

### Infrastructure

- PostgreSQL database (Solid Queue / Solid Cache / Solid Cable — database-backed, no Redis needed)
- Deployed on Heroku (`git push heroku master`, app `re-play`) — the Procfile release phase runs `db:migrate` automatically. Solid Queue runs inside Puma (`SOLID_QUEUE_IN_PUMA` config var). **Mode `async`** (`SOLID_QUEUE_MODE=async` on Heroku, read by `config/puma.rb`, since 11/12/2026): dispatcher, worker and scheduler run as threads inside the Puma process. In the default `fork` mode they are 4 extra Ruby processes; on the Basic dyno (512 Mo) that gave permanent « R14 — Memory quota exceeded » alerts, back 5 minutes after every restart (measured locally in production mode: 516 Mo real memory in `fork`, 249 Mo in `async`). To go back: `heroku config:unset SOLID_QUEUE_MODE`. Trade-off: a job that crashes hard takes the web server with it. The `anthropic` gem alone costs ~52 Mo at load (vs ~14 Mo for `ruby_llm` before 31/10/2026) — lazy-loading it is a possible further saving, not done.
- **Ruby version on Heroku**: Heroku ignores `.ruby-version` on its own; it reads the version from `Gemfile.lock` (`RUBY VERSION`), fed by `ruby file: ".ruby-version"` in the `Gemfile`. Without it production silently ran Heroku's default (3.3.9 instead of 3.3.14, found and fixed on 07/12/2026, v108). When bumping Ruby, change `.ruby-version`, the `Dockerfile` and the `RUBY VERSION` block of `Gemfile.lock` (`ruby 3.3.14p208` form), then check the build log line « Using Ruby version ».
- **Gem updates**: `bundle update` / `bundle lock` fail in this project (resolution error on `simple_form`, taken from GitHub). Edit `Gemfile.lock` by hand (version line, runtime dependencies, `CHECKSUMS` sha256 of the fetched `.gem`), then `bundle install`. CI's `scan_ruby` job can turn red with no code change when a new advisory is published: run `bundle exec bundler-audit update` then `bin/bundler-audit` locally before pushing. Last done 07/12/2026: rack 3.2.9.
- **Deploying a migration during working hours** costs a few failed saves: between the release phase (`db:migrate`) and the dyno restart (~30 s), the running dyno's prepared statements no longer match the table and a save inside a transaction raises `ActiveRecord::PreparedStatementCacheExpired` (500). Seen on 11/12/2026 at 15h49 (v114, column `toys.real_price`): one operator's toy form (J10905) failed and had to be saved again. Deploy migrations before 9h00 or after the team leaves, as on 07/12/2026.
- **After a deploy**, check more than `/up`: a job that only runs on user action (pricing) is not exercised by the health check. Read `heroku logs -a re-play | grep "PriceiaJob :"` after the first toy is saved, and look at Sentry. Failed jobs stay in `SolidQueue::FailedExecution` and can be re-run with `.retry`.
- Error monitoring: Sentry (active only when `SENTRY_DSN` is set, and never in `rails runner` / `rails console` processes: a `heroku run` dyno gets the production env, so a failing throwaway script would show up as a production crash — locked by `test/initializers/sentry_initializer_test.rb`). Uptime: UptimeRobot on `GET /up`.
