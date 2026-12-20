// Fault injection is confined to the Fairy echo control, outside the SDK.
import {load} from './fairyc.mjs'

let api
let calls = 0
let prior
self.onmessage = async ({data: {generation, tick, payload}}) => {
    const reply = {generation, tick, status: 'ok'}
    if (tick === 0) {
        try {
            if (generation === 1) return // Simulate a stalled preparation.
            if (generation === 2) {
                api = await load(new URL('./missing.wasm', import.meta.url))
            } else {
                api = await load()
            }
            self.postMessage({...reply, result: calls})
        } catch {
            self.postMessage({...reply, status: 'failed'})
        }
        return
    }
    calls++
    if (payload.stall) {
        // Hold this worker past the host deadline, even without a JS timer.
        const end = performance.now() + 2000
        while (performance.now() < end) api.fairy_echo(0n)
    }
    if (payload.stale) {
        if (prior) self.postMessage(prior)
        self.postMessage({...reply, generation: generation - 1, result: 'stale'})
    }
    const value = api.fairy_echo(BigInt.asIntN(64, payload.value))
    prior = {...reply, result: {value: BigInt.asUintN(64, value), calls, tick}}
    self.postMessage(prior)
}
