#!/usr/bin/env bash
# Compile l'app, ses 3 extensions et les tests pour le simulateur iOS, sans signature ni secret.
# Sert à corriger les erreurs de compilation sans dépendre du compte Apple Developer.
set -uo pipefail
cd "$(dirname "$0")/../.."
SUMMARY="${GITHUB_STEP_SUMMARY:-/dev/stdout}"
mkdir -p build

XCODE=$(ls -d /Applications/Xcode_26*.app 2>/dev/null | sort -V | tail -1 || true)
[ -n "$XCODE" ] || XCODE=$(ls -d /Applications/Xcode_*.app | sort -V | tail -1)
sudo xcode-select -s "$XCODE"
xcodebuild -version
command -v xcodegen >/dev/null || brew install xcodegen
xcodegen generate

xcodebuild build-for-testing -project Quinze.xcodeproj -scheme Quinze -configuration Debug \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath build/DerivedData \
  CODE_SIGNING_ALLOWED=NO 2>&1 | tee build/compile.log
status=${PIPESTATUS[0]}
# Nofri (app Église copte) : même code, condition NOFRI, ses extensions et son widget.
xcodebuild build -project Quinze.xcodeproj -scheme Nofri -configuration Debug \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath build/DerivedData \
  CODE_SIGNING_ALLOWED=NO 2>&1 | tee -a build/compile.log
nofri=${PIPESTATUS[0]}
[ "$status" -ne 0 ] || status=$nofri
# Hazzat (feuilles de hazzat, hors ligne) : app indépendante.
xcodebuild build -project Quinze.xcodeproj -scheme Hazzat -configuration Debug \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath build/DerivedData \
  CODE_SIGNING_ALLOWED=NO 2>&1 | tee -a build/compile.log
hazzat=${PIPESTATUS[0]}
[ "$status" -ne 0 ] || status=$hazzat
# Clair (l'actu expliquée) : app indépendante.
xcodebuild build -project Quinze.xcodeproj -scheme Clair -configuration Debug \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath build/DerivedData \
  CODE_SIGNING_ALLOWED=NO 2>&1 | tee -a build/compile.log
clair=${PIPESTATUS[0]}
[ "$status" -ne 0 ] || status=$clair
# Graphi (la Bible dans l'ordre du temps) : app indépendante.
xcodebuild build -project Quinze.xcodeproj -scheme Graphi -configuration Debug \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath build/DerivedData \
  CODE_SIGNING_ALLOWED=NO 2>&1 | tee -a build/compile.log
graphi=${PIPESTATUS[0]}
[ "$status" -ne 0 ] || status=$graphi

errors=$(grep -E "^/.*: error: " build/compile.log | sed 's#^.*/Quinze/Quinze/##; s#^/Users/runner/work/[^/]*/[^/]*/##' | sort -u)
count=$(printf '%s' "$errors" | grep -c . || true)
{
  if [ "$status" -eq 0 ]; then
    echo "### Compilation réussie (Quinze et Nofri : apps, extensions, widget et tests)"
  else
    echo "### Compilation en échec : $count erreur(s)"
    echo '```'
    printf '%s\n' "$errors" | head -n 300
    grep -E "error:" build/compile.log | grep -vE "^/.*: error: " | sort -u | head -n 30
    echo '```'
  fi
} >> "$SUMMARY"
exit "$status"
