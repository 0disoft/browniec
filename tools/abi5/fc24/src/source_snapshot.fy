use std.text as text
use std.bytes as bytes

// Native host snapshots only. Names are opaque source identities, not paths;
// this API never opens files, resolves imports or grants guest capabilities.
export enum Error { State
 Limit
 Name
 Duplicate
 Utf8
 Bounds }
export struct Span { source: usize
 start: usize
 end: usize }
export struct Position { line: usize
 byte_column: usize }
export struct Builder {
    data: [4096]u8
 names: [4096]u8
    // Ranges are contiguous. Storing only ends fits 32 members in the old directory size.
    ends: [32]usize
 name_ends: [32]usize
    used: usize
 names_used: usize
 count: usize
 source_limit: usize
 name_limit: usize
}
export resource Snapshot { sources: Builder
 wide: bytes.Buffer
 drop { } }
export source_limit() -> usize{return 4096}
export wide_limit() -> usize{return 16384}
export name_limit() -> usize{return 4096}
export file_limit() -> usize{return 16}
export expanded_file_limit() -> usize{return 32}
export identity_limit() -> usize{return 256}
export no_source() -> Span{return Span{source:32,start:0,end:0}}
// Fairy C supports widening casts. Build a bounded packed word bit by bit.
export packed_word(value: usize) -> u32{
    assert(value<=4294967295)
    var rest: usize=value
var packed: u32=0
var power: u32=1
    for(rest!=0){if((rest&1)!=0){packed|=power}rest>>=1
if(rest!=0){power<<=1}}
    return packed
}
export builder(source_bytes: usize,name_bytes: usize) -> result[Builder, Error]{
    if(source_bytes>source_limit() || name_bytes>name_limit()){return .err(.Limit)}
    return .ok(empty_builder(source_bytes,name_bytes))
}
export wide_builder(name_bytes: usize) -> result[Builder, Error]{
    if(name_bytes>name_limit()){return .err(.Limit)}
    return .ok(empty_builder(wide_limit(),name_bytes))
}
empty_builder(source_bytes: usize,name_bytes: usize) -> Builder{
    return Builder{data:[0 repeat 4096],names:[0 repeat 4096],ends:[0 repeat 32],
        name_ends:[0 repeat 32],used:0,names_used:0,count:0,
        source_limit:source_bytes,name_limit:name_bytes}
}
identity(name: view []u8) -> bool{
    if(name.len==0 || name.len>identity_limit() || !text.validate_utf8(name).is_ok){return false}
    var i: usize=0
for(i<name.len){if(name[i]<32 || name[i]==127){return false}i+=1}
    return true
}
// Copyable compiler scratch is never admitted authority. Authenticate packed
// ranges before indexing/subtracting even when a native caller forged fields.
shape(b: view Builder,files: usize,limit: usize) -> result[usize, Error]{
    if((files!=file_limit() && files!=expanded_file_limit()) ||
        b.source_limit>limit || b.name_limit>name_limit() || b.count>files ||
        b.used>b.source_limit || b.names_used>b.name_limit){return .err(.State)}
    var end: usize=0
var name_end: usize=0
var i: usize=0
    for(i<expanded_file_limit()){
        if(i<b.count){
            if(b.ends[i]<end || b.ends[i]>b.used || b.name_ends[i]<=name_end ||
                b.name_ends[i]>b.names_used || b.name_ends[i]-name_end>identity_limit()){return .err(.State)}
            end=b.ends[i]
name_end=b.name_ends[i]
        }else if(b.ends[i]!=0 || b.name_ends[i]!=0){return .err(.State)}
        i+=1
    }
    if(end!=b.used || name_end!=b.names_used){return .err(.State)}
    return .ok(b.count)
}
export pending(b: view Builder) -> usize{return b.count}
export source_bytes(b: view Builder) -> usize{return b.used}
export name_bytes(b: view Builder) -> usize{return b.names_used}
start(ends: view []usize,id: usize) -> usize{return if(id==0){0}else{ends[id-1]}}
// Validate all bounds/encoding/identity before the first write. Both pools have
// a checked subtraction before addition; a rejected append leaves them intact.
export add(b: edit Builder,name: view []u8,source: view []u8) -> result[usize, Error]{
    return add_with_files(b,name,source,file_limit())
}
export add_with_files(b: edit Builder,name: view []u8,source: view []u8,files: usize) -> result[usize, Error]{
    discard try check_row(b,name,source,files,source_limit())
    offset: usize=b.used
    var i: usize=0
for(i<source.len){b.data[offset+i]=source[i]
i+=1}
    return .ok(record_row(b,name,source.len))
}
// The loader writes into the uncommitted suffix of its owning buffer.
export record_wide(b: edit Builder,data: view bytes.Buffer,name: view []u8,length: usize) -> result[usize, Error]{
    payload: view []u8=bytes.view(data)
    if(b.source_limit!=wide_limit() || b.used>payload.len || length>payload.len-b.used){return .err(.Limit)}
    discard try check_row(b,name,payload[b.used..b.used+length],file_limit(),wide_limit())
    return .ok(record_row(b,name,length))
}
check_row(b: view Builder,name: view []u8,source: view []u8,files: usize,limit: usize) -> result[usize, Error]{
    discard try shape(b,files,limit)
    if(b.count==files || source.len>b.source_limit-b.used ||
        name.len>b.name_limit-b.names_used){return .err(.Limit)}
    if(!identity(name)){return .err(.Name)}
    if(!text.validate_utf8(source).is_ok){return .err(.Utf8)}
    names: view []u8=view b.names
    var i: usize=0
    for(i<b.count){
        if(bytes.equal(names[start(view b.name_ends,i)..b.name_ends[i]],name)){return .err(.Duplicate)}
        i+=1
    }
    return .ok(0)
}
record_row(b: edit Builder,name: view []u8,length: usize) -> usize{
    id: usize=b.count
begin: usize=b.names_used
    end: usize=b.used+length
    var i: usize=0
for(i<name.len){b.names[begin+i]=name[i]
i+=1}
    b.ends[id]=end
b.name_ends[id]=begin+name.len
    b.used=end
b.names_used=begin+name.len
b.count=id+1
    return id
}
// Independently authenticate all caller-mutable scratch before taking a private
// value snapshot. No mutable view or reference into the original builder escapes.
export freeze(b: view Builder) -> result[Snapshot, Error]{
    return freeze_with_files(b,file_limit())
}
export freeze_with_files(b: view Builder,files: usize) -> result[Snapshot, Error]{
    discard try validate(b,view b.data,files,source_limit())
    return .ok(Snapshot{sources:*b,wide:bytes.empty()})
}
@effects(alloc)
export freeze_wide(b: view Builder,data: bytes.Buffer) -> result[Snapshot, Error]{
    if(b.source_limit!=wide_limit()){return .err(.State)}
    discard try validate(b,bytes.view(view data),file_limit(),wide_limit())
    return .ok(Snapshot{sources:*b,wide:move data})
}
validate(b: view Builder,data: view []u8,files: usize,limit: usize) -> result[usize, Error]{
    count: usize=try shape(b,files,limit)
var i: usize=0
    if(b.used>data.len){return .err(.Bounds)}
    names: view []u8=view b.names
    for(i<count){
        name: view []u8=names[start(view b.name_ends,i)..b.name_ends[i]]
        if(!identity(name)){return .err(.Name)}
        if(!text.validate_utf8(data[start(view b.ends,i)..b.ends[i]]).is_ok){return .err(.Utf8)}
        var j: usize=0
for(j<i){
            if(bytes.equal(name,names[start(view b.name_ends,j)..b.name_ends[j]])){return .err(.Duplicate)}
            j+=1
        }i+=1
    }
    return .ok(count)
}
sources(p: view Snapshot) -> view Builder{return view p.sources}
export count(p: view Snapshot) -> usize{return sources(p).count}
export snapshot_bytes(p: view Snapshot) -> usize{return sources(p).used}
export wide_capacity(p: view Snapshot) -> usize{return bytes.capacity(view p.wide)}
// Contiguous original source bytes, sealed in the same order as whole().
export payload(p: view Snapshot) -> view []u8{
    b: view Builder=sources(p)
    data: view []u8=if(b.source_limit==wide_limit()){bytes.view(view p.wide)}else{view b.data}
    return data[..b.used]
}
// Initialized payload/name bytes only, excluding fixed native storage/metadata.
export initialized_bytes(p: view Snapshot) -> usize{
    b: view Builder=sources(p)
return b.used+b.names_used
}
export name(p: view Snapshot,id: usize) -> result[view []u8, Error]{
    b: view Builder=sources(p)
if(id>=b.count){return .err(.Bounds)}
    names: view []u8=view b.names
    return .ok(names[start(view b.name_ends,id)..b.name_ends[id]])
}
export whole(p: view Snapshot,id: usize) -> result[Span, Error]{
    b: view Builder=sources(p)
if(id>=b.count){return .err(.Bounds)}
    return .ok(Span{source:id,start:0,end:b.ends[id]-start(view b.ends,id)})
}
selected(p: view Snapshot,span: Span) -> result[usize, Error]{
    b: view Builder=sources(p)
    if(span.source>=b.count || span.start>span.end){return .err(.Bounds)}
    begin: usize=start(view b.ends,span.source)
length: usize=b.ends[span.source]-begin
    if(span.end>length){return .err(.Bounds)}
    return .ok(begin+span.start)
}
export view(p: view Snapshot,span: Span) -> result[view []u8, Error]{
    begin: usize=try selected(p,span)
data: view []u8=payload(p)
    return .ok(data[begin..begin+span.end-span.start])
}
export subspan(p: view Snapshot,parent: Span,start: usize,end: usize) -> result[Span, Error]{
    begin: usize=try selected(p,parent)
    if(start>end || end>parent.end-parent.start){return .err(.Bounds)}
    return .ok(Span{source:parent.source,start:parent.start+start,end:parent.start+end})
}
// The prefix ends immediately before the position being reported.
export prefix_position(prefix: view []u8) -> Position{
    var line: usize=1
var column: usize=1
var at: usize=0
    for(at<prefix.len){if(prefix[at]==10){line+=1
column=1}else{column+=1}at+=1}
    return Position{line:line,byte_column:column}
}
// Positions count original UTF-8 bytes, not Unicode scalars. LF completes a
// line break; CR in CRLF remains part of the previous line until that LF.
export position(p: view Snapshot,span: Span) -> result[Position, Error]{
    begin: usize=try selected(p,span)
b: view Builder=sources(p)
data: view []u8=payload(p)
    return .ok(prefix_position(data[start(view b.ends,span.source)..begin]))
}

// Explicit immutable copy, preserving original identities/bytes without retaining
// a module index's compiler-only binding tables or borrowing its resource fields.
@effects(alloc)
export duplicate(snapshot: view Snapshot) -> result[Snapshot, bytes.BufferError]{
    b: view Builder=sources(snapshot)
    wide: bytes.Buffer=if(b.source_limit==wide_limit()){try bytes.copy(payload(snapshot))}else{bytes.empty()}
    return .ok(Snapshot{sources:*b,wide:move wide})
}
