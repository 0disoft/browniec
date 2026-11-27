module value_view_runtime;
import value_buffer_views as views;
import value_ir as value_ir;
import value_frames as frames;
import value_frame_layout as layouts;
import value_frame_meter as meter;
import value_roots as roots;
import buffer_growth as growth;
import buffer_utf8_scan as utf8;
import cells as cells;
import ir as ir;
import std::bytes as bytes;
import std::vec as vec;

// Private descriptors occupy their own invocation-local vector, never canonical
// value slots or guest words. Only authenticated frame*16+id bindings select them.
pub fn bool present(ref ir::Program p){
    if(p.arities[p.entry]==1){return true;}
    var usize pc=0;while(pc<p.count){let u8 op=p.code[pc*8];
        if(value_ir::view_operation(op)){return true;}pc+=1;}return false;
}
pub fn usize setup_cost(){return roots::read_lease_cost();}
pub fn usize metadata_charge(){return views::metadata_charge();}
pub fn frames::Error failure(views::Error e){return switch(e){
    case .Fuel:{.Fuel}case .Quota:{.Quota}case .Allocation:{.Allocation}
    case .Bounds:{.Bounds}case .Capacity:{.Quota}case .State:{.State}
    case .Binding:{.Owner}case .Stale:{.Owner}
};}
fn Result<usize,frames::Error> index(i64 value){return switch(cells::unpack(value,0)){
    case .ok(v):{.ok(v)}case .err(_):{.err(.Value)}
};}
pub fn Result<usize,frames::Error> setup(ref ir::Program p,ref mut vec::Vec<views::Pool> pools,
    ref vec::Vec<frames::State> states,ref mut vec::Vec<roots::State> owners,
    ref vec::Vec<bytes::Buffer> data,ref vec::Vec<bytes::Buffer> scratch,
    growth::Limits limits,ref mut usize fuel){
    if(vec::len<views::Pool>(pools)!=0){return .err(.State);}
    if(!present(p)){return .ok(0);}
    if(vec::len<frames::State>(states)!=1 || vec::len<roots::State>(owners)!=1){return .err(.State);}
    let growth::Limits remaining=switch(meter::remaining(vec::at<frames::State>(states,0).used,limits)){
        case .ok(v):{v}case .err(_):{return .err(.Quota);}
    };
    if(!vec::reserve<views::Pool>(pools,1).is_ok){return .err(.Allocation);}
    let ref mut roots::State store=vec::at_mut<roots::State>(owners,0);
    var views::Pool pool=switch(views::open(store,data,scratch,remaining,fuel)){
        case .ok(v):{v}case .err(e):{return .err(failure(e));}
    };
    switch(vec::push<views::Pool>(pools,pool)){
        case .ok(_):{}case .err(_):{
            let usize closed=switch(views::shutdown(ref mut pool,store,data,scratch)){
                case .ok(v):{v}case .err(e):{return .err(failure(e));}
            };return .err(.Allocation);
        }
    };return .ok(0);
}
// The retained entry's sole formal authorizes a view, never a Buffer owner.
pub fn Result<bool,frames::Error> bind_input(usize destination,ref u8[] input,
    ref mut vec::Vec<views::Pool> pools,ref vec::Vec<frames::State> states,
    ref mut vec::Vec<roots::State> owners,ref mut vec::Vec<bytes::Buffer> data,
    ref mut vec::Vec<bytes::Buffer> scratch,growth::Limits limits,ref mut usize fuel,usize deadline){
    if(destination>=16 || vec::len<views::Pool>(pools)!=1 ||
        vec::len<frames::State>(states)!=1 || vec::len<roots::State>(owners)!=1){return .err(.State);}
    let growth::Limits remaining=switch(meter::remaining(vec::at<frames::State>(states,0).used,limits)){
        case .ok(v):{v}case .err(_):{return .err(.Quota);}
    };
    let ref mut roots::State store=vec::at_mut<roots::State>(owners,0);
    let usize binding=roots::input_binding();
    let Option<usize> inserted=switch(roots::insert_until(store,data,scratch,binding,input,remaining,fuel,deadline)){
        case .ok(v):{v}case .err(e):{return .err(switch(e){
            case .Fuel:{.Fuel}case .Quota:{.Quota}case .Allocation:{.Allocation}case .Bounds:{.Bounds}
            case .State:{.State}case .Binding:{.Owner}case .Serial:{.Owner}case .Owners:{.Quota}
        });}
    };
    return switch(inserted){
        case .none:{.ok(false)}
        case .some(serial):{
            switch(views::begin(vec::at_mut<views::Pool>(pools,0),store,data,scratch,serial,binding,
                destination,0,input.len,fuel)){
                case .ok(_):{.ok(true)}case .err(e):{.err(failure(e))}
            }
        }
    };
}
// A caller's bindings survive ordinary calls. The departing activation must
// close every own binding before any return publication or frame reuse.
pub fn Result<usize,frames::Error> empty_frame(ref vec::Vec<views::Pool> pools,usize frame){
    if(frame>=32 || vec::len<views::Pool>(pools)>1){return .err(.State);}
    if(vec::len<views::Pool>(pools)==0){return .ok(0);}
    let ref views::Pool pool=vec::at<views::Pool>(pools,0);
    if(pool.closed){return .err(.State);}var usize i=0;
    while(i<32){let views::Row row=pool.rows[i];
        if(row.live && (row.binding>=512 || row.binding/16==frame)){return .err(.State);}i+=1;
    }return .ok(0);
}
pub fn Result<usize,frames::Error> shutdown(ref mut vec::Vec<views::Pool> pools,
    ref mut vec::Vec<roots::State> owners,ref vec::Vec<bytes::Buffer> data,ref vec::Vec<bytes::Buffer> scratch){
    if(vec::len<views::Pool>(pools)==0){return .ok(0);}
    if(vec::len<views::Pool>(pools)!=1 || vec::len<roots::State>(owners)!=1){return .err(.State);}
    return switch(views::shutdown(vec::at_mut<views::Pool>(pools,0),vec::at_mut<roots::State>(owners,0),data,scratch)){
        case .ok(v):{.ok(v)}case .err(e):{.err(failure(e))}
    };
}
// Invocation-local continuation. The existing view pool owns the leases;
// abandoning this cursor leaves them available to normal VM cleanup.
pub struct Predicate {
    frames::Token frame;
    usize destination;
    u8 op;
    views::Utf8Scan utf8;
    views::EqualScan equality;
}
fn Predicate predicate(u8 op,usize dst,frames::Token frame){
    let views::Ticket ticket=views::Ticket{.slot=0,.generation=0};
    let views::Row row=views::Row{.generation=0,.live=false,.binding=0,.serial=0,
        .owner_binding=0,.owner_slot=0,.owner_generation=0,.start=0,.length=0};
    return Predicate{.frame=frame,.destination=dst,.op=op,
        .utf8=views::Utf8Scan{.ticket=ticket,.source=row,.progress=utf8::start()},
        .equality=views::EqualScan{.left_ticket=ticket,.left=row,.right_ticket=ticket,.right=row,.offset=0,.active=false}};
}

