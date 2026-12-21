// Explicit capture after settlement. The caller supplies references, never
// the starting positions or deltas. This module has no execution or file API.
import {rule} from "./movement.mjs";

export const movementSources = Object.freeze({add:rule,sub:rule.replace("x + dx","x - dx")});

export function movementCase(refs,modes,budget,report,committedPositions) {
    if (!Array.isArray(refs) || !(modes instanceof Uint8Array) ||
        modes.length<1 || modes.length>4096 || refs.length!==modes.length ||
        !Number.isInteger(budget) || budget<0 || budget>0xffffffff)
        throw TypeError("invalid movement case");
    const steps = Array.from(modes,(mode,i)=>{
        const input = refs[i];
        if (typeof input!=="string" || !/^[a-zA-Z0-9_][a-zA-Z0-9_.-]{0,95}$/.test(input) ||
            mode>3 || (!i && mode>1)) throw TypeError("invalid movement step");
        return {plan:mode&1 ? "sub" : "add",input,cap:5,previous:mode>=2 ? "x" : null};
    });
    const tick = {schema:"brownie.tick/1",fuel:String(budget),steps};
    if (report instanceof DOMException && report.name==="TimeoutError")
        return {tick,observed:{stop:"deadline",index:null,spent:0,unknown:true,
            committed:false,error:6,reason:null,offset:null,values:[]}};
    const {stop,completed,spent,index,error,offset} = report;
    const committed = stop==="complete", trap = stop==="rule";
    if (!Number.isInteger(completed) || completed<0 || completed>steps.length ||
        !Number.isInteger(spent) || spent<0 || spent>budget ||
        (committed && (completed!==steps.length || !(committedPositions instanceof Int32Array) ||
            committedPositions.length!==steps.length)) ||
        (trap && (completed<1 || index!==completed-1 || error!==6 || !Number.isInteger(offset))) ||
        (stop==="fuel" && completed===steps.length) ||
        (!committed && !trap && stop!=="fuel")) throw TypeError("invalid movement report");
    return {tick,observed:{stop:committed ? "complete" : trap ? "trap" : "deferred",
        index:trap ? index : completed,spent,unknown:false,committed,error:trap ? error : 0,
        reason:null,offset:trap ? offset : null,values:committed ? Array.from(committedPositions,String) : []}};
}
