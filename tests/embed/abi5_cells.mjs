// Read the unmodified engine event stream from abi5_cells --dump.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const events = readFileSync(0);
const patterns = [
  0n, (1n << 64n) - 1n, 1n << 31n, (1n << 32n) - 1n, 1n << 32n,
  (1n << 53n) + 1n, (1n << 63n) - 1n, 1n << 63n, 0x89abcdef01234567n,
];
assert.equal(events.length, 3 * patterns.length * 104);
let offset = events.byteOffset;
for (const type of ['i64', 'u64', 'index']) {
  for (const expected of patterns) {
    const view = new DataView(events.buffer, offset, 104);
    const lo = BigInt(view.getUint32(16, true));
    const hi = BigInt(view.getUint32(20, true));
    const bits = (hi << 32n) | lo;
    assert.equal(bits, expected);
    assert.equal(view.getBigUint64(24, true), 5n);
    if (type === 'i64') {
      assert.equal(view.getBigInt64(16, true), BigInt.asIntN(64, expected));
    } else {
      assert.equal(view.getBigUint64(16, true), expected);
    }
    offset += 104;
  }
}
console.log('PASS DataView and BigInt decoding of 27 engine events');
