module tests::m2::value_buffer_view_lowering;
import value_buffer_call_work as work;
import value_buffer_source as buffers;
import value_source_context as context;
import value_source_bindings as bindings;
import metadata_budget as budget;
import lexer as lexer;
import value_source as source;
import value_buffer_copy_source as copies;
import value_source_loops as looping;
import std::vec as vec;
import value_view_source_work as view_work;
import value_view_source as views;
import value_ir as values;
import value_properties as properties;
import value_intern_work as interning;
import value_properties_work as checking;
import value_source_functions as functions;
import functions as signatures;
import ir as ir;
import verifier as verifier;
import vm as vm;
import buffer_growth as growth;
import errors as errors;
import std::bytes as bytes;
fn values::Program empty(){return values::Program{.body=ir::empty(),.catalog=properties::empty(),.types=[0;16],.functions=[0;16],.parameters=[0;128],.results=[0;16]};}
fn void same_body(ref ir::Program a,ref ir::Program b){
    {var usize i=0;while(i<2048){assert(a.code[i]==b.code[i]);i+=1;}}
    {var usize i=0;while(i<128){assert(a.constants[i]==b.constants[i]);i+=1;}}
    {var usize i=0;while(i<256){assert(a.offsets[i]==b.offsets[i]);i+=1;}}
    assert(a.count==b.count);
    assert(a.registers==b.registers);
    assert(a.constant_count==b.constant_count);
    {var usize i=0;while(i<16){assert(a.starts[i]==b.starts[i]);i+=1;}}
    {var usize i=0;while(i<16){assert(a.ends[i]==b.ends[i]);i+=1;}}
    {var usize i=0;while(i<16){assert(a.register_starts[i]==b.register_starts[i]);i+=1;}}
    {var usize i=0;while(i<16){assert(a.register_ends[i]==b.register_ends[i]);i+=1;}}
    {var usize i=0;while(i<16){assert(a.arities[i]==b.arities[i]);i+=1;}}
    {var usize i=0;while(i<256){assert(a.call_args[i]==b.call_args[i]);i+=1;}}
    {var usize i=0;while(i<32){assert(a.call_arities[i]==b.call_arities[i]);i+=1;}}
    assert(a.function_count==b.function_count);
    assert(a.entry==b.entry);
    assert(a.call_count==b.call_count);
    {var usize i=0;while(i<128){assert(a.types[i]==b.types[i]);i+=1;}}
    {var usize i=0;while(i<16){assert(a.return_types[i]==b.return_types[i]);i+=1;}}
    {var usize i=0;while(i<128){assert(a.slots[i]==b.slots[i]);i+=1;}}
    {var usize i=0;while(i<16){assert(a.array_functions[i]==b.array_functions[i]);i+=1;}}
    {var usize i=0;while(i<16){assert(a.record_functions[i]==b.record_functions[i]);i+=1;}}
    {var usize i=0;while(i<128){assert(a.array_parameters[i]==b.array_parameters[i]);i+=1;}}
    {var usize i=0;while(i<128){assert(a.record_parameters[i]==b.record_parameters[i]);i+=1;}}
    {var usize i=0;while(i<16){assert(a.array_results[i]==b.array_results[i]);i+=1;}}
    {var usize i=0;while(i<16){assert(a.record_results[i]==b.record_results[i]);i+=1;}}
    {var usize i=0;while(i<16){assert(a.slice_roots[i]==b.slice_roots[i]);i+=1;}}
    {var usize i=0;while(i<128){assert(a.slice_parameters[i]==b.slice_parameters[i]);i+=1;}}
    {var usize i=0;while(i<16){assert(a.slice_origins[i]==b.slice_origins[i]);i+=1;}}
    {var usize i=0;while(i<16){assert(a.slice_functions[i]==b.slice_functions[i]);i+=1;}}
    {var usize i=0;while(i<16){assert(a.slice_elements[i]==b.slice_elements[i]);i+=1;}}
    {var usize i=0;while(i<4096){assert(a.list_operands[i]==b.list_operands[i]);i+=1;}}
    assert(a.list_used==b.list_used);
    assert(a.arrays.count==b.arrays.count && a.records.count==b.records.count && a.records.layouts.count==b.records.layouts.count);
    var usize i=0;while(i<16){assert(a.arrays.elements[i]==b.arrays.elements[i] && a.arrays.lengths[i]==b.arrays.lengths[i] && a.arrays.mutable[i]==b.arrays.mutable[i]);assert(a.records.records[i]==b.records.records[i] && a.records.mutable[i]==b.records.mutable[i]);i+=1;}
    i=0;while(i<32){assert(a.records.layouts.fields[i]==b.records.layouts.fields[i]);i+=1;}
    i=0;while(i<512){assert(a.records.layouts.kinds[i]==b.records.layouts.kinds[i] && a.records.layouts.types[i]==b.records.layouts.types[i]);i+=1;}
}
fn void same(ref values::Program a,ref values::Program b){
    same_body(ref a.body,ref b.body);
    var usize i=0;while(i<128){assert(a.parameters[i]==b.parameters[i]);i+=1;}
    i=0;while(i<16){assert(a.types[i]==b.types[i] && a.functions[i]==b.functions[i] && a.results[i]==b.results[i]);i+=1;}
    assert(a.catalog.count==b.catalog.count);i=0;while(i<64){let properties::Node p=a.catalog.nodes[i];let properties::Node q=b.catalog.nodes[i];assert(p.kind==q.kind && p.first==q.first && p.second==q.second && p.extent==q.extent);i+=1;}
    assert(a.catalog.records.count==b.catalog.records.count);i=0;while(i<32){assert(a.catalog.records.fields[i]==b.catalog.records.fields[i]);i+=1;}
    i=0;while(i<512){assert(a.catalog.records.kinds[i]==b.catalog.records.kinds[i] && a.catalog.records.types[i]==b.catalog.records.types[i]);i+=1;}
}
fn void compare_kind(ref u8[] input,bool success,u8 kind){var values::Program a=empty();var values::Program b=empty();
    let Result<usize,errors::Error> x=source::lower_candidate(input,ref mut a,false);let Result<usize,errors::Error> y=source::lower_candidate(input,ref mut b,true);same(ref a,ref b);
    switch(x){case .ok(n):{assert(success);assert(switch(y){case .ok(m):{n==m}case .err(_):{false}});
        assert(verifier::inspect_values(ref b).is_ok);let growth::Limits limits=growth::Limits{.object=4096,.instance=1048576,.engine=1048576};
        assert(switch(vm::run_values(ref b,10000000,0,limits)){case .ok(v):{v==42}case .err(_):{false}});}
        case .err(e):{assert(!success && (kind==0 || e.kind==kind));assert(switch(y){case .ok(_):{false}case .err(z):{e.kind==z.kind && e.offset==z.offset}});}};
}

