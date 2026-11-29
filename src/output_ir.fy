module output_ir;
import ir as ir;
import static_ir as statics;
import errors as errors;
import metadata_budget as budget;

// PRIVATE EMIT 116: dst=0,a=site,b=1 shared byte view / 2 live byte loan.
// Bytes4..7 are zero. No register or loan is defined, consumed or closed.
pub fn Result<usize,errors::Error> emit(ref mut ir::Program p,usize site,u8 kind,usize at){
    if(site>=16 || (kind!=1 && kind!=2)){return .err(errors::make(3,at));}
    let usize pc=ir::raw(p,116,0,site,kind as usize,at)?;
    p.code[pc*8+4]=0;p.code[pc*8+5]=0;p.code[pc*8+6]=0;p.code[pc*8+7]=0;
    return .ok(pc);
}
pub fn bool canonical(ref ir::Program p,usize pc){
    if(pc>=p.count || pc>=256){return false;}let usize at=pc*8;
    return p.code[at]==116 && p.code[at+1]==0 && p.code[at+2]<16 &&
        (p.code[at+3]==1 || p.code[at+3]==2) && p.code[at+4]==0 &&
        p.code[at+5]==0 && p.code[at+6]==0 && p.code[at+7]==0;
}
// Called inside the complete canonical scalar/owner/loan/CFG proof. Same numeric
// site in the other namespace confers no authority. Suspended exclusive loans fail.
pub fn Result<usize,errors::Error> inspect(ref ir::Program p,ref statics::Sites sites,
    usize pc,usize f,usize live,usize views){
    if(!sites.output || !canonical(p,pc)){return .err(errors::make(5,pc));}
    let usize at=pc*8;let usize site=p.code[at+2] as usize;let usize one=1;
    if(p.code[at+3]==1){
        if(sites.functions[site]!=f || sites.definitions[site]>=pc ||
            (sites.kinds[site]!=1 && sites.kinds[site]!=3) || (views&(one<<site))==0){return .err(errors::make(5,pc));}
    }else{
        if((live&(one<<(32+site)))==0 || (live&(one<<(48+site)))!=0 ||
            ir::slice_element(p,site,pc)?!=10){return .err(errors::make(5,pc));}
        let usize root=p.slice_roots[site] as usize;
        if(root!=0){
            if(root>p.arrays.count || root>16 || p.array_functions[root-1] as usize!=f ||
                (live&(one<<(root-1)))==0){return .err(errors::make(5,pc));}
        }else if(p.slice_functions[site] as usize!=f+1 || p.slice_origins[site]==0){return .err(errors::make(5,pc));}
    }return .ok(pc);
}

// Walk only a verified output Program. Follow both outcomes of conditional
// branches; constant folding is not part of authority analysis.
pub struct Reachability { bool[256] seen; usize[256] work; usize count; usize cursor; bool emits; }
pub fn Reachability reachability(){
    return Reachability{.seen=[false;256],.work=[0;256],.count=0,.cursor=0,.emits=false};
}
pub fn bool emits(ref Reachability search){return search.emits;}
pub fn Result<bool,errors::Error> advance_reachability(ref mut Reachability search,ref ir::Program p,usize deadline,ref mut usize fuel){
    if(search.count==0){enqueue(search,p.starts[p.entry]);}
    let usize end=search.cursor+16;
    while(search.cursor<search.count && search.cursor<end && !search.emits){
        discard budget::visit(fuel,deadline,0)?;
        let usize pc=search.work[search.cursor];
        search.cursor+=1;
        let usize at=pc*8;
        let u8 op=p.code[at];
        if(op==116){search.emits=true;break;}
        if(op==8 || op==25 || op==39 || op==50 || op==65 || op==79 || op==82){continue;}
        let usize a=p.code[at+2] as usize;
        if(op==19 || op==22 || op==20 || op==21 || op==24){
            let usize branch=if(op==19 || op==22){a}else if(op==24){p.code[at+4] as usize}else{p.code[at+3] as usize};
            enqueue(search,branch);
            if(op==19 || op==22){continue;}
        }
        if(op==9 || op==64 || op==66 || op==78){
            enqueue(search,p.starts[a]);
        }
        enqueue(search,pc+1);
    }
    return .ok(search.emits || search.cursor==search.count);
}
pub fn Result<bool,errors::Error> reachable_emit(ref ir::Program p,usize deadline,ref mut usize fuel){
    var Reachability search=reachability();
    while(!advance_reachability(ref mut search,p,deadline,fuel)?){}
    return .ok(search.emits);
}
fn void enqueue(ref mut Reachability search,usize pc){
    if(search.seen[pc]){return;}
    search.seen[pc]=true;
    let usize slot=search.count;
    search.work[slot]=pc;
    search.count+=1;
}
