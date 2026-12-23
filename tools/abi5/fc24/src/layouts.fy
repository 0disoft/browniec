use ir as ir
use syntax as syntax
use scalar as scalar
use lexer as lex
use errors as errors
use cells as cells
use emitter as emitter

// Layouts are compile-time only. A record register holds an input offset,
// never an address. Its b operand identifies the layout during lowering.
export wire(src: view []u8,s: edit syntax.Parser,n: ir.Name,offset: usize) -> result[syntax.Field, errors.Error]{
    at: usize=s.token.begin
    var t: u8=syntax.type_id(src,s)
    var big: bool=false
    if(t!=3 && t!=10){
        if(s.token.end-at<5){return .err(errors.make(3,at))}
        end: usize=s.token.end
        big=lex.equal(src[end-2..end],b"be")
        if(!big && !lex.equal(src[end-2..end],b"le")){return .err(errors.make(3,at))}
        s.token.end=end-2
        t=syntax.type_id(src,s)
        s.token.end=end
        if(t!=1 && t!=4 && t!=5 && t!=6 && t!=9 && t!=11){return .err(errors.make(3,at))}
    }
    discard try syntax.take(src,s,2)
    return .ok(syntax.Field{name:n,offset:offset,tag:t,big:big})
}
layout_id(src: view []u8,s: view syntax.Parser,n: ir.Name) -> usize{
    var i: usize=0
    for(i<s.types && !syntax.same(src,n,s.layouts[i].name)){i+=1}
    return i
}
layout_decl(src: view []u8,s: edit syntax.Parser) -> result[usize, errors.Error]{
    discard try syntax.take(src,s,2)
    n: ir.Name=try syntax.name(src,s)
    if(s.types>=64){return .err(errors.make(4,n.start))}
    if(layout_id(src,s,n)!=s.types){return .err(errors.make(3,n.start))}
    discard try syntax.take(src,s,123)
    first: usize=s.fields_used
    var width: usize=0
    for(s.token.kind!=125){
        if(s.fields_used>=512){return .err(errors.make(4,s.token.begin))}
        key: ir.Name=try syntax.name(src,s)
        var i: usize=first
        for(i<s.fields_used){
            if(syntax.same(src,key,s.fields[i].name)){return .err(errors.make(3,key.start))}
            i+=1
        }
        discard try syntax.take(src,s,58)
        field: syntax.Field=try wire(src,s,key,width)
        slot: usize=s.fields_used
        s.fields[slot]=field
        s.fields_used+=1
        width+=scalar.bits(field.tag)/8
        if(!s.newline && s.token.kind!=125){return .err(errors.make(2,s.token.begin))}
    }
    if(width==0){return .err(errors.make(3,n.start))}
    discard try syntax.take(src,s,125)
    id: usize=s.types
    end: usize=s.fields_used
    s.layouts[id]=syntax.Layout{name:n,first:first,end:end,width:width}
    s.types+=1
    return .ok(id)
}
export layout_arg(src: view []u8,s: edit syntax.Parser) -> result[usize, errors.Error]{
    discard try syntax.take(src,s,91)
    n: ir.Name=try syntax.name(src,s)
    id: usize=layout_id(src,s,n)
    if(id==s.types){return .err(errors.make(3,n.start))}
    discard try syntax.take(src,s,93)
    return .ok(id)
}
export byte_input(src: view []u8,s: edit syntax.Parser,p: view ir.Workspace) -> result[usize, errors.Error]{
    discard try syntax.take(src,s,40)
    n: ir.Name=try syntax.name(src,s)
    id: usize=syntax.lookup(src,s,n)
    if(id==512 || !s.locals[id].live || p.code[s.locals[id].reg].tag!=7){
        return .err(errors.make(3,n.start))
    }
    return .ok(id)
}
export load_field(p: edit ir.Workspace,x: usize,field: syntax.Field,at: usize) -> result[usize, errors.Error]{
    return emitter.add(p,if(field.big){55}else{57},field.tag,x,field.offset,at,0)
}
export member(src: view []u8,s: edit syntax.Parser,p: edit ir.Workspace,x: usize) -> result[usize, errors.Error]{
    layout: syntax.Layout=s.layouts[p.code[x].b]
    discard try syntax.take(src,s,46)
    key: ir.Name=try syntax.name(src,s)
    var i: usize=layout.first
    for(i<layout.end){
        if(syntax.same(src,key,s.fields[i].name)){return load_field(p,x,s.fields[i],key.start)}
        i+=1
    }
    return .err(errors.make(3,key.start))
}
export record(p: edit ir.Workspace,s: view syntax.Parser,id: usize,offset: usize,at: usize) -> result[usize, errors.Error]{
    width: i64=try cells.pack(s.layouts[id].width,at)
    return emitter.add(p,54,8,offset,id,at,width)
}

export parser() -> syntax.Parser{
    unused: syntax.Local=syntax.Local{name:ir.blank(),reg:0,writable:false,live:false}
    empty_layout: syntax.Layout=syntax.Layout{name:ir.blank(),first:0,end:0,width:0}
    empty_field: syntax.Field=syntax.Field{name:ir.blank(),offset:0,tag:0,big:false}
    return syntax.Parser{layouts:[empty_layout repeat 64],types:0,fields:[empty_field repeat 512],fields_used:0,token:lex.empty(),newline:false,line_bound:false,nesting:0,locals:[unused repeat 512],count:0,function:0,rule:false}
}
export prefix(src: view []u8,s: edit syntax.Parser) -> result[usize, errors.Error]{
    discard try syntax.take(src,s,0)
    for(syntax.word(src,s,b"layout")){discard try layout_decl(src,s)}
    return .ok(s.types)
}

// Reuse the verified image's source on demand. No field table is retained
// during execution. Each row carries a name span and three numeric values.
export describe(data: *const u8,length: usize,words: edit []usize) -> usize{
    src: view []u8=unsafe{byte_slice.from_raw_parts(view length,data,length)}
    var s: syntax.Parser=parser()
    count: usize=switch(prefix(src,edit  s)){case .ok(n):{n}case .err(_):{return 0}}
    if(words.len<2+5*(count+s.fields_used)){return 0}
    words[0]=count
words[1]=s.fields_used
    var i: usize=0
    var pos: usize=2
    for(i<count){
        item: syntax.Layout=s.layouts[i]
        words[pos]=item.name.start
words[pos+1]=item.name.end
        words[pos+2]=item.width
words[pos+3]=item.first
words[pos+4]=item.end-item.first
        pos+=5
i+=1
    }
    i=0
    for(i<s.fields_used){
        field: syntax.Field=s.fields[i]
        words[pos]=field.name.start
words[pos+1]=field.name.end
        words[pos+2]=field.offset
words[pos+3]=field.tag as usize
words[pos+4]=if(field.big){1}else{0}
        pos+=5
i+=1
    }
    return pos
}