@test fn void buffer_operations_match_raw_candidates_and_execute_once(){
    compare(b"module main;fn i32 main(){var b=bytes::empty();var s=bytes::empty();_ = bytes::reserve(ref mut b,8);_ = bytes::push(ref mut b,7);bytes::write(ref mut b,0,40);_ = bytes::push(ref mut s,2);_ = bytes::append(ref mut b,ref s);return if(bytes::len(ref b)==2 && bytes::read(ref b,0)==40 && bytes::read(ref b,1)==2){42}else{0};}",true);
    compare(b"module main;fn i32 main(){var b=brownie::bytes::empty();_ = brownie::bytes::push(ref mut b,42);return if(brownie::bytes::len(ref b)==1){42}else{0};}",true);
    compare(b"module main;fn i32 main(){var b=bytes::empty();var count=bytes::empty();_ = bytes::push(ref mut b,0);bytes::write(ref mut b,if(true){_ = bytes::push(ref mut count,1);0}else{0},42);return if(bytes::len(ref count)==1 && bytes::read(ref b,0)==42){42}else{0};}",true);
    compare(b"module main;fn i32 main(){var b=bytes::empty();_ = bytes::push(ref mut b,if(true){return 42;}else{0});return 0;}",true);
    compare(b"module main;fn i32 main(){var b=bytes::empty();_ = bytes::push(ref mut b,1);_ = bytes::append(ref mut b,ref b);return 42;}",false);
    compare(b"module main;fn i32 main(){let bytes=42;_ = bytes::empty();return 42;}",false);
    compare(b"module main;fn i32 main(){var b=bytes::empty();_ = bytes::read(ref b,);return 42;}",false);
    compare(b"module main;fn i32 main(){var b=bytes::empty();bytes::write(ref mut b,if(true){return 42;}else{0},1);return 0;}",true);
    compare(b"module main;fn i32 main(){var b=bytes::empty();bytes::write(ref mut b,if(true){return 42;}else{return 0;},1);return 0;}",false);
    compare(b"module main;fn i32 main(){let b=bytes::empty();_ = bytes::push(ref mut b,42);return 42;}",false);
    compare(b"module main;fn i32 main(){var b=bytes::empty();_ = bytes::push(ref b,42);return 42;}",false);
    compare(b"module main;fn i32 main(){var b=bytes::empty();_ = bytes::len(ref mut b);return 42;}",false);
    compare(b"module main;fn i32 main(){_ = bytes::unknown();return 42;}",false);
    compare(b"module main;fn i32 main(){_ = bytes::empty(42);return 42;}",false);
}
@test fn void buffer_call_cursor_waits_and_resumes_children_without_publishing(){
    let ref u8[] input=b"brownie::bytes::write(ref mut b,0,42)";var lexer::State s=lexer::empty();assert(lexer::next(input,ref mut s).is_ok);
    var work::State w=work::begin(64,0,0);var budget::State meter=budget::empty();var usize turns=0;var usize expressions=0;var usize loans=0;var usize finals=0;
    assert(!work::prepared(ref w).is_ok);
    while(!w.done){assert(turns<160);let u8 phase=w.phase;let usize cursor=s.cursor;
        assert(budget::reset(ref mut meter,0).is_ok && budget::admit(ref mut meter,1,0).is_ok);let usize total=meter.total;
        assert(work::advance(input,ref mut s,ref mut w,ref mut meter).is_ok && w.phase==phase && cursor==s.cursor && meter.total==total);
        assert(budget::reset(ref mut meter,0).is_ok && work::advance(input,ref mut s,ref mut w,ref mut meter).is_ok);
        if(w.request!=0){let u8 request=w.request;assert(budget::reset(ref mut meter,0).is_ok && work::advance(input,ref mut s,ref mut w,ref mut meter).is_ok && meter.last==0);
            if(request==1){assert(lexer::next(input,ref mut s).is_ok);expressions+=1;}if(request==3){loans+=1;}if(request==10){assert(s.kind==0);finals+=1;}
            assert(work::resume(ref mut w,request,context::scalar(0,0),if(request==7){64}else{0}).is_ok && !work::resume(ref mut w,request,context::nothing(),0).is_ok);}
        turns+=1;}
    assert(expressions==3 && loans==1 && finals==1);let usize total=meter.total;assert(work::advance(input,ref mut s,ref mut w,ref mut meter).is_ok && total==meter.total);
}
@test fn void buffer_finish_separates_children_and_completion_is_inert(){
    var values::Program p=empty();p.body.function_count=1;var bindings::State s=bindings::empty();var buffers::Finish w=buffers::finishing(95,buffers::none(),buffers::none(),0,0,64,7);var budget::State meter=budget::empty();var usize turns=0;
    while(!w.done){let u8 phase=w.phase;let usize count=p.body.count;assert(budget::reset(ref mut meter,7).is_ok && budget::admit(ref mut meter,1,7).is_ok);
        assert(buffers::advance_finish(ref mut p,ref mut s,ref mut w,ref mut meter).is_ok && phase==w.phase && p.body.count==count);
        assert(budget::reset(ref mut meter,7).is_ok && buffers::advance_finish(ref mut p,ref mut s,ref mut w,ref mut meter).is_ok && w.request==1);
        assert(budget::reset(ref mut meter,7).is_ok && buffers::advance_finish(ref mut p,ref mut s,ref mut w,ref mut meter).is_ok && meter.last==0);
        assert(buffers::service_finish(ref mut p,ref mut s,ref mut w).is_ok && !buffers::service_finish(ref mut p,ref mut s,ref mut w).is_ok);turns+=1;assert(turns<10);}
    assert(turns==3 && p.body.count==1 && s.next==1 && s.live==1);let usize total=meter.total;assert(buffers::advance_finish(ref mut p,ref mut s,ref mut w,ref mut meter).is_ok && total==meter.total && p.body.count==1);
}

