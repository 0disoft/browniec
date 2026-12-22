// Runtime checks enforce the approved signature, bounds and snapshot identity.
export type Cell = number | boolean | bigint | Uint8Array;
export type Scalar = "i32" | "bool" | "i64" | "u64";
export type Bundle = {
    source: string;
    deployment: object;
    policy: object | string;
    run: object;
};
export interface Plan {
    readonly generation: number;
    readonly deployment_digest: string;
    readonly program_digest: string;
    readonly bound: number;
    readonly limits: Readonly<{deadline_ms:number; fuel:number; input_bytes:number}>;
    readonly signature: {
        readonly rule: string;
        readonly params: readonly (readonly [string, Scalar | "bytes"])[];
        readonly output: Scalar;
    };
    readonly ranges?: Readonly<Record<string,Readonly<{min:number|bigint; max:number|bigint}>>>;
}
export interface Snapshot {
    readonly generation: number;
    readonly plans: readonly (Plan & {readonly key:string})[];
}
export interface Step {
    key: string;
    args: readonly Cell[];
    generation?: number;
    snapshot?: number;
    cap?: number;
    previous?: null;
}
// Experimental. Omit the named input from args, preserving the remaining order.
export type LinkedStep = Omit<Step,"previous"> & {previous?: string | null};
export interface FuelForecast {
    advisory: true;
    tick_fuel: string;
    required_upper: string;
    first_local_limit: null | {
        index: number; key: string | null; bound: number;
        cap: number; grant: number; cap_low: boolean; grant_low: boolean;
    };
    first_budget_pressure: null | {
        index: number; key: string | null; bound: number;
        prefix_upper: string; certain_if_reached: boolean;
    };
}
export function forecastFuel(plan: Plan, count: number, options: Shared): FuelForecast;
export function forecastFuel(snapshot: Snapshot, steps: readonly Step[],
    options: {tickFuel: bigint; caps?: never}): FuelForecast;

export function forecastLinkedFuel(snapshot: Snapshot, steps: readonly LinkedStep[],
    options: {tickFuel: bigint; caps?: never}): FuelForecast;
export interface TickEvent {
    generation: number;
    output: Scalar;
    outcome: "return" | "denied" | "deferred" | "fail" | "trap";
    value: number | bigint | boolean | null;
    error: number | null;
    offset: number | null;
    reason: string | null;
    fuel_used: number | null;
}
export type Batch<E = TickEvent> = {committed:true; events:E[]} |
    {committed:false; index:number; event:E};
export type Fuel = {spent:bigint; unknown:false};
type Keyed = TickEvent & {key:string};
export type TickReport = Fuel & {generation:number} & (
    {committed:true; events:Keyed[]} |
    {committed:false; index:number; key:string; event:Keyed; status:string; reason:string|number}
);
export type Interruption = {committed:false; generation:number; index:null; key:null;
    status:"timeout"|"closed"|"revoked"|"cancelled"|"worker_error"; reason:string} &
    ({spent:null; unknown:true} | {spent:0n; unknown:false});
type Options = {signal?:AbortSignal; timeoutMs?:number};
type Rows = Options & {batch?:false; tickTimeoutMs?:number; tickFuel?:never; caps?:never};
type Packed = {batch:true; tickTimeoutMs:number; signal?:AbortSignal; timeoutMs?:never};
type Shared = {tickFuel:bigint; caps?:readonly number[]};
type SharedTick = Shared & {packedResults?:boolean};
declare class Lifecycle {
    cancel():void;
    revoke():void;
    close():void;
}
export class TypedWorker extends Lifecycle {
    readonly plan:Plan|undefined;
    prepare(bundle:Bundle,options?:Options):Promise<Plan>;
    recover(options?:Options):Promise<Plan>;
    tick(plan:Plan,args:readonly Cell[],options?:Rows | (Packed & (Shared | {tickFuel?:never;caps?:never}))):Promise<TickEvent>;
    tickMany(plan:Plan,rows:readonly (readonly Cell[])[],options:Packed & SharedTick):Promise<Batch & Fuel>;
    tickMany(plan:Plan,rows:readonly (readonly Cell[])[],options?:Rows | (Packed & {tickFuel?:never;caps?:never})):Promise<Batch>;
}
export type Binding = {key:string; bundle:Bundle};
export class TypedPlanSession extends Lifecycle {
    readonly snapshot:Snapshot|undefined;
    prepare(approval:{generation:number; shareModule?:boolean; plans:readonly [Binding] | readonly [Binding,Binding]},options?:Options):Promise<Snapshot>;
    recover(options?:Options):Promise<Snapshot>;
    tick(snapshot:Snapshot,steps:readonly Step[],options:{tickFuel:bigint; tickTimeoutMs:number; signal?:AbortSignal; packedResults?:boolean}):Promise<TickReport>;
    tickLinked(snapshot:Snapshot,steps:readonly LinkedStep[],options:{tickFuel:bigint; tickTimeoutMs:number; signal?:AbortSignal; packedResults?:boolean}):Promise<TickReport>;
}

export function cellToJSON(kind:"i64"|"u64",value:bigint):string;
export function cellToJSON(kind:"i32",value:number):number;
export function cellToJSON(kind:"bool",value:boolean):boolean;
export function cellFromJSON(kind:"i64"|"u64",value:string):bigint;
export function cellFromJSON(kind:"i32",value:number):number;
export function cellFromJSON(kind:"bool",value:boolean):boolean;
export interface TickDiagnostic {
    schema:"brownie.tick-diagnostic/1";
    cost_model:"brownie.fuel/4";
    rule_id:string|null;
    plan:string|null;
    index:number|null;
    input_ref:string|null;
    generation:number|null;
    snapshot_generation:number|null;
    stop:TickEvent["outcome"]|Interruption["status"];
    code:string|null;
    status:number|null;
    reason:string|null;
    offset:number|null;
    fuel_used:number|null;
    spent:string|null;
    unknown:boolean;
}
export function tickDiagnostics(plan:Plan,report:Batch | TickEvent,refs?:readonly string[]):TickDiagnostic[];
export function tickDiagnostics(snapshot:Snapshot,report:TickReport | Interruption,refs?:readonly string[]):TickDiagnostic[];
