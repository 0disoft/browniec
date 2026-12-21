import type {Plan, Snapshot, Step, TypedPlanSession, TypedWorker, TickDiagnostic} from "./typed-client.mjs";

export type RecordingStep = Step & {input:string};
export interface RecordingOptions {
    tickFuel:bigint;
    tickTimeoutMs:number;
    signal?:AbortSignal;
    includeInputs?:boolean;
}
export interface Recording {
    tick:{schema:"brownie.tick/1";fuel:string;steps:{plan:string;input:string;cap:number;previous:null}[]};
    bindings:Record<string,object>;
    diagnostics:TickDiagnostic[];
    inputs?:Record<string,object>;
    observed:null | {stop:"complete"|"fail"|"trap"|"deferred";index:number;spent:number;
        unknown:false;committed:boolean;error:number;reason:string|null;offset:number|null;values:(boolean|string)[]};
    unavailable:string|null;
}
export function recordWorkerTick(worker:TypedPlanSession,handle:Snapshot,steps:readonly RecordingStep[],options:RecordingOptions):Promise<Recording>;
export function recordWorkerTick(worker:TypedWorker,handle:Plan,steps:readonly RecordingStep[],options:RecordingOptions):Promise<Recording>;
