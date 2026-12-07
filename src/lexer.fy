module lexer;

import errors as errors;
import cells as cells;
import literal_source as literals;
import lexer_work as staged;
import metadata_budget as budget;

// 0 EOF, 1 integer, 2 identifier, 3 byte literal, 4 text literal.
// Literal spans retain raw spelling; decoded storage belongs to the compiler.
// 5 is a qualified name in explicitly scoped source only.
// Other punctuation uses its ASCII byte.
// 128 ==, 129 !=, 130 <=, 131 >=, 132 &&, 133 ||, 134 <<, 135 >>.
// 136 +=, 137 -=, 138 *=, 139 /=, 140 %=, 141 <<=, 142 >>=, 143 &=, 144 ^=, 145 |=.
pub struct State { usize cursor; usize begin; usize end; usize tokens; u8 kind; i64 value; bool min_magnitude; u32 context; }
pub fn State empty() {
    return State { .cursor = 0, .begin = 0, .end = 0, .tokens = 0, .kind = 0, .value = 0, .min_magnitude = false, .context = 0 };
}
pub fn State snapshot(ref State s) {
    return State {.cursor=s.cursor,.begin=s.begin,.end=s.end,
        .tokens=s.tokens,.kind=s.kind,.value=s.value,.min_magnitude=s.min_magnitude,.context=s.context};
}
pub fn bool equal(ref u8[] a, ref u8[] b) {
    if (a.len != b.len) { return false; }
    var usize i = 0;
    while (i < a.len) { if (a[i] != b[i]) { return false; } i += 1; }
    return true;
}
fn bool letter(u8 ch) {
    return (ch >= 65 && ch <= 90) || (ch >= 97 && ch <= 122) || ch == 95;
}
fn bool digit(u8 ch) { return ch >= 48 && ch <= 57; }
fn bool bom(ref u8[] source, usize at) {
    return at + 2 < source.len && source[at] == 239 && source[at + 1] == 187 && source[at + 2] == 191;
}

fn Result<usize, errors::Error> block_comment(ref u8[] source, usize cursor, usize begin) {
    var usize depth = 1;
    var usize at = cursor + 2;
    while (at < source.len && depth != 0) {
        let u8 ch = source[at];
        if (ch == 0) { return .err(errors::make(1, at)); }
        if (bom(source, at)) { return .err(errors::make(1, at)); }
        if (ch == 13) {
            if (at + 1 < source.len && source[at + 1] == 10) {
                at += 2;
                continue;
            }
            return .err(errors::make(1, at));
        }
        if (ch == 47 && at + 1 < source.len && source[at + 1] == 42) {
            if (depth == 2048) { return .err(errors::make(4, at)); }
            depth += 1;
            at += 2;
            continue;
        }
        if (ch == 42 && at + 1 < source.len && source[at + 1] == 47) {
            depth -= 1;
            at += 2;
            continue;
        }
        at += 1;
    }
    if (depth != 0) { return .err(errors::make(1, begin)); }
    return .ok(at);
}

fn Result<usize, errors::Error> line_comment(ref u8[] source, usize cursor) {
    var usize at = cursor + 2;
    while (at < source.len) {
        let u8 ch = source[at];
        if (ch == 0) { return .err(errors::make(1, at)); }
        if (bom(source, at)) { return .err(errors::make(1, at)); }
        if (ch == 10) { return .ok(at + 1); }
        if (ch == 13) {
            if (at + 1 < source.len && source[at + 1] == 10) {
                return .ok(at + 2);
            }
            return .err(errors::make(1, at));
        }
        at += 1;
    }
    return .ok(at);
}

