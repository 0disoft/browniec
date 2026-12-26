# Brownie C

[English](README.md) | [한국어](README.ko.md) | [Español](README.es.md) | [中文](README.zh.md) | [Français](README.fr.md) | **हिन्दी**

Brownie C (`.brc`) से आप छूट की गणना या बाइनरी रिकॉर्ड की जाँच जैसे नियम अपने ऐप में जोड़ सकते हैं। Fairy C में लिखी गई बाइटकोड वर्चुअल मशीन हर प्रोग्राम को चलाने से पहले जाँचती है और बिना गार्बेज कलेक्शन, फ़्लोटिंग-पॉइंट गणित या बाहरी I/O के स्पष्ट Fuel बजट में चलाती है।

[4.9.0 SDK (ABI 6)](docs/embedding/abi6.md) ·
[3.70.0 नियम SDK (ABI 5)](docs/embedding/abi5.md) ·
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

## Brownie C 4.9.0 (`ABI 6`, `Fuel 5`)

Linux AMD64 का अलग विकासाधीन SDK (`build/sdk6`, `libbrownie.so.6`, `libbc6frame.so`) C और Rust इंटरफ़ेस व `./brownie4` CLI (`migrate`, `run`, `--version`) के साथ `bc_get_api_v6` निर्यात करता है। यह Fairy C `v4.38.0` (`fairyc-language/24`) की निजी प्रति लिंक करता है, हर पथ पर प्रमाण माँगता है, कॉलर के संरेखित सेशन बफ़र में एकल नियम चलाता है और स्पष्ट `span` व वैकल्पिक `field` फ़्रेम सीमाएँ (wire `4`) समर्थित करता है।

C नीति API और CLI अधिकतम 16 अनिवार्य स्केलर नियम चलाते हैं। सभी जाँच पूरी होने पर ही परिणाम मिलता है और अस्वीकृति को प्राथमिकता मिलती है। (`bc_get_policy_v1`, `policy-check`, `policy-run`)

एक ही स्वीकृति से सत्यापित पैकेट फ़ील्ड और होस्ट के तथ्य नीति ग्राफ़ से जुड़ते हैं। (`bc_get_frame_policy_v1`, `brownie.frame-policy/1`)

टैग तालिका में अधिकतम 256 u8 नियम हो सकते हैं। इंडेक्स की मंज़ूरी के समय चुने हुए टैग के अलावा हर इनपुट की जाँच होती है। (`bc_get_tag_table_v1`, `brownie.tag-table/1`)

Linux C API और CLI में सत्यापित `segments.brc` नियम से खंडों में मिले 16-बिट रिकॉर्ड का वेक्टर योग निकाल सकते हैं। (`bc_get_segments_v1`, `--segment-size`)

पैकेट एक्सेस नीति Linux C और Rust, स्केलर संदर्भ और Chrome Worker पर एक ही निर्णय अनुबंध का उपयोग करती है। हर लक्ष्य के लिए अलग मंज़ूरी चाहिए। (`bc_get_cross_v1`, `brownie.cross/1`)

`policy-review` एक ही स्वीकृत परीक्षण डेटा पर दोनों अनुमोदनों को चलाता है और मूल इनपुट मान दिखाए बिना पहला अंतर बताता है।

फ़्रेम्ड नियम उदाहरण (`examples/v4/frame.brc`):

```text
rule frame(body: bytes): i32 {
    return sum(i32, body)
}
```

कॉन्फ़िगर किए गए Fairy C `v4.38.0` ABI 5 विकास वातावरण से बिल्ड, जाँच और चलाएँ:

```sh
source build/abi5-dev/env.sh
python3 -B tools/abi6/build.py
/usr/bin/python3 -B tools/abi6/verify.py
./brownie4 --version
```

`migrate`, `run`, फ़्रेमिंग विकल्प और होस्ट सेशन अनुबंध के लिए [ABI 6 गाइड](docs/embedding/abi6.md) और [v4 उदाहरण](examples/v4) देखें।