fn void compare(ref u8[] input,bool success){compare_kind(input,success,0);}

@test fn void view_operands_effects_and_rejections_match_raw_candidates(){
    compare(b"module main;fn i32 main(){var b=bytes::empty();_ = bytes::push(ref mut b,7);_ = bytes::push(ref mut b,42);let v=bytes::view(ref b);let whole=v[..];let tail=v[1..];let head=v[..1];return if(whole.len==2 && tail[0]==42 && head[0]==7){42}else{0};}",true);
    compare(b"module main;fn i32 main(){var b=bytes::empty();_ = bytes::push(ref mut b,42);var count=bytes::empty();let v=bytes::view(ref b);let child=v[if(true){_ = bytes::push(ref mut count,1);0}else{0}..if(true){_ = bytes::push(ref mut count,1);1}else{1}];return if(count.is_ok){42}else{0};}",false);
    compare(b"module main;fn i32 main(){var b=bytes::empty();_ = bytes::push(ref mut b,42);var count=bytes::empty();let v=bytes::view(ref b);let child=v[if(true){_ = bytes::push(ref mut count,1);0}else{0}..if(true){_ = bytes::push(ref mut count,1);1}else{1}];return if(bytes::len(ref count)==2 && child[0]==42){42}else{0};}",true);
    compare(b"module main;fn i32 main(){return if(bytes::view(ref bytes::empty()).len==0){42}else{0};}",true);
    compare(b"module main;fn i32 main(){var b=bytes::empty();let v=bytes::view(ref b);_ = v[0..];return 42;}",true);
    compare(b"module main;fn i32 main(){var b=bytes::empty();let v=bytes::view(ref b);_ = v[0;return 42;}",false);
    compare(b"module main;fn i32 main(){var b=bytes::empty();let v=bytes::view(ref b);_ = v.length;return 42;}",false);
    compare(b"module main;fn i32 main(){var b=bytes::empty();let v=bytes::view(ref b);bytes::write(ref mut b,0,42);_ = v;return 42;}",false);
    compare(b"module main;fn i32 main(){var b=bytes::empty();let v=bytes::view(ref b);_ = v[if(true){return 42;}else{return 0;}];}",true);
    compare(b"module main;fn i32 main(){var b=bytes::empty();let v=bytes::view(ref b);_ = v[if(true){return 42;}else{return 0;}];return 0;}",false);
}
@test fn void view_index_cursor_captures_before_endpoints_and_waits_once(){
    let ref u8[] input=b"[0..]";var lexer::State s=lexer::empty();assert(lexer::next(input,ref mut s).is_ok);var view_work::Index w=view_work::index(views::value(0,0),0,0);var budget::State meter=budget::empty();var usize turns=0;var usize capture=0;var usize expressions=0;var usize lengths=0;var usize results=0;
    assert(!view_work::index_result(ref w).is_ok);
    while(!w.done){assert(turns<100);let u8 phase=w.phase;let usize cursor=s.cursor;
        assert(budget::reset(ref mut meter,0).is_ok && budget::admit(ref mut meter,1,0).is_ok);let usize total=meter.total;
        assert(view_work::advance_index(input,ref mut s,ref mut w,ref mut meter).is_ok && phase==w.phase && cursor==s.cursor && total==meter.total);
        assert(budget::reset(ref mut meter,0).is_ok && view_work::advance_index(input,ref mut s,ref mut w,ref mut meter).is_ok);
        if(w.request!=0){let u8 request=w.request;assert(budget::reset(ref mut meter,0).is_ok && view_work::advance_index(input,ref mut s,ref mut w,ref mut meter).is_ok && meter.last==0);
            if(request==1){assert(s.kind==91 && expressions==0);capture+=1;}if(request==5){assert(capture==1 && lexer::next(input,ref mut s).is_ok);expressions+=1;}
            if(request==7){lengths+=1;}if(request==8){assert(s.kind==0);results+=1;}
            let usize n=if(request==3 && s.kind==46){1}else{0};assert(view_work::resume_index(ref mut w,request,context::scalar(0,0),n).is_ok && !view_work::resume_index(ref mut w,request,context::nothing(),0).is_ok);}
        turns+=1;}
    assert(capture==1 && expressions==1 && lengths==1 && results==1);let usize total=meter.total;assert(view_work::advance_index(input,ref mut s,ref mut w,ref mut meter).is_ok && total==meter.total);
}
fn void lexical_same(ref bindings::State s){let Result<usize,errors::Error> a=views::lexical_roots_raw(s,0,7);var views::Lexical w=views::lexical(0,7);var budget::State meter=budget::empty();var usize turns=0;
    var usize error_kind=0;var usize offset=0;var bool failed=false;
    while(!w.done && !failed){assert(turns<200);let usize row=w.row;let u8 phase=w.phase;assert(budget::reset(ref mut meter,7).is_ok && budget::admit(ref mut meter,1,7).is_ok);let usize total=meter.total;
        assert(views::advance_lexical(s,ref mut w,ref mut meter).is_ok && row==w.row && phase==w.phase && total==meter.total);assert(budget::reset(ref mut meter,7).is_ok);
        switch(views::advance_lexical(s,ref mut w,ref mut meter)){case .ok(_):{if(phase==3 && w.phase==3){assert(w.row-row<=1);}}case .err(e):{error_kind=e.kind as usize;offset=e.offset;failed=true;}};
        if(!failed && w.request!=0){switch(views::service_lexical(s,ref mut w)){case .ok(_):{}case .err(e):{error_kind=e.kind as usize;offset=e.offset;failed=true;}};}turns+=1;}
    if(w.done){let usize total=meter.total;assert(views::advance_lexical(s,ref mut w,ref mut meter).is_ok && total==meter.total);}
    switch(a){case .ok(v):{assert(!failed && v==w.roots);}case .err(e):{assert(failed && e.kind as usize==error_kind && e.offset==offset);}};
}
@test fn void view_lexical_roots_scan_one_owner_name_and_preserve_raw_errors(){
    var bindings::State s=bindings::empty();s.next=1;s.live=1;s.views.origins[0]=1;s.names.count=1;s.bindings[0]=1;lexical_same(ref s);
    s.bindings[0]=0;lexical_same(ref s);s.views.retained=1;lexical_same(ref s);s.names.count=65;lexical_same(ref s);s.names.count=0;s.views.retained=0;s.live=0;lexical_same(ref s);
}
@test fn void special_buffer_call_depth_32_and_33_match_raw_on_default_stack(){
    var usize depth=32;while(depth<=33){var bytes::Buffer input=bytes::empty();assert(bytes::append(ref mut input,b"module main;fn i32 main(){var b=bytes::empty();_ = bytes::push(ref mut b,0);if(").is_ok);var usize i=0;
        while(i<depth){assert(bytes::append(ref mut input,b"bytes::read(ref b,").is_ok);i+=1;}assert(bytes::append(ref mut input,b"0").is_ok);i=0;
        while(i<depth){assert(bytes::append(ref mut input,b")").is_ok);if(i+1<depth){assert(bytes::append(ref mut input,b" as usize").is_ok);}i+=1;}
        assert(bytes::append(ref mut input,b"==0){return 42;}return 0;}").is_ok);compare_kind(bytes::view(ref input),depth==32,4);depth+=1;}
}

