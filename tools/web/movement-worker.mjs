import {createMovement} from "./movement.mjs";

// Direct movement owns two distinct Wasm instances and their private plans.
const game = await createMovement();
const x = new Int32Array(1), dx = new Int32Array(1), mode = new Uint8Array(1);
self.onmessage = async ({data})=>{
    const {id,budget,grouped} = data;
    let {positions,changes,operations} = data;
    try {
        if (data.single) {
            x[0] = positions;
            dx[0] = changes;
            mode[0] = operations;
            positions = x;
            changes = dx;
            operations = mode;
        }
        const report = await game.advance(positions,changes,operations,budget,{grouped});
        if (report.stop==="complete") {
            if (data.single) return self.postMessage({id,report,positions:x[0]});
            self.postMessage({id,report,positions},[positions.buffer]);
        } else {
            self.postMessage({id,report});
        }
    } catch {
        self.postMessage({id,failure:true});
        self.close();
    }
};
self.postMessage({id:0,ready:true});