## नियम लेखन और बहु-नियम SDK (`3.70.0`, `ABI 5`, `brownie.fuel/4`)

Linux AMD64 नियम SDK [Fairy C `v4.38.0` और `fairyc-language/24`](tools/abi5/fc24/README.md) के साथ `./brownie`, `libbrownie.so.5`, C और Rust (`brownie_embed`) बाइंडिंग, सात JSON स्कीमा और `brownie.fuel/4` लागत मॉडल प्रदान करता है।

- **स्टैटिक Fuel और स्केलर रेंज**: पाथ-संवेदनशील Fuel सीमाएँ समझें, हेल्पर कॉल संदर्भ विशेषज्ञता और स्वीकृत `i32`/`i64`/`u64` रेंज लागू करें, सीमा/बजट तुलना (`analyze --compare-limits`) करें और कॉम्पैक्ट इमेज बनाएँ।
- **पैक्ड लेआउट और SIMD बाइट ऑपरेशन**: स्पष्ट `le`/`be` एंडियननेस वाले पैक्ड रिकॉर्ड परिभाषित करें और सीमित रेंज में `sum`, `min`, `max`, `count`, `find` चलाएँ।
- **पाइपलाइन, स्ट्रीम और बैच**: `2`–`8` स्वीकृत नियम पाइपलाइन में जोड़ें, साझा डेडलाइन वाली फ़्रेम्ड स्ट्रीम चलाएँ, VM कार्यक्षेत्र दोबारा इस्तेमाल करें और प्रति कॉल `4,096` पंक्तियों तक मूल्यांकन करें।
- **रूट, तुलना और टेलीमेट्री**: पुनः अनुमोदित रोलबैक वाले स्नैपशॉट (`BC5_EXT_ROUTE`), कॉर्पस/सैंपल तुलना (`compare --corpus`, `BC5_EXT_SHADOW`), वैकल्पिक निष्पादन काउंटर (`BC5_EXT_TELEMETRY`), स्थानीय बंडल सत्यापन ([बंडल कार्यप्रवाह](docs/engineering/abi5-bundles.md)) और टिक रिकॉर्ड/रीप्ले (`tick-record`, `tick-replay`) का समर्थन।
- **प्रायोगिक ब्राउज़र SDK**: टाइप्ड स्केलर, बाइट व रिकॉर्ड नियम, Worker रिकवरी, क्रमबद्ध बैच और पूरे टिक की समय सीमा के लिए अलग Ubuntu Wasm बिल्ड ([वेब गाइड](docs/engineering/abi5-web.md))।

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

### त्वरित शुरुआत (`./brownie`, Linux AMD64)

```sh
python3 -B tools/build-abi5.py
./brownie check examples/v3/checkout.brc
./brownie analyze examples/v3/ledger.brc --explain
./brownie limits --json
```

बिल्ड किए गए SDK की जाँच `/usr/bin/python3 -B tools/verify-abi5.py build/sdk5` से करें। [examples/v3](examples/v3), [भाषा गाइड](tools/abi5/spec/language.md) और [व्याकरण](tools/abi5/grammar.ebnf) देखें।

### `brownie` CLI कमांड

