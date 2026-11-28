module tests::m2::value_view_lookup;
import value_buffer_views as views;
import value_roots as roots;
import buffer_owners as owners;
import buffer_growth as growth;
import std::bytes as bytes;
import std::vec as vec;
// Frozen original 9256469 header, resolver and lookup for diagnostic parity.
fn views::Error root_error(roots::Error e){return switch(e){case .Fuel:{.Fuel}case .State:{.State}
    case .Binding:{.Binding}case .Serial:{.Stale}case .Owners:{.Capacity}
    case .Quota:{.Quota}case .Allocation:{.Allocation}case .Bounds:{.Bounds}};}

fn views::Row get(ref views::Pool pool,usize slot){assert(slot<32);return pool.rows[slot];}

fn Result<usize,views::Error> header(ref views::Pool pool){
    if(pool.closed){return .err(.State);}var usize i=0;
    while(i<32){let views::Row row=get(pool,i);
        if(row.live){
            if(row.generation==0 || row.binding>=512 || row.serial==0 || row.owner_binding>roots::input_binding() ||
                row.owner_slot>=16 || row.owner_generation==0){return .err(.State);}
            var usize j=0;while(j<i){let views::Row other=get(pool,j);if(other.live){
                if(other.binding==row.binding || (other.serial==row.serial &&
                    (other.owner_binding!=row.owner_binding || other.owner_slot!=row.owner_slot ||
                        other.owner_generation!=row.owner_generation))){return .err(.State);}
            }j+=1;}
        }else if(row.binding!=512 || row.serial!=0 || row.owner_binding!=512 ||
            row.owner_slot!=16 || row.owner_generation!=0 || row.start!=0 || row.length!=0){return .err(.State);}
        i+=1;
    }return .ok(0);
}

fn Result<views::Row,views::Error> resolve(ref views::Pool pool,ref roots::State store,ref vec::Vec<bytes::Buffer> data,
    ref vec::Vec<bytes::Buffer> scratch,views::Ticket ticket,usize selected){
    let usize checked=header(pool)?;
    if(ticket.slot>=32 || ticket.generation==0){return .err(.Stale);}
    let views::Row row=get(pool,ticket.slot);
    if(!row.live || row.generation!=ticket.generation){return .err(.Stale);}
    if(row.binding!=selected){return .err(.Binding);}
    let owners::Owner owner=switch(roots::describe(store,data,scratch,row.serial,row.owner_binding)){
        case .ok(v):{v}case .err(e):{return .err(root_error(e));}
    };
    if(!owner.reading || owner.generation!=row.owner_generation || row.start>owner.length ||
        row.length>owner.length-row.start){return .err(.State);}
    var bool matched=false;var usize i=0;while(i<16){let roots::Row actual=store.rows[i];
        if(actual.serial==row.serial && actual.binding==row.owner_binding &&
            actual.slot==row.owner_slot && actual.generation==row.owner_generation){matched=true;}i+=1;}
    if(!matched){return .err(.State);}return .ok(row);
}

fn Result<views::Ticket,views::Error> original(ref views::Pool pool,ref roots::State store,
    ref vec::Vec<bytes::Buffer> data,ref vec::Vec<bytes::Buffer> scratch,usize selected){
    let usize checked=header(pool)?;
    if(selected>=512){return .err(.Binding);}var usize i=0;
    while(i<32){let views::Row row=get(pool,i);if(row.live && row.binding==selected){
        let views::Ticket ticket=views::Ticket{.slot=i,.generation=row.generation};
        let views::Row authenticated=resolve(pool,store,data,scratch,ticket,selected)?;
        return .ok(ticket);
    }i+=1;}return .err(.Binding);
}
fn growth::Limits limits(){return growth::Limits{.object=4096,.instance=32768,.engine=32768};}
fn usize root_ok(Result<usize,roots::Error> r){return switch(r){case .ok(v):{v}case .err(_):{assert(false);0}};}
fn usize ok(Result<usize,views::Error> r){return switch(r){case .ok(v):{v}case .err(_):{assert(false);0}};}
fn views::Ticket ticket(Result<views::Ticket,views::Error> r){return switch(r){
    case .ok(v):{v}case .err(_):{assert(false);views::Ticket{.slot=32,.generation=0}}};}
fn u8 code(views::Error e){return switch(e){case .Fuel:{1}case .State:{2}case .Binding:{3}case .Stale:{4}
    case .Capacity:{5}case .Bounds:{6}case .Quota:{7}case .Allocation:{8}};}
