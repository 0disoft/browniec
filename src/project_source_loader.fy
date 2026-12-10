module project_source_loader;
import project_manifest as project;
import anchored_source_loader as anchored;
import source_snapshot as sources;
import project_sources as binding;
import module_entry as entries;
import project_program as programs;

pub enum Error { Limit; Acquisition; Binding; Compile; Deadline; }
struct Members { u8[4096] names; usize[32] ends; usize used; usize count; }
pub fn usize maximum_sources(){return sources::file_limit();}
fn Result<Members,Error> members(ref project::Project metadata,usize source_bytes,usize files){
    let usize count=project::count(metadata);
    if(count==0 || count>files || source_bytes>4096){return .err(.Limit);}
    var u8[4096] names=[0;4096];var usize[32] ends=[0;32];var usize used=0;var usize i=0;
    while(i<count){
        let ref u8[] path=switch(project::path(metadata,i)){
            case .ok(v):{v}case .err(_):{return .err(.Binding);}
        };
        if(path.len==0 || path.len>240 || path.len>4096-used){return .err(.Limit);}
        var usize j=0;while(j<path.len){names[used+j]=path[j];j+=1;}
        used+=path.len;ends[i]=used;i+=1;
    }
    return .ok(Members{.names=names,.ends=ends,.used=used,.count=count});
}
pub fn Result<sources::Snapshot,Error> load(ref project::Project metadata,ref u8[] root,usize source_bytes){
    return load_until(metadata,root,source_bytes,0);
}
pub fn Result<sources::Snapshot,Error> load_until(ref project::Project metadata,ref u8[] root,usize source_bytes,usize deadline){
    let Members paths=members(metadata,source_bytes,maximum_sources())?;
    return switch(anchored::load_until(root,ref paths.names[..paths.used],ref paths.ends[..paths.count],source_bytes,3840,deadline)){
        case .ok(v):{.ok(v)}case .err(e):{.err(switch(e){case .Limit:{.Limit}case .Deadline:{.Deadline}case .Request:{.Acquisition}case .Native:{.Acquisition}case .Admission:{.Acquisition}})}
    };
}
pub fn Result<sources::Snapshot,Error> load_from(ref project::Project metadata,ref mut anchored::Root root,usize source_bytes){
    return load_from_until(metadata,root,source_bytes,0);
}
pub fn Result<sources::Snapshot,Error> load_from_until(ref project::Project metadata,ref mut anchored::Root root,
                                                     usize source_bytes,usize deadline){
    return load_from_with_files(metadata,root,source_bytes,deadline,maximum_sources());
}
pub fn Result<sources::Snapshot,Error> load_from_with_files(ref project::Project metadata,ref mut anchored::Root root,
    usize source_bytes,usize deadline,usize files){
    let Members paths=members(metadata,source_bytes,files)?;
    let usize names=if(files==maximum_sources()){3840}else{4096};
    return switch(anchored::load_from_with_files(root,ref paths.names[..paths.used],ref paths.ends[..paths.count],source_bytes,names,deadline,files)){
        case .ok(v):{.ok(v)}case .err(e):{.err(switch(e){case .Limit:{.Limit}case .Deadline:{.Deadline}case .Request:{.Acquisition}case .Native:{.Acquisition}case .Admission:{.Acquisition}})}
    };
}
pub fn Result<sources::Snapshot,Error> load_trusted(ref project::Project metadata,ref mut anchored::Root root,usize deadline){
    let usize limit=sources::wide_limit();
    return load_wide(metadata,root,limit,limit,deadline);
}
pub fn Result<sources::Snapshot,Error> load_wide(ref project::Project metadata,ref mut anchored::Root root,
    usize source_bytes,usize member_bytes,usize deadline){
    let Members paths=members(metadata,sources::source_limit(),maximum_sources())?;
    return switch(anchored::load_wide(root,ref paths.names[..paths.used],ref paths.ends[..paths.count],3840,source_bytes,member_bytes,deadline)){
        case .ok(v):{.ok(v)}case .err(e):{.err(switch(e){case .Limit:{.Limit}case .Deadline:{.Deadline}case .Request:{.Acquisition}case .Native:{.Acquisition}case .Admission:{.Acquisition}})}
    };
}
pub fn Result<entries::Entry,Error> select(ref project::Project metadata,ref u8[] root,usize source_bytes){
    let sources::Snapshot snapshot=load(metadata,root,source_bytes)?;
    return switch(binding::select(metadata,snapshot)){
        case .ok(v):{.ok(v)}case .err(_):{.err(.Binding)}
    };
}
// Consume the admitted metadata. Real project_program verification/compilation
// retains its requirements; its existing run API denies any requirement.
pub fn Result<programs::Program,Error> compile(project::Project metadata,ref u8[] root,
                                              usize source_bytes,usize image_limit){
    let entries::Entry selected=select(ref metadata,root,source_bytes)?;
    return switch(programs::compile(metadata,selected,image_limit)){
        case .ok(v):{.ok(v)}case .err(_):{.err(.Compile)}
    };
}
