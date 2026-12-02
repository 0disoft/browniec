module main;
import runtime_engine as engine;
import std::vec as vec;
import ir as ir;

unsafe extern C fn void bc_probe_arm(usize size);
unsafe extern C fn usize bc_probe_count();
unsafe extern C fn void bc_probe_watch(usize size);
unsafe extern C fn usize bc_probe_seen();
unsafe extern C fn usize bc_probe_live();

fn Result<engine::Event,engine::Error> execute(ref mut engine::Engine e,usize program,usize fuel,u8 mode){
    let usize id=engine::create_instance(e,program,fuel)?;
    var engine::Event event=engine::prepare_value_instance(e,id,1048576)?;
    assert(engine::instance_memory(e)?.current>0);
    unsafe{bc_probe_watch(27008);}
    if(mode==2){unsafe{bc_probe_arm(27008);}}
    var usize steps=0;
    while(event.kind==4 && steps<8192){
        if(mode==1 && unsafe{bc_probe_seen()}!=0){
            event=engine::cancel_ready(e,id)?;
            break;
        }
        event=engine::step_instance(e,id,if(mode==1){1}else{256})?;steps+=1;
    }
    while(event.kind==4 && steps<16384){event=engine::step_instance(e,id,256)?;steps+=1;}
    assert(event.kind!=4 && engine::instance_memory(e)?.current==0);
    discard engine::destroy_instance(e,id)?;
    return .ok(event);
}

fn Result<usize,engine::Error> exercise(){
    var engine::Engine e=engine::create(engine::Limits{.programs=1,.instances=2,.fuel=4000000})?;
    let usize program=engine::compile_values(ref mut e,b"RESERVE_GUEST")?;
    let engine::Event success=execute(ref mut e,program,4000000,0)?;
    assert(success.kind==1 && success.value==77 && unsafe{bc_probe_seen()}!=0);
    let engine::Event exhausted=execute(ref mut e,program,4000000-success.remaining-1,0)?;
    assert(exhausted.kind==2 && exhausted.diagnostic.code.kind==8);
    let engine::Event cancelled=execute(ref mut e,program,4000000,1)?;
    assert(cancelled.kind==3 && unsafe{bc_probe_seen()}!=0);
    let engine::Event denied=execute(ref mut e,program,4000000,2)?;
    assert(denied.kind==1 && denied.value==42 && unsafe{bc_probe_count()}==1);
    let engine::Event retry=execute(ref mut e,program,4000000,0)?;
    assert(retry.kind==1 && retry.value==77 && retry.remaining==success.remaining);
    discard engine::release_program(ref mut e,program)?;
    assert(engine::program_memory(ref e)?.program_bytes==0);
    return engine::destroy(ref mut e);
}

fn i32 main(){
    if(unsafe{bc_probe_count()}!=0){
        engine::retain_native_bindings();
        var vec::Vec<ir::Program> witness=vec::empty<ir::Program>();
        discard vec::push<ir::Program>(ref mut witness,ir::empty());
    }
    if(!exercise().is_ok){return 1;}
    return if(unsafe{bc_probe_live()}==0){0}else{2};
}
