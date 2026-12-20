import {Session} from './session.mjs'

function summary(samples) {
    samples.sort((a, b) => a - b)
    const percentile = p => samples[Math.ceil(p * samples.length) - 1]
    return {p50_ms: percentile(.5), p95_ms: percentile(.95)}
}

export async function measure() {
    const results = []
    for (const workers of [1, 2]) {
        const sessions = Array.from({length: workers}, () =>
            new Session(new URL('./batch-worker.mjs', import.meta.url)))
        try {
            const start = performance.now()
            await Promise.all(sessions.map(s => s.prepare()))
            results.push({workers, setup_ms: performance.now() - start})
            for (const rows of [1, 100, 1000]) {
                const input = BigInt64Array.from({length: 2 * rows},
                    (_, i) => i % 2 ? -3n : (1n << 53n) + BigInt(i))
                const output = new BigInt64Array(input.length)
                const samples = [[], []]
                // Amortize Chrome's timer resolution for short round trips.
                const repeats = rows === 1 ? 64 : 8
                const step = workers === 1 ? rows : 1
                // Alternating destinations must never be regrouped by worker.
                const runs = [1, step].map(size => {
                    const list = []
                    for (let i = 0; i < rows; i += size) {
                        list.push([sessions[i % workers], input.slice(2*i, 2*(i+size)), 2*i])
                    }
                    return list
                })
                for (let pair = -4; pair < 32; pair++) {
                    for (let k = 0; k < 2; k++) {
                        const mode = (pair + k) & 1
                        output.fill(0n)
                        const before = performance.now()
                        for (let rep = 0; rep < repeats; rep++) {
                            for (const [session, data, offset] of runs[mode]) {
                                const reply = await session.tick(data)
                                output.set(reply, offset)
                            }
                        }
                        const elapsed = performance.now() - before
                        if (!input.every((value, i) => value === output[i])) throw Error('cell mismatch')
                        if (pair >= 0) samples[mode].push(elapsed / repeats)
                    }
                }
                results.push({workers, rows, repeats, messages: runs[1].length,
                    sequential: summary(samples[0]), grouped: summary(samples[1])})
            }
        } finally {
            for (const s of sessions) s.close()
        }
    }
    return results
}
