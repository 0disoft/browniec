module cli_catalog_diff;

import catalog_digest as hashes;
import cli_run_configuration as configuration;
import errors as errors;
import host_catalog as catalog;
import host_catalog_names as names;
import render as render;
import std::bytes as bytes;
import std::io as io;
import std::process as process;

fn Result<usize,catalog::Error> append(ref mut bytes::Buffer out,ref u8[] data){
    return switch(bytes::append(out,data)){
        case .ok(n):{.ok(n)}case .err(_):{.err(catalog::Error{.kind=.Allocation,.offset=0})}
    };
}

fn Result<usize,catalog::Error> number(ref mut bytes::Buffer out,usize value){
    return switch(bytes::append_usize(out,value)){
        case .ok(n):{.ok(n)}case .err(_):{.err(catalog::Error{.kind=.Allocation,.offset=0})}
    };
}

fn Result<usize,catalog::Error> qualified(ref mut bytes::Buffer out,ref catalog::Catalog c,usize row){
    discard append(out,catalog::module_name(c,row)?)?;
    discard append(out,b"::")?;
    return append(out,catalog::symbol(c,row)?);
}

// Only decoded identifiers, capability/revision tokens and fixed type spellings
// reach these strings. The catalog grammar excludes quotes and control bytes.
fn Result<usize,catalog::Error> declaration(ref mut bytes::Buffer out,ref catalog::Catalog c,usize row){
    if(row==catalog::count(c)){return append(out,b"null");}
    discard append(out,b"{\"id\":")?;
    discard number(out,row)?;
    discard append(out,b",\"effect\":\"")?;
    discard append(out,catalog::effect(c,row)?)?;
    discard append(out,b"\",\"capability\":\"")?;
    discard append(out,catalog::capability(c,row)?)?;
    discard append(out,b"\",\"parameters\":[")?;
    let usize count=catalog::parameter_count(c,row)?;
    var usize i=0;
    while(i<count){
        if(i!=0){discard append(out,b",")?;}
        discard append(out,b"\"")?;
        discard append(out,catalog::parameter_type(c,row,i)?)?;
        discard append(out,b"\"")?;
        i+=1;
    }
    discard append(out,b"],\"result\":\"")?;
    discard append(out,catalog::result_type(c,row)?)?;
    discard append(out,b"\",\"adapter_revision\":\"")?;
    discard append(out,catalog::adapter_revision(c,row)?)?;
    return append(out,b"\"}");
}

fn Result<bool,catalog::Error> parameters_changed(ref catalog::Catalog old,usize a,ref catalog::Catalog next,usize b){
    let usize count=catalog::parameter_count(old,a)?;
    if(count!=catalog::parameter_count(next,b)?){return .ok(true);}
    var usize i=0;
    while(i<count){
        if(catalog::parameter_tag(old,a,i)?!=catalog::parameter_tag(next,b,i)?){return .ok(true);}
        i+=1;
    }
    return .ok(false);
}

fn Result<usize,catalog::Error> reason(ref mut bytes::Buffer out,usize count,ref u8[] field){
    if(count!=0){discard append(out,b",")?;}
    discard append(out,field)?;
    return .ok(count+1);
}

