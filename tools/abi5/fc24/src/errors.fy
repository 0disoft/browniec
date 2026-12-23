use std.num as num

// The offset stays numeric for v1 consumers. Location records its domain.
// Location tags: 0 source byte, 1 instruction index, 2 absent.
export instruction_location() -> u8{return 1}
export absent_location() -> u8{return 2}
// Kind18 is the distinct compiler must_use_result diagnostic.
export deadline_kind() -> u8{return 30}
export memory_limit_kind() -> u8{return 32}
export cancelled_kind() -> u8{return 33}
export output_io_kind() -> u8{return 34}
export output_encoding_kind() -> u8{return 35}
export engine_poisoned_kind() -> u8{return 36}
export host_failure_kind() -> u8{return 37}
// Internal typed compiler marker; Engine converts it to a source limit diagnostic.
export compile_depth_kind() -> u8{return 38}
export worker_io_kind() -> u8{return 39}
// Detail fills part of the alignment padding before offset on the native targets.
export struct Error { kind: u8
 location: u8
 expected: u8
 actual: u8
 related_low: u8
 related_high: u8
 declaration: u8
 offset: usize }
export parameter_declaration() -> u8{return 0}
export function_declaration() -> u8{return 1}
export local_type_declaration() -> u8{return 2}
export make(kind: u8, offset: usize) -> Error {
    return Error{kind:kind,location:0,expected:0,actual:0,related_low:0,related_high:0,declaration:parameter_declaration(),offset:offset}
}
export project_sources_limit(maximum: usize,actual: usize) -> Error{
    var error: Error=absent(4,0)
    upper: i64=switch(num.i64_from_usize(maximum)){case .ok(n):{n}case .err(_):{return error}}
    count: i64=switch(num.i64_from_usize(actual)){case .ok(n):{n}case .err(_):{return error}}
    limit: u8=switch(num.u8_from_i64(upper)){case .ok(n):{n}case .err(_):{return error}}
    received: u8=switch(num.u8_from_i64(count)){case .ok(n):{n}case .err(_):{return error}}
    error.expected=limit
error.actual=received
    return error
}
export has_project_sources_limit(error: Error) -> bool{return error.kind==4 && error.expected!=0}
export argument_type(at: usize,expected: u8,actual: u8,declaration: usize) -> Error{
    return scalar_type(at,expected,actual,declaration,parameter_declaration())
}
export return_type(at: usize,expected: u8,actual: u8,declaration: usize) -> Error{
    return scalar_type(at,expected,actual,declaration,function_declaration())
}
export initializer_type(at: usize,expected: u8,actual: u8,declaration: usize) -> Error{
    return scalar_type(at,expected,actual,declaration,local_type_declaration())
}
scalar_type(at: usize,expected: u8,actual: u8,declaration: usize,role: u8) -> Error{
    var error: Error=make(3,at)
    wide: i64=switch(num.i64_from_usize(declaration)){case .ok(n):{n} case .err(_):{return error}}
    low: u8=switch(num.u8_from_i64(wide%256)){case .ok(n):{n} case .err(_):{return error}}
    high: u8=switch(num.u8_from_i64(wide/256)){case .ok(n):{n} case .err(_):{return error}}
    error.expected=expected
    error.actual=actual
    error.related_low=low
    error.related_high=high
    error.declaration=role
    return error
}
export related_offset(error: Error) -> usize{
    return error.related_low as usize+256*(error.related_high as usize)
}
// The instruction index is zero-based; 0 is a valid location.
// JSON v1 keeps the index in byte_offset for compatibility.
export instruction(pc: usize) -> Error{
    var error: Error=make(5,pc)
error.location=instruction_location()
return error
}
export absent(kind: u8,legacy_offset: usize) -> Error{
    var error: Error=make(kind,legacy_offset)
error.location=absent_location()
return error
}
