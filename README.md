# G-rez-l-int-gration-et-la-livraison-continue-Application-CI

Workflow GitHub Actions réutilisable (`.github/workflows/ci.yml`, `workflow_call`) pour les projets front (Node/Angular) et back (Java). Il enchaîne **tests → image Docker GHCR → release semantic-release**.

## Pipeline

```text
test ──▶ build ──▶ release (uniquement sur main)
```

| Job | Rôle |
| --- | --- |
| `test` | Installe le runtime (`java` : JDK Temurin + cache Gradle en lecture seule hors `main` ; `node` : Node + cache npm sur `package-lock.json`), exécute `install-command` puis `test-command`, et archive `report-paths` dans l’artefact `test-reports` (même en cas d’échec). |
| `build` | Construit `./Dockerfile` à la racine du projet avec Docker Buildx (cache GHA) et pousse l’image sur GHCR. Tags : nom de branche, SHA du commit, et `latest` **uniquement sur `main`**. |
| `release` | Exécuté seulement sur `main` après `build` : `semantic-release` crée le tag `vX.Y.Z` et la GitHub Release, et met à jour la version du projet. |

## Entrées (`with`)

| Input | Requis | Défaut | Description |
| --- | --- | --- | --- |
| `runtime` | oui | — | `java` ou `node` |
| `java-version` | non | `21` | Version du JDK (Temurin) |
| `node-version` | non | `22` | Version de Node pour `test` |
| `install-command` | non | `''` | Commande d’installation, ex. `npm ci` (vide pour Gradle) |
| `test-command` | oui | — | Commande de tests, ex. `npm test -- --watch=false` ou `./mvnw verify` |
| `report-paths` | oui | — | Glob des rapports à uploader, ex. `coverage/**` |
| `image-name` | oui | — | Nom complet de l’image GHCR, ex. `ghcr.io/<owner>/<app>-front` |
| `require-version-file` | non | `true` | Échoue si aucun fichier de version n’est détecté ; passer `false` pour autoriser une release sans bump de fichier |

## Secret

| Secret | Requis | Usage |
| --- | --- | --- |
| `GHCR_WRITE_TOKEN` | oui | Mot de passe de `docker/login-action` sur `ghcr.io`. Passer `${{ secrets.GITHUB_TOKEN }}` côté appelant. |

## Permissions côté appelant

Un workflow appelé ne peut pas avoir plus de permissions que son appelant. Sur le job ou le workflow appelant :

```yaml
permissions:
  contents: write        # commit de bump + tag + GitHub Release
  issues: write          # commentaires sur les issues
  pull-requests: write   # commentaires sur les PR
  packages: write        # push de l'image GHCR
```

La protection de branche sur `main` doit autoriser `GITHUB_TOKEN` / `github-actions[bot]` à pousser directement, sinon le commit de bump échoue.

## Exemples d’utilisation

### Projet Angular / Node

```yaml
name: CI

on:
  push:
    branches: [main, setup]
  pull_request:

permissions:
  contents: write
  issues: write
  pull-requests: write
  packages: write

jobs:
  ci:
    uses: NicolaCo/G-rez-l-int-gration-et-la-livraison-continue-Application-CI/.github/workflows/ci.yml@main
    with:
      runtime: node
      node-version: '22'
      install-command: npm ci
      test-command: npm test -- --watch=false
      report-paths: coverage/**
      image-name: ghcr.io/NicolaCo/mon-app-front
    secrets:
      GHCR_WRITE_TOKEN: ${{ secrets.GITHUB_TOKEN }}
```

### Projet Java (Maven ou Gradle)

```yaml
jobs:
  ci:
    uses: NicolaCo/G-rez-l-int-gration-et-la-livraison-continue-Application-CI/.github/workflows/ci.yml@main
    with:
      runtime: java
      java-version: '21'
      test-command: ./mvnw -f back/pom.xml verify
      report-paths: back/target/site/jacoco/**
      image-name: ghcr.io/NicolaCo/mon-app-back
    secrets:
      GHCR_WRITE_TOKEN: ${{ secrets.GITHUB_TOKEN }}
```

Le `Dockerfile` doit se trouver à la racine du dépôt appelant.

## Détection et mise à jour de la version

Aucun input de fichier de version n’est nécessaire : le job `release` détecte automatiquement le fichier présent (racine d’abord, puis recherche jusqu’à 3 niveaux, en excluant `.git`, `node_modules`, `target`, `build`) :

| `runtime` | Fichiers détectés (ordre de priorité) | Mise à jour |
| --- | --- | --- |
| `node` | `package.json` | `npm version --no-git-tag-version` (`package.json` + `package-lock.json`) |
| `java` | `pom.xml` | `mvn versions:set -DgenerateBackupPoms=false` |
| `java` | `build.gradle`, `build.gradle.kts`, `gradle.properties` | `sed` sur la ligne `version` |

Le fichier modifié est commité avec `chore(release): <version> [skip ci]` (évite de relancer la CI en boucle), puis le tag `v<version>` et la GitHub Release sont créés sur ce commit. **Aucune publication npm** n’est effectuée.

Si aucun fichier de version n’est détecté, le job `release` échoue par défaut pour éviter une release/tag désynchronisé ; passer `require-version-file: false` pour autoriser explicitement une release sans mise à jour de fichier.

## Règles de release

`semantic-release` utilise la convention Angular sur les commits arrivés sur `main` depuis le dernier tag `vX.Y.Z` :

| Message de commit | Type | Exemple depuis `v1.0.0` |
| --- | --- | --- |
| `fix:` / `perf:` | patch | `v1.0.1` |
| `feat:` | minor | `v1.1.0` |
| `feat!:` ou `BREAKING CHANGE:` | major | `v2.0.0` |
| `ci:`, `chore:`, `docs:`, `test:`, `refactor:` | aucune release | — |

- Si le dépôt n’a **aucun tag `v*`**, le premier commit déclencheur produit **`v1.0.0`** (pas `0.0.1`). Pour démarrer en `0.x`, poser un tag initial : `git tag v0.0.1 <sha> && git push origin v0.0.1`.
- Avec **Squash and merge**, c’est le titre de la PR qui sert de message de commit analysé.
- La version déjà écrite dans `package.json` ou `pom.xml` n’est pas utilisée comme point de départ : seul l’historique des tags Git compte.

Note :
Le script run-tests.sh servait à tester les mécaniques de test en local.