fn Result<usize, errors::Error> scan(ref u8[] source, ref mut State s) {
    while (s.cursor < source.len) {
        if (s.cursor == (scope_start(s.context)) && bom(source, s.cursor)) { s.cursor += 3; continue; }
        let u8 ch = source[s.cursor];
        if (bom(source, s.cursor)) { return .err(errors::make(1, s.cursor)); }
        if (ch == 0) { return .err(errors::make(1, s.cursor)); }
        if (ch == 32 || ch == 9 || ch == 10) { s.cursor += 1; continue; }
        if (ch == 13) {
            if (s.cursor + 1 < source.len && source[s.cursor + 1] == 10) {
                s.cursor += 2;
                continue;
            }
            return .err(errors::make(1, s.cursor));
        }
        if (ch == 47 && s.cursor + 1 < source.len && source[s.cursor + 1] == 47) {
            let usize closed = line_comment(source, s.cursor)?;
            s.cursor = closed;
            continue;
        }
        if (ch == 47 && s.cursor + 1 < source.len && source[s.cursor + 1] == 42) {
            let usize opener = s.cursor;
            let usize closed = block_comment(source, s.cursor, opener)?;
            s.cursor = closed;
            continue;
        }
        break;
    }
    s.begin = s.cursor;
    s.tokens += 1;
    if (s.tokens > 1024) { return .err(errors::make(4, s.begin)); }
    s.value = 0;
    s.min_magnitude = false;
    if (s.cursor == source.len) { s.kind = 0; s.end = s.cursor; return .ok(0); }
    let u8 ch = source[s.cursor];
    let u8 literal=literals::kind(source,s.cursor);
    if(literal!=0){
        let usize end=literals::scan(source,s.cursor)?;
        s.kind=literal;s.cursor=end;s.end=end;return .ok(0);
    }
    // C string ownership/FFI is outside the accepted guest profile.
    if(ch==99 && s.cursor+1<source.len && source[s.cursor+1]==34){return .err(errors::make(1,s.begin));}
    if (digit(ch)) {
        s.kind = 1;
        var usize magnitude=0;
        while (s.cursor < source.len && digit(source[s.cursor])) {
            let usize part = (source[s.cursor] - 48) as usize;
            // Accept the full unsigned domain without wrapping the scanner.
            if (magnitude > 1844674407370955161 || (magnitude == 1844674407370955161 && part > 5)) {
                return .err(errors::make(3, s.begin));
            }
            magnitude = magnitude * 10 + part;
            s.cursor += 1;
        }
        s.min_magnitude = magnitude == 9223372036854775808;
        s.value = cells::pack(magnitude,s.begin)?;
    } else if (letter(ch)) {
        s.kind = 2;
        while (s.cursor < source.len && (letter(source[s.cursor]) || digit(source[s.cursor]))) { s.cursor += 1; }
    } else {
        if (s.cursor + 1 < source.len) {
            let u8 after = source[s.cursor + 1];
            if((ch==60 || ch==62) && after==ch && s.cursor+2<source.len && source[s.cursor+2]==61){
                s.kind=if(ch==60){141}else{142};s.cursor+=3;s.end=s.cursor;return .ok(0);
            }
            var u8 pair = 0;
            if (ch == 61 && after == 61) { pair = 128; }
            else if (ch == 33 && after == 61) { pair = 129; }
            else if (ch == 60 && after == 61) { pair = 130; }
            else if (ch == 62 && after == 61) { pair = 131; }
            else if (ch == 38 && after == 38) { pair = 132; }
            else if (ch == 124 && after == 124) { pair = 133; }
            else if (ch == 60 && after == 60) { pair = 134; }
            else if (ch == 62 && after == 62) { pair = 135; }
            else if(after==61){
                if(ch==43){pair=136;}else if(ch==45){pair=137;}else if(ch==42){pair=138;}
                else if(ch==47){pair=139;}else if(ch==37){pair=140;}
                else if(ch==38){pair=143;}else if(ch==94){pair=144;}else if(ch==124){pair=145;}
            }
            if (pair != 0) { s.kind = pair; s.cursor += 2; s.end = s.cursor; return .ok(0); }
        }
        if (ch != 40 && ch != 41 && ch != 123 && ch != 125 && ch != 59 &&
            ch != 43 && ch != 45 && ch != 42 && ch != 47 && ch != 37 && ch != 61 && ch != 44 &&
            ch != 33 && ch != 60 && ch != 62 && ch != 46 && ch != 58 && ch != 63 &&
            ch != 38 && ch != 94 && ch != 124 && ch != 126 && ch != 91 && ch != 93) {
            return .err(errors::make(1, s.begin));
        }
        s.kind = ch;
        s.cursor += 1;
    }
    s.end = s.cursor;
    return .ok(0);
}