fn void same(ref views::Pool p,ref roots::State s,ref vec::Vec<bytes::Buffer> data,
    ref vec::Vec<bytes::Buffer> scratch,usize selected){
    let Result<views::Ticket,views::Error> before=original(p,s,data,scratch,selected);
    let Result<views::Ticket,views::Error> after=views::lookup(p,s,data,scratch,selected);
    assert(switch(before){case .ok(a):{switch(after){case .ok(b):{a.slot==b.slot && a.generation==b.generation}case .err(_):{false}}}
        case .err(a):{switch(after){case .ok(_):{false}case .err(b):{code(a)==code(b)}}}});
}
// Baseline 209267c batch: retain complete staged header validation. Standalone
// lookup is independently checked against the frozen header/resolver above.
fn Result<usize,views::Error> original_aliases(ref mut views::Pool pool,ref roots::State store,
    ref vec::Vec<bytes::Buffer> data,ref vec::Vec<bytes::Buffer> scratch,
    ref usize[] sources,ref usize[] destinations,ref mut usize fuel){
    if(sources.len!=destinations.len){return .err(.Binding);}
    if(sources.len>8){return .err(.Capacity);}
    let usize charge=views::range_cost()*sources.len;let usize available=*fuel;
    if(available<charge){return .err(.Fuel);};*fuel=available-charge;
    let usize checked=header(pool)?;if(sources.len==0){return .ok(0);}
    var views::Pool staged=*pool;var usize i=0;
    while(i<sources.len){let views::Ticket source=views::lookup(pool,store,data,scratch,sources[i])?;
        let views::Row row=get(pool,source.slot);let usize staged_checked=header(ref staged)?;
        if(destinations[i]>=512){return .err(.Binding);}var usize j=0;
        while(j<32){if(staged.rows[j].live && staged.rows[j].binding==destinations[i]){return .err(.Binding);}j+=1;}
        var usize slot=0;while(slot<32){if(!staged.rows[slot].live && staged.rows[slot].generation!=0){break;}slot+=1;}
        if(slot==32){return .err(.Capacity);}let usize generation=staged.rows[slot].generation;
        staged.rows[slot]=views::Row{.generation=generation,.live=true,.binding=destinations[i],.serial=row.serial,
            .owner_binding=row.owner_binding,.owner_slot=row.owner_slot,.owner_generation=row.owner_generation,
            .start=row.start,.length=row.length};i+=1;
    }
    *pool=staged;return .ok(sources.len);
}
fn void same_pool(ref views::Pool a,ref views::Pool b){
    assert(a.closed==b.closed);var usize i=0;while(i<32){let views::Row x=a.rows[i];let views::Row y=b.rows[i];
        assert(x.generation==y.generation && x.live==y.live && x.binding==y.binding && x.serial==y.serial &&
            x.owner_binding==y.owner_binding && x.owner_slot==y.owner_slot && x.owner_generation==y.owner_generation &&
            x.start==y.start && x.length==y.length);i+=1;}
}
fn void alias_same(ref views::Pool p,ref roots::State s,ref vec::Vec<bytes::Buffer> data,
    ref vec::Vec<bytes::Buffer> scratch,ref usize[] sources,ref usize[] destinations,usize fuel){
    var views::Pool before=*p;var views::Pool after=*p;var usize old_fuel=fuel;var usize new_fuel=fuel;
    let Result<usize,views::Error> old=original_aliases(ref mut before,s,data,scratch,sources,destinations,ref mut old_fuel);
    let Result<usize,views::Error> got=views::aliases(ref mut after,s,data,scratch,sources,destinations,ref mut new_fuel);
    assert(old_fuel==new_fuel);
    assert(switch(old){case .ok(a):{switch(got){case .ok(b):{a==b}case .err(_):{false}}}
        case .err(a):{switch(got){case .ok(_):{false}case .err(b):{code(a)==code(b)}}}});
    same_pool(ref before,ref after);if(!got.is_ok){same_pool(ref after,p);}
}
fn void alias_queries(ref views::Pool p,ref roots::State s,ref vec::Vec<bytes::Buffer> data,ref vec::Vec<bytes::Buffer> scratch){
    var usize[8] from=[16;8];var usize[8] to=[128,129,130,131,132,133,134,135];let usize[4] sizes=[0,1,2,8];var usize i=0;
    while(i<4){let usize n=sizes[i];alias_same(p,s,data,scratch,ref from[..n],ref to[..n],512*n);i+=1;}
    alias_same(p,s,data,scratch,ref from,ref to,4095);
    alias_same(p,s,data,scratch,ref from[..1],ref to[..0],0);
    let usize[9] too_many=[16;9];let usize[9] destinations=[128;9];alias_same(p,s,data,scratch,ref too_many,ref destinations,0);
    from[7]=128;alias_same(p,s,data,scratch,ref from,ref to,4096);from[7]=16;
    to[7]=128;alias_same(p,s,data,scratch,ref from,ref to,4096);
    to[7]=512;alias_same(p,s,data,scratch,ref from,ref to,4096);
}
fn void queries(ref views::Pool p,ref roots::State s,ref vec::Vec<bytes::Buffer> data,ref vec::Vec<bytes::Buffer> scratch){
    same(p,s,data,scratch,16);same(p,s,data,scratch,23);same(p,s,data,scratch,47);
    same(p,s,data,scratch,511);same(p,s,data,scratch,512);same(p,s,data,scratch,18446744073709551615);
    alias_queries(p,s,data,scratch);
}
fn views::Pool pool_fault(ref views::Pool clean,usize i,usize mode){
    var views::Pool p=*clean;
    if(mode==0){p.closed=true;}
    else if(mode==1){p.rows[i].generation=0;}
    else if(mode==2){p.rows[i].binding=512;}
    else if(mode==3){p.rows[i].serial=0;}
    else if(mode==4){p.rows[i].owner_binding=512;}
    else if(mode==5){p.rows[i].owner_slot=16;}
    else if(mode==6){p.rows[i].owner_generation=0;}
    else if(mode==7){p.rows[i].start=18446744073709551615;}
    else if(mode==8){p.rows[i].length=18446744073709551615;}
    else if(mode==9){p.rows[i].binding=clean.rows[0].binding;}
    else if(mode==10){p.rows[i].owner_binding=17;}
    else if(mode==11){p.rows[i].owner_slot=15;}
    else if(mode==12){p.rows[i].owner_generation=2;}
    else if(mode==13){let bool live=p.rows[i].live;p.rows[i].live=!live;}
    else if(mode==14){p.rows[i].generation=18446744073709551615;}
    else{p.rows[i].serial=18446744073709551615;}
    return p;
}
fn void corrupt(ref views::Pool clean,ref roots::State s,ref vec::Vec<bytes::Buffer> data,
    ref vec::Vec<bytes::Buffer> scratch,usize i,usize mode){
    let views::Pool p=pool_fault(clean,i,mode);queries(ref p,s,data,scratch);
}
fn void root_faults(ref views::Pool p,ref roots::State clean,
    ref vec::Vec<bytes::Buffer> data,ref vec::Vec<bytes::Buffer> scratch){
    var roots::State s=*clean;s.table.slots[0].reading=false;queries(p,ref s,data,scratch);
    s=*clean;s.rows[0].generation+=1;queries(p,ref s,data,scratch);
    s=*clean;s.table.slots[0].length=0;queries(p,ref s,data,scratch);
    s=*clean;s.closed=true;queries(p,ref s,data,scratch);
    s=*clean;s.ledger.used+=1;queries(p,ref s,data,scratch);
}
@test fn void original_lookup_matches_all_pool_sizes_metadata_faults_and_error_priorities(){
    var vec::Vec<bytes::Buffer> data=vec::empty<bytes::Buffer>();var vec::Vec<bytes::Buffer> scratch=vec::empty<bytes::Buffer>();
    var usize fuel=1000000;var roots::State s=switch(roots::open(ref mut data,ref mut scratch,limits(),ref mut fuel)){
        case .ok(v):{v}case .err(_):{assert(false);original_lookup_matches_all_pool_sizes_metadata_faults_and_error_priorities();return;}};
    let usize serial=root_ok(roots::insert(ref mut s,ref mut data,ref mut scratch,16,b"abc",limits(),ref mut fuel));
    var views::Pool p=switch(views::open(ref mut s,ref data,ref scratch,limits(),ref mut fuel)){
        case .ok(v):{v}case .err(_):{assert(false);original_lookup_matches_all_pool_sizes_metadata_faults_and_error_priorities();return;}};
    var usize count=0;var views::Ticket first=views::Ticket{.slot=32,.generation=0};
    while(count<=32){queries(ref p,ref s,ref data,ref scratch);var usize i=0;
        while(i<count){same(ref p,ref s,ref data,ref scratch,16+i);i+=1;}
        if(count==0 || count==1 || count==8 || count==32){i=0;while(i<32){var usize mode=0;
            while(mode<16){corrupt(ref p,ref s,ref data,ref scratch,i,mode);mode+=1;}i+=1;}root_faults(ref p,ref s,ref data,ref scratch);}
        if(count==32){break;}
        if(count==0){first=ticket(views::begin(ref mut p,ref mut s,ref data,ref scratch,serial,16,16,0,3,ref mut fuel));}
        else{let views::Ticket added=ticket(views::alias(ref mut p,ref mut s,ref data,ref scratch,first,16,16+count,ref mut fuel));}
        count+=1;
    }
    let usize closed=ok(views::shutdown(ref mut p,ref mut s,ref data,ref scratch));
    assert(root_ok(roots::drain(ref mut s,ref mut data,ref mut scratch))==0);
}
// Frozen 595fefb handoff/move. Keep all three complete resolver calls as an
// independent oracle; do not route this through the optimized public move.
fn Result<usize,views::Error> original_pay(ref mut usize fuel){
    let usize charge=views::move_cost();let usize available=*fuel;if(available<charge){return .err(.Fuel);};
    *fuel=available-charge;return .ok(charge);
}
fn Result<views::Ticket,views::Error> original_move(ref mut views::Pool p,ref roots::State s,
    ref vec::Vec<bytes::Buffer> data,ref vec::Vec<bytes::Buffer> scratch,views::Ticket source,
    usize selected,usize destination,ref mut usize fuel){
    let usize paid=original_pay(fuel)?;let views::Row row=resolve(p,s,data,scratch,source,selected)?;
    if(destination>=512){return .err(.Binding);}var usize i=0;
    while(i<32){if(i!=source.slot && p.rows[i].live && p.rows[i].binding==destination){return .err(.Binding);}i+=1;}
    var views::Row moved=row;moved.binding=destination;p.rows[source.slot]=moved;return .ok(source);
}
fn Result<views::Ticket,views::Error> original_handoff(ref mut views::Pool p,ref roots::State s,
    ref vec::Vec<bytes::Buffer> data,ref vec::Vec<bytes::Buffer> scratch,views::Ticket source,
    usize selected,usize destination,views::Ticket origin,usize origin_binding,ref mut usize fuel){
    let usize paid=original_pay(fuel)?;let views::Row row=resolve(p,s,data,scratch,source,selected)?;
    let views::Row caller=resolve(p,s,data,scratch,origin,origin_binding)?;
    if(row.serial!=caller.serial || row.owner_binding!=caller.owner_binding ||
        row.owner_slot!=caller.owner_slot || row.owner_generation!=caller.owner_generation){return .err(.Binding);}
    if(row.start<caller.start){return .err(.Bounds);}let usize offset=row.start-caller.start;
    if(offset>caller.length || row.length>caller.length-offset){return .err(.Bounds);}
    if(destination==selected){return .err(.Binding);}var usize prepaid=views::move_cost();
    return original_move(p,s,data,scratch,source,selected,destination,ref mut prepaid);
}
fn void handoff_same(ref views::Pool p,ref roots::State s,ref vec::Vec<bytes::Buffer> data,
    ref vec::Vec<bytes::Buffer> scratch,views::Ticket source,usize selected,usize destination,
    views::Ticket origin,usize origin_binding,usize fuel){
    var views::Pool before=*p;var views::Pool after=*p;var roots::State after_store=*s;
    var usize old_fuel=fuel;var usize new_fuel=fuel;
    let Result<views::Ticket,views::Error> old=original_handoff(ref mut before,s,data,scratch,source,selected,
        destination,origin,origin_binding,ref mut old_fuel);
    let Result<views::Ticket,views::Error> got=views::handoff(ref mut after,ref mut after_store,data,scratch,
        source,selected,destination,origin,origin_binding,ref mut new_fuel);
    assert(old_fuel==new_fuel);
    assert(switch(old){case .ok(a):{switch(got){case .ok(b):{a.slot==b.slot && a.generation==b.generation}case .err(_):{false}}}
        case .err(a):{switch(got){case .ok(_):{false}case .err(b):{code(a)==code(b)}}}});
    same_pool(ref before,ref after);if(!got.is_ok){same_pool(ref after,p);}
    assert(after_store.next==s.next && after_store.external==s.external && after_store.closed==s.closed);
    assert(after_store.ledger.used==s.ledger.used && after_store.ledger.peak==s.ledger.peak &&
        after_store.ledger.engine_used==s.ledger.engine_used && after_store.ledger.engine_peak==s.ledger.engine_peak);
    var usize i=0;while(i<16){let roots::Row a=after_store.rows[i];let roots::Row b=s.rows[i];
        let owners::Owner x=after_store.table.slots[i];let owners::Owner y=s.table.slots[i];
        assert(a.serial==b.serial && a.binding==b.binding && a.slot==b.slot && a.generation==b.generation);
        assert(x.generation==y.generation && x.live==y.live && x.reading==y.reading &&
            x.length==y.length && x.capacity==y.capacity);i+=1;}
}
fn usize handoff_queries(ref views::Pool p,ref roots::State s,ref vec::Vec<bytes::Buffer> data,
    ref vec::Vec<bytes::Buffer> scratch,usize count){
    let usize last=if(count==0){0}else{count-1};
    let views::Ticket source=views::Ticket{.slot=last,.generation=1};
    let views::Ticket origin=views::Ticket{.slot=0,.generation=1};var usize mode=0;
    while(mode<11){var views::Ticket from=source;var views::Ticket caller=origin;
        var usize selected=16+last;var usize owner=16;var usize destination=128;var usize fuel=256;
        if(mode==1){fuel=257;}else if(mode==2){destination=selected;}else if(mode==3){destination=16;}
        else if(mode==4){destination=512;}else if(mode==5){from.slot=32;}
        else if(mode==6){caller.generation=0;}else if(mode==7){selected=511;}
        else if(mode==8){owner=511;}else if(mode==9){fuel=255;}else if(mode==10){fuel=0;}
        handoff_same(p,s,data,scratch,from,selected,destination,caller,owner,fuel);mode+=1;
    }return mode;
}
@test fn void handoff_matches_original_for_all_pool_sizes_faults_and_error_priorities(){
    var vec::Vec<bytes::Buffer> data=vec::empty<bytes::Buffer>();var vec::Vec<bytes::Buffer> scratch=vec::empty<bytes::Buffer>();
    var usize fuel=1000000;var roots::State s=switch(roots::open(ref mut data,ref mut scratch,limits(),ref mut fuel)){
        case .ok(v):{v}case .err(_):{assert(false);handoff_matches_original_for_all_pool_sizes_faults_and_error_priorities();return;}};
    let usize serial=root_ok(roots::insert(ref mut s,ref mut data,ref mut scratch,16,b"abc",limits(),ref mut fuel));
    var views::Pool p=switch(views::open(ref mut s,ref data,ref scratch,limits(),ref mut fuel)){
        case .ok(v):{v}case .err(_):{assert(false);handoff_matches_original_for_all_pool_sizes_faults_and_error_priorities();return;}};
    var usize count=0;var usize comparisons=0;var views::Ticket first=views::Ticket{.slot=32,.generation=0};
    while(count<=32){comparisons+=handoff_queries(ref p,ref s,ref data,ref scratch,count);
        if(count==0 || count==1 || count==8 || count==32){var usize i=0;while(i<32){var usize mode=0;
            while(mode<16){let views::Pool bad=pool_fault(ref p,i,mode);
                comparisons+=handoff_queries(ref bad,ref s,ref data,ref scratch,count);mode+=1;}i+=1;}
            var usize mode=0;while(mode<5){var roots::State bad=s;
                if(mode==0){bad.table.slots[0].reading=false;}else if(mode==1){bad.rows[0].generation+=1;}
                else if(mode==2){bad.table.slots[0].length=0;}else if(mode==3){bad.closed=true;}else{bad.ledger.used+=1;}
                comparisons+=handoff_queries(ref p,ref bad,ref data,ref scratch,count);mode+=1;}
        }
        if(count==32){break;}
        if(count==0){first=ticket(views::begin(ref mut p,ref mut s,ref data,ref scratch,serial,16,16,0,3,ref mut fuel));}
        else{let views::Ticket added=ticket(views::alias(ref mut p,ref mut s,ref data,ref scratch,first,16,16+count,ref mut fuel));}
        count+=1;
    }
    assert(comparisons==23111 && bytes::equal(bytes::view(vec::at<bytes::Buffer>(ref data,0)),b"abc"));
    assert(vec::len<bytes::Buffer>(ref scratch)==0 && s.table.slots[0].reading);
    let usize closed=ok(views::shutdown(ref mut p,ref mut s,ref data,ref scratch));
    assert(root_ok(roots::drain(ref mut s,ref mut data,ref mut scratch))==0 && s.ledger.used==0);
}
// Baseline 79e86d0 close/shutdown, using the independent frozen header/resolver.
// Keep retirement and last-sibling release separate from the production helper.
fn Result<usize,views::Error> original_close(ref mut views::Pool p,ref mut roots::State s,
    ref vec::Vec<bytes::Buffer> data,ref vec::Vec<bytes::Buffer> scratch,views::Ticket source,usize selected){
    let views::Row row=resolve(p,s,data,scratch,source,selected)?;var usize siblings=0;var usize i=0;
    while(i<32){if(i!=source.slot && p.rows[i].live && p.rows[i].serial==row.serial){siblings+=1;}i+=1;}
    if(siblings==0){switch(roots::end_read(s,data,scratch,row.serial,row.owner_binding,
        owners::Token{.slot=row.owner_slot,.generation=row.owner_generation})){
        case .ok(_):{}case .err(e):{return .err(root_error(e));}
    };}
    p.rows[source.slot]=views::Row{.generation=if(row.generation==18446744073709551615){0}else{row.generation+1},
        .live=false,.binding=512,.serial=0,.owner_binding=512,.owner_slot=16,.owner_generation=0,.start=0,.length=0};
    return .ok(siblings);
}
fn Result<usize,views::Error> original_shutdown(ref mut views::Pool p,ref mut roots::State s,
    ref vec::Vec<bytes::Buffer> data,ref vec::Vec<bytes::Buffer> scratch){
    if(p.closed){return .ok(0);}let usize checked=header(p)?;var usize i=0;
    while(i<32){let views::Row row=p.rows[i];if(row.live){
        let usize closed=original_close(p,s,data,scratch,views::Ticket{.slot=i,.generation=row.generation},row.binding)?;
    }i+=1;}
    switch(roots::release_metadata(s,data,scratch,views::metadata_charge())){
        case .ok(_):{}case .err(e):{return .err(root_error(e));}
    };
    p.closed=true;return .ok(0);
}
fn void same_ledger(ref growth::Ledger a,ref growth::Ledger b){
    assert(a.used==b.used && a.engine_used==b.engine_used && a.peak==b.peak && a.engine_peak==b.engine_peak &&
        a.pending==b.pending && a.old_capacity==b.old_capacity && a.new_capacity==b.new_capacity &&
        a.before_used==b.before_used && a.before_engine_used==b.before_engine_used);
}
fn void same_table(ref owners::Table a,ref owners::Table b){
    var usize i=0;while(i<16){let owners::Owner x=a.slots[i];let owners::Owner y=b.slots[i];
        assert(x.generation==y.generation && x.live==y.live && x.reading==y.reading &&
            x.length==y.length && x.capacity==y.capacity);i+=1;}
}
fn void same_store(ref roots::State a,ref roots::State b){
    assert(a.next==b.next && a.external==b.external && a.closed==b.closed);
    same_ledger(ref a.ledger,ref b.ledger);same_table(ref a.table,ref b.table);
    assert(a.closing.active==b.closing.active && a.closing.source.slot==b.closing.source.slot &&
        a.closing.source.generation==b.closing.source.generation && a.closing.capacity==b.closing.capacity &&
        a.closing.charge==b.closing.charge);
    same_ledger(ref a.closing.before,ref b.closing.before);same_table(ref a.closing.after,ref b.closing.after);
    var usize i=0;while(i<16){let roots::Row x=a.rows[i];let roots::Row y=b.rows[i];
        assert(x.serial==y.serial && x.binding==y.binding && x.slot==y.slot && x.generation==y.generation);i+=1;}
}
fn void shutdown_same(ref views::Pool p,ref roots::State s,ref vec::Vec<bytes::Buffer> data,
    ref vec::Vec<bytes::Buffer> scratch){
    // Controlled metadata-only oracle branches share immutable backing. Neither
    // branch owns/extracts a Buffer, and only the original fixture is drained.
    var views::Pool before=*p;var views::Pool after=*p;var roots::State old_store=*s;var roots::State new_store=*s;
    let usize data_capacity=vec::capacity<bytes::Buffer>(data);let usize scratch_capacity=vec::capacity<bytes::Buffer>(scratch);
    let Result<usize,views::Error> old=original_shutdown(ref mut before,ref mut old_store,data,scratch);
    let Result<usize,views::Error> got=views::shutdown(ref mut after,ref mut new_store,data,scratch);
    assert(switch(old){case .ok(a):{switch(got){case .ok(b):{a==b}case .err(_):{false}}}
        case .err(a):{switch(got){case .ok(_):{false}case .err(b):{code(a)==code(b)}}}});
    // Failure may have closed earlier rows: compare exact partial progress.
    same_pool(ref before,ref after);same_store(ref old_store,ref new_store);
    if(got.is_ok){let views::Pool closed=after;let roots::State released=new_store;
        assert(ok(views::shutdown(ref mut after,ref mut new_store,data,scratch))==0);
        same_pool(ref after,ref closed);same_store(ref new_store,ref released);
    }
    assert(vec::len<bytes::Buffer>(data)==16 && vec::len<bytes::Buffer>(scratch)==0);
    assert(vec::capacity<bytes::Buffer>(data)==data_capacity && vec::capacity<bytes::Buffer>(scratch)==scratch_capacity);
    var usize i=0;while(i<16){let ref bytes::Buffer root=vec::at<bytes::Buffer>(data,i);
        assert(bytes::len(root)==3 && bytes::capacity(root)==64 && bytes::equal(bytes::view(root),b"abc"));i+=1;}
}
@test fn void shutdown_matches_original_for_all_pool_sizes_faults_partial_progress_and_retirement(){
    var vec::Vec<bytes::Buffer> data=vec::empty<bytes::Buffer>();var vec::Vec<bytes::Buffer> scratch=vec::empty<bytes::Buffer>();
    var usize fuel=1000000;var roots::State s=switch(roots::open(ref mut data,ref mut scratch,limits(),ref mut fuel)){
        case .ok(v):{v}case .err(_):{assert(false);shutdown_matches_original_for_all_pool_sizes_faults_partial_progress_and_retirement();return;}};
    var usize[16] serials=[0;16];var usize i=0;while(i<16){
        serials[i]=root_ok(roots::insert(ref mut s,ref mut data,ref mut scratch,i,b"abc",limits(),ref mut fuel));i+=1;}
    var views::Pool p=switch(views::open(ref mut s,ref data,ref scratch,limits(),ref mut fuel)){
        case .ok(v):{v}case .err(_):{assert(false);shutdown_matches_original_for_all_pool_sizes_faults_partial_progress_and_retirement();return;}};
    var usize count=0;var usize comparisons=0;
    while(count<=32){shutdown_same(ref p,ref s,ref data,ref scratch);comparisons+=1;
        if(count==0 || count==1 || count==8 || count==32){i=0;while(i<32){var usize mode=0;
            while(mode<16){let views::Pool bad=pool_fault(ref p,i,mode);
                shutdown_same(ref bad,ref s,ref data,ref scratch);comparisons+=1;mode+=1;}i+=1;}
            var usize mode=0;while(mode<5){var roots::State bad=s;
                if(mode==0){bad.table.slots[15].reading=false;}else if(mode==1){bad.rows[15].generation+=1;}
                else if(mode==2){bad.table.slots[15].length=0;}else if(mode==3){bad.closed=true;}else{bad.ledger.used+=1;}
                shutdown_same(ref p,ref bad,ref data,ref scratch);comparisons+=1;mode+=1;}
        }
        if(count==32){break;}let usize owner=count%16;
        let views::Ticket added=ticket(views::begin(ref mut p,ref mut s,ref data,ref scratch,serials[owner],owner,32+count,0,3,ref mut fuel));
        count+=1;
    }
    assert(comparisons==2101);
    // A late bad window retains exactly the failing row and its physical lease.
    var views::Pool bad=p;var roots::State partial=s;bad.rows[31].start=18446744073709551615;
    let usize last_binding=bad.rows[31].binding;
    let usize first_binding=bad.rows[0].binding;
    bad.rows[31].binding=first_binding;
    var views::Shutdown closing=views::begin_shutdown(ref bad);
    i=0;while(i<31){
        assert(switch(views::advance_shutdown(ref mut closing,ref mut bad,ref mut partial,ref data,ref scratch)){
            case .ok(done):{!done}case .err(_):{false}
        });
        assert(closing.checked==i+1 && closing.next==0 && bad.rows[i].live);
        i+=1;
    }
    assert(!views::advance_shutdown(ref mut closing,ref mut bad,ref mut partial,ref data,ref scratch).is_ok);
    assert(closing.checked==31 && closing.next==0 && views::snapshot(ref bad).live==32);
    assert(closing.last_aliases==2147450880 && partial.external==views::metadata_charge());
    i=0;while(i<16){assert(partial.table.slots[i].reading);i+=1;}
    bad.rows[31].binding=last_binding;
    assert(views::advance_shutdown(ref mut closing,ref mut bad,ref mut partial,ref data,ref scratch).is_ok);
    assert(closing.checked==32 && closing.next==0 && closing.last_aliases==4294901760);
    let usize root_generation=partial.rows[15].generation;
    partial.rows[15].generation=root_generation+1;
    i=0;while(i<15){
        assert(switch(views::advance_shutdown(ref mut closing,ref mut bad,ref mut partial,ref data,ref scratch)){
            case .ok(done):{!done}case .err(_):{false}
        });
        assert(closing.roots.checked==i+1 && closing.next==0);
        i+=1;
    }
    assert(!views::advance_shutdown(ref mut closing,ref mut bad,ref mut partial,ref data,ref scratch).is_ok);
    assert(closing.roots.checked==15 && closing.next==0 && views::snapshot(ref bad).live==32);
    i=0;while(i<16){assert(partial.table.slots[i].reading);i+=1;}
    partial.rows[15].generation=root_generation;
    assert(views::advance_shutdown(ref mut closing,ref mut bad,ref mut partial,ref data,ref scratch).is_ok);
    assert(closing.roots.checked==16 && closing.next==0);
    i=0;while(i<31){
        assert(switch(views::advance_shutdown(ref mut closing,ref mut bad,ref mut partial,ref data,ref scratch)){
            case .ok(done):{!done}case .err(_):{false}
        });
        assert(closing.next==i+1 && views::snapshot(ref bad).live==31-i && partial.external==views::metadata_charge());
        assert(!bad.rows[i].live && bad.rows[i+1].live && partial.table.slots[i%16].reading==(i<16));
        i+=1;
    }
    let Result<bool,views::Error> failed=views::advance_shutdown(ref mut closing,ref mut bad,ref mut partial,ref data,ref scratch);
    assert(switch(failed){case .ok(_):{false}case .err(e):{code(e)==2}});
    assert(closing.next==31 && views::snapshot(ref bad).live==1 && !bad.closed && partial.external==views::metadata_charge());
    i=0;while(i<16){assert(partial.table.slots[i].reading==(i==15));i+=1;}
    bad.rows[31].start=0;
    assert(switch(views::advance_shutdown(ref mut closing,ref mut bad,ref mut partial,ref data,ref scratch)){
        case .ok(done):{!done}case .err(_):{false}
    });
    assert(closing.next==32 && !partial.table.slots[15].reading && partial.external==views::metadata_charge());
    assert(switch(views::advance_shutdown(ref mut closing,ref mut bad,ref mut partial,ref data,ref scratch)){
        case .ok(done):{done}case .err(_):{false}
    });
    assert(bad.closed && partial.external==0 && closing.roots.pending_extents==0);

    // Leave the last root without a view so its backing still needs a check.
    let views::Ticket early=views::Ticket{.slot=15,.generation=p.rows[15].generation};
    let views::Ticket late=views::Ticket{.slot=31,.generation=p.rows[31].generation};
    assert(ok(views::close(ref mut p,ref mut s,ref data,ref scratch,early,47))==1);
    assert(ok(views::close(ref mut p,ref mut s,ref data,ref scratch,late,63))==0);
    closing=views::begin_shutdown(ref p);
    while(!switch(views::advance_shutdown(ref mut closing,ref mut p,ref mut s,ref data,ref scratch)){
        case .ok(done):{done}case .err(_):{assert(false);true}
    }){}
    assert(closing.roots.pending_extents==32768 && s.external==0);
    let usize charged=s.ledger.used;
    let usize length=s.table.slots[15].length;
    s.table.slots[15].length=0;
    var roots::Drain drain=switch(roots::resume_drain(ref closing.roots,ref s,ref data,ref scratch)){
        case .ok(v):{v}case .err(_):{assert(false);return;}
    };
    assert(!roots::advance_drain(ref mut drain,ref mut s,ref mut data,ref mut scratch).is_ok);
    assert(drain.pending_extents==32768 && vec::len<bytes::Buffer>(ref data)==16 && s.ledger.used==charged);
    s.table.slots[15].length=length;
    assert(switch(roots::advance_drain(ref mut drain,ref mut s,ref mut data,ref mut scratch)){
        case .ok(done):{!done}case .err(_):{false}
    });
    assert(drain.pending_extents==0 && vec::len<bytes::Buffer>(ref data)==16 && s.ledger.used==charged);
    while(!switch(roots::advance_drain(ref mut drain,ref mut s,ref mut data,ref mut scratch)){
        case .ok(done):{done}case .err(_):{assert(false);true}
    }){}
    assert(s.closed && s.ledger.used==0 && vec::len<bytes::Buffer>(ref data)==0);
}
@test fn void full_pool_lookup_then_read_keeps_exact_fuel_and_last_alias_cleanup(){
    var vec::Vec<bytes::Buffer> data=vec::empty<bytes::Buffer>();var vec::Vec<bytes::Buffer> scratch=vec::empty<bytes::Buffer>();
    var usize fuel=1000000;var roots::State s=switch(roots::open(ref mut data,ref mut scratch,limits(),ref mut fuel)){
        case .ok(v):{v}case .err(_):{assert(false);full_pool_lookup_then_read_keeps_exact_fuel_and_last_alias_cleanup();return;}};
    let usize serial=root_ok(roots::insert(ref mut s,ref mut data,ref mut scratch,16,b"abc",limits(),ref mut fuel));
    var views::Pool p=switch(views::open(ref mut s,ref data,ref scratch,limits(),ref mut fuel)){
        case .ok(v):{v}case .err(_):{assert(false);full_pool_lookup_then_read_keeps_exact_fuel_and_last_alias_cleanup();return;}};
    let views::Ticket first=ticket(views::begin(ref mut p,ref mut s,ref data,ref scratch,serial,16,16,0,3,ref mut fuel));
    var usize i=1;while(i<32){let views::Ticket added=ticket(views::alias(ref mut p,ref mut s,ref data,ref scratch,first,16,16+i,ref mut fuel));i+=1;}
    fuel=4096*views::read_cost();i=0;while(i<4096){
        let views::Ticket selected=ticket(views::lookup(ref p,ref s,ref data,ref scratch,47));
        assert(switch(views::read(ref p,ref s,ref data,ref scratch,selected,47,1,ref mut fuel)){
            case .ok(v):{v==98}case .err(_):{false}});i+=1;
    }assert(fuel==0 && s.table.slots[0].reading);
    let usize closed=ok(views::shutdown(ref mut p,ref mut s,ref data,ref scratch));
    assert(fuel==0 && !s.table.slots[0].reading);
    assert(root_ok(roots::drain(ref mut s,ref mut data,ref mut scratch))==0 && s.ledger.used==0);
}

