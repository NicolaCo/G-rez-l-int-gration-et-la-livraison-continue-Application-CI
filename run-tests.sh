#!/usr/bin/env bash
set -euo pipefail

EXIT_DETECTION=10
EXIT_DEPENDENCY=11

usage() {
  cat <<'EOF'
Usage: run-tests.sh

Runs unit tests for the current project (back or front), auto-detected.
Run this script from inside the backend or frontend project directory.
Generated test reports are copied into the ./test-results directory.
EOF
}

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
  usage
  exit 0
fi

detect_target() {
  local dir="$1"
  if [[ -f "$dir/build.gradle" || -f "$dir/build.gradle.kts" ]]; then
    echo "back"
    return 0
  fi
  if [[ -f "$dir/angular.json" ]]; then
    echo "front"
    return 0
  fi
  return 1
}

copy_reports() {
  local target="$1"
  local project_dir="$2"
  local dest="$project_dir/test-results"

  rm -rf "$dest"
  mkdir -p "$dest"

  case "$target" in
    back)
      if compgen -G "$project_dir/build/test-results/test/TEST-*.xml" > /dev/null; then
        cp "$project_dir"/build/test-results/test/TEST-*.xml "$dest/"
      fi
      if [[ -d "$project_dir/build/reports/tests/test" ]]; then
        cp -r "$project_dir/build/reports/tests/test" "$dest/html"
      fi
      ;;
    front)
      if [[ -f "$project_dir/.vitest/junit/output.xml" ]]; then
        cp "$project_dir/.vitest/junit/output.xml" "$dest/output.xml"
      fi
      if [[ -d "$project_dir/reports" ]]; then
        cp -r "$project_dir/reports/." "$dest/"
      fi
      if [[ -d "$project_dir/coverage" ]]; then
        cp -r "$project_dir/coverage" "$dest/coverage"
      fi
      ;;
  esac

  if find "$dest" -mindepth 1 -print -quit | grep -q .; then
    echo "==> Rapports de test copiés dans : $dest"
  else
    echo "==> Aucun rapport de test trouvé à copier dans : $dest"
  fi
}

check_dependencies() {
  local target="$1"
  local project_dir="$2"

  case "$target" in
    back)
      if ! command -v java >/dev/null 2>&1; then
        echo "Error: Java est introuvable. Installez un JDK avant de lancer les tests." >&2
        exit "$EXIT_DEPENDENCY"
      fi
      if [[ ! -x "$project_dir/gradlew" ]] && ! command -v gradle >/dev/null 2>&1; then
        echo "Error: ni ./gradlew ni gradle n'est disponible dans : $project_dir" >&2
        exit "$EXIT_DEPENDENCY"
      fi
      ;;
    front)
      if ! command -v npm >/dev/null 2>&1; then
        echo "Error: npm est introuvable. Installez Node/npm avant de lancer les tests." >&2
        exit "$EXIT_DEPENDENCY"
      fi
      if [[ ! -d "$project_dir/node_modules" ]]; then
        echo "Error: dépendances front manquantes ($project_dir/node_modules absent). Lancez \"npm ci\" (ou \"npm install\") dans $project_dir." >&2
        exit "$EXIT_DEPENDENCY"
      fi
      ;;
  esac
}

# Detect from the current working directory first, then from the script's location.
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TARGET=""
PROJECT_DIR=""

if TARGET="$(detect_target "$PWD")"; then
  PROJECT_DIR="$PWD"
elif TARGET="$(detect_target "$SCRIPT_DIR")"; then
  PROJECT_DIR="$SCRIPT_DIR"
else
  echo "Error: impossible de détecter le projet (back ou front)." >&2
  echo "Lancez ce script depuis le dossier back (Java/Gradle) ou front (Angular)." >&2
  exit "$EXIT_DETECTION"
fi

check_dependencies "$TARGET" "$PROJECT_DIR"

STATUS=0

case "$TARGET" in
  back)
    echo "==> Backend détecté — lancement des tests unitaires (Gradle) dans : $PROJECT_DIR"
    cd "$PROJECT_DIR"
    rm -rf "$PROJECT_DIR/build/test-results" "$PROJECT_DIR/build/reports/tests"
    if [[ -x "./gradlew" ]]; then
      ./gradlew test || STATUS=$?
    else
      gradle test || STATUS=$?
    fi
    copy_reports "back" "$PROJECT_DIR" || echo "Warning: échec de la copie des rapports de test." >&2
    ;;
  front)
    echo "==> Frontend détecté — lancement des tests unitaires (Angular/Vitest) dans : $PROJECT_DIR"
    cd "$PROJECT_DIR"
    rm -rf "$PROJECT_DIR/.vitest" "$PROJECT_DIR/reports" "$PROJECT_DIR/coverage"
    npm test || STATUS=$?
    copy_reports "front" "$PROJECT_DIR" || echo "Warning: échec de la copie des rapports de test." >&2
    ;;
esac

exit "$STATUS"
