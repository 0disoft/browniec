// Isolate Worker round trips with an empty acknowledgment and no VM.
const {chromium} = require("playwright");
const http = require("node:http");
const assert = require("node:assert/strict");

async function main() {
    const server = http.createServer((req, res) => {
        res.writeHead(200, {
            "Content-Type": "text/html",
            "Cross-Origin-Opener-Policy": "same-origin",
            "Cross-Origin-Embedder-Policy": "require-corp"
        }).end("<!doctype html>");
    });
    await new Promise(resolve => server.listen(0, "127.0.0.1", resolve));
    let browser;
    try {
        browser = await chromium.launch({channel:"chrome", headless:true});
        const page = await browser.newPage();
        await page.goto("http://127.0.0.1:" + server.address().port);
        const rows = await page.evaluate(async () => {
            if (!crossOriginIsolated) throw Error("isolated clock required");
            const script = new Blob(["onmessage = e => postMessage(e.data.byteLength)"],
                                    {type:"text/javascript"});
            const url = URL.createObjectURL(script);
            const worker = new Worker(url);
            const sizes = [0, 24, 2400, 24000, 98304];
            const rows = [];
            try {
                for (let i = 0; i < 505; i++) {
                    const size = sizes[i % sizes.length];
                    const buffer = new ArrayBuffer(size);
                    const reply = new Promise((resolve, reject) => {
                        worker.onmessage = e => resolve(e.data);
                        worker.onerror = reject;
                    });
                    const start = performance.now();
                    worker.postMessage(buffer, [buffer]);
                    const actual = await reply;
                    const elapsed = performance.now() - start;
                    if (actual !== size || !buffer.detached) throw Error("transfer failed");
                    if (i >= sizes.length) rows.push([size, elapsed]);
                }
                return rows;
            } finally {
                worker.terminate();
                URL.revokeObjectURL(url);
            }
        });
        assert.equal(rows.length, 500);
        console.log(JSON.stringify({chrome:browser.version(), unit:"ms", rows}));
    } finally {
        await browser?.close();
        server.close();
    }
}
main().catch(error => { console.error(error); process.exitCode = 1; });
