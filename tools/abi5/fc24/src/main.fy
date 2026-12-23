// Keep the pinned SDK module set after removing legacy static_image.
use std.vec as vec
use ir as ir
use compiler as compiler
use vm as vm
use proof as proof
use migration as migration
use bridge as bridge
use layouts as layouts

extern C bc5_marker(index: u32)
@ffi_borrow(Result)
extern C bc5_witness() -> *const u8

encoded_instruction() -> ir.Encoded{return ir.encode(ir.instruction(),0,0,0)}

main() -> i32{
    unsafe{bc5_marker(1)}
    var p: ir.Workspace=ir.empty()
    data: *const u8=unsafe{bc5_witness()}
    unsafe{bc5_marker(2)}
    discard compiler.compile(edit  p,data,1)
    var r: [1]i64=[0 repeat 1]
    var base: [1]usize=[0 repeat 1]
    var lengths: [1]usize=[0 repeat 1]
    var present: [1]u8=[0 repeat 1]
    var stack: [1]usize=[0 repeat 1]
    r_view: edit []i64=edit  r[..]
    base_view: edit []usize=edit  base[..]
    lengths_view: edit []usize=edit  lengths[..]
    present_view: edit []u8=edit  present[..]
    stack_view: edit []usize=edit  stack[..]
    var witness: [1]ir.Encoded=[encoded_instruction() repeat 1]
    code: view []ir.Encoded=view witness[..]
    constants: view []i64=view p.constants[..]
    sites: view []usize=view p.sites[..]
    functions: view []ir.Function=view p.fnlist[..]
    unsafe{bc5_marker(3)}
    discard vm.execute(code,constants,sites,functions,data,1,1,1,0,0,r_view,base_view,lengths_view,present_view,stack_view)
    var candidate: [4096]u8=[0 repeat 4096]
    target: edit []u8=edit  candidate[..]
    unsafe{bc5_marker(4)}
    discard migration.convert(data,1,target)
    var trace: [1]usize=[0 repeat 1]
    view_trace: edit []usize=edit  trace[..0]
    unsafe{bc5_marker(5)}
    discard proof.analyze(code,constants,sites,functions,1,view_trace,constants)
    var header: [32]usize=[0 repeat 32]
    var digest: [64]u8=[0 repeat 64]
    h: edit []usize=edit  header[..]
    d: edit []u8=edit  digest[..]
    unsafe{bc5_marker(6)}
    discard bridge.describe(view p,h,d)
    var ops: [1]ir.Encoded=[encoded_instruction() repeat 1]
    var fun: [1]ir.Function=[ir.function() repeat 1]
    op_view: edit []ir.Encoded=edit  ops[..]
    fn_view: edit []ir.Function=edit  fun[..]
    dest: edit []usize=edit  header[..]
    pool: edit []i64=edit  r[..]
    var sizes: [4]usize=[0 repeat 4]
    shape: edit []usize=edit  sizes[..]
    unsafe{bc5_marker(7)}
    discard bridge.freeze(view p,op_view,pool,dest,fn_view,shape)
    unsafe{bc5_marker(8)}
    discard encoded_instruction()
    unsafe{bc5_marker(9)}
    discard ir.function()
    info: edit []usize=edit  header[..]
    unsafe{bc5_marker(10)}
    discard layouts.describe(data,1,info)
    return 0
}
