# Changelog — BRVM Décision

Format : [Keep a Changelog](https://keepachangelog.com/fr/1.1.0/), versions [SemVer](https://semver.org/lang/fr/).
`version: X.Y.Z+N` dans `pubspec.yaml` : X.Y.Z = versionName, N = versionCode (toujours croissant).

## [2.6.1] — 2026-11-29
Fin de l'audit (petits écrans + Actus).
### Ajouté
- Actus › **⭐ Mes titres** (onglet par défaut) : détachements à venir puis infos officielles (avis BRVM, communiqués) puis presse, pour tes favoris, ta wishlist et tes positions. Source affichée (avis BRVM / estimé), rappel « détenir le titre la veille » à J-3. Reconnaît les actus qui ne citent que le nom de la société (accents ignorés, mots génériques comme « Société » écartés).
### Modifié
- Accueil, petit écran ou grande police : bandeau BRVM Composite compact (indices sur une ligne défilante, sans mini-graphe), libellé de recherche raccourci, filtres Favoris / Secteur / Tri sur plusieurs lignes au lieu d'une rangée qui cachait le tri.
### Corrigé
- Accueil : « cours du … » affichait l'heure de consultation le week-end (« Dimanche 29 novembre ») ; il affiche la dernière séance (« ven. 27/11 »), d'après l'historique BRVM-C ou à défaut le dernier jour ouvré.
- Actus › Mes titres ne se mettait pas à jour après l'ajout d'un favori (il suit désormais le portefeuille en direct).
### Tests
- `test/my_agenda_test.dart` (tri, filtrage, reconnaissance par nom). Visite : SNTS mis en favori pour vérifier l'onglet rempli.

## [2.6.0] — 2026-11-29
Parcours prioritaire validé : **préparer un achat** (fiche → plan → cible → alerte).
### Ajouté
- Fiche titre : bouton « Préparer un achat » (ou « Mon plan : achat à … » s'il existe). L'écran guide en 3 étapes : prix visé (puces Au cours / −3 / −5 / −7 %) et budget, stop et objectif, thèse ; puis affiche le plan chiffré : quantité, frais, total débité, écart au cours, perte si stop, gain si objectif, gain/risque, rendement du dividende au prix visé.
- Contrôles : stop ≥ prix ou objectif ≤ prix bloquants ; budget trop faible ; prix hors limite de séance BRVM (±7,5 %) ; risque > risque par trade (quantité max proposée) ; gain/risque < 2 ; volume de la dernière séance et 20 % du volume moyen.
- « Enregistrer le plan » met à jour la wishlist (cible, budget, stop, objectif, thèse) et crée l'alerte de prix (sans doublon). Puis « Simuler l'achat » ou « J'ai acheté » préremplis.
- Wishlist : chaque carte montre stop/objectif et l'état de son alerte (🔔 active / 🔕 aucune) ; entrée « Plan d'achat ».
### Règle « quel chiffre fait foi »
- Dividende : l'avis BRVM prime (étiqueté « avis BRVM »), sinon estimation Sika Finance (« estimé »), sinon « indisponible » — jamais un chiffre sans source.
### Tests
- `test/buy_plan_test.dart` (5 cas de calcul) et `test/buy_plan_flow_test.dart` (parcours complet en 320 dp / 130 % : plan → wishlist + alerte). Visite émulateur : 3 captures du plan d'achat ajoutées.

## [2.5.1] — 2026-11-29
Suite de l'audit externe de la 2.5.0.
### Corrigé
- **Portefeuille (priorité 1)** : une vente supérieure à la quantité détenue créditait toute la quantité saisie (1 000 déposés, 1 action à 100, vente de 2 à 200 → 1 300 FCFA). Seule la quantité détenue est désormais créditée ; la saisie est refusée avec date et quantités (y compris si elle casse une vente ultérieure) ; un bandeau liste les incohérences de l'historique ou d'un import (vente > détenu, liquidités négatives).
- Navigation en grande police : « Portefeuille » passait sur deux lignes → « Avoirs » sur écran étroit (infobulle complète conservée).
### Modifié
- Backtest : « Même plan sur l'indice BRVM-C » + note (indice de prix, sans dividendes ni frais).
- Ordre simulé : hypothèse d'exécution affichée (dernier cours publié, en une fois) ; ordre bloqué au-delà du volume de la dernière séance ou si aucun échange, avertissement au-delà de 20 %.
- Fiche titre : l'écart entre « Analyse automatique » et « Score quantitatif » est expliqué (score de base + ajustements dividende/liquidité).
- Accueil : date des cours et heure de mise à jour séparées.
- Notifications : autorisation demandée à la création de la 1re alerte, plus au 1er lancement.
- 600-839 dp : barre de navigation latérale et largeur de lecture bornée à 640 dp.
### Tests
- `test/portfolio_integrity_test.dart` (5 cas, dont celui de l'audit). Visite 53 écrans : petit (320 dp, 130 %) et moyen (700 dp) sans débordement.

## [2.5.0] — 2026-11-29
### Ajouté
- **IA sur le téléphone** (gratuite, sans clé, hors-ligne) : Réglages › « IA sur le téléphone » télécharge Gemma 4 E2B (2,6 Go, conseillé) ou Qwen3 0.6B (345 Mo, dépannage), avec progression, annulation et suppression. Utilisable dans le chat et le comité IA (fournisseur « Sur le téléphone »). Moteur LiteRT-LM de Google via `flutter_edge_ai`. Interrupteur GPU (désactivé par défaut).
### Modifié
- Android 11 minimum (exigence du moteur embarqué) ; APK arm64 : 21 → 44 Mo.
- Téléchargement des modèles en service de premier plan `dataSync` (sinon Android coupait l'app au lancement du téléchargement).
### Tests
- `integration_test/on_device_test.dart` (appareil arm64) et `test/on_device_host_test.dart` (même moteur sur PC) : Gemma 4 E2B répond juste (« SAFC … +7,4 % ») en 2,7 s sur CPU PC ; Qwen3 0.6B se trompe de titre.

## [2.4.1] — 2026-11-28
### Corrigé
- IA : les erreurs des fournisseurs sont expliquées en français (crédit épuisé, clé refusée, modèle introuvable, trop de requêtes) au lieu du message HTTP brut en anglais.
### Tests
- `test/ai_openai_test.dart` (tags live + openai) : Lister, chat avec contexte marché réel, comité complet — `OPENAI_API_KEY=… flutter test test/ai_openai_test.dart` ; la clé n'est jamais versionnée.

## [2.4.0] — 2026-11-28
Recette bout-en-bout : `integration_test/tour_test.dart` parcourt **53 écrans et dialogues** (marché, fiche, Suivi, Portefeuille + 5 types d'opération, 6 onglets Actus, 13 outils, réglages), capture chaque écran et relève tout débordement — en taille normale ET en 320 dp + police 130 %.
### Corrigé
- Dialogue « Nouvelle opération » : champs collés et sans aide → espacement, type explicité, quantité + prix côte à côte, frais seulement quand ils s'appliquent (IRVM pour un dividende), total calculé en direct, erreurs explicites au lieu d'un bouton qui ne fait rien.
- Fiche titre : 8 boutons de période coupés en grande police → chips défilantes ; titre d'analyse qui se repliait ; libellés de boutons coupés.
- Portefeuille : chiffres en escalier → grille 2 colonnes alignée ; bouton « Revue IA » tronqué.
- Portefeuille virtuel : bandeau « Paramètres » écrasé, dialogue de paramètres qui débordait de 74 px.
- Ordre simulé, wishlist, alerte de prix, calculateur, projection, backtest : espacements, unités en suffixe (FCFA, %), libellés courts.
- Onglets Suivi / Discipline défilants ; menu de tri ; assistant IA sans clé (débordement de 270 px) → message clair « Pas de clé IA ».
- Thème : boutons segmentés compacts, dialogues aux bords arrondis et marges réduites sur petit écran.

## [2.3.2] — 2026-11-28
### Modifié (inspiré de Daba Finance)
- Actus / OPV / Annonces : la barre « Filtrer » (180 px, plus haute que les chips, mal alignée) est remplacée par une recherche pleine largeur + une rangée de chips défilante (Mes titres, types d'annonce) — plus de menu déroulant.
- Les actualités deviennent des cartes : étiquette de catégorie colorée (OPV · presse/officiel, Dividende, Avis officiel, Communiqué…), titre en gras, date, source et bouton « Lire » / « Ouvrir le PDF » ; compteur d'éléments ; état vide illustré.
- Testé en largeur 320 dp + police 130 % (étiquettes tronquées proprement, date toujours visible).

## [2.3.1] — 2026-11-28
### Corrigé
- Onglet « OPV & opérations » : l'OPV Coris Bank International CI (souscription du 30/11 au 04/12/2026) n'apparaissait pas. La BRVM ne publie son avis qu'à la première cotation et Sika Finance n'expose que les actus du jour → ajout de la presse (Google Actualités, 60 jours, 4 requêtes OPV/introduction/emprunt), détection élargie (« ouvre son capital », « cède 20 % de son capital », « conquête de la BRVM »).
- Alertes : les OPV annoncées dans la presse déclenchent une alerte ; les articles d'une même opération sont regroupés en un seul message.

## [2.3.0] — 2026-11-28
### Ajouté
- **Alertes & notifications** (cloche en haut de l'écran, ou Outils) :
  - déclencheurs : alertes de prix, cibles de wishlist, forte variation d'un titre suivi (seuil réglable), détachements de dividende (J-N), OPV / introductions / emprunts (avis BRVM), communiqués et AG des sociétés suivies, nouvelles vidéos YouTube, résumé de clôture ;
  - canaux : notification Android, Telegram (ton propre bot, bouton « Trouver ma conversation »), WhatsApp (CallMeBot, gratuit vers ton numéro), SMS natif depuis la SIM (option « alertes importantes seulement ») ; bouton Tester par canal ;
  - vérification en arrière-plan app fermée (WorkManager : 15 min à 3 h) + bouton « Tester en arrière-plan » ; historique des envois ;
  - pas de doublon : une alerte par cotation ; les avis déjà publiés au 1er lancement ne déclenchent rien.
- **YouTube bourse** : 13 chaînes BRVM vérifiées en suggestion, ajout de n'importe quelle chaîne par @pseudo ou lien, fil des dernières vidéos (flux RSS, sans clé API).
- **Ressources en ligne** : 18 liens vérifiés (BRVM, AMF-UMOA, DC/BR, BCEAO, UMOA-Titres, Sika Finance, Richbourse…).
### Technique
- Plugin local `packages/brvm_sms` (SmsManager) ; `flutter_local_notifications`, `workmanager`, `permission_handler` ; compileSdk 37 + desugaring.

## [2.2.0] — 2026-11-28
Audit design (skills impeccable, review-animations, break-ui).
### Corrigé
- Petit écran / grande police : la ligne de cotation débordait (prix et variation coupés) → mise en page dédiée, nom sur une ligne.
- En-tête : l'indice passait sur deux lignes (« 12345, / 67 ») et le mini-graphe débordait → texte réduit automatiquement, graphe flexible, séparateur de milliers.
- Bandeau d'erreur : l'exception brute s'affichait → phrase claire, détail technique au toucher (ⓘ).
- Marché sans cotation : affichait « Aucun titre ne correspond » → « Aucune cotation publiée » + Actualiser ; filtre vide → bouton « Tout afficher ».
- Barre de navigation : « Portefeuille » sur deux lignes en écran étroit → libellé de l'onglet actif seulement.
- Indice manquant : affichait 0,00 en vert → « — » neutre.
### Animations
- Respect du réglage Android « Supprimer les animations » (durées à zéro, squelette fixe).
- Jauges de score : plus de remontée depuis 0 à chaque affichage (450 ms au lieu de 900 ms).
- Étoile favori : plus d'apparition depuis une taille nulle ; état vide : entrée plus courte et discrète.
### Dev
- Jeux de données « pire cas / vide / un titre » (`--dart-define=BRVM_DEV=true`), absents de la version normale.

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