pub fn Predicate idle_predicate(){
    return predicate(0,0,frames::Token{.frame=0,.generation=0});
}

pub fn Result<Predicate,frames::Error> begin_predicate(u8 op,usize dst,usize a,usize b,frames::Token current,
    ref layouts::Plan plan,ref frames::State state,ref vec::Vec<bytes::Buffer> data,
    ref vec::Vec<views::Pool> pools,ref roots::State store,ref vec::Vec<bytes::Buffer> backing,
    ref vec::Vec<bytes::Buffer> scratch,ref mut usize fuel){
    if(dst>=128 || a>=16 || current.frame>=32 || current.generation==0 || vec::len<views::Pool>(pools)!=1 ||
        (op!=127 && op!=128) || (op==127 && b!=0) || b>=16){return .err(.State);}
    discard frames::inspect_frame(plan,state,data,current)?;
    let ref views::Pool pool=vec::at<views::Pool>(pools,0);
    let usize base=current.frame*16;let usize selected=base+a;
    let views::Ticket left=switch(views::lookup(pool,store,backing,scratch,selected)){
        case .ok(v):{v}case .err(e):{return .err(failure(e));}
    };
    var Predicate cursor=predicate(op,dst,current);
    if(op==127){
        cursor.utf8=switch(views::begin_utf8(pool,store,backing,scratch,left,selected,fuel)){
            case .ok(v):{v}case .err(e):{return .err(failure(e));}
        };
        return .ok(cursor);
    }
    let usize right_binding=base+b;
    let views::Ticket right=switch(views::lookup(pool,store,backing,scratch,right_binding)){
        case .ok(v):{v}case .err(e):{return .err(failure(e));}
    };
    cursor.equality=switch(views::begin_equal(pool,store,backing,scratch,left,selected,right,right_binding,fuel)){
        case .ok(v):{v}case .err(e):{return .err(failure(e));}
    };
    return .ok(cursor);
}

