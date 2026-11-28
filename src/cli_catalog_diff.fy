module cli_catalog_diff;

import cli_run_configuration as configuration;
import errors as errors;
import host_catalog as catalog;
import host_catalog_names as names;
import render as render;
import std::bytes as bytes;
import std::io as io;
import std::process as process;

struct Changes { usize[64] indices; usize count; }

fn Result<Changes,catalog::Error> new_writes(ref catalog::Catalog old,ref catalog::Catalog next){
    var Changes changes=Changes{.indices=[0;64],.count=0};
    let usize old_count=catalog::count(old);
    let usize next_count=catalog::count(next);
    var usize previous=0;
    var usize i=0;
    while(i<next_count){
        if(bytes::equal(catalog::effect(next,i)?,b"write")){
            let ref u8[] scope=catalog::module_name(next,i)?;
            let ref u8[] symbol=catalog::symbol(next,i)?;
            var bool existing_write=false;
            // Both catalogs have canonical qualified-name order.
            while(previous<old_count){
                let ref u8[] old_scope=catalog::module_name(old,previous)?;
                let ref u8[] old_symbol=catalog::symbol(old,previous)?;
                if(!names::before(old_scope,old_symbol,scope,symbol)){
                    existing_write=bytes::equal(old_scope,scope) && bytes::equal(old_symbol,symbol)
                        && bytes::equal(catalog::effect(old,previous)?,b"write");
                    break;
                }
                previous+=1;
            }
            if(!existing_write){
                let usize slot=changes.count;
                changes.indices[slot]=i;
                changes.count+=1;
            }
        }
        i+=1;
    }
    return .ok(changes);
}

fn Result<usize,errors::Error> append(ref mut bytes::Buffer output,ref u8[] data){
    return switch(bytes::append(output,data)){
        case .ok(n):{.ok(n)}case .err(_):{.err(errors::absent(15,0))}
    };
}

fn Result<bytes::Buffer,errors::Error> report(ref catalog::Catalog next,ref Changes changes){
    // Each name has at most 128 module bytes, 2 separators, 64 symbol bytes and LF.
    var bytes::Buffer output=switch(bytes::with_capacity(changes.count*195)){
        case .ok(v):{v}case .err(_):{return .err(errors::absent(15,0));}
    };
    var usize i=0;
    while(i<changes.count){
        let usize index=changes.indices[i];
        let ref u8[] scope=switch(catalog::module_name(next,index)){
            case .ok(v):{v}case .err(e):{return .err(configuration::catalog_failure(e));}
        };
        let ref u8[] symbol=switch(catalog::symbol(next,index)){
            case .ok(v):{v}case .err(e):{return .err(configuration::catalog_failure(e));}
        };
        discard append(ref mut output,scope)?;
        discard append(ref mut output,b"::")?;
        discard append(ref mut output,symbol)?;
        discard append(ref mut output,b"\n")?;
        i+=1;
    }
    return .ok(output);
}

@effects(console)
fn i32 fail(errors::Error error){
    return render::selected_outcome(.Text,false,true,0,error,0);
}

@effects(console,filesystem)
pub fn i32 cli(usize argc){
    let errors::Error usage=errors::absent(10,0);
    if(argc!=5){return fail(usage);}
    var u8[16] flag=[0;16];
    let usize length=switch(process::arg(4,ref mut flag)){
        case .ok(v):{v}case .err(_):{return fail(usage);}
    };
    let ref u8[] option=ref flag;
    if(!bytes::equal(option[..length],b"--deny-new-write")){return fail(usage);}

    let catalog::Catalog old=switch(configuration::read_catalog(2)){
        case .ok(v):{v}case .err(e):{return fail(e);}
    };
    let catalog::Catalog next=switch(configuration::read_catalog(3)){
        case .ok(v):{v}case .err(e):{return fail(e);}
    };
    let Changes changes=switch(new_writes(ref old,ref next)){
        case .ok(v):{v}case .err(e):{return fail(configuration::catalog_failure(e));}
    };
    if(changes.count==0){return if(io::write("no new write declarations\n").is_ok){0}else{7};}
    let bytes::Buffer output=switch(report(ref next,ref changes)){
        case .ok(v):{v}case .err(e):{return fail(e);}
    };
    let ref u8[] data=bytes::view(ref output);
    return switch(io::write_bytes(data)){case .ok(n):{if(n==data.len){4}else{7}}case .err(_):{7}};
}
