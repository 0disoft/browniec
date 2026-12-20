const assert = require('node:assert/strict')
const fs = require('node:fs')
const http = require('node:http')
const path = require('node:path')
const {chromium} = require('playwright')

const site = process.argv[2]
const record = JSON.parse(fs.readFileSync(path.join(site, 'build.json')))
assert.deepEqual(record.exports, ['fairy_echo'])
assert.deepEqual(record.imports, [])
assert.equal(record.memoryBytes, 16 << 20)
assert.ok(record.arguments.includes('-sALLOW_MEMORY_GROWTH=0'))
const files = new Map()
for (const name of ['fairyc.wasm', 'fairyc.mjs', 'session.mjs', 'echo-worker.mjs', 'batch-worker.mjs', 'batch.mjs']) {
    const bytes = fs.readFileSync(path.join(name.startsWith('fairyc.') ? site : __dirname, name))
    if (name.startsWith('fairyc.')) {
        assert.equal(require('node:crypto').createHash('sha256').update(bytes).digest('hex'), record.sha256[name])
    }
    files.set('/' + name, bytes)
}
const server = http.createServer((req, res) => {
    if (req.url === '/') {
        res.setHeader('Content-Type', 'text/html')
        return res.end('<!doctype html>')
    }
    if (!files.has(req.url)) {
        res.writeHead(404)
        return res.end()
    }
    res.setHeader('Content-Type', req.url.endsWith('.mjs') ? 'text/javascript' : 'application/wasm')
    res.end(files.get(req.url))
})

server.listen(0, '127.0.0.1', async () => {
    let browser
    try {
        browser = await chromium.launch({channel: 'chrome', headless: true})
        const page = await browser.newPage()
        await page.goto('http://127.0.0.1:' + server.address().port)
        if (process.argv[3] === '--batch') {
            const measurements = await page.evaluate(async () => (await import('./batch.mjs')).measure())
            console.log(JSON.stringify({chrome: browser.version(), measurements}))
            return
        }
        const report = await page.evaluate(async () => {
            const {Session} = await import('./session.mjs')
            const s = new Session(new URL('./echo-worker.mjs', location.href))
            async function rejected(promise, reason) {
                try { await promise } catch (e) {
                    if (e.message === reason) return
                    throw e
                }
                throw Error('expected ' + reason)
            }
            try {
                await rejected(s.prepare(150), 'timeout')
                await rejected(s.prepare(), 'worker failure')
                await rejected(s.tick({value: 0n}), 'unavailable')
                const initial = await s.prepare()
                const first = await s.tick({value: 7n})
                const second = await s.tick({stale: true, value: 1n << 63n})
                const blocked = s.tick({stall: true, value: 99n}, 100)
                await rejected(s.tick({value: 9n}), 'unavailable')
                await rejected(blocked, 'timeout')
                await rejected(s.tick({value: 10n}), 'unavailable')
                const restored = await s.prepare()
                const next = await s.tick({stale: true, value: (1n << 64n) - 1n})
                const pending = s.tick({value: 11n})
                s.close()
                await rejected(pending, 'closed')
                await rejected(s.prepare(), 'unavailable')
                return {initial, first, second, restored, next, generation: s.generation, discarded: s.discarded}
            } finally {
                s.close()
            }
        })
        assert.deepEqual(report, {
            initial: 0, first: {value: 7n, calls: 1, tick: 1},
            second: {value: 1n << 63n, calls: 2, tick: 2},
            restored: 0, next: {value: (1n << 64n) - 1n, calls: 1, tick: 1},
            generation: 4, discarded: 3
        })
        console.log('PASS Chrome', browser.version(), 'Fairy echo Worker load failure, timeouts, restart, stale replies, no replay and close')
    } finally {
        await browser?.close()
        server.close()
    }
})