// True means the instruction has published. False leaves the destination
// untouched. Each advance scans at most 256 bytes or comparison pairs.
pub fn Result<bool,frames::Error> step_predicate(ref mut Predicate cursor,frames::Token current,
    ref vec::Vec<views::Pool> pools,ref roots::State store,ref vec::Vec<bytes::Buffer> backing,
    ref vec::Vec<bytes::Buffer> scratch,ref mut i64[] registers,usize allowance){
    if(cursor.frame.frame!=current.frame || cursor.frame.generation!=current.generation ||
        registers.len!=128 || cursor.destination>=128 || vec::len<views::Pool>(pools)!=1){return .err(.State);}
    let ref views::Pool pool=vec::at<views::Pool>(pools,0);
    var Option<bool> result=.none;
    if(cursor.op==127){
        let roots::Utf8Status status=switch(views::step_utf8(pool,store,backing,scratch,allowance,ref mut cursor.utf8)){
            case .ok(v):{v}case .err(e):{return .err(failure(e));}
        };
        result=switch(status){
            case .Pending:{.none}case .Valid:{.some(true)}case .Invalid:{.some(false)}
        };
    }else if(cursor.op==128){
        let roots::EqualStatus status=switch(views::step_equal(pool,store,backing,scratch,allowance,ref mut cursor.equality)){
            case .ok(v):{v}case .err(e):{return .err(failure(e));}
        };
        result=switch(status){
            case .Pending:{.none}case .Equal:{.some(true)}case .Different:{.some(false)}
        };
    }else{return .err(.State);}
    return switch(result){
        case .none:{.ok(false)}
        case .some(value):{
            cursor.op=0;
            registers[cursor.destination]=if(value){1}else{0};
            .ok(true)
        }
    };
}

pub fn Result<usize,frames::Error> instruction(u8 op,usize dst,usize a,usize b,usize hi,frames::Token current,
    ref layouts::Plan plan,ref frames::State state,ref vec::Vec<bytes::Buffer> data,
    ref mut vec::Vec<views::Pool> pools,ref mut roots::State store,
    ref vec::Vec<bytes::Buffer> roots,ref vec::Vec<bytes::Buffer> scratch,
    ref mut i64[] registers,ref mut usize fuel){
    if(registers.len!=128 || current.frame>=32 || current.generation==0 ||
        vec::len<views::Pool>(pools)!=1 || ((op<105 || op>111) && op!=127 && op!=128)){return .err(.State);}
    if(op==127 || op==128){
        if(hi!=0){return .err(.State);}
        var Predicate cursor=begin_predicate(op,dst,a,b,current,plan,state,data,pools,store,roots,scratch,fuel)?;
        while(true){if(step_predicate(ref mut cursor,current,pools,store,roots,scratch,registers,256)?){return .ok(0);}}
        return .err(.State);
    }
    let usize checked=frames::inspect_frame(plan,state,data,current)?;
    if(op<=106){if(dst>=16 || a>=16 || b>=128 || hi>=128){return .err(.Bounds);}}
    else if(op<=108){if(dst>=16 || a>=16 || b!=0 || hi!=0){return .err(.State);}}
    else if(op==109){if(dst>=16 || a!=0 || b!=0 || hi!=0){return .err(.State);}}
    else{if(dst>=128 || a>=16 || b>=128 || hi!=0 || (op==110 && b!=0)){return .err(.State);}}
    // Unpack every scalar endpoint before touching a descriptor or root lease.
    let usize lo=if(op==105 || op==106 || op==111){index(registers[b])?}else{0};
    let usize end=if(op==105 || op==106){index(registers[hi])?}else{0};
    let usize base=current.frame*16;let ref mut views::Pool pool=vec::at_mut<views::Pool>(pools,0);
    if(op==105){
        let frames::BufferKey key=frames::buffer_view_key(plan,state,data,
            frames::Address{.frame=current.frame,.generation=current.generation,.slot=a},store,roots,scratch,fuel)?;
        return switch(views::begin(pool,store,roots,scratch,key.serial,key.binding,base+dst,lo,end,fuel)){
            case .ok(_):{.ok(0)}case .err(e):{.err(failure(e))}
        };
    }
    let usize selected=base+if(op==109){dst}else{a};
    let views::Ticket source=switch(views::lookup(pool,store,roots,scratch,selected)){
        case .ok(v):{v}case .err(e):{return .err(failure(e));}
    };
    if(op==109){return switch(views::close(pool,store,roots,scratch,source,selected)){
        case .ok(v):{.ok(v)}case .err(e):{.err(failure(e))}
    };}
    if(op==110){
        let usize length=switch(views::length(pool,store,roots,scratch,source,selected,fuel)){
            case .ok(v):{v}case .err(e):{return .err(failure(e));}
        };
        registers[dst]=switch(cells::pack(length,0)){case .ok(v):{v}case .err(_):{return .err(.Value);}};
        return .ok(0);
    }
    if(op==111){
        let u8 value=switch(views::read(pool,store,roots,scratch,source,selected,lo,fuel)){
            case .ok(v):{v}case .err(e):{return .err(failure(e));}
        };registers[dst]=value as i64;return .ok(0);
    }
    let Result<views::Ticket,views::Error> result=if(op==106){
        views::range(pool,store,roots,scratch,source,selected,base+dst,lo,end,fuel)
    }else if(op==107){views::alias(pool,store,roots,scratch,source,selected,base+dst,fuel)}
    else{views::move(pool,store,roots,scratch,source,selected,base+dst,fuel)};
    return switch(result){case .ok(_):{.ok(0)}case .err(e):{.err(failure(e))}};
}

