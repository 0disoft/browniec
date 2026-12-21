// The host supplies an immutable, reviewed session URL, never a moving link.
export function movementHost() {
    let active, changing = false, generation = 0, last = 0;
    async function change(expected, url, drainMs = 1000) {
        if (changing || expected !== generation || !Number.isSafeInteger(drainMs) ||
            drainMs < 0 || drainMs > 60000) throw Error("invalid transition");
        changing = true;
        let game;
        try {
            const {createMovement} = await import(url);
            game = await createMovement({worker:true,singleWorker:true});
            const x = Int32Array.of(10);
            const probe = await game.advance(x,Int32Array.of(-3),Uint8Array.of(0),5);
            if (probe.stop !== "complete" || x[0] !== 7) throw Error("probe failed");
            const old = active;
            active = {game, pending:null};
            generation++;
            game = undefined;
            if (old) {
                let timer;
                try {
                    if (old.pending) await Promise.race([old.pending.catch(()=>{}),
                        new Promise(done=>{timer=setTimeout(done,drainMs);})]);
                } finally { clearTimeout(timer); old.game.close(); }
            }
            return generation;
        } finally { changing = false; game?.close(); }
    }
    async function advance(id, positions, changes, modes, fuel) {
        const session = active;
        if (!session || session.pending || !Number.isSafeInteger(id) || id <= last)
            throw Error("busy or stale request");
        last = id;
        const staged = new Int32Array(positions);
        try {
            session.pending = session.game.advance(staged,changes,modes,fuel);
            const result = await session.pending;
            if (session !== active) throw Error("retired session");
            if (result.stop === "complete") positions.set(staged);
            return result;
        } finally { session.pending = null; }
    }
    return {change,advance,close() {
        if (changing) throw Error("transition pending");
        active?.game.close();
        active = undefined;
    }};
}
