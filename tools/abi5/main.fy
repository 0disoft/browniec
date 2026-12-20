module main;

// Keep the pinned SDK module set after removing legacy static_image.
import std::vec as vec;
import ir as ir;
import compiler as compiler;
import vm as vm;
import proof as proof;
import migration as migration;
import bridge as bridge;
import layouts as layouts;

unsafe extern C fn void bc5_marker(u32 index);
@ffi_borrow(Result)
unsafe extern C fn ptr u8 bc5_witness();

fn ir::Encoded encoded_instruction(){return ir::encode(ir::instruction(),0,0,0);}

fn i32 main(){
    unsafe{bc5_marker(1)};
    var ir::Workspace p=ir::empty();
    let ptr u8 data=unsafe{bc5_witness()};
    unsafe{bc5_marker(2)};
    discard compiler::compile(ref mut p,data,1);
    var i64[1] r=[0;1];
    var usize[1] base=[0;1];
    var usize[1] lengths=[0;1];
    var u8[1] present=[0;1];
    var usize[1] stack=[0;1];
    let ref mut i64[] r_view=ref mut r[..];
    let ref mut usize[] base_view=ref mut base[..];
    let ref mut usize[] lengths_view=ref mut lengths[..];
    let ref mut u8[] present_view=ref mut present[..];
    let ref mut usize[] stack_view=ref mut stack[..];
    var ir::Encoded[1] witness=[encoded_instruction();1];
    let ref ir::Encoded[] code=ref witness[..];
    let ref i64[] constants=ref p.constants[..];
    let ref usize[] sites=ref p.sites[..];
    let ref ir::Function[] functions=ref p.fnlist[..];
    unsafe{bc5_marker(3)};
    discard vm::execute(code,constants,sites,functions,data,1,1,1,0,0,r_view,base_view,lengths_view,present_view,stack_view);
    var u8[4096] candidate=[0;4096];
    let ref mut u8[] target=ref mut candidate[..];
    unsafe{bc5_marker(4)};
    discard migration::convert(data,1,target);
    var usize[1] trace=[0;1];
    let ref mut usize[] view_trace=ref mut trace[..0];
    unsafe{bc5_marker(5)};
    discard proof::analyze(code,constants,sites,functions,1,view_trace,constants);
    var usize[32] header=[0;32];
    var u8[64] digest=[0;64];
    let ref mut usize[] h=ref mut header[..];
    let ref mut u8[] d=ref mut digest[..];
    unsafe{bc5_marker(6)};
    discard bridge::describe(ref p,h,d);
    var ir::Encoded[1] ops=[encoded_instruction();1];
    var ir::Function[1] fun=[ir::function();1];
    let ref mut ir::Encoded[] op_view=ref mut ops[..];
    let ref mut ir::Function[] fn_view=ref mut fun[..];
    let ref mut usize[] dest=ref mut header[..];
    let ref mut i64[] pool=ref mut r[..];
    var usize[4] sizes=[0;4];
    let ref mut usize[] shape=ref mut sizes[..];
    unsafe{bc5_marker(7)};
    discard bridge::freeze(ref p,op_view,pool,dest,fn_view,shape);
    unsafe{bc5_marker(8)};
    discard encoded_instruction();
    unsafe{bc5_marker(9)};
    discard ir::function();
    let ref mut usize[] info=ref mut header[..];
    unsafe{bc5_marker(10)};
    discard layouts::describe(data,1,info);
    return 0;
}
