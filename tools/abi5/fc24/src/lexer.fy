use errors as errors
use cells as cells
use literal_source as literals

// 0 EOF, 1 integer, 2 identifier, 3 byte literal, 4 text literal.
// Literal spans retain raw spelling; decoded storage belongs to the compiler.
// 5 is a qualified name in explicitly scoped source only.
// Other punctuation uses its ASCII byte.
// 128 ==, 129 !=, 130 <=, 131 >=, 132 &&, 133 ||, 134 <<, 135 >>.
// 136 +=, 137 -=, 138 *=, 139 /=, 140 %=, 141 <<=, 142 >>=, 143 &=, 144 ^=, 145 |=.
export struct State { cursor: usize
 begin: usize
 end: usize
 tokens: usize
 kind: u8
 value: i64
 min_magnitude: bool
 context: u32 }
export empty() -> State {
    return State { cursor : 0, begin : 0, end : 0, tokens : 0, kind : 0, value : 0, min_magnitude : false, context : 0 }
}
export snapshot(s: view State) -> State {
    return State {cursor:s.cursor,begin:s.begin,end:s.end,
        tokens:s.tokens,kind:s.kind,value:s.value,min_magnitude:s.min_magnitude,context:s.context}
}
export equal(a: view []u8, b: view []u8) -> bool {
    if (a.len != b.len) { return false }
    var i: usize = 0
    for (i < a.len) { if (a[i] != b[i]) { return false } i += 1 }
    return true
}
letter(ch: u8) -> bool {
    return (ch >= 65 && ch <= 90) || (ch >= 97 && ch <= 122) || ch == 95
}
digit(ch: u8) -> bool { return ch >= 48 && ch <= 57 }
bom(source: view []u8, at: usize) -> bool {
    return at + 2 < source.len && source[at] == 239 && source[at + 1] == 187 && source[at + 2] == 191
}

block_comment(source: view []u8, cursor: usize, begin: usize) -> result[usize, errors.Error] {
    var depth: usize = 1
    var at: usize = cursor + 2
    for (at < source.len && depth != 0) {
        ch: u8 = source[at]
        if (ch == 0) { return .err(errors.make(1, at)) }
        if (bom(source, at)) { return .err(errors.make(1, at)) }
        if (ch == 13) {
            if (at + 1 < source.len && source[at + 1] == 10) {
                at += 2
                continue
            }
            return .err(errors.make(1, at))
        }
        if (ch == 47 && at + 1 < source.len && source[at + 1] == 42) {
            if (depth == 2048) { return .err(errors.make(4, at)) }
            depth += 1
            at += 2
            continue
        }
        if (ch == 42 && at + 1 < source.len && source[at + 1] == 47) {
            depth -= 1
            at += 2
            continue
        }
        at += 1
    }
    if (depth != 0) { return .err(errors.make(1, begin)) }
    return .ok(at)
}

line_comment(source: view []u8, cursor: usize) -> result[usize, errors.Error] {
    var at: usize = cursor + 2
    for (at < source.len) {
        ch: u8 = source[at]
        if (ch == 0) { return .err(errors.make(1, at)) }
        if (bom(source, at)) { return .err(errors.make(1, at)) }
        if (ch == 10) { return .ok(at + 1) }
        if (ch == 13) {
            if (at + 1 < source.len && source[at + 1] == 10) {
                return .ok(at + 2)
            }
            return .err(errors.make(1, at))
        }
        at += 1
    }
    return .ok(at)
}

