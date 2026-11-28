# Changelog — BRVM Décision

Format : [Keep a Changelog](https://keepachangelog.com/fr/1.1.0/), versions [SemVer](https://semver.org/lang/fr/).
`version: X.Y.Z+N` dans `pubspec.yaml` : X.Y.Z = versionName, N = versionCode (toujours croissant).

## [2.1.0] — 2026-11-28
### Ajouté
- Nouveau design : thème vert/or clair & sombre, en-tête BRVM Composite avec mini-graphe 3 mois et largeur du marché, avatars par secteur, prix animés, jauges de score animées, squelettes de chargement, états vides illustrés.
- Mode tablette / grand écran : rail de navigation + liste/fiche côte à côte.
- Accessibilité : libellés lecteur d'écran sur les cotations, infobulles, taille de police système respectée (plafonnée à 140 %).
- Icône et écran de démarrage de l'app.
- Journal des erreurs local (Réglages) : exceptions conservées sur l'appareil, copiables.
- Chaîne de release : signature release, minification R8, APK par architecture (~3× plus légers), AAB Play Store, script `scripts/release.sh`, CI GitHub Actions, test d'intégration sur émulateur.
### Modifié
- Les tests « live » sont tagués et exclus par défaut (`--exclude-tags live`).

## [2.0.0] — 2026-11-28
### Ajouté
- Buzz & sentiment 30 jours (presse Google/Bing, YouTube, X via Grok).
- Discipline « Market Wizards » : principes, taille de position à risque fixe, checklist avant achat, journal.

## [1.x] — 2026-11-28
- Marché, fiches titres, analyse automatique sans IA, watchlist, wishlist, alertes, portefeuilles réel et virtuel, simulateurs, actualités/OPV/détachements, comité IA multi-fournisseurs optionnel.
