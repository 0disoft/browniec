# Brownie C

[English](README.md) | [한국어](README.ko.md) | [Español](README.es.md) | [中文](README.zh.md) | **Français** | [हिन्दी](README.hi.md)

Brownie C (`.brc`) permet d’intégrer des règles dans une application pour calculer une remise ou vérifier un enregistrement binaire. Une machine virtuelle à bytecode écrite en Fairy C vérifie chaque programme avant son exécution sous un budget Fuel explicite, sans ramasse-miettes, virgule flottante ni E/S ambiantes.

[SDK 4.9.0 (ABI 6)](docs/embedding/abi6.md) ·
[SDK de règles 3.70.0 (ABI 5)](docs/embedding/abi5.md) ·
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

## Brownie C 4.9.0 (`ABI 6`, `Fuel 5`)

Le SDK de développement isolé pour Linux AMD64 (`build/sdk6`, `libbrownie.so.6`, `libbc6frame.so`) exporte `bc_get_api_v6` avec des interfaces C et Rust et la CLI `./brownie4` (`migrate`, `run`, `--version`). Il lie une copie privée de Fairy C `v4.38.0` (`fairyc-language/24`), exige une preuve sur chaque chemin, exécute une seule règle dans une mémoire de session alignée appartenant à l’appelant et ajoute les limites explicites `span` et `field` optionnel (wire `4`).

L’API C et la CLI prennent en charge jusqu’à 16 règles scalaires obligatoires. Le refus prime sur l’autorisation après toutes les vérifications. (`bc_get_policy_v1`, `policy-check`, `policy-run`)

Une seule approbation lie les champs validés du paquet et les faits de l’hôte au graphe de règles. (`bc_get_frame_policy_v1`, `brownie.frame-policy/1`)

Une table accepte jusqu’à 256 règles u8. L’approbation de l’index vérifie toutes les entrées autres que la valeur indiquée. (`bc_get_tag_table_v1`, `brownie.tag-table/1`)

L’API C Linux et la CLI proposent une somme vectorisée des enregistrements de 16 bits fragmentés avec la règle validée `segments.brc`. (`bc_get_segments_v1`, `--segment-size`)

Le profil d’accès aux paquets partage le même contrat de décision entre C et Rust sous Linux, la référence scalaire et un Worker Chrome. Chaque cible exige sa propre approbation. (`bc_get_cross_v1`, `brownie.cross/1`)

`policy-review` rejoue deux approbations avec les mêmes données de test autorisées et indique la première différence sans divulguer les valeurs brutes.

Exemple de règle cadrée (`examples/v4/frame.brc`) :

```text
rule frame(body: bytes): i32 {
    return sum(i32, body)
}
```

Compilez, vérifiez et exécutez depuis un environnement ABI 5 configuré avec Fairy C `v4.38.0` :

```sh
source build/abi5-dev/env.sh
python3 -B tools/abi6/build.py
/usr/bin/python3 -B tools/abi6/verify.py
./brownie4 --version
```

Consultez le [guide ABI 6](docs/embedding/abi6.md) et les [exemples v4](examples/v4) pour `migrate`, `run`, les options de cadrage et le contrat de session.

## SDK d’écriture et règles multiples (`3.70.0`, `ABI 5`, `brownie.fuel/4`)

Le SDK Linux AMD64 fournit `./brownie`, `libbrownie.so.5`, des liaisons C et Rust (`brownie_embed`), sept schémas JSON et le modèle de coût `brownie.fuel/4` avec [Fairy C `v4.38.0` et `fairyc-language/24`](tools/abi5/fc24/README.md).

- **Fuel statique et plages scalaires** : explique les bornes sensibles au chemin, spécialise les appels auxiliaires, applique les plages `i32`/`i64`/`u64`, compare deux jeux de limites (`analyze --compare-limits`) et produit des images compactes.
- **Dispositions compactes et SIMD** : définit des enregistrements avec boutisme explicite (`le`/`be`) et agrège les champs (`sum`, `min`, `max`, `count`, `find`) sur des plages bornées.
- **Pipelines, flux et lots** : enchaîne `2`–`8` règles approuvées, traite des flux cadrés avec échéance partagée, réutilise les espaces de travail VM et évalue jusqu’à `4 096` lignes par lot.
- **Routes, comparaison et télémétrie** : gère les instantanés avec retour arrière réapprouvé (`BC5_EXT_ROUTE`), compare corpus et échantillons (`compare --corpus`, `BC5_EXT_SHADOW`), active des compteurs optionnels (`BC5_EXT_TELEMETRY`), vérifie les paquets locaux ([paquets locaux](docs/engineering/abi5-bundles.md)) et enregistre/rejoue les ticks (`tick-record`, `tick-replay`).
- **SDK expérimental pour navigateur** : compilation Wasm distincte sous Ubuntu pour règles scalaires, d’octets et d’enregistrements, reprise de Workers, lots ordonnés et échéances par tick ([guide web](docs/engineering/abi5-web.md)).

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

