module ir;

import cells as cells;

// IDs are part of the typed ABI. Bytes are an immutable external view.
pub struct Name { usize start; usize end; }
// The VM fetches operands and price together. Error locations and
// immediates are indexed by the original PC only when needed.
pub struct Inst { u8 op; u8 tag; u8 price; u8 pair; u32 slot; usize a; usize b; }
pub struct Function { Name name; usize start; usize count; u8 result; }
pub struct Workspace {
    u8[64] digest; usize count; usize entry; usize functions;
    Function[128] fnlist; Inst[4096] code; usize[4096] sites; i64[4096] constants;
    u8[256] success; u8[256] failure; u8 next_type;
}
pub fn Name blank(){return Name{.start=0,.end=0};}
pub fn Inst instruction(){
    return Inst{.op=0,.tag=0,.price=0,.pair=0,.slot=0,.a=0,.b=0};
}
pub fn Function function(){
    return Function{.name=blank(),.start=0,.count=0,.result=0};
}
pub fn Workspace empty(){
    let Function f=function();
    let Inst inst=instruction();
    return Workspace{.digest=[0;64],.count=0,.entry=128,.functions=0,.fnlist=[f;128],.code=[inst;4096],.sites=[0;4096],.constants=[0;4096],.success=[0;256],.failure=[0;256],.next_type=16};
}
// Private result words, independent of generated struct layouts.
pub fn usize[5] event(i64 value,usize used,usize at,usize error,usize detail){
    var usize[5] words=[0;5];
    words[0]=switch(cells::unpack(value,at)){case .ok(v):{v}case .err(_):{0}};
    words[1]=used;words[2]=at;words[3]=error;words[4]=detail;
    return words;
}
pub fn bool takes_bytes(ref Inst[] code,Function entry){
    return entry.count==1 && code[entry.start].tag==7;
}
pub fn usize admission_cost(bool binary,usize fields,usize length){
    return 1+if(binary){(length+31)/32}else{fields};
}
pub fn u8 price_of(u8 op){
    if(op==9){return 8;}
    if(op==5 || op==6){return 4;}
    if(op==31 || op==55 || op==57){return 2;}
    return 1;
}
pub fn bool immediate(Inst ins,usize pc){
    let u8 op=ins.op;
    return op==1 || op==32 || op==44 || op==54 || op==56 || ((op==19) && ins.a<pc);
}
pub fn bool reduction(u8 op){return (op>=60 && op<=68);}
pub fn bool binary_numeric(u8 op){return (op>=2 && op<=6) || (op>=11 && op<=16) || (op>=50 && op<=53);}
pub fn bool wire_access(u8 op){return (op>=54 && op<=57);}
pub fn bool comparison(u8 op){return (op>=11 && op<=16);}
pub fn bool mask(u8 op){return (op>=63 && op<=66);}
pub fn bool projected(u8 op){return op==67 || op==68;}
pub fn bool branch(u8 op){return op==20 || op==21;}
pub fn bool terminal(u8 op){return op==8 || op==33;}
pub fn bool indexed(u8 op){return op==43 || op==44;}
pub fn bool unary(u8 op){return op==7 || op==10;}
pub fn bool record(u8 op){return op==54 || op==56;}
pub fn bool wire(u8 op){return op==55 || op==57;}
pub fn bool span_pair(u8 op){return op==66;}
pub fn bool extrema(u8 op){return op==61 || op==62;}
pub fn u8 reduction_type(u8 op){
    if(op==61){return 10;}
    if(op==62){return 10;}
    if(op==63){return 12;}
    if(op==64){return 12;}
    if(op==65){return 2;}
    if(op==66){return 2;}
    if(op==67){return 9;}
    if(op==68){return 9;}
    return 0;
}
pub fn bool reduction_result(u8 op,u8 tag){
    if(op==60){return tag==1 || tag==9;}
    return reduction(op) && tag==reduction_type(op);
}
pub fn usize fuel_max(){return 16000000;}
pub fn i64 loop_max(){return 16000000;}
pub fn usize over_budget(){return 16000001;}
pub fn usize unknown_bound(){return 16000002;}

// Operand b packs the record stride above a three-bit byte offset.
fn usize projection_scale(){return 8;}
pub fn bool valid_projection(usize stride,usize offset){
    return (stride==2 || stride==4) && offset<=stride-2;
}
pub fn usize pack_projection(usize stride,usize offset){
    return stride*projection_scale()+offset;
}
pub fn usize projection_stride(usize operand){return operand/projection_scale();}
pub fn usize projection_offset(usize operand){return operand%projection_scale();}