@test fn void copy_operations_keep_raw_ir_failure_prefixes_and_independent_owners(){
    compare(b"module main;fn i32 main(){var b=bytes::empty();_ = bytes::push(ref mut b,42);let Result<Buffer,u8> r=bytes::copy(ref b);switch(r){case .ok(c):{return if(bytes::read(ref c,0)==42 && bytes::read(ref b,0)==42){42}else{0};}case .err(_):{return 0;}}}",true);
    compare(b"module main;fn i32 main(){var b=bytes::empty();_ = bytes::push(ref mut b,42);let v=bytes::view(ref b);let r=bytes::copy(ref v[0..1]);switch(r){case .ok(c):{return if(bytes::read(ref c,0)==42 && v[0]==42){42}else{0};}case .err(_):{return 0;}}}",true);
    compare(b"module main;fn i32 main(){let r=bytes::copy(ref bytes::empty());switch(r){case .ok(c):{return if(bytes::len(ref c)==0){42}else{0};}case .err(_):{return 0;}}}",true);
    compare(b"module main;fn i32 main(){let usize r=bytes::copy(ref bytes::empty());return 42;}",false);
    compare(b"module main;fn i32 main(){let r=bytes::copy(ref bytes::view(ref bytes::empty())[0..]);_ = r;return 42;}",true);
    compare(b"module main;fn i32 main(){let r=bytes::copy(ref bytes::empty();return 42;}",false);
    compare(b"module main;fn i32 main(){let b=bytes::empty();let r=bytes::copy(ref mut b);_ = r;return 42;}",false);
}
@test fn void copy_cursor_waits_and_publishes_each_child_only_once(){
    var values::Program p=empty();p.body.function_count=1;var bindings::State ledger=bindings::empty();
    let context::Value buffer=switch(buffers::empty(ref mut p,ref mut ledger,64,7)){case .ok(v):{v}case .err(_):{assert(false);context::nothing()}};
    let buffers::Reference loan=switch(buffers::begin(ref p,ref mut ledger,buffer,false,7)){case .ok(v):{v}case .err(_):{assert(false);buffers::none()}};
    var copies::Copy w=copies::copying(loan.slot,false,loan.temporary,64,7,loan,true);var budget::State meter=budget::empty();var vec::Vec<bindings::Snapshot> paths=vec::empty<bindings::Snapshot>();var looping::State flow=looping::empty();var usize services=0;
    assert(!copies::prepared(ref w).is_ok);
    while(!w.done){let u8 phase=w.phase;let usize count=p.body.count;assert(budget::reset(ref mut meter,7).is_ok && budget::admit(ref mut meter,1,7).is_ok);
        assert(copies::advance(ref mut p,ref mut ledger,ref mut paths,ref mut flow,ref mut w,ref mut meter).is_ok && phase==w.phase && count==p.body.count);
        assert(budget::reset(ref mut meter,7).is_ok && copies::advance(ref mut p,ref mut ledger,ref mut paths,ref mut flow,ref mut w,ref mut meter).is_ok && w.request==1 && count==p.body.count);
        assert(budget::reset(ref mut meter,7).is_ok && copies::advance(ref mut p,ref mut ledger,ref mut paths,ref mut flow,ref mut w,ref mut meter).is_ok && meter.last==0 && phase==w.phase);
        assert(copies::service(ref mut p,ref mut ledger,ref mut paths,ref mut flow,ref mut w).is_ok && !copies::service(ref mut p,ref mut ledger,ref mut paths,ref mut flow,ref mut w).is_ok);services+=1;assert(services<50);}
    assert(services==37 && ledger.next==6 && ledger.live==2 && ledger.reads==0 && vec::len<bindings::Snapshot>(ref paths)==0 && copies::prepared(ref w).is_ok);
    var usize i=0;var usize appended=0;while(i<p.body.count){if(p.body.code[i*8]==104){appended+=1;}i+=1;}assert(appended==1);
    let usize total=meter.total;let usize count=p.body.count;assert(copies::advance(ref mut p,ref mut ledger,ref mut paths,ref mut flow,ref mut w,ref mut meter).is_ok && total==meter.total && count==p.body.count);
}

