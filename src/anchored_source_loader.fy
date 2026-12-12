module anchored_source_loader;
import source_snapshot as sources;
import std::bytes as bytes;

// Native adapter. No Fairy resource layout crosses the C boundary.
@ffi_borrow(root) @ffi_owned(Result)
unsafe extern C fn ptr mut void bc_asl_open(ptr u8 root,usize length);
@ffi_borrow(path) @ffi_borrow(out) @ffi_borrow(used) @ffi_borrow(status) @ffi_owned(Result)
unsafe extern C fn ptr mut void bc_asl_open_project(ptr u8 path,usize length,ptr mut u8 out,
    usize capacity,ptr mut usize used,ptr mut u32 status);
@ffi_borrow(owner) @ffi_borrow(name)
unsafe extern C fn u32 bc_asl_member(ptr mut void owner,ptr u8 name,usize length);
@ffi_borrow(owner)
unsafe extern C fn u32 bc_asl_collect_with_files(ptr mut void owner,usize source_bytes,usize deadline,usize files);
@ffi_borrow(owner)
unsafe extern C fn u32 bc_asl_collect_wide(ptr mut void owner,usize limit,usize member_limit,usize deadline);
@ffi_borrow(owner) @ffi_borrow(out)
unsafe extern C fn usize bc_asl_copy(ptr mut void owner,usize index,u32 part,ptr mut u8 out,usize capacity);
@ffi_consume(owner)
unsafe extern C fn void bc_asl_close(ptr mut void owner);
resource Directory {
    ptr mut void handle;
    cleanup { if(this.handle!=null){unsafe {bc_asl_close(this.handle)};} }
}
pub resource Root { Directory directory; usize manifest_bytes; cleanup { } }
pub enum Error { Request; Native; Admission; Limit; Deadline; }
pub enum ProjectOpen { Input; Limit; Allocation; }

pub fn Result<Root,ProjectOpen> open_project(ref u8[] path,ref mut u8[] data){
    var usize used=0;var u32 status=0;
    let ptr mut void owner=unsafe{bc_asl_open_project(path as ptr u8,path.len,data as ptr mut u8,
        data.len,ref mut used as ptr mut usize,ref mut status as ptr mut u32)};
    let Directory directory=Directory{.handle=owner};
    if(directory.handle==null){
        return .err(if(status==3){.Limit}else if(status==9){.Allocation}else{.Input});
    }
    assert(used<=data.len);
    return .ok(Root{.directory=directory,.manifest_bytes=used});
}
pub fn usize manifest_bytes(ref Root root){return root.manifest_bytes;}

