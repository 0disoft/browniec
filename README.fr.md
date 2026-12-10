# Brownie C

[English](README.md) | [한국어](README.ko.md) | [Español](README.es.md) | [中文](README.zh.md) | **Français** | [हिन्दी](README.hi.md)

Brownie C (`.brc`) est un langage embarqué de règles et de transformation d'octets doté d'une VM bytecode bornée implémentée en Fairy C. Les programmes sont vérifiés statiquement avant exécution et s'exécutent sous un budget explicite d'opérations `--fuel`, sans ramasse-miettes, calcul flottant ni accès ambiant aux fichiers ou au réseau.

[Documentation](docs-site/src/content/docs/en/index.md) ·
[Contrat CLI](docs/cli/command-contract.md) ·
[Notes de version v0.39.0](docs/ops/releases/v0.39.0.md) ·
[Versions](https://github.com/0disoft/browniec/releases)

## En un coup d'œil

- **Vérification statique avant exécution** : les erreurs de typage, cas `switch` manquants et emprunts conflictuels `ref` / `ref mut` sur des tranches sont rejetés avant le lancement de la VM.
- **Mesure déterministe via `--fuel`** : chaque opération de la VM consomme du Fuel (`256` par défaut, `16 000 000` max) afin d'arrêter proprement les boucles infinies ; les dépassements d'entiers, divisions par zéro et accès hors limites déclenchent également un trap propre.
- **Frontière de VM confinée** : le bytecode est généré uniquement en mémoire depuis le source — sans JIT, chargement externe de bytecode, GC, flottants, pointeurs bruts (`ptr`) ni E/S OS ambiantes.
- **Exécution isolée et politiques hôtes** : prend en charge l'exécution `--isolated` (workers AppContainer/Job sous Windows ou workers enfants sous Linux) et des autorisations explicites par politique/catalogue pour l'accès structuré à l'hôte.
- **SDK C intégrable (révision 2)** : paquets SDK C distincts pour [Windows](docs/embedding/windows-c-sdk.md) et [Linux](docs/embedding/linux-c-sdk.md) destinés aux hôtes natifs de confiance.

Exemple de règle (`examples/shipping-fee.brc`) :

```c
module main;

fn i32 evaluate(i32 order_total) {
    if (order_total < 30000) {
        return 3000;
    }
    return 0;
}
```

## Démarrage rapide

### Compiler et exécuter

Prérequis : **Python 3.10+**, **Git**, **Go 1.27.4** (pour l'amorçage du compilateur) et une chaîne d'outils C (**MSVC + Windows SDK** sous Windows x64, ou **GCC** sous Linux AMD64 / Ubuntu WSL). Voir [toolchain.json](toolchain.json) et [Configuration de la chaîne d'outils](docs/engineering/toolchain-setup.md) pour la version épinglée de Fairy C (`v0.31.0`, SDK `stage0.89`).

**Windows (PowerShell) :**

```powershell
python -B tools/setup-toolchain.py --from-source
./build/toolchain/fairyc.exe build --release --locked
./build/browniec.exe check examples/answer.brc --json
./build/browniec.exe run examples/answer.brc --json
```

**Linux AMD64 (shell) :**

```sh
python3 -B tools/setup-toolchain.py --from-source
./build/toolchain/fairyc build --release --locked
./build/browniec run examples/answer.brc --json
```

Omettez `--release` pour une compilation de développement. L'exécution de `examples/answer.brc` se termine avec le code `0` et affiche un objet JSON contenant `return_i32: 77`.

### Évaluer des règles et exemples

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

## Commandes CLI

| Commande | Rôle |
| --- | --- |
| `browniec check SOURCE` / `--project FILE` | Compile et vérifie la syntaxe, les types et les emprunts sans exécuter le code invité |
| `browniec run SOURCE` / `--project FILE` | Vérifie et exécute un programme (`--input FILE\|--stdin`, `--fuel N`, `--isolated`) |
| `browniec eval-i32 SOURCE N` | Évalue une règle `evaluate` pure `i32` (`--isolated` pris en charge sous Windows) |
| `browniec test-i32` / `test-project` | Exécute des lots CSV/cas attendus avec une seule compilation |
| `browniec inspect` | Inspecte `--ir`, `--limits`, `--capabilities` ou `--project-profiles` |
| `browniec catalog-hash` / `catalog-diff` | Calcule les empreintes SHA-256 du catalogue et audite les droits d'écriture hôte |

Ajoutez `--json` (`browniec.result/v1`) ou `--json-v2` (`browniec.result/v2`) pour obtenir une sortie structurée. Les entrées CLI mono-fichier acceptent jusqu'à `4 096` octets UTF-8 ; les projets ordinaires acceptent `16` sources par défaut (`32` avec `--project-32`) dans le même budget source de `4 096` octets. Voir [Contrat CLI](docs/cli/command-contract.md) et [Configuration](docs/cli/configuration.md).

## Profil du langage et périmètre de livraison

Le profil `brownie.safe/0.3` vise la validation de données applicatives, les codecs d'octets et l'évaluation de règles :

- **Inclus** : `bool`, `u8`, `i32`, `i64`, `u32`, `usize` ; tableaux scalaires (`1..4096` éléments) ; `struct` simples acycliques bornés ; emprunts `ref` / `ref mut` et vues texte/octets ; `Option` / `Result` avec `?` ; arithmétique vérifiée.
- **Exclus** : `resource` utilisateur, génériques, énumérations arbitraires, pointeurs bruts, FFI, JIT, chaînes dynamiques, tables associatives, fermetures, threads et GC invité.

| Niveau | Rôle visé | État actuel |
| --- | --- | --- |
| `core` | Compilateur source et CLI VM bornée | Sous-ensembles expérimentaux actifs (`i32`/`i64`/`u8`/`u32`/`usize`/`bool`, tableaux, structs simples, tranches, `?`, `--project`, `eval-i32`) |
| `restricted` | Worker isolé + courtier | Workers Windows AppContainer/Job pour règles scalaires, mono-fichier et projets configurés ; routes worker Linux pour entrées d'octets et projets configurés |
| `embed` | Intégration hôte natif via ABI C | Paquets SDK C révision 2 distincts pour hôtes natifs de confiance sous Windows et Linux ([guide Windows](docs/embedding/windows-c-sdk.md), [guide Linux](docs/embedding/linux-c-sdk.md)) |

Les exécutions CLI ordinaires s'appliquent uniquement aux **sources locales de confiance** ; tout code non fiable requiert un worker isolé par l'OS (`--isolated`). Réussir la vérification VM ne prouve ni l'exactitude métier d'une règle ni la sûreté des adaptateurs hôtes externes.

## Documentation

| Sujet | Document |
| --- | --- |
| Guide utilisateur et aperçu du langage | [docs-site](docs-site/src/content/docs/en/index.md) · [Notes de version v0.39.0](docs/ops/releases/v0.39.0.md) |
| Architecture et frontières de confiance | [ARCHITECTURE.md](ARCHITECTURE.md) · [Spécification produit](docs/product/02-spec.md) · [Référence de conception](docs/design-baseline.md) |
| Contrats CLI et intégration | [Contrat de commandes](docs/cli/command-contract.md) · [Sorties et codes de retour](docs/cli/output-and-exit-codes.md) · [Notes CLI Linux](docs/engineering/linux-native-cli.md) |
| Index d'ingénierie et avancement | [docs/README.md](docs/README.md) · [Feuille de route](docs/product/01-roadmap.md) · [Travaux restants](docs/product/04-remaining-work.md) |
| Développement et validation | [DEVELOPMENT.md](DEVELOPMENT.md) · [VALIDATION.md](VALIDATION.md) · [Sondes M0](probes/m0/README.md) · [CONTRIBUTING.md](CONTRIBUTING.md) |

## Licence

[Apache-2.0](LICENSE) — voir [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) pour les notices tierces.
