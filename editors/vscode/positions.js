'use strict';

function boundary(bytes, offset, roundUp) {
  if (offset === bytes.length || (bytes[offset] & 0xc0) !== 0x80) return offset;
  let start = offset;
  while (start > 0 && offset - start < 4 && (bytes[start] & 0xc0) === 0x80) --start;
  const lead = bytes[start];
  const width = lead >= 0xc2 && lead <= 0xdf ? 2 : lead >= 0xe0 && lead <= 0xef ? 3
    : lead >= 0xf0 && lead <= 0xf4 ? 4 : 0;
  const end = start + width;
  if (end <= offset || end > bytes.length || !bytes.subarray(start + 1, end).every(byte => (byte & 0xc0) === 0x80)) {
    return offset;
  }
  return roundUp ? end : start;
}

function position(bytes, offset) {
  // Offset at LF in CRLF still points to the end of the preceding line.
  const end = bytes[offset] === 10 && bytes[offset - 1] === 13 ? offset - 1 : offset;
  const prefix = bytes.toString('utf8', 0, end);
  const lines = prefix.replace(/^\uFEFF/, '').split(/\r\n|\r|\n/);
  return { line: lines.length - 1, character: lines.at(-1).length };
}

function sourceRange(bytes, location) {
  const offset = location.offset;
  if (!Number.isSafeInteger(offset) || offset < 0 || offset > bytes.length) return null;
  const start = boundary(bytes, offset, false);
  let end = location.end_offset;
  if (end === undefined) {
    const codePoint = bytes.toString('utf8', start, start + 4).codePointAt(0);
    end = start + (codePoint === undefined || codePoint === 10 || codePoint === 13
      ? 0 : Math.min(bytes.length - start, Buffer.byteLength(String.fromCodePoint(codePoint))));
  }
  if (!Number.isSafeInteger(end) || end < offset || end > bytes.length) return null;
  return [position(bytes, start), position(bytes, end === offset ? start : boundary(bytes, end, true))];
}

module.exports = { sourceRange };