// Packed names use exclusive end offsets. Validate before opening the root.
fn bool valid(ref u8[] names,ref usize[] ends,usize source_bytes,usize name_bytes,usize files){
    let usize standard=sources::file_limit();let usize expanded=sources::expanded_file_limit();
    let usize paths=if(files==standard){3840}else{4096};
    if((files!=standard && files!=expanded) || ends.len==0 || ends.len>files ||
        names.len>paths || source_bytes>4096 || name_bytes>4096){return false;}
    var usize begin=0;var usize i=0;
    while(i<ends.len){
        if(ends[i]<=begin || ends[i]>names.len || ends[i]-begin>240){return false;}
        begin=ends[i];i+=1;
    }
    return begin==names.len;
}
pub fn Result<sources::Snapshot,Error> load(ref u8[] root,ref u8[] names,ref usize[] ends,
                                           usize source_bytes,usize name_bytes){
    return load_until(root,names,ends,source_bytes,name_bytes,0);
}
pub fn Result<sources::Snapshot,Error> load_until(ref u8[] root,ref u8[] names,ref usize[] ends,
                                                 usize source_bytes,usize name_bytes,usize deadline){
    let usize files=sources::file_limit();
    if(!valid(names,ends,source_bytes,name_bytes,files)){return .err(.Request);}
    let ptr mut void address=unsafe {bc_asl_open(root as ptr u8,root.len)};
    let Directory directory=Directory{.handle=address};
    if(directory.handle==null){return .err(.Native);}
    var Root owner=Root{.directory=directory,.manifest_bytes=0};
    return collect(ref mut owner,names,ends,source_bytes,name_bytes,deadline,files);
}
pub fn Result<sources::Snapshot,Error> load_from(ref mut Root owner,ref u8[] names,ref usize[] ends,
                                                usize source_bytes,usize name_bytes){
    return load_from_until(owner,names,ends,source_bytes,name_bytes,0);
}
pub fn Result<sources::Snapshot,Error> load_from_until(ref mut Root owner,ref u8[] names,ref usize[] ends,
                                                      usize source_bytes,usize name_bytes,usize deadline){
    return load_from_with_files(owner,names,ends,source_bytes,name_bytes,deadline,sources::file_limit());
}
pub fn Result<sources::Snapshot,Error> load_from_with_files(ref mut Root owner,ref u8[] names,ref usize[] ends,
    usize source_bytes,usize name_bytes,usize deadline,usize files){
    if(!valid(names,ends,source_bytes,name_bytes,files)){return .err(.Request);}
    return collect(owner,names,ends,source_bytes,name_bytes,deadline,files);
}
fn Result<sources::Snapshot,Error> collect(ref mut Root owner,ref u8[] names,ref usize[] ends,
                                          usize source_bytes,usize name_bytes,usize deadline,usize files){
    discard register(owner,names,ends)?;
    let u32 status=unsafe {bc_asl_collect_with_files(owner.directory.handle,source_bytes,deadline,files)};
    if(status!=0){return .err(collect_error(status));}
    return copy_with_files(owner,ends.len,source_bytes,name_bytes,files);
}
fn Result<usize,Error> register(ref mut Root owner,ref u8[] names,ref usize[] ends){
    var usize begin=0;var usize i=0;
    while(i<ends.len){
        let ref u8[] name=names[begin..ends[i]];
        if(unsafe {bc_asl_member(owner.directory.handle,name as ptr u8,name.len)}!=0){return .err(.Native);}
        begin=ends[i];i+=1;
    }
    return .ok(i);
}
fn Error collect_error(u32 status){return if(status==3){.Limit}else if(status==11){.Deadline}else{.Native};}
pub fn Result<sources::Snapshot,Error> load_wide(ref mut Root owner,ref u8[] names,ref usize[] ends,
    usize name_bytes,usize limit,usize member_limit,usize deadline){
    if(limit>sources::wide_limit() || !valid(names,ends,0,name_bytes,sources::file_limit())){return .err(.Request);}
    discard register(owner,names,ends)?;
    let u32 status=unsafe{bc_asl_collect_wide(owner.directory.handle,limit,member_limit,deadline)};
    if(status!=0){return .err(collect_error(status));}
    var sources::Builder builder=switch(sources::wide_builder(name_bytes)){
        case .ok(v):{v}case .err(_):{return .err(.Admission);}
    };
    var bytes::Buffer data=bytes::empty();
    if(!bytes::resize_zeroed(ref mut data,limit).is_ok){return .err(.Admission);}
    var u8[240] name=[0;240];var usize i=0;
    while(i<ends.len){
        let usize at=sources::source_bytes(ref builder);
        let usize length=unsafe{bc_asl_copy(owner.directory.handle,i,0,ref mut name[..] as ptr mut u8,240)};
        if(length==0 || length>240){return .err(.Native);}
        let usize copied=copy_payload(owner,i,at,ref mut data);
        if(copied>limit-at){return .err(.Native);}
        if(!sources::record_wide(ref mut builder,ref data,ref name[..length],copied).is_ok){return .err(.Admission);}
        i+=1;
    }
    return switch(sources::freeze_wide(ref builder,data)){case .ok(v):{.ok(v)}case .err(_):{.err(.Admission)}};
}
fn usize copy_payload(ref Root owner,usize row,usize at,ref mut bytes::Buffer data){
    let ref mut u8[] target=bytes::view_mut(data);
    let usize length=target.len-at;
    return unsafe{bc_asl_copy(owner.directory.handle,row,1,target[at..target.len] as ptr mut u8,length)};
}

// Copies the bounded, already acquired bytes for source diagnostics.
pub fn Result<sources::Snapshot,Error> copy_collected(ref Root owner,usize count,usize source_bytes,usize name_bytes){
    return copy_with_files(owner,count,source_bytes,name_bytes,sources::file_limit());
}
fn Result<sources::Snapshot,Error> copy_with_files(ref Root owner,usize count,usize source_bytes,usize name_bytes,usize files){
    if(count==0 || count>files){return .err(.Request);}
    var sources::Builder builder=switch(sources::builder(source_bytes,name_bytes)){
        case .ok(v):{v}case .err(_):{return .err(.Admission);}
    };
    var u8[240] name=[0;240];var u8[4096] data=[0;4096];var usize i=0;
    while(i<count){
        let usize nl=unsafe {bc_asl_copy(owner.directory.handle,i,0,ref mut name[..] as ptr mut u8,240)};
        let usize dl=unsafe {bc_asl_copy(owner.directory.handle,i,1,ref mut data[..] as ptr mut u8,4096)};
        if(nl==0 || nl>240 || dl>4096){return .err(.Native);}
        if(!sources::add_with_files(ref mut builder,ref name[..nl],ref data[..dl],files).is_ok){return .err(.Admission);}
        i+=1;
    }
    return switch(sources::freeze_with_files(ref builder,files)){
        case .ok(v):{.ok(v)}case .err(_):{.err(.Admission)}
    };
}