// Move an initialized arm owner, or verify the empty slots and pay the
// same frame operation cost when the arm was not selected.
pub fn Result<usize,frames::Error> transfer_if_live(ref layouts::Plan plan,ref mut frames::State state,
    ref mut vec::Vec<bytes::Buffer> data,ref mut vec::Vec<bytes::Buffer> temp,
    frames::Address source,frames::Address destination,ref mut roots::State store,
    ref mut vec::Vec<bytes::Buffer> backing,ref mut vec::Vec<bytes::Buffer> scratch,
    ref mut vec::Vec<views::Pool> pools,ref mut usize fuel){
    if(source.frame!=destination.frame || source.slot==destination.slot){return .err(.State);}
    if(frames::buffer_initialized(plan,state,data,destination,store,backing,scratch)?){return .err(.State);}
    if(frames::buffer_initialized(plan,state,data,source,store,backing,scratch)?){
        return transfer(plan,state,data,temp,source,destination,store,backing,scratch,pools,fuel);
    }
    let usize count=vec::len<views::Pool>(pools);
    if(count>1){return .err(.State);}
    if(count==1){
        let ref views::Pool pool=vec::at<views::Pool>(pools,0);
        if(pool.closed){return .err(.State);}
        let usize selected=source.frame*16+source.slot;
        let usize target=destination.frame*16+destination.slot;
        var usize i=0;while(i<32){
            let views::Row row=pool.rows[i];
            if(row.live && (row.owner_binding==selected || row.owner_binding==target)){return .err(.Owner);}
            i+=1;
        }
    }
    let usize cost=switch(meter::operation_cost(8)){case .ok(v):{v}case .err(_):{return .err(.State);}};
    return switch(meter::pay(cost,fuel)){case .ok(_):{.ok(0)}case .err(_):{.err(.Fuel)}};
}

// Same-activation pinned exact Buffer MOVE88. Authenticate every native alias
// before asking frames to atomically rebind the continuously leased real root.
// Descriptor publication after success is infallible; no lease/fuel fabrication,
// root retirement, payload copy, generation change or rollback is involved.
pub fn Result<usize,frames::Error> transfer(ref layouts::Plan plan,ref mut frames::State state,
    ref mut vec::Vec<bytes::Buffer> data,ref mut vec::Vec<bytes::Buffer> temp,
    frames::Address source,frames::Address destination,ref mut roots::State store,
    ref mut vec::Vec<bytes::Buffer> backing,ref mut vec::Vec<bytes::Buffer> scratch,
    ref mut vec::Vec<views::Pool> pools,ref mut usize fuel){
    if(vec::len<views::Pool>(pools)==0){return frames::transfer(plan,state,data,temp,source,destination,false,store,backing,scratch,fuel);}
    if(vec::len<views::Pool>(pools)!=1 || source.frame!=destination.frame){return .err(.State);}
    let usize selected=source.frame*16+source.slot;let usize target=destination.frame*16+destination.slot;
    let ref mut views::Pool pool=vec::at_mut<views::Pool>(pools,0);
    var usize serial=0;var usize i=0;
    while(i<32){let views::Row row=pool.rows[i];if(row.live){
        // Even a stale destination alias must not acquire a fresh root by rename.
        if(row.owner_binding==target){return .err(.Owner);}
        if(row.owner_binding==selected){
            let views::Ticket checked=switch(views::lookup(pool,store,backing,scratch,row.binding)){
                case .ok(v):{v}case .err(e):{return .err(failure(e));}
            };
            if(row.binding/16!=source.frame){return .err(.State);}
            serial=row.serial;
        }
    }i+=1;}
    if(serial==0){return frames::transfer(plan,state,data,temp,source,destination,false,store,backing,scratch,fuel);}
    let frames::BufferKey key=frames::inspect_buffer_move(plan,state,data,temp,source,destination,store,backing,scratch)?;
    if(key.serial!=serial){return .err(.Owner);}
    let usize moved=frames::move_read_buffer(plan,state,data,temp,source,destination,store,backing,scratch,fuel)?;
    i=0;while(i<32){if(pool.rows[i].live && pool.rows[i].serial==serial){pool.rows[i].owner_binding=target;}i+=1;}
    return .ok(moved);
}
