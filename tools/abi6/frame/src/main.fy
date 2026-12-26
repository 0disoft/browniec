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

// Packet fields: version, kind, flags, sequence, status, count, tag,
// length and data. Zero finishes a branch. Codes 101..105 reject it.
export advance(field: i64, value: i64, version: i64, kind: i64,
               more: i64, max_items: i64, max_data: i64) -> i64 {
    if field == 1 {
        if value != 1 && value != 2 { return 101 }
        return 2
    }
    if field == 2 {
        if value != 1 && value != 2 { return 102 }
        if version == 2 { return 3 }
    }
    if field == 3 {
        if value > 1 { return 103 }
        if value == 1 { return 4 }
    }
    if field == 2 || field == 3 || field == 4 {
        if kind == 2 { return 5 }
        return 6
    }
    if field == 5 { return 0 }
    if field == 6 {
        if value > max_items { return 104 }
        if value == 0 { return 0 }
        return 7
    }
    if field == 7 { return 8 }
    if field == 8 {
        if value > max_data { return 105 }
        return 9
    }
    if more != 0 { return 7 }
    return 0
}

// Both operands are completed decision tags. A lower stable rule ID wins
// ties between matching votes. No match never creates an explanation.
export policy_wins(previous: i64, prior_id: i64, vote: i64, node: i64) -> i64 {
    if vote == 4 { return 0 }
    if previous == 4 { return 1 }
    if vote == previous {
        if node < prior_id { return 1 }
        return 0
    }
    if vote == 3 { return 1 }
    return 0
}

// An absent wire field must never become a policy fact through zero padding.
// Item slots start at 10 with a stride of eight (tag, length, six bytes).
export slot_present(slot: i64, version: i64, kind: i64, sequence: i64,
                    count: i64, length: i64, item: i64, byte_index: i64) -> i64 {
    if slot == 3 && version != 2 { return 0 }
    if slot == 5 && sequence == 0 { return 0 }
    if slot == 6 && kind != 2 { return 0 }
    if slot >= 7 && kind != 1 { return 0 }
    if slot >= 10 {
        if item >= count { return 0 }
        if byte_index >= length { return 0 }
    }
    return 1
}

// The closed tagged layout has two branches, each with a stride of two.
// Only complete fields inside the current borrow can use unaligned lanes.
export segment_width(tag: i64, span: i64, available: i64, enabled: i64) -> i64 {
    if tag != 1 && tag != 2 { return 0 }
    if enabled == 0 || span < 128 { return 1 }
    if available == 32 { return 32 }
    if available == 16 { return 16 }
    return 1
}
