module cells;

import errors as errors;

// Linux AMD64 specialization of src/cells.fy. The register representation
// is total in both directions. Numeric range checks belong to the caller.
unsafe extern C fn i64 bc3_cell_pack(usize bits);
unsafe extern C fn usize bc3_cell_unpack(i64 cell);

pub fn Result<i64,errors::Error> pack(usize value,usize offset) {
    discard offset;
    return .ok(unsafe{bc3_cell_pack(value)});
}

pub fn Result<usize,errors::Error> unpack(i64 value,usize offset) {
    discard offset;
    return .ok(unsafe{bc3_cell_unpack(value)});
}
