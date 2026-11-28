#!/usr/bin/env bash
# Chaîne de release locale de BRVM Décision.
#   ./scripts/release.sh            -> analyse, tests hors-ligne, APK signés (par ABI + universel), AAB, checksums
#   ./scripts/release.sh --live     -> ajoute les tests sur les vraies sources
#   ./scripts/release.sh --bump     -> incrémente le build number (+N) avant de construire
# Sorties : ../releases/<version>/  (APK, AAB, SHA256SUMS, CHANGELOG extrait)
set -euo pipefail
cd "$(dirname "$0")/.."

LIVE=0; BUMP=0
for a in "$@"; do
  case "$a" in
    --live) LIVE=1 ;;
    --bump) BUMP=1 ;;
    *) echo "option inconnue: $a"; exit 2 ;;
  esac
done

if [ "$BUMP" = 1 ]; then
  python - <<'E'
import re
p = 'pubspec.yaml'
s = open(p, encoding='utf8').read()
m = re.search(r'^version: (\d+\.\d+\.\d+)\+(\d+)', s, re.M)
s = s.replace(m.group(0), f'version: {m.group(1)}+{int(m.group(2)) + 1}')
open(p, 'w', encoding='utf8').write(s)
print('build ->', int(m.group(2)) + 1)
E
fi

VERSION=$(grep -E '^version:' pubspec.yaml | sed 's/version: //' | tr -d '\r')
NAME=${VERSION%%+*}
echo "== BRVM Décision $VERSION"

[ -f android/key.properties ] || echo "!! android/key.properties absent : APK signé avec la clé DEBUG"

echo "== 1/5 dépendances";   flutter pub get >/dev/null
echo "== 2/5 analyse";       flutter analyze --no-fatal-infos
echo "== 3/5 tests";         flutter test --exclude-tags live,ollama
if [ "$LIVE" = 1 ]; then     flutter test --tags live --exclude-tags ollama; fi
echo "== 4/5 build APK";     flutter build apk --release --split-per-abi
                             flutter build apk --release
echo "== 5/5 build AAB";     flutter build appbundle --release

OUT="../releases/$NAME"
mkdir -p "$OUT"
cp build/app/outputs/flutter-apk/app-release.apk          "$OUT/BRVM-Decision-$NAME-universel.apk"
for abi in arm64-v8a armeabi-v7a x86_64; do
  f="build/app/outputs/flutter-apk/app-$abi-release.apk"
  [ -f "$f" ] && cp "$f" "$OUT/BRVM-Decision-$NAME-$abi.apk"
done
cp build/app/outputs/bundle/release/app-release.aab        "$OUT/BRVM-Decision-$NAME.aab"
( cd "$OUT" && sha256sum *.apk *.aab > SHA256SUMS )
awk "/^## \\[$NAME\\]/{f=1;print;next} /^## \\[/{f=0} f" CHANGELOG.md > "$OUT/NOTES.md" || true
ls -la "$OUT"
echo "== OK : $OUT  (sur ton téléphone : BRVM-Decision-$NAME-arm64-v8a.apk)"
