// One monotonic deadline for a whole tick, including staging and publication.
export function tickDeadline(tickTimeoutMs) {
    if (tickTimeoutMs === undefined) return () => Infinity;
    if (!Number.isInteger(tickTimeoutMs) || tickTimeoutMs < 1 || tickTimeoutMs > 60000)
        throw RangeError("tickTimeoutMs must be 1..60000");
    const end = performance.now() + tickTimeoutMs;
    return () => {
        const remaining = end - performance.now();
        if (remaining <= 0) throw new DOMException("tick deadline exceeded","TimeoutError");
        return remaining;
    };
}