| कमांड | उद्देश्य |
| --- | --- |
| `brownie init PROJECT [--template ...]` | नियम प्रोजेक्ट बनाएँ (`shipping`, `checkout` या `ledger`) |
| `brownie prepare PROJECT [विकल्प]` | सीमाओं और नीतियों के साथ परिनियोजन निर्देशिका तैयार करें |
| `brownie check PROJECT [--json]` | निष्पादन के बिना v3 नियम की स्टैटिक जाँच करें |
| `brownie run PROJECT --deployment ... --policy ... --run ... --input ...` | अनुमोदित नियम को JSON स्केलर या बाइट इनपुट पर चलाएँ |
| `brownie pipeline PROJECT --input ... [--stream [--batch-size N]]` | बहु-चरणीय टाइप्ड पाइपलाइन या फ़्रेम्ड पाइपलाइन स्ट्रीम चलाएँ |
| `brownie stream PROJECT --deployment ... --policy ... --run ... --input ...` | फ़्रेम्ड पंक्ति स्ट्रीम चलाएँ (वैकल्पिक `--batch-size`) |
| `brownie analyze PROJECT [--explain] [--compare-limits BEFORE AFTER]` | Fuel ऊपरी सीमा, लागत पथ या सीमा/बजट तुलना करें |
| `brownie inspect PROJECT [--layouts]` | संकलित मेटाडेटा और पैक्ड रिकॉर्ड लेआउट देखें |
| `brownie fmt` / `brownie fix` / `brownie explain` | कोड फ़ॉर्मेट करें, सुरक्षित सुधार करें या डायग्नोस्टिक कोड समझें |
| `brownie diff OLD NEW` / `brownie compare OLD NEW --input ...` | तैयार परिनियोजन मेटाडेटा या निष्पादन परिणाम और Fuel अंतर की तुलना करें |
| `brownie compare OLD NEW --corpus FILE --format jsonl --strict-contract` | इनपुट समूह के परिणाम और Fuel की तुलना करें और रूट की सख़्त संगतता दिखाएँ |
| `brownie preflight PREPARED --target typed-worker --json` | मंज़ूरी दिए बिना Worker की संगतता जाँचें |
| `brownie tick-record TICK ACTIVE --inputs FILE` | दिए गए इनपुट से रीप्ले का मामला सहेजें |
| `brownie tick-replay CASE ACTIVE CANDIDATE --inputs FILE --trace` | बीच के परिणामों समेत पहला अंतर खोजें |
| `brownie tick-replay --suite SUITE ACTIVE CANDIDATE` | सत्र बदले बिना अनिवार्य मामलों और अनुमत बदलावों की जाँच करें |
| `brownie migrate PROJECT` | प्रोजेक्ट मेनिफ़ेस्ट माइग्रेट करें |
| `brownie limits [--json]` | ABI 5 सीमाएँ (`65,536` सोर्स बाइट्स, `128` फ़ंक्शन, `4,096` बैच पंक्तियाँ, `1,048,576` इनपुट बाइट्स) और प्रकार दिखाएँ |

## दस्तावेज़

| विषय | दस्तावेज़ |
| --- | --- |
| ABI 6 SDK और उदाहरण | [ABI 6 गाइड](docs/embedding/abi6.md) · [v4 उदाहरण](examples/v4) |
| ABI 5 SDK और भाषा | [ABI 5 गाइड](docs/embedding/abi5.md) · [भाषा गाइड](tools/abi5/spec/language.md) · [व्याकरण](tools/abi5/grammar.ebnf) · [v3 उदाहरण](examples/v3) |
| बंडल, ब्राउज़र और टूलचेन | [स्थानीय बंडल](docs/engineering/abi5-bundles.md) · [ब्राउज़र SDK](docs/engineering/abi5-web.md) · [Fairy C `v4.38.0` प्रोफ़ाइल](tools/abi5/fc24/README.md) |
| दस्तावेज़ साइट (EN) | [docs-site](docs-site/src/content/docs/en/index.md) |
| विकास और योगदान | [DEVELOPMENT.md](DEVELOPMENT.md) · [CONTRIBUTING.md](CONTRIBUTING.md) |

## लाइसेंस

[Apache-2.0 WITH LLVM-exception](LICENSE) (`Copyright 2026 0disoft`) — [LICENSE-LLVM-EXCEPTION](LICENSE-LLVM-EXCEPTION), [NOTICE](NOTICE) और [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) देखें। `editors/vscode` पैकेज `Apache-2.0` ही रखता है।
