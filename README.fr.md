# Brownie C

[English](README.md) | [한국어](README.ko.md) | [Español](README.es.md) | [中文](README.zh.md) | **Français** | [हिन्दी](README.hi.md)

Brownie C (`.brc`) permet d’intégrer des règles dans une application pour calculer une remise ou vérifier un enregistrement binaire. Une machine virtuelle à bytecode écrite en Fairy C vérifie chaque programme avant son exécution.

[SDK de développement 4.1.0 (ABI 6)](docs/embedding/abi6.md) ·
[Guide du SDK 3.70.0 (ABI 5)](docs/embedding/abi5.md) ·
[Paquets locaux et retour arrière](docs/engineering/abi5-bundles.md) ·
[Guide du langage](tools/abi5/spec/language.md) ·
[Grammaire](tools/abi5/grammar.ebnf) ·
[Documentation (EN)](docs-site/src/content/docs/en/index.md) ·
[Versions](https://github.com/0disoft/browniec/releases)

> [!WARNING]
> Il n'est pas recommandé d'utiliser Brownie C pour des projets critiques avant `v7.7.0`.
> À la sortie de `v7.0.0`, toutes les versions précédentes et leurs dépendances aval seront supprimées.

## Objectifs de conception

L’application hôte doit pouvoir intégrer les règles en toute sécurité et prévoir leur coût. Elle approuve les conditions d’entrée et fixe le budget de Fuel. Les règles s’exécutent sans ramasse-miettes, calcul en virgule flottante ni accès direct aux entrées et sorties externes.

Nous visons un moteur compact et des paquets limités aux fichiers nécessaires à chaque cible. Les vérifications couvrent les cibles et les cas indiqués. Mesurez la taille et la latence dans votre application.

## SDK de développement · Brownie C 4.1.0 (ABI 6)

Sous Linux AMD64, le **[SDK de développement Brownie C 4.1.0 (`ABI 6`, `Fuel 5`)](docs/embedding/abi6.md)** isolé exporte `bc_get_api_v6` via `build/sdk6` (`libbrownie.so.6`, `libbc6frame.so`) et la CLI `./brownie4` (`migrate`, `run`, `--version`). Il lie une copie privée du moteur scalaire Fairy C `4.38.0` (`fairyc-language/24`), exige une preuve sur chaque chemin et ajoute les limites explicites `span` et `field` (`examples/v4/frame.brc`). Les programmes ABI 5 et `./brownie` restent séparés.

```sh
source build/abi5-dev/env.sh
python3 -B tools/abi6/build.py
/usr/bin/python3 -B tools/abi6/verify.py
./brownie4 --version
```

## Base de développement conservée · Brownie C 3.70.0 (ABI 5)

Ce guide suit `HEAD`. Le dernier tag public est **[`v3.50.0`](https://github.com/0disoft/browniec/tree/v3.50.0)** ([notes](docs/ops/releases/v3.50.0.md)) ; l’ancien tag [v0.42.0](https://github.com/0disoft/browniec/tree/v0.42.0) précède l’ABI 5.

La ligne conservée **Brownie C 3.70.0 (`ABI 5`, `brownie.fuel/4`)** pour Linux AMD64 est fournie via `./brownie` et `libbrownie.so.5` avec des liaisons C et Rust. Les espaces de développement ABI 5 configurés utilisent [Fairy C v4.38.0 et language 24](tools/abi5/fc24/README.md) ; le verrou racine historique `toolchain.json` reste sur `v3.30.0` (`language 21`).

- **[Intervalles Worker](docs/engineering/abi5-web.md#wide-endpoints)** — Les intervalles du Worker acceptent `i32`, `i64` et `u64`.
- **[3.47–3.50](docs/embedding/abi5.md#rust-multi-plan-ticks-in-347)** — Rust accepte plusieurs plans par tick. Repérez les écarts intermédiaires, examinez les suites de cas et testez la nouvelle session avant la bascule.
- **[3.46](docs/engineering/abi5-tick-workspace.md)** — L’essai n’a pas atteint la réduction visée de 10 % du p95. La machine virtuelle d’origine reste en service.
- **[3.41–3.45](docs/embedding/abi5.md#execution-targets-in-341)** — Vérifiez la compatibilité avant approbation. Les lots typés préservent l’ordre et acceptent les valeurs `u64`.
- **[3.37–3.40](docs/engineering/abi5-bundles.md)** — Réutilisez la mémoire du tick, traitez les mouvements en une requête au Worker, rejouez des ticks hors ligne et restaurez un paquet vérifié.
- **[3.33–3.36 · SDK expérimental pour navigateur](docs/engineering/abi5-web.md)** — Des cas communs permettent de comparer les résultats et le Fuel des moteurs natif, de référence et web. Les Workers typés gèrent les scalaires, les octets et les enregistrements, la reprise et une échéance pour tout le tick.
- [Comparer les limites d’entrée et les budgets de Fuel (3.32)](docs/embedding/abi5.md#compare-input-limits-and-fuel-in-332) · `analyze --compare-limits`
- **Routes de règles et comparaison de déploiements (3.14)** : prépare, publie et rétablit par nouvelle approbation des instantanés de règles, et exécute `diff` / `compare` entre déploiements préparés ([détails](docs/embedding/abi5.md#rule-routes-and-deployment-comparison-in-314)).
- **Pipelines natifs et flux reprenables (3.13)** : exécute des pipelines typés de 2 à 8 étapes et des flux cadrés reprenables avec échéance partagée optionnelle (3.8) ([détails](docs/embedding/abi5.md#native-pipelines-and-resumable-streams-in-313)).
- **Enregistrements compacts et opérations SIMD (3.12)** : inspecte les dispositions compactes (`le`/`be`) et agrège les champs typés (`sum`, `min`, `max`, `count`, `find`) ([détails](docs/embedding/abi5.md#record-field-operations-in-312)).
- **Espaces de travail réutilisables et lots ordonnés (3.7, 3.11)** : réutilise les tampons VM et de lot appartenant à l'appelant pour évaluer jusqu'à `4 096` lignes par appel ([détails](docs/embedding/abi5.md#reusable-execution-workspace-in-311)).
- **Bornes Fuel statiques et images compactes (3.5, 3.6, 3.10)** : explique les bornes Fuel sensibles au chemin, spécialise les appels auxiliaires, applique des plages scalaires approuvées et génère des images compactes ([détails](docs/embedding/abi5.md#call-contexts-and-scalar-ranges-in-310)).
- **Découverte de contrat et télémétrie optionnelle (3.9, 3.14)** : interroge les limites et types avec `./brownie limits --json`, et active des compteurs par plan/étape via `BC5_EXT_TELEMETRY`.

Exemple de règle (`examples/v3/checkout.brc`) :

```text
rule checkout(subtotal: i64, member: bool, coupon: i64): i64 {
    if subtotal < 0 {
        fail InvalidSubtotal
    }
    if coupon < 0 {
        fail InvalidCoupon
    }
    var total := subtotal
    if member && subtotal >= 30000 {
        if coupon > subtotal {
            total = 0
        } else {
            total -= coupon
        }
    }
    if total < 30000 {
        total += 3000
    }
    return total
}
```

### Démarrage rapide (ABI 5 / Linux AMD64)

Pour l’archive locale `3.70.0` et le retour vers `3.60.0`, consultez le [guide de passation](docs/engineering/abi5-370-handoff.md). Avec le [profil de développement ABI 5](tools/abi5/fc24/README.md) activé, la commande ci-dessous reconstruit natif, référence et web ; sans lui, le flux `language 21` (`toolchain.json`, `v3.30.0`) reste disponible.

```sh
python3 -B tools/build-abi5.py
./brownie check examples/v3/checkout.brc
./brownie analyze examples/v3/ledger.brc --explain
./brownie limits --json
```

Consultez [examples/v3](examples/v3), le [guide compact du langage](tools/abi5/spec/language.md), la [grammaire](tools/abi5/grammar.ebnf) et la [vérification ABI 5](docs/embedding/abi5.md#build-and-verify-in-the-repository). Vérifiez le SDK compilé avec `/usr/bin/python3 -B tools/verify-abi5.py build/sdk5`.

### Commandes CLI `brownie` (ABI 5)

| Commande | Rôle |
| --- | --- |
| `brownie init PROJECT [--template ...]` | Crée un projet de règle (`shipping`, `checkout` ou `ledger`) |
| `brownie prepare PROJECT [options]` | Compile et prépare un répertoire de déploiement avec bornes, limites et politiques |
| `brownie check PROJECT [--json]` | Compile et vérifie statiquement une règle v3 sans l'exécuter |
| `brownie run PROJECT --deployment ... --policy ... --run ... --input ...` | Exécute une règle approuvée sur un JSON scalaire ou des octets bruts |
| `brownie pipeline PROJECT --input ...` | Exécute un pipeline typé multi-étapes |
| `brownie stream PROJECT --deployment ... --policy ... --run ... --input ...` | Traite un flux de lignes cadrées (`--batch-size` optionnel) |
| `brownie analyze PROJECT [--explain] [--input-bytes N] [--ranges ...]` | Calcule les bornes Fuel structurelles et explique les chemins de coût |
| `brownie inspect PROJECT [--layouts]` | Inspecte les métadonnées compilées et dispositions compactes |
| `brownie fmt` / `brownie fix` / `brownie explain` | Formate le code, applique des corrections sûres ou explique les diagnostics |
| `brownie diff OLD NEW` / `brownie compare OLD NEW --input ...` | Compare les métadonnées ou les résultats d'exécution et deltas de Fuel |
| `brownie preflight PREPARED --target typed-worker --json` | Vérifier la compatibilité du Worker sans accorder d’autorisation |
| `brownie analyze PROJECT --compare-limits BEFORE AFTER` | Comparer les limites d’entrée, les bornes et les budgets de Fuel |
| `brownie compare OLD NEW --corpus FILE --format jsonl --strict-contract` | Comparer les résultats et le Fuel sur un corpus et indiquer la compatibilité stricte des routes |
| `brownie tick-record TICK ACTIVE --inputs FILE` | Enregistrer un cas avec des entrées explicites |
| `brownie tick-replay CASE ACTIVE CANDIDATE --inputs FILE --trace` | Repérer le premier écart, y compris dans les résultats intermédiaires |
| `brownie tick-replay --suite SUITE ACTIVE CANDIDATE` | Évaluer les cas obligatoires et les changements permis sans changer de session |
| `brownie migrate PROJECT` | Migre d'anciens manifestes de projet |
| `brownie limits [--json]` | Affiche les limites ABI 5 (`65 536` octets source, `128` fonctions, `4 096` lignes par lot, `1 048 576` octets d'entrée) et les types |

## SDK précédents (ABI 4 / ABI 3)

- **[SDK Linux AMD64 2.5.0 (ABI 4)](docs/embedding/abi4.md)** : relie jusqu'à huit [règles en pipeline](docs/embedding/abi4.md#rule-pipelines-in-25), prend en charge les [flux cadrés](docs/embedding/abi4.md#framed-streams-in-24), prouve les bornes Fuel pour les [règles d'octets prises en charge](docs/embedding/abi4.md#byte-rule-proofs-in-22) et accepte des enregistrements jusqu'à huit champs entiers. Voir les [mesures mono-worker](docs/embedding/abi4.md#single-worker-execution-in-23) et l'[exemple checkout](examples/record-checkout.brc). Conservez le SDK ABI 3 pour rollback et réapprouvez les projets migrés.
- **[SDK de développement Linux AMD64 1.59.0 (ABI 3)](docs/embedding/abi3.md#relocatable-sdk)** : fournit `browniec-sdk`, CMake, pkg-config et Rust pour les règles entières et d'octets en lecture seule. [Benchmark paquets](docs/embedding/abi3.md#prepared-byte-calls-and-benchmarking-in-115) · [Planification automatique et réglage](docs/embedding/abi3.md#adaptive-byte-batches-in-119)

## CLI et langage hérités (`browniec` 0.73 / ABI 2)

> [!NOTE]
> Le manifeste racine `fairy.toml`, les anciens exemples (`examples/*.brc`) et la CLI `browniec` restent sur la ligne héritée `brownie.safe/0.3` / `0.73` (séparée de `brownie` 3.70.0 / ABI 5). Le [site de documentation (EN)](docs-site/src/content/docs/en/index.md) couvre la piste v3 (ABI 5) et les sections héritées.

### En un coup d'œil

- **Vérification statique avant exécution** : les erreurs de typage, cas `switch` manquants et emprunts conflictuels `ref` / `ref mut` sur des tranches sont rejetés avant le lancement de la VM.
- **Mesure déterministe via `--fuel`** : chaque opération de la VM consomme du Fuel (`256` par défaut, `16 000 000` max) afin d'arrêter proprement les boucles infinies ; les dépassements d'entiers, divisions par zéro et accès hors limites déclenchent également un trap propre.
- **Frontière de VM confinée** : le bytecode est généré uniquement en mémoire depuis le source — sans JIT, chargement externe de bytecode, GC, flottants, pointeurs bruts (`ptr`) ni E/S OS ambiantes.
- **Exécution isolée et politiques hôtes** : prend en charge l'exécution `--isolated` (workers AppContainer/Job sous Windows ou workers enfants sous Linux) et des autorisations explicites par politique/catalogue pour l'accès structuré à l'hôte.
- **SDK C intégrable (révision 2)** : paquets SDK C distincts pour [Windows](docs/embedding/windows-c-sdk.md) et [Linux](docs/embedding/linux-c-sdk.md) destinés aux hôtes natifs de confiance.

Exemple hérité (`examples/shipping-fee.brc`) :

```c
module main;

fn i32 evaluate(i32 order_total) {
    if (order_total < 30000) {
        return 3000;
    }
    return 0;
}
```

### Démarrage rapide (versions héritées de `browniec`)

Téléchargez dans le même dossier le ZIP de la CLI Windows AMD64 ou Linux
AMD64 et le fichier `SHA256SUMS.txt` de la même version. Le guide indique
comment vérifier et extraire le ZIP, puis lancer `check`, `run` et `eval-i32`.
[Versions](https://github.com/0disoft/browniec/releases) · [Guide par plateforme](README.md#quickstart-legacy-browniec-releases)

Pour intégrer Brownie C dans un programme C, utilisez le SDK de votre système.
[SDK Windows](docs/embedding/windows-c-sdk.md) · [SDK Linux](docs/embedding/linux-c-sdk.md)

Pour compiler depuis les sources, consultez le [guide de développement](DEVELOPMENT.md).

### Évaluer des règles et exemples hérités

Les exemples suivants utilisent une copie des sources et la CLI `browniec` compilée dans celle-ci.

- **Règle scalaire unique et lot de tests CSV** :
  ```powershell
  ./build/browniec.exe eval-i32 examples/shipping-fee.brc 29999 --json
  ./build/browniec.exe eval-i32 examples/shipping-fee.brc 30000 --json
  ./build/browniec.exe test-i32 examples/shipping-fee.brc examples/shipping-fee.csv
  ```
  `eval-i32` retourne respectivement `3000` et `0` ; `test-i32` compile une seule fois et affiche `test-i32: 2 cases passed`.
- **Registre binaire de commandes (`examples/packet-ledger.brc`)** :
  ```powershell
  python -c "from pathlib import Path; Path('build/packet-ledger.bin').write_bytes(bytes.fromhex('464201010102030090'))"
  ./build/browniec.exe run examples/packet-ledger.brc --input build/packet-ledger.bin --fuel 16000000 --json-v2
  ```
  Valide un registre binaire structuré avec somme de contrôle modulo 251 et retourne `return_i32: 6` (ou `-1` à `-5` si le paquet est invalide). Voir les [commandes de régression](VALIDATION.md#binary-order-ledger-regression).

### Commandes CLI héritées `browniec`

| Commande | Rôle |
| --- | --- |
| `browniec check SOURCE` / `--project FILE` | Compile et vérifie la syntaxe, les types et les emprunts sans exécuter le code invité |
| `browniec run SOURCE` / `--project FILE` | Vérifie et exécute un programme (`--input FILE\|--stdin`, `--fuel N`, `--isolated`) |
| `browniec eval-i32 SOURCE N` | Évalue une règle `evaluate` pure `i32` (`--isolated` pris en charge sous Windows) |
| `browniec test-i32` / `test-project` | Exécute des lots CSV/cas attendus avec une seule compilation |
| `browniec inspect` | Inspecte `--ir`, `--limits`, `--capabilities` ou `--project-profiles` |
| `browniec catalog-hash` / `catalog-diff` | Calcule les empreintes SHA-256 du catalogue et audite les droits d'écriture hôte |

Ajoutez `--json` (`browniec.result/v1`) ou `--json-v2` (`browniec.result/v2`) pour obtenir une sortie structurée. Les entrées CLI mono-fichier acceptent jusqu'à `4 096` octets UTF-8 ; les projets ordinaires acceptent `16` sources par défaut (`32` avec `--project-32`) dans le même budget source de `4 096` octets. Voir [Contrat CLI](docs/cli/command-contract.md) et [Configuration](docs/cli/configuration.md).

### Profil du langage hérité et périmètre de livraison

Le profil `brownie.safe/0.3` vise la validation de données applicatives, les codecs d'octets et l'évaluation de règles :

- **Inclus** : `bool`, `u8`, `i32`, `i64`, `u32`, `usize` ; tableaux scalaires (`1..4096` éléments) ; `struct` simples acycliques bornés ; emprunts `ref` / `ref mut` et vues texte/octets ; `Option` / `Result` avec `?` ; arithmétique vérifiée.
- **Exclus** : `resource` utilisateur, génériques, énumérations arbitraires, pointeurs bruts, FFI, JIT, chaînes dynamiques, tables associatives, fermetures, threads et GC invité.

| Niveau | Rôle visé | État actuel |
| --- | --- | --- |
| `core` | Compilateur source et CLI VM bornée | Sous-ensembles expérimentaux actifs (`i32`/`i64`/`u8`/`u32`/`usize`/`bool`, tableaux, structs simples, tranches, `?`, `--project`, `eval-i32`) |
| `restricted` | Worker isolé + courtier | Workers Windows AppContainer/Job pour règles scalaires, mono-fichier et projets configurés ; routes worker Linux pour entrées d'octets et projets configurés |
| `embed` | Intégration hôte natif via ABI C | Paquets SDK C révision 2 sous Windows et Linux ([Windows](docs/embedding/windows-c-sdk.md), [Linux](docs/embedding/linux-c-sdk.md)) ; SDK ABI 3/4/5/6 pour Linux AMD64 |

Les exécutions CLI ordinaires s'appliquent uniquement aux **sources locales de confiance** ; tout code non fiable requiert un worker isolé par l'OS (`--isolated`). Réussir la vérification VM ne prouve ni l'exactitude métier d'une règle ni la sûreté des adaptateurs hôtes externes.

## Documentation

| Sujet | Document |
| --- | --- |
| SDK de développement et langage actuel | [Guide 4.1.0 ABI 6](docs/embedding/abi6.md) · [Exemples v4](examples/v4) · [Guide 3.70.0 ABI 5](docs/embedding/abi5.md) · [Guide du langage](tools/abi5/spec/language.md) · [Grammaire](tools/abi5/grammar.ebnf) · [Exemples v3](examples/v3) |
| SDK précédents | [Guide ABI 4](docs/embedding/abi4.md) · [Guide ABI 3](docs/embedding/abi3.md) |
| Site de documentation (EN) | [docs-site](docs-site/src/content/docs/en/index.md) · [Notes v3.50.0](docs/ops/releases/v3.50.0.md) · [v0.39.0 (hérité)](docs/ops/releases/v0.39.0.md) |
| Architecture et frontières de confiance | [ARCHITECTURE.md](ARCHITECTURE.md) · [Spécification produit](docs/product/02-spec.md) · [Référence de conception](docs/design-baseline.md) |
| Contrats CLI et intégration hérités | [Contrat de commandes](docs/cli/command-contract.md) · [Sorties et codes de retour](docs/cli/output-and-exit-codes.md) · [Notes CLI Linux](docs/engineering/linux-native-cli.md) |
| Index d'ingénierie et avancement | [docs/README.md](docs/README.md) · [Feuille de route](docs/product/01-roadmap.md) · [Travaux restants](docs/product/04-remaining-work.md) |
| Développement et validation | [DEVELOPMENT.md](DEVELOPMENT.md) · [VALIDATION.md](VALIDATION.md) · [Sondes M0](probes/m0/README.md) · [CONTRIBUTING.md](CONTRIBUTING.md) |

## Licence

[Apache-2.0 WITH LLVM-exception](LICENSE) (`Copyright 2026 0disoft`) — voir [LICENSE-LLVM-EXCEPTION](LICENSE-LLVM-EXCEPTION), [NOTICE](NOTICE) et [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). Le paquet `editors/vscode` conserve `Apache-2.0`.
