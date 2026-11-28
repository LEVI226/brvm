# BRVM Décision — app perso d'aide à la décision (Flutter)

## Alertes, YouTube, ressources (v2.3)
Cloche en haut de l'écran → **Alertes & notifications**.

| Canal | Mise en place | Coût |
|---|---|---|
| Notification Android | rien (autorisation demandée au 1er lancement) | gratuit |
| Telegram | @BotFather → `/newbot` → coller le jeton → envoyer `/start` au bot → « Trouver ma conversation » | gratuit |
| WhatsApp | ajouter +34 666 38 75 36 (CallMeBot), lui écrire `I allow callmebot to send me messages`, coller la clé reçue | gratuit, usage perso, service tiers |
| SMS | activer → autoriser → numéro destinataire | prix d'un SMS de ton forfait |

Déclencheurs : prix d'alerte, cibles wishlist, forte variation (seuil), détachements J-N, OPV/introductions, communiqués/AG des titres suivis, vidéos YouTube, résumé de clôture.
Vérification app fermée toutes les 15 min à 3 h (WorkManager ; Android peut décaler). Jetons/clés dans le stockage chiffré.

Outils → **YouTube bourse** (13 chaînes BRVM vérifiées + ajout par @pseudo) et **Ressources en ligne** (18 liens officiels et d'analyse).

## Build, release & qualité (v2.1)
| Quoi | Commande / fichier |
|---|---|
| Release complète (analyse, tests, APK signés par ABI + universel, AAB, SHA256) | `cd app && bash scripts/release.sh` (`--live` : + tests sur les vraies sources, `--bump` : +1 build) → `releases/<version>/` |
| Tests rapides hors-ligne | `flutter test --exclude-tags live,ollama` |
| Tests sur les vraies sources | `flutter test --tags live --exclude-tags ollama` |
| Test d'intégration sur émulateur/téléphone | `flutter test integration_test -d emulator-5554` |
| CI GitHub Actions | `.github/workflows/android.yml` (push/PR : tests + APK ; tag `v*` : Release signée ; lundi : tests live) |
| Version | `pubspec.yaml` → `version: X.Y.Z+N` ; historique dans `app/CHANGELOG.md` |
| Signature | clé `C:\Users\ulric\.android-keys\brvm-decision.jks`, mots de passe dans `app/android/key.properties` (non versionnés). **Sauvegarde-les** : sans eux, impossible de mettre à jour l'app installée. |
| Erreurs en production | Réglages › Journal des erreurs (local, copiable) |

Secrets GitHub pour la CI signée : `BRVM_KEYSTORE_BASE64` (`base64 -w0 brvm-decision.jks`), `BRVM_KEYSTORE_PASSWORD`, `BRVM_KEY_PASSWORD`.

## Navigation (v2) — fonctionne entièrement SANS IA
| Onglet | Contenu |
|---|---|
| **Marché** | Cote complète, indices, bandeaux : alertes déclenchées, wishlist en zone d'achat, détachements à venir de tes titres |
| **Suivi** | ★ Watchlist (variation, détachement à venir) · 🎯 Wishlist (prix cible, budget, priorité, thèse, « zone d'achat ✓ », titres achetables) · 🔔 Alertes |
| **Portefeuille** | Portefeuille réel (gain réel hors trésorerie) |
| **Actus** | 📰 Sika Finance + avis BRVM · 🚀 OPV & opérations (introductions, premières cotations, emprunts, augmentations de capital, fractionnements, radiations) · 💰 Détachements (à venir J-x, exercice, palmarès rendement 4 ans + croissance) · 📢 Annonces émetteurs (communiqués, AG, notations, dirigeants, seuils, résolutions) · 📄 BOC / AG |
| **Outils** | Portefeuille virtuel (argent fictif, cours réels, frais) · « Et si j'avais investi… » (backtest DCA + dividendes vs BRVM-C) · Projection d'épargne · Calculateur d'ordre · Assistant IA (optionnel) · Réglages |

Fiche titre : **analyse automatique sans IA** (✅ points forts / 👀 à surveiller / ⚠️ risques + verdict), historique dividendes 4 ans, menu wishlist / ordre simulé / backtest. Le Comité IA n'apparaît que si une clé est configurée.

## Détail des fonctions (v1)
| Onglet | Contenu | Source |
|---|---|---|
| **Marché** | 48 actions (cours, veille, ouverture, volume, variation), BRVM-C / BRVM-30 / BRVM-PRES, capitalisation, valeur échangée, hausses/baisses, recherche, filtre secteur, tri, favoris ★, alertes de prix | brvm.org |
| **Fiche titre** | Graphique 1M→5A/Max + MM20/MM50, perf 1M/3M/6M/1A/YTD, RSI14, MM200, volatilité, drawdown, plus haut/bas 52s, liquidité, rendement dividende, **score quantitatif 0-100** (formule transparente dans `lib/analysis/indicators.dart`) | sikafinance (historique OHLCV) |
| **Comité IA** | 4 membres (Value, Dividendes, Technique, Risk manager) répartis sur **Claude / GPT / Gemini / Grok / Ollama**, puis un président tranche : verdict, plan (entrée, taille, stop, objectif), checklist. Inspiré du *board* de founder-skill | tes clés API |
| **Portefeuille** | Dépôts, retraits, achats, ventes, dividendes, frais → PRU, +/- latentes et réalisées, **gain réel = valeur – apports nets** (la trésorerie ne gonfle pas la perf), poids, revue IA du portefeuille, export/import JSON | local |
| **Dividendes & docs** | Calendrier des dividendes (montant net, détachement, paiement et avis officiel), Bulletins Officiels de la Cote (PDF), convocations d'AG | BRVM. Sika Finance complète les détachements à venir et fournit les rendements historiques. |
| **IA** | Chat avec contexte auto (cote complète + dividendes + ton portefeuille) | |
| **Réglages** | Clés (stockées chiffrées : Keystore/Keychain), modèle par fournisseur avec bouton **Lister** (récupère les modèles réels de ta clé) et **Tester**, URL Ollama/OpenRouter, rafraîchissement auto, proxy CORS (Web) | |

Hors-ligne : dernier marché et historiques en cache (`shared_preferences`), historique complété de façon incrémentale.

## Lancer
```bash
cd app
flutter pub get
flutter run                 # téléphone Android branché (débogage USB)
flutter build apk --release # -> build/app/outputs/flutter-apk/app-release.apk
flutter run -d chrome       # Web : nécessite le proxy CORS (prérempli corsproxy.io)
```
Windows : activer le Mode développeur (`start ms-settings:developers`) — Flutter en a besoin pour les plugins.

Ollama depuis le téléphone : `OLLAMA_HOST=0.0.0.0 ollama serve`, puis Base URL `http://<IP-du-PC>:11434/v1`, modèle `qwen3.5:9b` (ou ton alias).

## Toutes les données (collecteur Python, stdlib seule)
```bash
cd collector
python brvm_collect.py                 # tout, depuis 2015, incrémental
python brvm_collect.py --only SNTS,ORAC --since 2020-01-01
```
Sortie `collector/data/` : `annonces.csv` (~510 avis/annonces, colonne `operation` = OPV/cotations/splits), `dividends_history.csv` (4 exercices), `dividends_upcoming.csv`, `quotes_latest.csv` (avec secteur/pays), `market_latest.json`, `history/<TICKER>.csv` (OHLCV quotidien, 48 titres + BRVMC + BRVM30), `dividends.csv`, `boc.csv`, `ag.csv`, `brvm_bundle.json`.

## Limites connues
- Flutter lit les pages publiques BRVM et Sika Finance. Les tests en direct dans `test/brvm_test.dart` vérifient les parseurs.
- sikafinance limite chaque requête à ~89 jours → l'app découpe automatiquement.
- L’écran **Actus → Détachements → Exercice** s’appuie sur le [calendrier officiel de la BRVM](https://www.brvm.org/fr/esv/paiement-de-dividendes). Les lignes complémentaires de Sika Finance portent le nom de leur source. Le collecteur Python utilise encore Richbourse pour son export `dividends.csv`.
- Le backtest utilise le calendrier historique BRVM. Les titres détenus avant le détachement donnent droit au dividende, crédité à la première séance disponible à partir de la date de paiement. Pour un exercice sans avis exploitable, le montant annuel de Sika Finance reste associé à une date estimée au 1er juillet de l’année suivante.
- Pas de fondamentaux (PER, PNB, résultat net) en source gratuite structurée : l'IA est instruite de le dire et de renvoyer au BOC / rapports.
- Pas de notifications push en arrière-plan : les alertes sont vérifiées à chaque rafraîchissement.
- Aide à la décision, pas un conseil en investissement.

`flutter test test/brvm_test.dart` vérifie les sources en direct et les calculs locaux. `flutter test test/ai_ollama_test.dart` exige un serveur Ollama local et le modèle `qwen-fast-64k:latest`.