@test fn void body_type_rows_wait_for_catalog_proof_and_publish_once(){
    var properties::Catalog catalog=properties::empty();
    catalog.count=1;
    catalog.nodes[0]=properties::Node{.kind=1,.first=1,.second=0,.extent=0};
    var interning::State w=interning::begin(5,0,0,9);
    var checking::State proof=checking::empty();
    var budget::State meter=budget::empty();
    var usize fuel=budget::unlimited();
    assert(!interning::prepared(ref w).is_ok);
    var usize stages=0;
    while(w.phase!=3){
        let u8 phase=w.phase;let usize row=w.row;
        assert(budget::reset(ref mut meter,9).is_ok && budget::admit(ref mut meter,1,9).is_ok);
        assert(if(phase==0){interning::advance_lookup(ref catalog,ref mut w,ref mut meter,0,ref mut fuel).is_ok}
            else{interning::advance_append(ref mut catalog,ref mut w,ref mut proof,ref mut meter,0,ref mut fuel).is_ok});
        assert(w.phase==phase && w.row==row && catalog.count==1 && catalog.nodes[1].kind==0);
        assert(budget::reset(ref mut meter,9).is_ok);
        assert(if(phase==0){interning::advance_lookup(ref catalog,ref mut w,ref mut meter,0,ref mut fuel).is_ok}
            else{interning::advance_append(ref mut catalog,ref mut w,ref mut proof,ref mut meter,0,ref mut fuel).is_ok});
        if(w.phase!=3){assert(catalog.count==1 && catalog.nodes[1].kind==0 && !interning::prepared(ref w).is_ok);}
        stages+=1;assert(stages<2000);
    }
    assert(catalog.count==2 && catalog.nodes[1].kind==5);
    assert(interning::prepared(ref w).is_ok);
    assert(interning::advance_append(ref mut catalog,ref mut w,ref mut proof,ref mut meter,0,ref mut fuel).is_ok);
    assert(catalog.count==2);
}

