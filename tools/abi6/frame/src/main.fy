extern C bc6_read_length(cell: i64, width: i64, order: i64, unit: i64, included: i64) -> i64

export extent(cell: i64, width: i64, order: i64, unit: i64, included: i64) -> i64 {
    return unsafe { bc6_read_length(cell, width, order, unit, included) }
}

// Validate the declaration before consulting the enclosing region.
// A negative result from the scalar codec is an impossible wire quantity.
export check_span(bytes: i64, minimum: i64, maximum: i64, remaining: i64, exact: i64) -> i64 {
    if bytes < 0 { return 1 }
    if bytes < minimum { return 2 }
    if bytes > maximum { return 3 }
    if bytes > remaining { return 4 }
    if exact != 0 && bytes < remaining { return 5 }
    return 0
}
