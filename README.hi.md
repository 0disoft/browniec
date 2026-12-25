# Brownie C

[English](README.md) | [한국어](README.ko.md) | [Español](README.es.md) | [中文](README.zh.md) | [Français](README.fr.md) | **हिन्दी**

Brownie C (`.brc`) से आप छूट की गणना या बाइनरी रिकॉर्ड की जाँच जैसे नियम अपने ऐप में जोड़ सकते हैं। Fairy C में लिखी गई बाइटकोड वर्चुअल मशीन हर प्रोग्राम को चलाने से पहले उसकी जाँच करती है।

[4.1.0 विकासाधीन SDK (ABI 6)](docs/embedding/abi6.md) ·
[3.70.0 SDK गाइड (ABI 5)](docs/embedding/abi5.md) ·
[स्थानीय बंडल की जाँच और रोलबैक](docs/engineering/abi5-bundles.md) ·
[भाषा गाइड](tools/abi5/spec/language.md) ·
[व्याकरण](tools/abi5/grammar.ebnf) ·
[दस्तावेज़ (EN)](docs-site/src/content/docs/en/index.md) ·
[रिलीज़](https://github.com/0disoft/browniec/releases)

> [!WARNING]
> `v7.7.0` आने से पहले Brownie C का उपयोग महत्वपूर्ण प्रोजेक्ट्स में करने की सलाह नहीं दी जाती है।
> `v7.0.0` रिलीज़ होने पर पहले की सभी रिलीज़ और डाउनस्ट्रीम निर्भरताएँ हटा दी जाएँगी।

## डिज़ाइन के लक्ष्य

होस्ट प्रोग्राम में नियमों को सुरक्षित रूप से जोड़ना और उनकी लागत का अनुमान लगाना आसान होना चाहिए। होस्ट इनपुट की शर्तें मंज़ूर करता है और Fuel बजट तय करता है। नियम बिना गार्बेज कलेक्शन, फ़्लोटिंग-पॉइंट गणना या बाहरी इनपुट और आउटपुट तक सीधी पहुँच के चलते हैं।

हमारा लक्ष्य रनटाइम को छोटा रखना और हर प्लेटफ़ॉर्म के लिए केवल ज़रूरी बिल्ड फ़ाइलें वितरित करना है। जाँच के नतीजे बताए गए प्लेटफ़ॉर्म और मामलों तक सीमित हैं। अपने ऐप में आकार और विलंब मापें।

## विकासाधीन SDK · Brownie C 4.1.0 (ABI 6)

Linux AMD64 पर अलग **[Brownie C 4.1.0 विकासाधीन SDK (`ABI 6`, `Fuel 5`)](docs/embedding/abi6.md)** `build/sdk6` (`libbrownie.so.6`, `libbc6frame.so`) और `./brownie4` CLI (`migrate`, `run`, `--version`) से `bc_get_api_v6` निर्यात करता है। यह समीक्षित Fairy C `4.38.0` (`fairyc-language/24`) स्केलर इंजन की निजी प्रति लिंक करता है, हर पथ पर प्रमाण माँगता है और स्पष्ट `span` व वैकल्पिक `field` सीमाएँ (`examples/v4/frame.brc`) जोड़ता है। मौजूदा ABI 5 प्रोग्राम और `./brownie` अलग बने रहते हैं।

```sh
source build/abi5-dev/env.sh
python3 -B tools/abi6/build.py
/usr/bin/python3 -B tools/abi6/verify.py
./brownie4 --version
```

## संरक्षित विकास आधार · Brownie C 3.70.0 (ABI 5)

यह गाइड `HEAD` पर आधारित है। नवीनतम प्रकाशित टैग **[`v3.50.0`](https://github.com/0disoft/browniec/tree/v3.50.0)** ([नोट्स](docs/ops/releases/v3.50.0.md)) है; पुराना टैग [v0.42.0](https://github.com/0disoft/browniec/tree/v0.42.0) ABI 5 से पहले का है।

संरक्षित Linux AMD64 **Brownie C 3.70.0 नियम SDK (`ABI 5`, `brownie.fuel/4`)** C और Rust बाइंडिंग के साथ `./brownie` और `libbrownie.so.5` प्रदान करता है। कॉन्फ़िगर किए गए ABI 5 विकास वर्कस्पेस [Fairy C v4.38.0 और language 24](tools/abi5/fc24/README.md) का उपयोग करते हैं; अलग ऐतिहासिक रूट `toolchain.json` लॉक `v3.30.0` (`language 21`) पर रहता है।

- **[Worker सीमा नीतियाँ](docs/engineering/abi5-web.md#wide-endpoints)** — Worker में सीमा की नीति `i32`, `i64` और `u64` पर लागू होती है।
- **[3.47–3.50](docs/embedding/abi5.md#rust-multi-plan-ticks-in-347)** — Rust में एक टिक के भीतर कई प्लान चल सकते हैं। बीच के परिणामों में अंतर खोजें, रीप्ले के मामलों की समीक्षा करें और बदलाव से पहले नए सत्र की जाँच करें।
- **[3.46](docs/engineering/abi5-tick-workspace.md)** — परीक्षण में p95 को 10% घटाने का लक्ष्य पूरा नहीं हुआ। मूल VM को बनाए रखा गया।
- **[3.41–3.45](docs/embedding/abi5.md#execution-targets-in-341)** — मंज़ूरी से पहले संगतता जाँचें। बैच में इनपुट का क्रम बना रहता है और `u64` मान इस्तेमाल किए जा सकते हैं।
- **[3.37–3.40](docs/engineering/abi5-bundles.md)** — टिक का कार्यक्षेत्र दोबारा इस्तेमाल करें, एक Worker अनुरोध में गति की गणना करें, चुने हुए टिक ऑफ़लाइन दोहराएँ और जाँचे गए बंडल पर वापस जाएँ।
- **[3.33–3.36 · ब्राउज़र के लिए प्रायोगिक SDK](docs/engineering/abi5-web.md)** — समान मामलों पर नेटिव, संदर्भ और ब्राउज़र इंजन के परिणाम और Fuel की तुलना करें। टाइप वाले Worker स्केलर, बाइट और रिकॉर्ड इनपुट, विफलता के बाद रिकवरी और पूरे टिक की समय सीमा का समर्थन करते हैं।
- [इनपुट सीमाओं और Fuel बजट की तुलना (3.32)](docs/embedding/abi5.md#compare-input-limits-and-fuel-in-332) · `analyze --compare-limits`
- **नियम रूट और परिनियोजन तुलना (3.14)**: नियम स्नैपशॉट को स्टेज, प्रकाशित और पुनः अनुमोदित रोलबैक करें, तथा तैयार परिनियोजन पर `diff` / `compare` चलाएँ ([विवरण](docs/embedding/abi5.md#rule-routes-and-deployment-comparison-in-314)).
- **नेटिव पाइपलाइन और पुनः शुरू करने योग्य स्ट्रीम (3.13)**: 2–8 चरणों की टाइप्ड पाइपलाइन और वैकल्पिक साझा डेडलाइन (3.8) के साथ फ्रेम्ड स्ट्रीम चलाएँ ([विवरण](docs/embedding/abi5.md#native-pipelines-and-resumable-streams-in-313)).
- **पैक्ड रिकॉर्ड और SIMD बाइट ऑपरेशन (3.12)**: पैक्ड लेआउट (`le`/`be`) देखें और टाइप्ड रिकॉर्ड फ़ील्ड एकत्र (`sum`, `min`, `max`, `count`, `find`) करें ([विवरण](docs/embedding/abi5.md#record-field-operations-in-312)).
- **पुनः प्रयोज्य कार्यक्षेत्र और क्रमबद्ध बैच (3.7, 3.11)**: प्रति कॉल अधिकतम `4,096` पंक्तियों के लिए VM स्क्रैच और बैच बफ़र का पुनः उपयोग करें ([विवरण](docs/embedding/abi5.md#reusable-execution-workspace-in-311)).
- **स्टैटिक Fuel सीमाएँ और कॉम्पैक्ट इमेज (3.5, 3.6, 3.10)**: पाथ-संवेदनशील Fuel सीमाएँ समझें, हेल्पर कॉल संदर्भ विशेषज्ञता और स्वीकृत स्केलर रेंज लागू करें, और कॉम्पैक्ट इमेज बनाएँ ([विवरण](docs/embedding/abi5.md#call-contexts-and-scalar-ranges-in-310)).
- **अनुबंध खोज और वैकल्पिक टेलीमेट्री (3.9, 3.14)**: `./brownie limits --json` से SDK सीमाएँ और प्रकार देखें, तथा `BC5_EXT_TELEMETRY` से प्रति प्लान/चरण काउंटर सक्रिय करें।

उदाहरण नियम (`examples/v3/checkout.brc`):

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

### त्वरित शुरुआत (ABI 5 / Linux AMD64)

स्थानीय `3.70.0` संग्रह और `3.60.0` पर वापसी के लिए [हैंडऑफ़ गाइड](docs/engineering/abi5-370-handoff.md) देखें। [ABI 5 विकास प्रोफ़ाइल](tools/abi5/fc24/README.md) सक्रिय होने पर नीचे दिया बिल्ड नेटिव, संदर्भ और वेब को एक साथ तैयार करता है; इसके बिना `language 21` (`toolchain.json`, `v3.30.0`) उपलब्ध रहता है।

```sh
python3 -B tools/build-abi5.py
./brownie check examples/v3/checkout.brc
./brownie analyze examples/v3/ledger.brc --explain
./brownie limits --json
```

[examples/v3](examples/v3), [भाषा गाइड](tools/abi5/spec/language.md), [व्याकरण](tools/abi5/grammar.ebnf) और [ABI 5 सत्यापन](docs/embedding/abi5.md#build-and-verify-in-the-repository) देखें। बिल्ड किए गए SDK की जाँच `/usr/bin/python3 -B tools/verify-abi5.py build/sdk5` से करें।

### `brownie` CLI कमांड (ABI 5)

| कमांड | उद्देश्य |
| --- | --- |
| `brownie init PROJECT [--template ...]` | नियम प्रोजेक्ट बनाएँ (`shipping`, `checkout` या `ledger`) |
| `brownie prepare PROJECT [विकल्प]` | सीमाओं और नीतियों के साथ परिनियोजन निर्देशिका तैयार करें |
| `brownie check PROJECT [--json]` | निष्पादन के बिना v3 नियम की स्टैटिक जाँच करें |
| `brownie run PROJECT --deployment ... --policy ... --run ... --input ...` | अनुमोदित नियम को JSON स्केलर या बाइट इनपुट पर चलाएँ |
| `brownie pipeline PROJECT --input ...` | बहु-चरणीय टाइप्ड नियम पाइपलाइन चलाएँ |
| `brownie stream PROJECT --deployment ... --policy ... --run ... --input ...` | फ्रेम्ड पंक्ति स्ट्रीम चलाएँ (वैकल्पिक `--batch-size`) |
| `brownie analyze PROJECT [--explain] [--input-bytes N] [--ranges ...]` | संरचनात्मक Fuel ऊपरी सीमा और लागत पथ निकालें |
| `brownie inspect PROJECT [--layouts]` | संकलित मेटाडेटा और पैक्ड रिकॉर्ड लेआउट देखें |
| `brownie fmt` / `brownie fix` / `brownie explain` | कोड फ़ॉर्मेट करें, सुरक्षित सुधार करें या डायग्नोस्टिक कोड समझें |
| `brownie diff OLD NEW` / `brownie compare OLD NEW --input ...` | तैयार परिनियोजन मेटाडेटा या निष्पादन परिणाम और Fuel अंतर की तुलना करें |
| `brownie preflight PREPARED --target typed-worker --json` | मंज़ूरी दिए बिना Worker की संगतता जाँचें |
| `brownie analyze PROJECT --compare-limits BEFORE AFTER` | इनपुट सीमाओं, Fuel की ऊपरी सीमा और बजट की तुलना करें |
| `brownie compare OLD NEW --corpus FILE --format jsonl --strict-contract` | इनपुट समूह के परिणाम और Fuel की तुलना करें और रूट की सख़्त संगतता दिखाएँ |
| `brownie tick-record TICK ACTIVE --inputs FILE` | दिए गए इनपुट से रीप्ले का मामला सहेजें |
| `brownie tick-replay CASE ACTIVE CANDIDATE --inputs FILE --trace` | बीच के परिणामों समेत पहला अंतर खोजें |
| `brownie tick-replay --suite SUITE ACTIVE CANDIDATE` | सत्र बदले बिना अनिवार्य मामलों और अनुमत बदलावों की जाँच करें |
| `brownie migrate PROJECT` | पुराने प्रोजेक्ट मेनिफ़ेस्ट को माइग्रेट करें |
| `brownie limits [--json]` | ABI 5 सीमाएँ (`65,536` सोर्स बाइट्स, `128` फ़ंक्शन, `4,096` बैच पंक्तियाँ, `1,048,576` इनपुट बाइट्स) और प्रकार दिखाएँ |

## पिछले SDK (ABI 4 / ABI 3)

- **[Linux AMD64 SDK 2.5.0 (ABI 4)](docs/embedding/abi4.md)**: एक पाइपलाइन में आठ तक [नियम जोड़ता](docs/embedding/abi4.md#rule-pipelines-in-25) है, [फ्रेम्ड स्ट्रीम](docs/embedding/abi4.md#framed-streams-in-24) का समर्थन करता है, [समर्थित बाइट नियमों](docs/embedding/abi4.md#byte-rule-proofs-in-22) के लिए Fuel सीमा प्रमाणित करता है और आठ इंटीजर फ़ील्ड तक रिकॉर्ड स्वीकार करता है। [एकल-वर्कर मापन](docs/embedding/abi4.md#single-worker-execution-in-23) और [checkout उदाहरण](examples/record-checkout.brc) देखें। रोलबैक के लिए ABI 3 SDK रखें और माइग्रेट किए गए प्रोजेक्ट्स को पुनः अनुमोदित करें।
- **[Linux AMD64 विकास SDK 1.59.0 (ABI 3)](docs/embedding/abi3.md#relocatable-sdk)**: एकल और बैच इंटीजर व रीड-ओनली बाइट नियमों के लिए `browniec-sdk`, CMake, pkg-config और Rust प्रदान करता है। [पैकेट बेंचमार्क](docs/embedding/abi3.md#prepared-byte-calls-and-benchmarking-in-115) · [स्वचालित शेड्यूलिंग और ट्यूनिंग](docs/embedding/abi3.md#adaptive-byte-batches-in-119)

## लेगेसी CLI और भाषा (`browniec` 0.73 / ABI 2)

> [!NOTE]
> रूट `fairy.toml` मेनिफ़ेस्ट, पुराने उदाहरण (`examples/*.brc`) और `browniec` CLI अलग लेगेसी `brownie.safe/0.3` / `0.73` लाइन पर रहते हैं (`brownie` 3.70.0 / ABI 5 से अलग)। [दस्तावेज़ साइट (EN)](docs-site/src/content/docs/en/index.md) में अब v3 (ABI 5) और लेगेसी दोनों भाग शामिल हैं।

### एक नज़र में

- **निष्पादन से पहले स्टैटिक जाँच**: टाइप असंगति, अधूरी `switch` शाखाएँ और परस्पर विरोधी `ref` / `ref mut` स्लाइस बॉरो VM चलने से पहले ही अस्वीकार कर दिए जाते हैं।
- **नियतात्मक `--fuel` मापन**: प्रत्येक VM ऑपरेशन Fuel खर्च करता है (डिफ़ॉल्ट `256`, अधिकतम `16,000,000`), जिससे अनंत लूप सुरक्षित रूप से रुक जाते हैं; इंटीजर ओवरफ़्लो, शून्य से भाग और सीमा से बाहर एक्सेस भी स्पष्ट रूप से ट्रैप करते हैं।
- **सीमित VM सीमा**: बाइटकोड केवल सोर्स से मेमोरी में बनता है — कोई JIT, बाहरी बाइटकोड लोडिंग, GC, फ़्लोटिंग-पॉइंट टाइप, रॉ पॉइंटर (`ptr`) या डिफ़ॉल्ट OS I/O नहीं है।
- **आइसोलेटेड निष्पादन और होस्ट नीतियाँ**: `--isolated` निष्पादन (Windows AppContainer/Job वर्कर या Linux चाइल्ड वर्कर) तथा संरचित होस्ट एक्सेस के लिए स्पष्ट नीति/कैटलॉग अनुमतियों का समर्थन करता है।
- **एम्बेड करने योग्य C SDK (संशोधन 2)**: विश्वसनीय नेटिव होस्ट एप्लिकेशन के लिए अलग [Windows](docs/embedding/windows-c-sdk.md) और [Linux](docs/embedding/linux-c-sdk.md) C SDK पैकेज।

लेगेसी उदाहरण (`examples/shipping-fee.brc`):

```c
module main;

fn i32 evaluate(i32 order_total) {
    if (order_total < 30000) {
        return 3000;
    }
    return 0;
}
```

### त्वरित शुरुआत (लेगेसी `browniec` रिलीज़)

Windows AMD64 या Linux AMD64 का CLI ZIP और उसी रिलीज़ की
`SHA256SUMS.txt` फ़ाइल एक ही फ़ोल्डर में डाउनलोड करें। त्वरित शुरुआत गाइड
में चेकसम जाँचने, ZIP खोलने और `check`, `run` व `eval-i32` चलाने के निर्देश हैं।
[रिलीज़](https://github.com/0disoft/browniec/releases) · [प्लेटफ़ॉर्म गाइड](README.md#quickstart-legacy-browniec-releases)

C प्रोग्राम में Brownie C जोड़ने के लिए अपने प्लेटफ़ॉर्म का SDK डाउनलोड करें।
[Windows C SDK](docs/embedding/windows-c-sdk.md) · [Linux C SDK](docs/embedding/linux-c-sdk.md)

स्रोत से बिल्ड करने के लिए [डेवलपमेंट गाइड](DEVELOPMENT.md) देखें।

### लेगेसी नियम और उदाहरण चलाएँ

नीचे के उदाहरण स्रोत चेकआउट और उसमें बिल्ड किए गए `browniec` CLI का उपयोग करते हैं।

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

### लेगेसी `browniec` CLI कमांड्स

| कमांड | उद्देश्य |
| --- | --- |
| `browniec check SOURCE` / `--project FILE` | गेस्ट कोड चलाए बिना सिंटैक्स, टाइप और बॉरो सत्यापित करें |
| `browniec run SOURCE` / `--project FILE` | प्रोग्राम सत्यापित कर चलाएँ (`--input FILE\|--stdin`, `--fuel N`, `--isolated`) |
| `browniec eval-i32 SOURCE N` | शुद्ध `i32` `evaluate` नियम का मूल्यांकन करें (Windows पर `--isolated` समर्थित) |
| `browniec test-i32` / `test-project` | एक ही कंपाइलेशन में CSV/केस अपेक्षित परिणाम बैच टेस्ट चलाएँ |
| `browniec inspect` | `--ir`, `--limits`, `--capabilities`, या `--project-profiles` देखें |
| `browniec catalog-hash` / `catalog-diff` | कैटलॉग SHA-256 डाइजेस्ट निकालें और होस्ट राइट अनुमतियाँ ऑडिट करें |

मशीन-पठनीय आउटपुट के लिए `--json` (`browniec.result/v1`) या `--json-v2` (`browniec.result/v2`) पास करें। सिंगल-फ़ाइल CLI इनपुट अधिकतम `4,096` UTF-8 बाइट्स तक सीमित है; सामान्य प्रोजेक्ट्स समान `4,096`-बाइट सोर्स बजट में डिफ़ॉल्ट रूप से `16` सोर्स (`--project-32` के साथ `32`) स्वीकार करते हैं। [CLI अनुबंध](docs/cli/command-contract.md) और [कॉन्फ़िगरेशन](docs/cli/configuration.md) देखें।

### लेगेसी भाषा प्रोफ़ाइल और डिलीवरी सीमा

`brownie.safe/0.3` प्रोफ़ाइल एप्लिकेशन डेटा सत्यापन, बाइट कोडेक और नियम मूल्यांकन के लिए है:

- **शामिल**: `bool`, `u8`, `i32`, `i64`, `u32`, `usize`; स्केलर ऐरे (`1..4096` तत्व); सीमित अचक्रीय सादे `struct`; `ref` / `ref mut` बॉरो और टेक्स्ट/बाइट व्यू; `?` के साथ `Option` / `Result`; जाँचा हुआ अंकगणित।
- **बहिष्कृत**: उपयोगकर्ता-परिभाषित `resource`, जेनेरिक्स, मनमाने एनम, रॉ पॉइंटर, FFI, JIT, डायनामिक स्ट्रिंग, मैप, क्लोज़र, थ्रेड्स और गेस्ट GC।

| स्तर | अपेक्षित भूमिका | वर्तमान स्थिति |
| --- | --- | --- |
| `core` | सोर्स कंपाइलर और सीमित VM CLI | सक्रिय प्रयोगात्मक उपसमुच्चय (`i32`/`i64`/`u8`/`u32`/`usize`/`bool`, ऐरे, सादे struct, स्लाइस, `?`, `--project`, `eval-i32`) |
| `restricted` | आइसोलेटेड वर्कर + ब्रोकर | स्केलर नियम, सिंगल-फ़ाइल और कॉन्फ़िगर किए गए प्रोजेक्ट्स के लिए Windows AppContainer/Job वर्कर; बाइट इनपुट व प्रोजेक्ट्स के लिए Linux वर्कर रूट |
| `embed` | C ABI के माध्यम से नेटिव होस्ट एम्बेडिंग | Windows और Linux पर संशोधन 2 C SDK पैकेज ([Windows](docs/embedding/windows-c-sdk.md), [Linux](docs/embedding/linux-c-sdk.md)); Linux AMD64 के लिए ABI 3/4/5/6 SDK |

सामान्य CLI रन केवल **विश्वसनीय स्थानीय सोर्स** के लिए हैं; अविश्वसनीय कोड के लिए OS-आइसोलेटेड वर्कर (`--isolated`) आवश्यक है। VM जाँच पास होना किसी नियम की व्यावसायिक सत्यता या बाहरी होस्ट एडॉप्टर की सुरक्षा को प्रमाणित नहीं करता।

## दस्तावेज़

| विषय | दस्तावेज़ |
| --- | --- |
| वर्तमान विकासाधीन SDK और भाषा | [4.1.0 ABI 6 गाइड](docs/embedding/abi6.md) · [v4 उदाहरण](examples/v4) · [3.70.0 ABI 5 गाइड](docs/embedding/abi5.md) · [भाषा गाइड](tools/abi5/spec/language.md) · [व्याकरण](tools/abi5/grammar.ebnf) · [v3 उदाहरण](examples/v3) |
| पिछले SDK | [ABI 4 गाइड](docs/embedding/abi4.md) · [ABI 3 गाइड](docs/embedding/abi3.md) |
| दस्तावेज़ साइट (EN) | [docs-site](docs-site/src/content/docs/en/index.md) · [v3.50.0 नोट्स](docs/ops/releases/v3.50.0.md) · [v0.39.0 (लेगेसी)](docs/ops/releases/v0.39.0.md) |
| आर्किटेक्चर और ट्रस्ट सीमाएँ | [ARCHITECTURE.md](ARCHITECTURE.md) · [उत्पाद विनिर्देश](docs/product/02-spec.md) · [डिज़ाइन बेसलाइन](docs/design-baseline.md) |
| लेगेसी CLI और एम्बेडिंग अनुबंध | [कमांड अनुबंध](docs/cli/command-contract.md) · [आउटपुट और एग्ज़िट कोड](docs/cli/output-and-exit-codes.md) · [Linux CLI नोट्स](docs/engineering/linux-native-cli.md) |
| इंजीनियरिंग इंडेक्स और स्थिति | [docs/README.md](docs/README.md) · [रोडमैप](docs/product/01-roadmap.md) · [शेष कार्य](docs/product/04-remaining-work.md) |
| विकास और सत्यापन | [DEVELOPMENT.md](DEVELOPMENT.md) · [VALIDATION.md](VALIDATION.md) · [M0 प्रोब्स](probes/m0/README.md) · [CONTRIBUTING.md](CONTRIBUTING.md) |

## लाइसेंस

[Apache-2.0 WITH LLVM-exception](LICENSE) (`Copyright 2026 0disoft`) — [LICENSE-LLVM-EXCEPTION](LICENSE-LLVM-EXCEPTION), [NOTICE](NOTICE) और [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) देखें। `editors/vscode` पैकेज `Apache-2.0` ही रखता है।