fn Result<usize,catalog::Error> change(ref mut bytes::Buffer out,ref catalog::Catalog old,usize a,
    ref catalog::Catalog next,usize b,bool new_write,usize count){
    let bool added=a==catalog::count(old);
    let bool removed=b==catalog::count(next);
    var bytes::Buffer reasons=bytes::empty();
    if(added){discard append(ref mut reasons,b"\"added\"")?;}
    else if(removed){discard append(ref mut reasons,b"\"removed\"")?;}
    else{
        var usize n=0;
        if(!bytes::equal(catalog::effect(old,a)?,catalog::effect(next,b)?)){
            n=reason(ref mut reasons,n,b"\"effect\"")?;
        }
        if(!bytes::equal(catalog::capability(old,a)?,catalog::capability(next,b)?)){
            n=reason(ref mut reasons,n,b"\"capability\"")?;
        }
        if(parameters_changed(old,a,next,b)?){n=reason(ref mut reasons,n,b"\"parameters\"")?;}
        if(catalog::result_tag(old,a)?!=catalog::result_tag(next,b)?){n=reason(ref mut reasons,n,b"\"result\"")?;}
        if(!bytes::equal(catalog::adapter_revision(old,a)?,catalog::adapter_revision(next,b)?)){
            n=reason(ref mut reasons,n,b"\"adapter_revision\"")?;
        }
        if(n==0){return .ok(count);}
    }
    if(count!=0){discard append(out,b",")?;}
    discard append(out,b"{\"name\":\"")?;
    if(removed){discard qualified(out,old,a)?;}else{discard qualified(out,next,b)?;}
    discard append(out,b"\",\"reasons\":[")?;
    discard append(out,bytes::view(ref reasons))?;
    discard append(out,b"],\"new_write\":")?;
    discard append(out,if(new_write){b"true"}else{b"false"})?;
    discard append(out,b",\"before\":")?;
    discard declaration(out,old,a)?;
    discard append(out,b",\"after\":")?;
    discard declaration(out,next,b)?;
    discard append(out,b"}")?;
    return .ok(count+1);
}

// Merge in canonical qualified-name order. Each table's count denotes a
// missing side. Numeric IDs can shift when a preceding import is inserted.
fn Result<usize,catalog::Error> compare(ref mut bytes::Buffer out,ref catalog::Catalog old,ref catalog::Catalog next,bool json){
    if(json){
        let u8[64] before=hashes::hexadecimal(catalog::digest(old)?);
        let u8[64] after=hashes::hexadecimal(catalog::digest(next)?);
        discard append(out,b"{\"schema\":\"browniec.catalog-diff/v1\",\"command\":\"catalog-diff\",\"old_sha256\":\"")?;
        discard append(out,ref before)?;
        discard append(out,b"\",\"new_sha256\":\"")?;
        discard append(out,ref after)?;
        discard append(out,b"\",\"changes\":[")?;
    }
    let usize left=catalog::count(old);
    let usize right=catalog::count(next);
    var usize i=0;var usize j=0;
    var usize writes=0;var usize count=0;
    while(i<left || j<right){
        var usize a=i;var usize b=j;
        if(i<left && j<right){
            let ref u8[] x=catalog::module_name(old,i)?;
            let ref u8[] y=catalog::symbol(old,i)?;
            let ref u8[] u=catalog::module_name(next,j)?;
            let ref u8[] v=catalog::symbol(next,j)?;
            if(names::before(x,y,u,v)){b=right;}
            else if(names::before(u,v,x,y)){a=left;}
        }
        let bool new_write=b<right && bytes::equal(catalog::effect(next,b)?,b"write") &&
            (a==left || !bytes::equal(catalog::effect(old,a)?,b"write"));
        if(new_write){
            writes+=1;
            if(!json){discard qualified(out,next,b)?;discard append(out,b"\n")?;}
        }
        if(json){count=change(out,old,a,next,b,new_write,count)?;}
        if(a<left){i+=1;}
        if(b<right){j+=1;}
    }
    if(json){
        discard append(out,b"],\"new_write_count\":")?;
        discard number(out,writes)?;
        discard append(out,b"}\n")?;
    }else if(writes==0){discard append(out,b"no new write declarations\n")?;}
    return .ok(writes);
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
    let ref u8[] option=ref flag[..length];
    let bool json=bytes::equal(option,b"--json");
    if(!json && !bytes::equal(option,b"--deny-new-write")){return fail(usage);}
    let catalog::Catalog old=switch(configuration::read_catalog(2)){
        case .ok(v):{v}case .err(e):{return fail(e);}
    };
    let catalog::Catalog next=switch(configuration::read_catalog(3)){
        case .ok(v):{v}case .err(e):{return fail(e);}
    };
    var bytes::Buffer output=bytes::empty();
    let usize writes=switch(compare(ref mut output,ref old,ref next,json)){
        case .ok(v):{v}case .err(e):{return fail(configuration::catalog_failure(e));}
    };
    let ref u8[] data=bytes::view(ref output);
    return switch(io::write_bytes(data)){
        case .ok(n):{if(n!=data.len){7}else if(!json && writes!=0){4}else{0}}
        case .err(_):{7}
    };
}
