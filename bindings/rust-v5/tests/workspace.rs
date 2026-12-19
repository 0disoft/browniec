use brownie_embed::{Approval, Limits, Program};
use std::alloc::{GlobalAlloc, Layout, System};
use std::cell::Cell;

struct Count;
thread_local! {
    static ALLOCATIONS: Cell<usize> = const { Cell::new(0) };
}

// Count only allocations by the test thread, excluding test harness activity.
unsafe impl GlobalAlloc for Count {
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        ALLOCATIONS.with(|n| n.set(n.get() + 1));
        System.alloc(layout)
    }
    unsafe fn dealloc(&self, ptr: *mut u8, layout: Layout) {
        System.dealloc(ptr, layout)
    }
}
#[global_allocator]
static ALLOCATOR: Count = Count;

#[test]
fn batch_into_reuses_all_rust_storage() {
    let p = Program::compile(b"rule plus_one(n: i64): i64 { return n + 1 }").unwrap();
    let limits = Limits {
        fuel: 100,
        deadline_ms: 1000,
        input_bytes: 8,
    };
    let plan = p
        .approve(&Approval {
            digest: p.descriptor().digest,
            generation: 1,
            limits,
        })
        .unwrap();
    let data = 41i64.to_le_bytes();
    let rows = [data.as_slice(); 64];
    let mut work = plan.batch_workspace(rows.len()).unwrap();
    ALLOCATIONS.with(|n| n.set(0));
    for _ in 0..100 {
        let results = plan.execute_batch_into(&limits, &rows, &mut work).unwrap();
        assert_eq!(results.len(), 64);
        assert_eq!(results[63].bits, 42);
    }
    assert_eq!(ALLOCATIONS.with(Cell::get), 0);
    let events = plan.execute_batch(&limits, &rows).unwrap();
    assert_eq!(events.len(), 64);
    assert!(ALLOCATIONS.with(Cell::get) > 0);
}
