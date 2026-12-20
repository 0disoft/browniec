// Transport control only. Two i64 echoes per row, no Brownie rule evaluation.
import {load} from './fairyc.mjs'

const buffers = new Map([2, 200, 2000].map(n => [n, new BigInt64Array(n)]))
let echo
self.onmessage = async ({data: {generation, tick, payload}}) => {
    try {
        let result
        if (tick === 0) {
            echo = (await load()).fairy_echo
        } else {
            const output = buffers.get(payload.length)
            if (!(payload instanceof BigInt64Array) || !output) throw RangeError()
            for (let i = 0; i < payload.length; i++) output[i] = echo(payload[i])
            // Clone only the active bytes, without detaching the reusable arena.
            result = output
        }
        self.postMessage({generation, tick, status: 'ok', result})
    } catch {
        self.postMessage({generation, tick, status: 'failed'})
    }
}
