module cli_engine_diagnostics;

import anchored_source_loader as anchored;
import errors as errors;
import render as render;
import runtime_engine as engine;
import source_snapshot as sources;

fn errors::Error status_error(u32 status,bool compiling,u8 fallback){
    if(status==5){return errors::absent(11,0);}
    if(status==6){return errors::absent(15,0);}
    if(status==8){return errors::absent(if(compiling){4}else{errors::memory_limit_kind()},0);}
    return errors::absent(fallback,0);
}

pub fn errors::Error host_status(u32 status,bool compiling){
    return status_error(status,compiling,if(status==11){11}else{5});
}

pub fn errors::Error host_error(engine::Error failure,bool compiling){
    if(failure.diagnostic.code.kind!=0){return failure.diagnostic.code;}
    return host_status(failure.status,compiling);
}

pub fn errors::Error process_status(u32 status){
    return status_error(status,false,11);
}

pub fn errors::Error configured_error(engine::Error failure,bool compiling,u8 profile){
    if(failure.diagnostic.code.kind!=0){return failure.diagnostic.code;}
    if(failure.status==1){
        if(compiling){return errors::absent(9,0);}
        if(profile==0){return errors::absent(10,0);}
    }
    return status_error(failure.status,compiling,5);
}

@effects(console)
pub fn i32 project_failure(render::Format format,bool run,ref anchored::Root root,usize count,
    errors::Error error,sources::Span span,u8 profile){
    if(span.source<count && error.location==0){
        switch(anchored::copy_collected(root,count,sources::source_limit(),sources::name_limit())){
            case .ok(snapshot):{return render::project_failure(format,run,error,ref snapshot,span,profile);}
            case .err(_):{}
        };
    }
    return render::selected_outcome(format,run,true,0,error,profile);
}