scan(source: view []u8, s: edit State) -> result[usize, errors.Error] {
    for (s.cursor < source.len) {
        if (s.cursor == (scope_start(s.context)) && bom(source, s.cursor)) { s.cursor += 3
 continue }
        ch: u8 = source[s.cursor]
        if (bom(source, s.cursor)) { return .err(errors.make(1, s.cursor)) }
        if (ch == 0) { return .err(errors.make(1, s.cursor)) }
        if (ch == 32 || ch == 9 || ch == 10) { s.cursor += 1
 continue }
        if (ch == 13) {
            if (s.cursor + 1 < source.len && source[s.cursor + 1] == 10) {
                s.cursor += 2
                continue
            }
            return .err(errors.make(1, s.cursor))
        }
        if (ch == 47 && s.cursor + 1 < source.len && source[s.cursor + 1] == 47) {
            closed: usize = try line_comment(source, s.cursor)
            s.cursor = closed
            continue
        }
        if (ch == 47 && s.cursor + 1 < source.len && source[s.cursor + 1] == 42) {
            opener: usize = s.cursor
            closed: usize = try block_comment(source, s.cursor, opener)
            s.cursor = closed
            continue
        }
        break
    }
    s.begin = s.cursor
    s.tokens += 1
    if (s.tokens > 1024) { return .err(errors.make(4, s.begin)) }
    s.value = 0
    s.min_magnitude = false
    if (s.cursor == source.len) { s.kind = 0
 s.end = s.cursor
 return .ok(0) }
    ch: u8 = source[s.cursor]
    literal: u8=literals.kind(source,s.cursor)
    if(literal!=0){
        end: usize=try literals.scan(source,s.cursor)
        s.kind=literal
s.cursor=end
s.end=end
return .ok(0)
    }
    // C string ownership/FFI is outside the accepted guest profile.
    if(ch==99 && s.cursor+1<source.len && source[s.cursor+1]==34){return .err(errors.make(1,s.begin))}
    if (digit(ch)) {
        s.kind = 1
        var magnitude: i64=0
        for (s.cursor < source.len && digit(source[s.cursor])) {
            part: usize = (source[s.cursor] - 48) as usize
            // Accept the full unsigned domain without wrapping the scanner.
            magnitude = try cells.decimal(magnitude,part,s.begin)
            s.cursor += 1
        }
        s.min_magnitude = magnitude == -9223372036854775808
        s.value = magnitude
    } else if (letter(ch)) {
        s.kind = 2
        for (s.cursor < source.len && (letter(source[s.cursor]) || digit(source[s.cursor]))) { s.cursor += 1 }
    } else {
        if (s.cursor + 1 < source.len) {
            after: u8 = source[s.cursor + 1]
            if((ch==60 || ch==62) && after==ch && s.cursor+2<source.len && source[s.cursor+2]==61){
                s.kind=if(ch==60){141}else{142}
s.cursor+=3
s.end=s.cursor
return .ok(0)
            }
            var pair: u8 = 0
            if (ch == 61 && after == 61) { pair = 128 }
            else if (ch == 33 && after == 61) { pair = 129 }
            else if (ch == 60 && after == 61) { pair = 130 }
            else if (ch == 62 && after == 61) { pair = 131 }
            else if (ch == 38 && after == 38) { pair = 132 }
            else if (ch == 124 && after == 124) { pair = 133 }
            else if (ch == 60 && after == 60) { pair = 134 }
            else if (ch == 62 && after == 62) { pair = 135 }
            else if(after==61){
                if(ch==43){pair=136}else if(ch==45){pair=137}else if(ch==42){pair=138}
                else if(ch==47){pair=139}else if(ch==37){pair=140}
                else if(ch==38){pair=143}else if(ch==94){pair=144}else if(ch==124){pair=145}
            }
            if (pair != 0) { s.kind = pair
 s.cursor += 2
 s.end = s.cursor
 return .ok(0) }
        }
        if (ch != 40 && ch != 41 && ch != 123 && ch != 125 && ch != 59 &&
            ch != 43 && ch != 45 && ch != 42 && ch != 47 && ch != 37 && ch != 61 && ch != 44 &&
            ch != 33 && ch != 60 && ch != 62 && ch != 46 && ch != 58 && ch != 63 &&
            ch != 38 && ch != 94 && ch != 124 && ch != 126 && ch != 91 && ch != 93) {
            return .err(errors.make(1, s.begin))
        }
        s.kind = ch
        s.cursor += 1
    }
    s.end = s.cursor
    return .ok(0)
}

// Original start/end offsets (15 bits each), text-alias and scope flags.
export scope_start(packed: u32) -> usize{return packed as usize&32767}
export scope_end(packed: u32) -> usize{return (packed as usize>>15)&32767}
export scope_active(packed: u32) -> bool{return (packed&2147483648)!=0}
export has_text_alias(packed: u32) -> bool{return (packed&1073741824)!=0}
export scope_ceiling() -> usize{return 16384}
// This opt-in fence preserves file EOF/comments/BOM without rewriting bytes.
export scoped(source: view []u8,start: usize,end: usize,text_alias: bool) -> result[State, errors.Error]{
    if(start>end || end>source.len || end>scope_ceiling()){return .err(errors.make(4,start))}
    bits: usize=start | (end<<15) | 2147483648 | if(text_alias){1073741824}else{0}
    var rest: usize=bits
var packed: u32=0
var power: u32=1
    for(rest!=0){if((rest&1)!=0){packed|=power}rest>>=1
if(rest!=0){power<<=1}}
    var s: State=empty()
s.cursor=start
s.context=packed
return .ok(s)
}
export simple(source: view []u8,start: usize,end: usize) -> bool{
    if(start>=end || end>source.len || !letter(source[start])){return false}
    return identifier_tail(source,start+1,end)
}
identifier_tail(source: view []u8,start: usize,end: usize) -> bool{
    var i: usize=start
for(i<end){if(!letter(source[i]) && !digit(source[i])){return false}i+=1}return true
}
qualified(source: view []u8,s: edit State) -> result[usize, errors.Error]{
    first: usize=try scan(source,s)
    if(s.kind!=2 || (equal(source[s.begin..s.end],b"text") && !has_text_alias(s.context))){return .ok(first)}
    var look: State=snapshot(s)
    for(true){
        colon: usize=try scan(source,edit  look)
if(look.kind!=58){return .ok(first)}
        second: usize=try scan(source,edit  look)
if(look.kind!=58){return .ok(first)}
        name: usize=try scan(source,edit  look)
        if(look.kind!=2){return .err(errors.make(2,look.begin))}
        s.cursor=look.cursor
s.end=look.end
s.tokens=look.tokens
s.kind=5
    }return .ok(first)
}
export next_raw(source: view []u8, s: edit State) -> result[usize, errors.Error] {
    if(s.context==0){return scan(source,s)}
    start: usize=scope_start(s.context)
end: usize=scope_end(s.context)
    if(!scope_active(s.context) || end>scope_ceiling() || start>end || end>source.len || s.cursor<start || s.cursor>end){return .err(errors.make(5,s.cursor))}
    return qualified(source[..end],s)
}