// Original start/end offsets (15 bits each), text-alias and scope flags.
pub fn usize scope_start(u32 packed){return packed as usize&32767;}
pub fn usize scope_end(u32 packed){return (packed as usize>>15)&32767;}
pub fn bool scope_active(u32 packed){return (packed&2147483648)!=0;}
pub fn bool has_text_alias(u32 packed){return (packed&1073741824)!=0;}
pub fn usize scope_ceiling(){return 16384;}
// This opt-in fence preserves file EOF/comments/BOM without rewriting bytes.
pub fn Result<State,errors::Error> scoped(ref u8[] source,usize start,usize end,bool text_alias){
    if(start>end || end>source.len || end>scope_ceiling()){return .err(errors::make(4,start));}
    let usize bits=start | (end<<15) | 2147483648 | if(text_alias){1073741824}else{0};
    var usize rest=bits;var u32 packed=0;var u32 power=1;
    while(rest!=0){if((rest&1)!=0){packed|=power;}rest>>=1;if(rest!=0){power<<=1;}}
    var State s=empty();s.cursor=start;s.context=packed;return .ok(s);
}
pub fn bool simple(ref u8[] source,usize start,usize end){
    if(start>=end || end>source.len || !letter(source[start])){return false;}
    return identifier_tail(source,start+1,end);
}
fn bool identifier_tail(ref u8[] source,usize start,usize end){
    var usize i=start;while(i<end){if(!letter(source[i]) && !digit(source[i])){return false;}i+=1;}return true;
}
pub fn Result<bool,errors::Error> simple_with_budget(ref u8[] source,usize start,usize end,
    usize deadline,ref mut usize fuel){
    if(deadline==0 && *fuel==budget::unlimited()){return .ok(simple(source,start,end));}
    if(start>=end || end>source.len){return .ok(false);}
    discard budget::visit(fuel,deadline,start)?;
    if(!letter(source[start])){return .ok(false);}
    var usize cursor=start+1;
    var usize stop=if(end-start>64){start+64}else{end};
    while(true){
        if(!identifier_tail(source,cursor,stop)){return .ok(false);}
        if(stop==end){return .ok(true);}
        cursor=stop;
        discard budget::visit(fuel,deadline,start)?;
        stop=if(end-cursor>64){cursor+64}else{end};
    }
    return .ok(false);
}
fn Result<usize,errors::Error> qualified(ref u8[] source,ref mut State s){
    let usize first=scan(source,s)?;
    if(s.kind!=2 || (equal(source[s.begin..s.end],b"text") && !has_text_alias(s.context))){return .ok(first);}
    var State look=snapshot(s);
    while(true){
        let usize colon=scan(source,ref mut look)?;if(look.kind!=58){return .ok(first);}
        let usize second=scan(source,ref mut look)?;if(look.kind!=58){return .ok(first);}
        let usize name=scan(source,ref mut look)?;
        if(look.kind!=2){return .err(errors::make(2,look.begin));}
        s.cursor=look.cursor;s.end=look.end;s.tokens=look.tokens;s.kind=5;
    }return .ok(first);
}
pub fn Result<usize, errors::Error> next_raw(ref u8[] source, ref mut State s) {
    if(s.context==0){return scan(source,s);}
    let usize start=scope_start(s.context);let usize end=scope_end(s.context);
    if(!scope_active(s.context) || end>scope_ceiling() || start>end || end>source.len || s.cursor<start || s.cursor>end){return .err(errors::make(5,s.cursor));}
    return qualified(source[..end],s);
}

// Lowering-source token adapter; the raw scanner stays independent for parity.
// Preserve the raw general scanner's historical behavior beyond this profile.
pub fn Result<usize, errors::Error> next(ref u8[] source, ref mut State s){
    if(source.len>4096 && s.context==0){return next_raw(source,s);}return staged::next(source,s);
}

pub fn Result<usize,errors::Error> next_metered(ref u8[] source,ref mut State s,usize deadline,ref mut usize fuel){
    return staged::next_metered(source,s,deadline,fuel);
}

pub fn Result<usize,errors::Error> punctuation_metered(ref u8[] source,ref mut State s,
    u8 expected,usize deadline,ref mut usize fuel){
    if(s.kind!=expected){return .err(errors::make(2,s.begin));}
    return next_metered(source,s,deadline,fuel);
}

pub fn Result<usize,errors::Error> word_metered(ref u8[] source,ref mut State s,
    ref u8[] expected,usize deadline,ref mut usize fuel){
    if(s.kind!=2 || !equal(source[s.begin..s.end],expected)){return .err(errors::make(2,s.begin));}
    return next_metered(source,s,deadline,fuel);
}

// The raw compiler oracle keeps its scanner when no stop is configured.
pub fn Result<usize,errors::Error> next_with_budget(ref u8[] source,ref mut State s,
    usize deadline,ref mut usize fuel){
    if(deadline==0 && *fuel==budget::unlimited()){return next(source,s);}
    return next_metered(source,s,deadline,fuel);
}
// Lookahead may defer lexical diagnostics to the real parser. Budget failures
// still escape the scan because they originate outside token advancement.
pub fn Result<bool,errors::Error> next_advisory(ref u8[] source,ref mut State s,
    usize deadline,ref mut usize fuel){
    if(deadline==0 && *fuel==budget::unlimited()){return .ok(next(source,s).is_ok);}
    return staged::next_advisory_metered(source,s,deadline,fuel);
}
pub fn Result<usize,errors::Error> punctuation_with_budget(ref u8[] source,ref mut State s,
    u8 expected,usize deadline,ref mut usize fuel){
    if(s.kind!=expected){return .err(errors::make(2,s.begin));}
    return next_with_budget(source,s,deadline,fuel);
}
pub fn Result<usize,errors::Error> word_with_budget(ref u8[] source,ref mut State s,
    ref u8[] expected,usize deadline,ref mut usize fuel){
    if(s.kind!=2 || !equal(source[s.begin..s.end],expected)){return .err(errors::make(2,s.begin));}
    return next_with_budget(source,s,deadline,fuel);
}

pub fn Result<usize, errors::Error> word(ref u8[] source, ref mut State s, ref u8[] expected) {
    if (s.kind != 2 || !equal(source[s.begin..s.end], expected)) {
        return .err(errors::make(2, s.begin));
    }
    return next(source, s);
}
pub fn Result<usize, errors::Error> punctuation(ref u8[] source, ref mut State s, u8 kind) {
    if (s.kind != kind) { return .err(errors::make(2, s.begin)); }
    return next(source, s);
}
pub fn bool assignment(u8 kind){return kind==61 || (kind>=136 && kind<=145);}
