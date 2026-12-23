use cells as cells

// IDs are part of the typed ABI. Bytes are an immutable external view.
export struct Name { start: usize
 end: usize }
// Compiler and verifier use logical instruction indices until freeze.
export struct Inst { op: u8
 tag: u8
 price: u8
 pair: u8
 slot: u32
 a: usize
 b: usize }
// Private frozen image. Each index (constant slot and destination)
// fits in 16 bits under the 4096 instruction limit.
export struct Encoded {
    op: u8
 tag: u8
 price: u8
 pair: u8
 indices: u32
    logical_a: u32
 logical_b: u32
 a: u32
 b: u32
}
export encode(x: Inst,dst: usize,a: usize,b: usize) -> Encoded{
    return Encoded{op:x.op,tag:x.tag,price:x.price,pair:x.pair,
        indices:(cells.word(dst)<<16)|x.slot,
        logical_a:cells.word(x.a),logical_b:cells.word(x.b),
        a:cells.word(a),b:cells.word(b)}
}
export destination(x: Encoded) -> usize{return (x.indices>>16) as usize}
export constant_slot(x: Encoded) -> u32{return x.indices&65535}
export logical(x: Encoded) -> Inst{
    return Inst{op:x.op,tag:x.tag,price:x.price,pair:x.pair,
        slot:constant_slot(x),a:x.logical_a as usize,b:x.logical_b as usize}
}
export struct Function { name: Name
 start: usize
 count: usize
 result: u8 }
export struct Workspace {
    digest: [64]u8
 count: usize
 entry: usize
 functions: usize
    fnlist: [128]Function
 code: [4096]Inst
 sites: [4096]usize
 constants: [4096]i64
    success: [256]u8
 failure: [256]u8
 next_type: u8
}
export blank() -> Name{return Name{start:0,end:0}}
export instruction() -> Inst{
    return Inst{op:0,tag:0,price:0,pair:0,slot:0,a:0,b:0}
}
export function() -> Function{
    return Function{name:blank(),start:0,count:0,result:0}
}
export empty() -> Workspace{
    f: Function=function()
    inst: Inst=instruction()
    return Workspace{digest:[0 repeat 64],count:0,entry:128,functions:0,fnlist:[f repeat 128],code:[inst repeat 4096],sites:[0 repeat 4096],constants:[0 repeat 4096],success:[0 repeat 256],failure:[0 repeat 256],next_type:16}
}
// Private compiler and VM event. The result is a bit pattern, not an address.
export event(value: i64,used: usize,at: usize,error: usize,detail: usize) -> [6]u32{
    var words: [6]u32=[0 repeat 6]
    words[0]=cells.low(value)
    words[1]=cells.high(value)
    words[2]=cells.word(used)
    words[3]=cells.word(at)
    words[4]=cells.word(error)
    words[5]=cells.word(detail)
    return words
}
export takes_bytes(entry: Function,first_tag: u8) -> bool{
    return entry.count==1 && first_tag==7
}
export admission_cost(binary: bool,fields: usize,length: usize) -> usize{
    return 1+if(binary){(length+31)/32}else{fields}
}
export price_of(op: u8) -> u8{
    if(op==9){return 8}
    if(op==5 || op==6){return 4}
    if(op==31 || op==55 || op==57){return 2}
    return 1
}
export immediate(ins: Inst,pc: usize) -> bool{
    op: u8=ins.op
    return op==1 || op==32 || op==44 || op==54 || op==56 || op==71 || op==72 || ((op==19) && ins.a<pc)
}
export reduction(op: u8) -> bool{return (op>=60 && op<=72)}
export binary_numeric(op: u8) -> bool{return (op>=2 && op<=6) || (op>=11 && op<=16) || (op>=50 && op<=53)}
export wire_access(op: u8) -> bool{return (op>=54 && op<=57)}
export comparison(op: u8) -> bool{return (op>=11 && op<=16)}
export mask(op: u8) -> bool{return (op>=63 && op<=66)}
export projected(op: u8) -> bool{return (op>=67 && op<=72)}
export branch(op: u8) -> bool{return op==20 || op==21}
export terminal(op: u8) -> bool{return op==8 || op==33}
export indexed(op: u8) -> bool{return op==43 || op==44}
export unary(op: u8) -> bool{return op==7 || op==10}
export record(op: u8) -> bool{return op==54 || op==56}
export wire(op: u8) -> bool{return op==55 || op==57}
export field_search(op: u8) -> bool{return op==71 || op==72}
export span_pair(op: u8) -> bool{return op==66}
export extrema(op: u8) -> bool{return op==61 || op==62}
export reduction_type(op: u8) -> u8{
    if(op==61){return 10}
    if(op==62){return 10}
    if(op==63){return 12}
    if(op==64){return 12}
    if(op==65){return 2}
    if(op==66){return 2}
    if(op==67){return 9}
    if(op==68){return 9}
    if(op==71){return 12}
    if(op==72){return 12}
    return 0
}
export reduction_result(op: u8,tag: u8) -> bool{
    if(op==60){return tag==1 || tag==9}
    if(op==69){return tag==1 || (tag>=3 && tag<=5) || tag==10 || tag==11}
    if(op==70){return tag==1 || (tag>=3 && tag<=5) || tag==10 || tag==11}
    return reduction(op) && tag==reduction_type(op)
}
export fuel_max() -> usize{return 16000000}
export loop_max() -> i64{return 16000000}
export over_budget() -> usize{return 16000001}
export unknown_bound() -> usize{return 16000002}

// Operand b (or the immediate for field searches) contains the stride,
// six-bit byte offset, scalar tag and byte order. Layouts are packed.
export projection_stride(word: usize) -> usize{return word>>11}
export projection_offset(word: usize) -> usize{return (word>>5)&63}
export projection_tag(word: usize) -> usize{return (word>>1)&15}
export projection_width(word: usize) -> usize{
    t: usize=projection_tag(word)
    return if(t==3 || t==10){1}else if(t==4 || t==5){2}else{4}
}
export valid_projection(word: usize) -> bool{
    stride: usize=projection_stride(word)
    t: usize=projection_tag(word)
    return stride<=64 && projection_offset(word)+projection_width(word)<=stride &&
        (t==1 || t==3 || t==4 || t==5 || t==10 || t==11)
}
export pack_projection(stride: usize,offset: usize,tag: u8,big: bool) -> usize{
    return (stride<<11)|(offset<<5)|((tag as usize)<<1)|if(big){1}else{0}
}
