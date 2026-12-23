# Page Projet (devis RE-PLAY V2)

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
