module cli_input;

import errors as errors;
import std::fs as fs;
import std::process as process;
import std::text as text;

unsafe extern C fn u32 bc_cli_windows_features();
@ffi_borrow(path) @ffi_borrow(data) @ffi_borrow(used)
unsafe extern C fn u32 bc_linux_cli_read_source(ptr u8 path,usize length,ptr mut u8 data,usize limit,ptr mut usize used);

pub struct Source { u8[4096] data; usize length; }

fn Result<Source,errors::Error> read_linux_source(ref u8[] path){
    var Source source=Source{.data=[0;4096],.length=0};
    var usize used=0;
    let u32 status=unsafe{bc_linux_cli_read_source(path as ptr u8,path.len,
        ref mut source.data[..] as ptr mut u8,4096,ref mut used as ptr mut usize)};
    if(status==2){return .err(errors::make(4,4096));}
    if(status!=0){return .err(errors::absent(9,0));}
    source.length=used;
    return .ok(source);
}

// Read only a selected local disk file. This is not a restricted source collector.
@effects(filesystem)
pub fn Result<Source, errors::Error> read_source(usize argument) {
    var u8[4096] path = [0; 4096];
    let usize length = switch (process::arg(argument, ref mut path)) {
        case .ok(n): { n } case .err(_): { return .err(errors::absent(9, 0)); }
    };
    let ref u8[] path_view = ref path;
    let ref str name = switch (text::validate_utf8(path_view[..length])) {
        case .ok(value): { value } case .err(_): { return .err(errors::absent(9, 0)); }
    };
    if(unsafe{bc_cli_windows_features()}==0){return read_linux_source(path_view[..length]);}
    var fs::File file = switch (fs::open_read_utf8(name)) {
        case .ok(value): { value } case .err(_): { return .err(errors::absent(9, 0)); }
    };
    let bool disk = switch (fs::kind(ref file)) {
        case .ok(kind): { fs::kind_is_disk(kind) } case .err(_): { false }
    };
    if (!disk) { return .err(errors::absent(9, 0)); }
    var Source source = Source { .data = [0; 4096], .length = 0 };
    var usize used = 0;
    while (used < 4096) {
        let usize read = switch (fs::read(ref mut file, ref mut source.data[used..])) {
            case .ok(n): { n } case .err(_): { return .err(errors::absent(9, used)); }
        };
        if (read == 0) { source.length = used; return .ok(source); }
        used += read;
    }
    var u8[1] extra = [0; 1];
    let usize tail = switch (fs::read(ref mut file, ref mut extra)) {
        case .ok(n): { n } case .err(_): { return .err(errors::absent(9, used)); }
    };
    if (tail != 0) { return .err(errors::make(4, used)); }
    source.length = used;
    return .ok(source);
}