### Démarrage rapide (`./brownie`, Linux AMD64)

```sh
python3 -B tools/build-abi5.py
./brownie check examples/v3/checkout.brc
./brownie analyze examples/v3/ledger.brc --explain
./brownie limits --json
```

Vérifiez le SDK compilé avec `/usr/bin/python3 -B tools/verify-abi5.py build/sdk5`. Consultez [examples/v3](examples/v3), le [guide du langage](tools/abi5/spec/language.md) et la [grammaire](tools/abi5/grammar.ebnf).

### Commandes CLI `brownie`

| Commande | Rôle |
| --- | --- |
| `brownie init PROJECT [--template ...]` | Crée un projet de règle (`shipping`, `checkout` ou `ledger`) |
| `brownie prepare PROJECT [options]` | Compile et prépare un répertoire de déploiement avec bornes, limites et politiques |
| `brownie check PROJECT [--json]` | Compile et vérifie statiquement une règle v3 sans l'exécuter |
| `brownie run PROJECT --deployment ... --policy ... --run ... --input ...` | Exécute une règle approuvée sur un JSON scalaire ou des octets bruts |
| `brownie pipeline PROJECT --input ... [--stream [--batch-size N]]` | Exécute un pipeline typé multi-étapes ou en flux cadré |
| `brownie stream PROJECT --deployment ... --policy ... --run ... --input ...` | Traite un flux de lignes cadrées (`--batch-size` optionnel) |
| `brownie analyze PROJECT [--explain] [--compare-limits BEFORE AFTER]` | Calcule les bornes Fuel, explique les coûts ou compare deux ensembles de limites |
| `brownie inspect PROJECT [--layouts]` | Inspecte les métadonnées compilées et dispositions compactes |
| `brownie fmt` / `brownie fix` / `brownie explain` | Formate le code, applique des corrections sûres ou explique les diagnostics |
| `brownie diff OLD NEW` / `brownie compare OLD NEW --input ...` | Compare les métadonnées ou les résultats d'exécution et deltas de Fuel |
| `brownie compare OLD NEW --corpus FILE --format jsonl --strict-contract` | Compare les résultats et le Fuel sur un corpus et indique la compatibilité stricte des routes |
| `brownie preflight PREPARED --target typed-worker --json` | Vérifie la compatibilité du Worker sans accorder d’autorisation |
| `brownie tick-record TICK ACTIVE --inputs FILE` | Enregistre un cas de relecture avec des entrées explicites |
| `brownie tick-replay CASE ACTIVE CANDIDATE --inputs FILE --trace` | Repère le premier écart, y compris dans les résultats intermédiaires |
| `brownie tick-replay --suite SUITE ACTIVE CANDIDATE` | Évalue les cas obligatoires et les changements permis sans changer de session |
| `brownie migrate PROJECT` | Migre les manifestes de projet |
| `brownie limits [--json]` | Affiche les limites ABI 5 (`65 536` octets source, `128` fonctions, `4 096` lignes par lot, `1 048 576` octets d'entrée) et les types |

## Documentation

| Sujet | Document |
| --- | --- |
| SDK ABI 6 et exemples | [Guide ABI 6](docs/embedding/abi6.md) · [Exemples v4](examples/v4) |
| SDK ABI 5 et langage | [Guide ABI 5](docs/embedding/abi5.md) · [Guide du langage](tools/abi5/spec/language.md) · [Grammaire](tools/abi5/grammar.ebnf) · [Exemples v3](examples/v3) |
| Paquets, navigateur et toolchain | [Paquets locaux](docs/engineering/abi5-bundles.md) · [SDK navigateur](docs/engineering/abi5-web.md) · [Profil Fairy C `v4.38.0`](tools/abi5/fc24/README.md) |
| Site de documentation (EN) | [docs-site](docs-site/src/content/docs/en/index.md) |
| Développement et contribution | [DEVELOPMENT.md](DEVELOPMENT.md) · [CONTRIBUTING.md](CONTRIBUTING.md) |

## Licence

[Apache-2.0 WITH LLVM-exception](LICENSE) (`Copyright 2026 0disoft`) — voir [LICENSE-LLVM-EXCEPTION](LICENSE-LLVM-EXCEPTION), [NOTICE](NOTICE) et [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). Le paquet `editors/vscode` conserve `Apache-2.0`.
