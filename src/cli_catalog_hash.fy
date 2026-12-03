module cli_catalog_hash;

import catalog_digest as hash;
import cli_run_configuration as configuration;
import errors as errors;
import host_catalog as catalog;
import render as render;
import std::io as io;

@effects(console)
fn i32 fail(errors::Error error){
    return render::selected_outcome(.Text,false,true,0,error,0);
}

@effects(console,filesystem)
pub fn i32 cli(usize argc){
    if(argc!=3){return fail(errors::absent(10,0));}
    let catalog::Catalog imports=switch(configuration::read_catalog(2)){
        case .ok(v):{v}case .err(e):{return fail(e);}
    };
    let u32[8] digest=switch(catalog::digest(ref imports)){
        case .ok(v):{v}case .err(e):{return fail(configuration::catalog_failure(e));}
    };
    let u8[64] text=hash::hexadecimal(digest);
    return switch(io::write_bytes(ref text)){
        case .ok(n):{if(n==64 && io::write("\n").is_ok){0}else{7}}
        case .err(_):{7}
    };
}