// Empty alias admission authenticates the whole header without resolving a
// root. Compare arbitrary metadata, including states not produced by the VM,
// against the frozen pairwise oracle rather than assuming slot/serial identity.
fn void same_header(ref views::Pool pool,ref roots::State store,
    ref vec::Vec<bytes::Buffer> data,ref vec::Vec<bytes::Buffer> scratch){
    var views::Pool checked=*pool;let usize[1] empty=[0;1];var usize fuel=0;
    let Result<usize,views::Error> before=header(pool);
    let Result<usize,views::Error> after=views::aliases(ref mut checked,store,data,scratch,
        ref empty[..0],ref empty[..0],ref mut fuel);
    assert(switch(before){case .ok(a):{switch(after){case .ok(b):{a==b}case .err(_):{false}}}
        case .err(a):{switch(after){case .ok(_):{false}case .err(b):{code(a)==code(b)}}}});
    assert(fuel==0);same_pool(ref checked,pool);
}
@test fn void indexed_header_matches_pairwise_oracle_for_collisions_high_serials_and_binding_bits(){
    var vec::Vec<bytes::Buffer> data=vec::empty<bytes::Buffer>();var vec::Vec<bytes::Buffer> scratch=vec::empty<bytes::Buffer>();
    var usize fuel=roots::setup_cost();var roots::State store=switch(roots::open(ref mut data,ref mut scratch,limits(),ref mut fuel)){
        case .ok(v):{v}case .err(_):{assert(false);indexed_header_matches_pairwise_oracle_for_collisions_high_serials_and_binding_bits();return;}};
    var usize pattern=0;var usize comparisons=0;
    while(pattern<5){
        var views::Pool pool=views::Pool{.closed=false,.rows=[views::Row{.generation=1,.live=false,
            .binding=512,.serial=0,.owner_binding=512,.owner_slot=16,.owner_generation=0,.start=0,.length=0};32]};
        var usize count=0;
        while(count<=32){same_header(ref pool,ref store,ref data,ref scratch);comparisons+=1;
            if(count==32){break;}let usize i=count;let usize owner=if(pattern==0){0}else{i%16};
            let usize serial=if(pattern==0){1}else if(pattern==1){i+1}else if(pattern==2){63+64*i}
                else if(pattern==3){18446744073709551615-64*i}else{63+64*owner};
            pool.rows[i]=views::Row{.generation=1,.live=true,.binding=16*i+if(i%2==0){0}else{15},
                .serial=serial,.owner_binding=owner,.owner_slot=owner,.owner_generation=1,.start=0,.length=0};count+=1;
        }
        var usize i=0;while(i<32){var usize mode=0;while(mode<16){
            let views::Pool bad=pool_fault(ref pool,i,mode);same_header(ref bad,ref store,ref data,ref scratch);
            comparisons+=1;mode+=1;}i+=1;}
        // A later colliding key must still find its original representative;
        // neither binding bits nor a hash match prove alias coherence.
        i=1;while(i<32){var views::Pool bad=pool;bad.rows[i].serial=pool.rows[0].serial;
            bad.rows[i].owner_generation=2;same_header(ref bad,ref store,ref data,ref scratch);comparisons+=1;i+=1;}
        pattern+=1;
    }
    assert(comparisons==2880 && fuel==0);
    assert(root_ok(roots::drain(ref mut store,ref mut data,ref mut scratch))==0);
}
