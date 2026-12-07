module source_context;
import module_index as modules;
import source_snapshot as sources;
import lexer as lexer;
import errors as errors;
import source_name_work as staged_names;
import metadata_budget as budget;
import std::num as num;

// Copyable compiler scratch, never executable authority. Packed original spans
// use two 15-bit offsets, including the exclusive end of a 16 KiB input.
// The high bit below the reserved bit marks exported names. Alias targets
// use a separate byte so their spans support the same full range.
pub struct Table { u32[16] ends; u32[64] aliases; u32[16] functions; u32[32] records;
    usize modules; usize imports; usize function_count; usize record_count; u8[64] alias_targets; }
pub struct Input { u8[4096] data; usize used; Table context; }
pub fn Table empty(){return Table{.ends=[0;16],.aliases=[0;64],.functions=[0;16],.records=[0;32],
    .modules=0,.imports=0,.function_count=0,.record_count=0,.alias_targets=[0;64]};}
fn modules::Error error(sources::Span at){return modules::Error{.kind=.Bounds,.at=at};}
pub fn usize source_ceiling(){return sources::wide_limit();}
pub fn Result<u32,modules::Error> word(usize start,usize end,bool exported,sources::Span at){
    if(start>end || end>source_ceiling()){return .err(error(at));}
    return .ok(sources::packed_word(start | (end<<15) | if(exported){1073741824}else{0}));
}
pub fn usize begin(u32 word){return word as usize & 32767;}
pub fn usize end(u32 word){return (word as usize >> 15)&32767;}
pub fn bool exported(u32 word){return (word&1073741824)!=0;}
pub fn bool alias_word(ref Table t,usize row){
    return (t.aliases[row]>>30)==0 && (t.alias_targets[row] as usize)<t.modules;
}
pub fn bool symbol_word(u32 word){return (word>>31)==0;}
pub fn Result<usize,modules::Error> add_alias(ref mut Table t,usize start,usize end,usize target,sources::Span at){
    if(t.imports>=64 || target>=t.modules || target>=sources::expanded_file_limit()){return .err(error(at));}
    let u32 span=word(start,end,false,at)?;
    let i64 wide=switch(num::i64_from_usize(target)){case .ok(n):{n}case .err(_):{return .err(error(at));}};
    let u8 narrowed=switch(num::u8_from_i64(wide)){case .ok(n):{n}case .err(_):{return .err(error(at));}};
    let usize row=t.imports;t.aliases[row]=span;t.alias_targets[row]=narrowed;t.imports+=1;
    return .ok(row);
}
// Each cell holds two exclusive byte offsets packed in 16-bit halves.
pub fn usize module_end(ref Table t,usize file){
    let u32 cell=t.ends[file/2];
    return (if(file%2==0){cell&65535}else{cell>>16}) as usize;
}
pub fn void set_module_end(ref mut Table t,usize file,usize offset){
    assert(offset<=65535);
    let u32 value=sources::packed_word(offset);let usize cell=file/2;
    let u32 old=t.ends[cell];
    t.ends[cell]=if(file%2==0){(old&4294901760)|value}else{(old&65535)|(value<<16)};
}
fn bool shape(ref Table t,usize length){
    if(t.modules==0 || t.modules>sources::expanded_file_limit() || t.imports>64 || t.function_count>16 || t.record_count>32 || length>source_ceiling()){return false;}
    var usize prior=0;var usize i=0;
    while(i<t.modules){let usize last=module_end(t,i);if(last<=prior || last>length){return false;}prior=last;i+=1;}
    return prior==length;
}
// Callers validate shape first. Source EOF has no token owner.
pub fn usize owner(ref Table t,usize offset){
    var usize i=0;while(i<t.modules){if(offset<module_end(t,i)){return i;}i+=1;}return modules::no_module();
}
fn bool name(ref u8[] source,ref Table t,u32 item){
    let usize a=begin(item);let usize b=end(item);
    return a<b && b<=source.len && owner(t,a)==owner(t,b-1) && lexer::simple(source,a,b);
}
pub fn bool valid(ref u8[] source,ref Table t){
    if(!shape(t,source.len)){return false;}var usize i=0;
    while(i<t.imports){if(!alias_word(t,i) || !name(source,t,t.aliases[i])){return false;}i+=1;}
    i=0;while(i<t.function_count){if(!symbol_word(t.functions[i]) || !name(source,t,t.functions[i])){return false;}i+=1;}
    i=0;while(i<t.record_count){if(!symbol_word(t.records[i]) || !name(source,t,t.records[i])){return false;}i+=1;}return true;
}
pub fn Result<Input,modules::Error> collect(ref modules::Index index){
    let ref sources::Snapshot snapshot=modules::snapshot(index);let usize count=modules::count(index);
    var u8[4096] data=[0;4096];var usize used=0;var Table context=empty();
    var u32[16] functions=[0;16];var u32[32] records=[0;32];var usize fc=0;var usize rc=0;var usize i=0;
    if(count==0 || count>sources::expanded_file_limit() || modules::import_count(index)>64 || modules::symbol_count(index)>48){return .err(error(sources::no_source()));}
    while(i<count){
        let sources::Span all=switch(sources::whole(snapshot,i)){case .ok(v):{v}case .err(_):{return .err(error(sources::no_source()));}};
        let ref u8[] source=switch(sources::view(snapshot,all)){case .ok(v):{v}case .err(_):{return .err(error(all));}};
        if(source.len==0 || source.len>4096-used){return .err(error(all));}
        var usize j=0;while(j<source.len){data[used+j]=source[j];j+=1;}used+=source.len;set_module_end(ref mut context,i,used);i+=1;
    }
    context.modules=count;
    i=0;while(i<modules::import_count(index)){
        let modules::Import item=modules::import_at(index,i)?;
        if(item.target==modules::no_module()){i+=1;continue;}
        if(item.owner>=count || item.target>=count){return .err(error(item.alias));}
        let usize base=if(item.owner==0){0}else{module_end(ref context,item.owner-1)};
        discard add_alias(ref mut context,base+item.alias.start,base+item.alias.end,item.target,item.alias)?;i+=1;
    }
    i=0;while(i<modules::symbol_count(index)){
        let modules::Symbol item=modules::symbol(index,i)?;if(item.owner>=count){return .err(error(item.name));}
        let usize base=if(item.owner==0){0}else{module_end(ref context,item.owner-1)};
        let u32 packed=word(base+item.name.start,base+item.name.end,item.exported,item.name)?;
        if(item.kind==1){if(fc==16){return .err(error(item.name));}functions[fc]=packed;fc+=1;}
        else{if(item.kind!=2 || rc==32){return .err(error(item.name));}records[rc]=packed;rc+=1;}i+=1;
    }
    context.functions=functions;context.records=records;
    context.function_count=fc;context.record_count=rc;
    let ref u8[] initialized=ref data;
    if(!valid(initialized[..used],ref context)){return .err(error(sources::no_source()));}
    return .ok(Input{.data=data,.used=used,.context=context});
}
fn usize alias(ref u8[] source,ref Table t,usize caller,ref u8[] spelling){
    var usize i=0;while(i<t.imports){let u32 item=t.aliases[i];
        if(owner(t,begin(item))==caller && lexer::equal(source[begin(item)..end(item)],spelling)){return t.alias_targets[i] as usize;}i+=1;
    }return modules::no_module();
}
pub fn Result<lexer::State,errors::Error> state(ref u8[] source,ref Table t,usize offset){
    if(t.modules==0){var lexer::State s=lexer::empty();s.cursor=offset;return .ok(s);}
    if(!valid(source,t) || offset>=source.len){return .err(errors::make(5,offset));}
    let usize caller=owner(t,offset);let usize start=if(caller==0){0}else{module_end(t,caller-1)};
    var lexer::State s=lexer::scoped(source,start,module_end(t,caller),alias(source,t,caller,b"text")!=modules::no_module())?;
    s.cursor=offset;return .ok(s);
}
// A real import alias takes precedence over a private builtin spelling.
pub fn bool imported(ref u8[] source,ref Table t,usize at,ref u8[] spelling){
    return valid(source,t) && at<source.len && alias(source,t,owner(t,at),spelling)!=modules::no_module();
}
pub fn usize lookup_raw(ref u8[] source,ref Table t,usize a,usize b,bool record){
    let usize absent=if(record){32}else{16};
    if(!valid(source,t) || a>=b || b>source.len){return absent;}
    let usize caller=owner(t,a);if(caller>=t.modules || b>module_end(t,caller)){return absent;}
    let ref u8[] query=source[a..b];var lexer::State s=lexer::empty();
    if(!lexer::next(query,ref mut s).is_ok || s.kind!=2){return absent;}
    var usize target=caller;var usize first=s.begin;var usize last=s.end;
    if(s.end!=query.len){
        let usize qualifier_begin=s.begin;let usize qualifier_end=s.end;
        if(!lexer::next(query,ref mut s).is_ok || s.kind!=58){return absent;}
        if(!lexer::next(query,ref mut s).is_ok || s.kind!=58){return absent;}
        if(!lexer::next(query,ref mut s).is_ok || s.kind!=2){return absent;}
        first=s.begin;last=s.end;
        if(!lexer::next(query,ref mut s).is_ok || s.kind!=0){return absent;}
        target=alias(source,t,caller,query[qualifier_begin..qualifier_end]);if(target>=t.modules){return absent;}
    }
    var usize i=0;let usize count=if(record){t.record_count}else{t.function_count};
    while(i<count){let u32 item=if(record){t.records[i]}else{t.functions[i]};let usize selected=owner(t,begin(item));
        if(selected==target && lexer::equal(query[first..last],source[begin(item)..end(item)])){
            if(selected!=caller && !exported(item)){return absent;}return i;
        }i+=1;
    }return absent;
}
// Owning source-name adapter; scope and spelling checks resume independently.
pub fn usize lookup(ref u8[] source,ref Table t,usize a,usize b,bool record){
    var usize fuel=budget::unlimited();
    return switch(lookup_metered(source,t,a,b,record,0,ref mut fuel)){
        case .ok(id):{id}case .err(_):{if(record){32}else{16}}
    };
}
pub fn Result<usize,errors::Error> lookup_metered(ref u8[] source,ref Table t,usize a,usize b,bool record,
    usize deadline,ref mut usize fuel){
    let usize absent=if(record){32}else{16};
    var staged_names::State w=staged_names::begin(a,b,record);var budget::State meter=budget::empty();
    while(!w.done){
        discard budget::visit(fuel,deadline,a)?;
        if(!budget::reset(ref mut meter,0).is_ok){return .ok(absent);}
        if(!staged_names::advance(source,t,ref mut w,ref mut meter).is_ok){return .ok(absent);}
    }
    return .ok(w.result);
}
pub fn Result<usize,errors::Error> definition(ref u8[] source,ref Table t,usize id,bool record){
    if(!valid(source,t) || (record && id>=t.record_count) || (!record && id>=t.function_count)){return .err(errors::make(5,0));}
    return .ok(begin(if(record){t.records[id]}else{t.functions[id]}));
}
pub fn Result<sources::Span,modules::Error> location(ref u8[] source,ref Table t,usize offset){
    if(!valid(source,t) || offset>source.len){return .err(error(sources::no_source()));}
    let usize id=if(offset==source.len){t.modules-1}else{owner(t,offset)};
    let usize base=if(id==0){0}else{module_end(t,id-1)};let usize start=offset-base;
    return .ok(sources::Span{.source=id,.start=start,.end=start});
}