fn void same_error(Result<usize,errors::Error> first,Result<usize,errors::Error> second,u8 kind,usize at){
    let errors::Error a=switch(first){case .err(error):{error}case .ok(_):{assert(false);errors::make(0,0)}};
    let errors::Error b=switch(second){case .err(error):{error}case .ok(_):{assert(false);errors::make(0,0)}};
    assert(a.kind==kind && a.offset==at && a.kind==b.kind && a.offset==b.offset &&
        a.location==b.location && a.expected==b.expected && a.actual==b.actual &&
        a.related_low==b.related_low && a.related_high==b.related_high && a.declaration==b.declaration);
}

@test fn void body_type_interning_keeps_first_match_fuel_and_failed_appends(){
    var values::Program original=empty();
    original.catalog.count=1;
    original.catalog.nodes[0]=properties::Node{.kind=1,.first=1,.second=0,.extent=0};
    var values::Program raw=original;
    var values::Program staged=original;
    let usize allowance=10000000;
    var usize raw_fuel=allowance;var usize staged_fuel=allowance;
    assert(context::intern_raw(ref mut raw,5,0,0,17,0,ref mut raw_fuel).is_ok);
    assert(context::intern_with_budget(ref mut staged,5,0,0,17,0,ref mut staged_fuel).is_ok);
    assert(raw_fuel==staged_fuel && staged.catalog.count==2);same(ref raw,ref staged);

    let usize last=allowance-staged_fuel-1;
    raw=original;staged=original;raw_fuel=last;staged_fuel=last;
    let Result<usize,errors::Error> a=context::intern_raw(ref mut raw,5,0,0,17,0,ref mut raw_fuel);
    let Result<usize,errors::Error> b=context::intern_with_budget(ref mut staged,5,0,0,17,0,ref mut staged_fuel);
    same_error(a,b,4,17);assert(raw_fuel==staged_fuel && staged_fuel==0);
    same(ref staged,ref original);same(ref raw,ref original);

    original.catalog.nodes[1].first=7;
    raw=original;staged=original;raw_fuel=allowance;staged_fuel=allowance;
    let Result<usize,errors::Error> invalid_a=context::intern_raw(ref mut raw,5,7,0,21,0,ref mut raw_fuel);
    let Result<usize,errors::Error> invalid_b=context::intern_with_budget(ref mut staged,5,7,0,21,0,ref mut staged_fuel);
    same_error(invalid_a,invalid_b,3,21);assert(raw_fuel==staged_fuel);
    same(ref staged,ref original);same(ref raw,ref original);

    staged.catalog.count=64;staged_fuel=1;
    assert(switch(context::intern_with_budget(ref mut staged,1,1,0,17,0,ref mut staged_fuel)){
        case .ok(id):{id==0}case .err(_):{false}});
    assert(staged.catalog.count==64 && staged_fuel==0);
}

