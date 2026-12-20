// Experimental transport only. The caller chooses a trusted module worker.
// A stopped worker never owns the next request, even if an event was queued.
export class Session {
    #url
    #worker
    #generation = 0
    #tick = 0
    #pending
    #closed = false
    #ready = false
    #discarded = 0

    constructor(url) { this.#url = url }
    get generation() { return this.#generation }
    get discarded() { return this.#discarded }

    #stop(reason) {
        const request = this.#pending
        this.#pending = undefined
        this.#ready = false
        this.#worker?.terminate()
        this.#worker = undefined
        if (request) {
            clearTimeout(request.timer)
            request.reject(new Error(reason))
        }
    }

    close() {
        this.#closed = true
        this.#stop('closed')
    }

    #receive(worker, message) {
        const request = this.#pending
        if (!request || worker !== this.#worker ||
            message?.generation !== this.#generation || message.tick !== request.tick) {
            this.#discarded++
            return
        }
        if (performance.now() >= request.deadline) return this.#stop('timeout')
        if (message.status !== 'ok') return this.#stop('worker failure')
        clearTimeout(request.timer)
        this.#pending = undefined
        this.#ready = true
        request.resolve(message.result)
    }

    #send(tick, payload, ms) {
        return new Promise((resolve, reject) => {
            const deadline = performance.now() + ms
            const timer = setTimeout(() => this.#stop('timeout'), ms)
            this.#pending = {tick, deadline, timer, resolve, reject}
            try {
                this.#worker.postMessage({generation: this.#generation, tick, payload})
            } catch {
                this.#stop('invalid message')
            }
        })
    }

    async prepare(ms = 5000) {
        if (this.#closed || this.#worker) throw Error('unavailable')
        if (!Number.isInteger(ms) || ms < 1 || ms > 60000) throw RangeError('deadline')
        if (this.#generation === Number.MAX_SAFE_INTEGER) throw Error('generation exhausted')
        const worker = new Worker(this.#url, {type: 'module'})
        this.#worker = worker
        this.#generation++
        this.#tick = 0
        worker.onmessage = event => this.#receive(worker, event.data)
        worker.onerror = worker.onmessageerror = () => {
            if (worker === this.#worker) this.#stop('worker failure')
        }
        return this.#send(0, null, ms)
    }

    async tick(payload, ms = 1000) {
        if (!this.#ready || this.#pending) throw Error('unavailable')
        if (!Number.isInteger(ms) || ms < 1 || ms > 60000) throw RangeError('deadline')
        if (this.#tick === Number.MAX_SAFE_INTEGER) throw Error('tick exhausted')
        return this.#send(++this.#tick, payload, ms)
    }
}
