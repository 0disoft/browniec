# Brownie C

[English](README.md) | [한국어](README.ko.md) | [Español](README.es.md) | [中文](README.zh.md) | [Français](README.fr.md) | **हिन्दी**

Brownie C (`.brc`) Fairy C में कार्यान्वित एक सीमित बाइटकोड VM के साथ एम्बेडेड नियम और बाइट-रूपांतरण भाषा है। प्रोग्राम निष्पादन से पहले स्टैटिक जाँच से गुजरते हैं और गार्बेज कलेक्शन, फ़्लोटिंग-पॉइंट गणित या डिफ़ॉल्ट फ़ाइल/नेटवर्क एक्सेस के बिना स्पष्ट `--fuel` ऑपरेशन बजट के अंतर्गत चलते हैं।

[दस्तावेज़](docs-site/src/content/docs/en/index.md) ·
[CLI अनुबंध](docs/cli/command-contract.md) ·
[v0.39.0 रिलीज़ नोट्स](docs/ops/releases/v0.39.0.md) ·
[रिलीज़](https://github.com/0disoft/browniec/releases)

## एक नज़र में

- **निष्पादन से पहले स्टैटिक जाँच**: टाइप असंगति, अधूरी `switch` शाखाएँ और परस्पर विरोधी `ref` / `ref mut` स्लाइस बॉरो VM चलने से पहले ही अस्वीकार कर दिए जाते हैं।
- **नियतात्मक `--fuel` मापन**: प्रत्येक VM ऑपरेशन Fuel खर्च करता है (डिफ़ॉल्ट `256`, अधिकतम `16,000,000`), जिससे अनंत लूप सुरक्षित रूप से रुक जाते हैं; इंटीजर ओवरफ़्लो, शून्य से भाग और सीमा से बाहर एक्सेस भी स्पष्ट रूप से ट्रैप करते हैं।
- **सीमित VM सीमा**: बाइटकोड केवल सोर्स से मेमोरी में बनता है — कोई JIT, बाहरी बाइटकोड लोडिंग, GC, फ़्लोटिंग-पॉइंट टाइप, रॉ पॉइंटर (`ptr`) या डिफ़ॉल्ट OS I/O नहीं है।
- **आइसोलेटेड निष्पादन और होस्ट नीतियाँ**: `--isolated` निष्पादन (Windows AppContainer/Job वर्कर या Linux चाइल्ड वर्कर) तथा संरचित होस्ट एक्सेस के लिए स्पष्ट नीति/कैटलॉग अनुमतियों का समर्थन करता है।
- **एम्बेड करने योग्य C SDK (संशोधन 2)**: विश्वसनीय नेटिव होस्ट एप्लिकेशन के लिए अलग [Windows](docs/embedding/windows-c-sdk.md) और [Linux](docs/embedding/linux-c-sdk.md) C SDK पैकेज।

उदाहरण नियम (`examples/shipping-fee.brc`):

```c
module main;

fn i32 evaluate(i32 order_total) {
    if (order_total < 30000) {
        return 3000;
    }
    return 0;
}
```

## त्वरित शुरुआत

### बिल्ड करें और चलाएँ

पूर्वापेक्षाएँ: **Python 3.10+**, **Git**, **Go 1.27.4** (कंपाइलर बूटस्ट्रैप के लिए), और C टूलचेन (Windows x64 पर **MSVC + Windows SDK**, या Linux AMD64 / Ubuntu WSL पर **GCC**)। पिन किए गए Fairy C कंपाइलर (`v0.31.0`, SDK `stage0.89`) के लिए [toolchain.json](toolchain.json) और [टूलचेन सेटअप गाइड](docs/engineering/toolchain-setup.md) देखें।

**Windows (PowerShell):**

```powershell
python -B tools/setup-toolchain.py --from-source
./build/toolchain/fairyc.exe build --release --locked
./build/browniec.exe check examples/answer.brc --json
./build/browniec.exe run examples/answer.brc --json
```

**Linux AMD64 (shell):**

```sh
python3 -B tools/setup-toolchain.py --from-source
./build/toolchain/fairyc build --release --locked
./build/browniec run examples/answer.brc --json
```

डेवलपमेंट बिल्ड के लिए `--release` हटा दें। `examples/answer.brc` चलाने पर कोड `0` के साथ समाप्त होता है और `return_i32: 77` वाला JSON आउटपुट प्रिंट होता है।

### नियम और उदाहरण चलाएँ

- **एकल स्केलर नियम और CSV टेस्ट बैच**:
  ```powershell
  ./build/browniec.exe eval-i32 examples/shipping-fee.brc 29999 --json
  ./build/browniec.exe eval-i32 examples/shipping-fee.brc 30000 --json
  ./build/browniec.exe test-i32 examples/shipping-fee.brc examples/shipping-fee.csv
  ```
  `eval-i32` क्रमशः `3000` और `0` लौटाता है; `test-i32` एक बार कंपाइल कर `test-i32: 2 cases passed` रिपोर्ट करता है।
- **बाइनरी ऑर्डर लेजर (`examples/packet-ledger.brc`)**:
  ```powershell
  python -c "from pathlib import Path; Path('build/packet-ledger.bin').write_bytes(bytes.fromhex('464201010102030090'))"
  ./build/browniec.exe run examples/packet-ledger.brc --input build/packet-ledger.bin --fuel 16000000 --json-v2
  ```
  mod-251 चेकसम वाले फ्रेम्ड बाइनरी लेजर को सत्यापित करता है और `return_i32: 6` (या अमान्य पैकेट पर `-1` से `-5`) लौटाता है। [रिग्रेशन कमांड](VALIDATION.md#binary-order-ledger-regression) देखें।

## CLI कमांड्स

| कमांड | उद्देश्य |
| --- | --- |
| `browniec check SOURCE` / `--project FILE` | गेस्ट कोड चलाए बिना सिंटैक्स, टाइप और बॉरो सत्यापित करें |
| `browniec run SOURCE` / `--project FILE` | प्रोग्राम सत्यापित कर चलाएँ (`--input FILE\|--stdin`, `--fuel N`, `--isolated`) |
| `browniec eval-i32 SOURCE N` | शुद्ध `i32` `evaluate` नियम का मूल्यांकन करें (Windows पर `--isolated` समर्थित) |
| `browniec test-i32` / `test-project` | एक ही कंपाइलेशन में CSV/केस अपेक्षित परिणाम बैच टेस्ट चलाएँ |
| `browniec inspect` | `--ir`, `--limits`, `--capabilities`, या `--project-profiles` देखें |
| `browniec catalog-hash` / `catalog-diff` | कैटलॉग SHA-256 डाइजेस्ट निकालें और होस्ट राइट अनुमतियाँ ऑडिट करें |

मशीन-पठनीय आउटपुट के लिए `--json` (`browniec.result/v1`) या `--json-v2` (`browniec.result/v2`) पास करें। सिंगल-फ़ाइल CLI इनपुट अधिकतम `4,096` UTF-8 बाइट्स तक सीमित है; सामान्य प्रोजेक्ट्स समान `4,096`-बाइट सोर्स बजट में डिफ़ॉल्ट रूप से `16` सोर्स (`--project-32` के साथ `32`) स्वीकार करते हैं। [CLI अनुबंध](docs/cli/command-contract.md) और [कॉन्फ़िगरेशन](docs/cli/configuration.md) देखें।

## भाषा प्रोफ़ाइल और डिलीवरी सीमा

`brownie.safe/0.3` प्रोफ़ाइल एप्लिकेशन डेटा सत्यापन, बाइट कोडेक और नियम मूल्यांकन के लिए है:

- **शामिल**: `bool`, `u8`, `i32`, `i64`, `u32`, `usize`; स्केलर ऐरे (`1..4096` तत्व); सीमित अचक्रीय सादे `struct`; `ref` / `ref mut` बॉरो और टेक्स्ट/बाइट व्यू; `?` के साथ `Option` / `Result`; जाँचा हुआ अंकगणित।
- **बहिष्कृत**: उपयोगकर्ता-परिभाषित `resource`, जेनेरिक्स, मनमाने एनम, रॉ पॉइंटर, FFI, JIT, डायनामिक स्ट्रिंग, मैप, क्लोज़र, थ्रेड्स और गेस्ट GC।

| स्तर | अपेक्षित भूमिका | वर्तमान स्थिति |
| --- | --- | --- |
| `core` | सोर्स कंपाइलर और सीमित VM CLI | सक्रिय प्रयोगात्मक उपसमुच्चय (`i32`/`i64`/`u8`/`u32`/`usize`/`bool`, ऐरे, सादे struct, स्लाइस, `?`, `--project`, `eval-i32`) |
| `restricted` | आइसोलेटेड वर्कर + ब्रोकर | स्केलर नियम, सिंगल-फ़ाइल और कॉन्फ़िगर किए गए प्रोजेक्ट्स के लिए Windows AppContainer/Job वर्कर; बाइट इनपुट व प्रोजेक्ट्स के लिए Linux वर्कर रूट |
| `embed` | C ABI के माध्यम से नेटिव होस्ट एम्बेडिंग | Windows और Linux पर विश्वसनीय नेटिव होस्ट्स के लिए अलग संशोधन 2 C SDK पैकेज ([Windows गाइड](docs/embedding/windows-c-sdk.md), [Linux गाइड](docs/embedding/linux-c-sdk.md)) |

सामान्य CLI रन केवल **विश्वसनीय स्थानीय सोर्स** के लिए हैं; अविश्वसनीय कोड के लिए OS-आइसोलेटेड वर्कर (`--isolated`) आवश्यक है। VM जाँच पास होना किसी नियम की व्यावसायिक सत्यता या बाहरी होस्ट एडॉप्टर की सुरक्षा को प्रमाणित नहीं करता।

## दस्तावेज़

| विषय | दस्तावेज़ |
| --- | --- |
| उपयोगकर्ता गाइड और भाषा परिचय | [docs-site](docs-site/src/content/docs/en/index.md) · [v0.39.0 रिलीज़ नोट्स](docs/ops/releases/v0.39.0.md) |
| आर्किटेक्चर और ट्रस्ट सीमाएँ | [ARCHITECTURE.md](ARCHITECTURE.md) · [उत्पाद विनिर्देश](docs/product/02-spec.md) · [डिज़ाइन बेसलाइन](docs/design-baseline.md) |
| CLI और एम्बेडिंग अनुबंध | [कमांड अनुबंध](docs/cli/command-contract.md) · [आउटपुट और एग्ज़िट कोड](docs/cli/output-and-exit-codes.md) · [Linux CLI नोट्स](docs/engineering/linux-native-cli.md) |
| इंजीनियरिंग इंडेक्स और स्थिति | [docs/README.md](docs/README.md) · [रोडमैप](docs/product/01-roadmap.md) · [शेष कार्य](docs/product/04-remaining-work.md) |
| विकास और सत्यापन | [DEVELOPMENT.md](DEVELOPMENT.md) · [VALIDATION.md](VALIDATION.md) · [M0 प्रोब्स](probes/m0/README.md) · [CONTRIBUTING.md](CONTRIBUTING.md) |

## लाइसेंस

[Apache-2.0](LICENSE) — तृतीय-पक्ष सूचनाओं के लिए [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) देखें।