@test fn void body_types_and_later_function_headers_match_raw_ir_and_first_error(){
    compare_kind(b"module main;fn i32 adjust(i32 n){let Option<Result<i64,u8>> local=.none;_ = local;return if(true){n+2}else{0};}fn i32 main(){return adjust(40);}",true,0);
    compare_kind(b"module main;fn i32 adjust(i32 n){let Option<unknown> local=.none;return missing;}fn i32 main(){return adjust(40);}",false,3);
    compare_kind(b"module main;fn i32 adjust(i32 n){let Option<Result<i64,u8>> local=.none;_ = local;return if(true){n+2}else{0};}fn i32 main(){return missing;}",false,3);
}

@test fn void repeated_header_admission_publishes_no_binding_on_rejection(){
    let ref u8[] text=b"module main;fn i32 helper(i32 first,i32 second){return first;}fn i32 main(){return helper(42,0);}";
    var values::Program original=empty();
    var signatures::Table table=switch(signatures::scan_values(text,ref mut original.catalog)){
        case .ok(v):{v}case .err(_):{assert(false);signatures::empty()}};
    var functions::Plan plan=switch(functions::prepare(ref original.catalog,ref table)){
        case .ok(v):{v}case .err(_):{assert(false);functions::Plan{.results=[0;16],.parameters=[0;128]}}};
    original.body.function_count=table.count;original.body.entry=table.entry;original.body.return_types[0]=1;

    table.param_lengths[1]=7;
    let usize saved=plan.results[0];plan.results[0]=0;
    bad_header(text,ref original,ref table,ref plan,table.begins[0]);
    plan.results[0]=saved;
    bad_header(text,ref original,ref table,ref plan,table.param_begins[1]);
}
fn void bad_header(ref u8[] text,ref values::Program original,ref signatures::Table table,
    ref functions::Plan plan,usize at){
    var values::Program trial=*original;
    var bindings::State state=bindings::empty();
    var usize fuel=budget::unlimited();
    let Result<usize,errors::Error> a=functions::begin(ref mut trial,ref mut state,text,table,plan,0);
    same(ref trial,original);assert(state.next==0 && state.names.count==0);
    let Result<usize,errors::Error> b=functions::begin_with_budget(ref mut trial,ref mut state,text,table,plan,0,0,ref mut fuel);
    same_error(a,b,3,at);
    same(ref trial,original);assert(state.next==0 && state.names.count==0);
}
