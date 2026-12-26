"""Generate the ABI 6 result vocabulary and the JSON exchange contracts."""
import json

TAGS = ["value", "allow", "deny", "no_match"]
MAX = str(2**64 - 1)
# Decimal strings preserve generations even across JS / JSON boundaries.
limits = [MAX, "[1-9][0-9]{0,18}", "0"]
for i, digit in enumerate(MAX):
    low = int(i == 0)
    if int(digit) > low:
        limits.append(MAX[:i] + f"[{low}-{int(digit)-1}][0-9]{{{19-i}}}")
U64 = {"type": "string", "pattern": "^(?:" + "|".join(limits) + ")$(?![\\s\\S])"}
HASH = {"type": "string", "pattern": "^[0-9a-f]{64}$", "maxLength": 64}
POSITIVE = {**U64,"not":{"const":"0"}}
SCALAR = {"enum":[1,2,3,4,5,6,9,10,11,12]}
REASON = {"type": "integer", "minimum": 1, "maximum": 4294967295}

def record(**fields):
    return dict(type="object", properties=fields, required=list(fields), additionalProperties=False)

def review_schema():
    uint={"type":"integer","minimum":0,"maximum":4294967295}
    def array(item,cap):
        return dict(type="array",items=item,maxItems=cap)
    def optional(item):
        return {"oneOf":[item,{"type":"null"}]}
    slot={"type":"string","pattern":r"^(host|kind|version|flags|has_sequence|sequence|status|count|total|item\.[0-2]\.(tag|length|data\.[0-5]))$"}
    binding={"oneOf":[record(producer=REASON),record(field=uint,slot=slot)]}
    site=record(offset=uint,spent=uint)
    node=record(id=REASON,inputs=array(binding,8),sites=array(site,256),
                tag=uint,reason=uint,spent=U64,bound=U64)
    packet=record(depth={"const":2},items=uint,data_bytes=uint,fields=uint)
    side=record(digest=HASH,generation=U64,packet=optional(packet),nodes=array(node,16),
                decision=uint,winner=uint,reason=uint,spent=U64,fuel=U64,memory=U64,
                probes=uint,probe_fuel=uint)
    kind={"enum":("packet_limits field_source field_contract order binding logical_site value_or_type "
                  "tag reason spent bound node_count decision winner fuel memory identity approval_fuel "
                  "approval_memory approval_deadline_ms approval_calls approval_details approval_safe_integer").split()}
    change=record(kind=kind,node=optional(REASON),site=optional(uint))
    limits=dict(type="object",additionalProperties=False,properties={
        k:dict(type="array",minItems=2,maxItems=2,items=t)
        for k,t in dict(fuel=U64,memory=U64,deadline_ms=U64,calls=U64,details=uint,
                        safe_integer={"type":"boolean"}).items()})
    evidence=record(case=uint,first=optional(change),changes=array(change,128),
                    limits=limits,baseline=side,candidate=side)
    schema=record(schema={"const":"brownie.policy-review/1"},
                  status={"enum":["equivalent","different","unreproducible"]},
                  truncated={"type":"boolean"},cases={"type":"integer","minimum":0,"maximum":32},
                  kinds=array(kind,32),evidence=optional(evidence))
    schema["$schema"]="https://json-schema.org/draft/2020-12/schema"
    schema["if"]={"properties":{"status":{"const":"unreproducible"}}}
    schema["then"]={"properties":{"evidence":{"type":"null"},"cases":{"const":0}}}
    schema["else"]={"properties":{"evidence":{"type":"object"},"cases":{"minimum":1},"truncated":{"const":False}}}
    return schema

def schemas():
    yield "policy-review",review_schema()
    result = {"oneOf": [record(tag={"const": tag}, **(
        {"bits": U64} if tag == "value" else {} if tag == "no_match" else {"reason": REASON}
    )) for tag in TAGS]}
    wire = {"enum": ["cells", "fixed", "u32le"]}
    config = record(wire=wire, input_bytes={"type":"integer","minimum":0,"maximum":1048576},
                    decision={"oneOf":[{"type":"null"},record(allow=REASON,deny=REASON)]},
                    ranges={"type":"array","maxItems":8,"items":record(
                        field={"type":"integer","minimum":0,"maximum":7},minimum=U64,maximum=U64)})
    bound = dict(type="integer",minimum=0,maximum=1048576)
    length = dict(format={"enum":[f"u{bits}{order}" for bits in (8,16,32,64) for order in ("le","be")]},
                  unit_bytes={**bound,"minimum":1},includes_prefix={"type":"boolean"},
                  minimum=bound,maximum=bound)
    span = record(wire={"const":"span"},input_bytes={**bound,"minimum":1},
                  ranges={"const":[]}, decision=config["properties"]["decision"],
                  prefix=record(**length),field={"oneOf":[{"type":"null"},record(**length,offset=bound)]})
    packet=record(wire={"const":"packet"},input_bytes={"const":30},depth={"const":2},
                  items={"enum":[1,2,3]},data_bytes=dict(type="integer",minimum=0,maximum=6),
                  fields={"enum":[8,11,14]},projection={"const":"packet/1"},
                  decision=config["properties"]["decision"])
    packet["oneOf"]=[{"properties":{"items":{"const":n},"fields":{"const":5+3*n}}}
                     for n in range(1,4)]
    stream = {**packet, "properties":{**packet["properties"], "wire":{"const":"stream"},
                                       "projection":{"const":"body/1"}}}
    project = dict(source_sha256=HASH, contract={"oneOf":[config,span,packet,stream]},
                   inputs={"type":"array","maxItems":8,"items":{"enum":[7,*SCALAR["enum"]]}})
    deployment = dict(**project, target={"const":"linux-amd64"}, features={"enum":[1,3,5,7,9,11,17,19,49,51]},
                      abi={"const":6}, language={"const":24}, fuel={"const":5}, digest=HASH,
                      rule={"type":"string","minLength":1,"maxLength":64}, output=SCALAR, frame_fuel=POSITIVE, session_bytes=POSITIVE)
    approval = dict(digest=HASH,generation=POSITIVE,frame_fuel=POSITIVE,total_fuel=POSITIVE,memory=POSITIVE,
                    frames={**POSITIVE,"pattern":r"^(?:[1-9][0-9]{0,2}|[1-3][0-9]{3}|40[0-8][0-9]|409[0-6])$(?![\s\S])"},
                    feeds=POSITIVE,deadline_ms={**POSITIVE,"pattern":r"^(?:[1-9][0-9]{0,3}|[1-5][0-9]{4}|60000)$(?![\s\S])"})
    run = dict(generation=U64, frame_index=U64, consumed=U64, fuel_used={"oneOf":[U64,{"type":"null"}]},
               final={"type":"boolean"},status={"type":"integer","minimum":0,"maximum":12},
               guest={"enum":["none","return","fail","trap","invalid"]},
               progress={"enum":["need_input","need_output","complete","halted"]},
               produced={"enum":[0,1]},result={"oneOf":[result,{"type":"null"}]},
               error={"type":"integer"},reason={"type":"string"},required=U64,available=U64,
               **{k: {"oneOf":[U64,{"type":"null"}]} for k in
                  ("source_offset","relative_offset","absolute_offset","field_index")})
    for name, rev, fields in [('project',5,project),('deployment',5,deployment),
                              ('approval',1,approval),('run',5,run),
                              ('evidence',1,dict(digest=HASH,library=HASH,input_sha256=HASH,run_sha256=HASH))]:
        spec=record(schema={"const":f"brownie.{name}/{rev}"},**fields)
        spec["$schema"]="https://json-schema.org/draft/2020-12/schema"
        if name in ("project","deployment"):
            # A scalar signature has exactly one eight-byte cell per input.
            cells=[{"properties":{"inputs":{"items":SCALAR,"minItems":n,"maxItems":n},
                    "contract":{"properties":{"wire":{"const":"cells"},"input_bytes":{"const":8*n}}}}}
                   for n in range(9)]
            binary={"properties":{"inputs":{"const":[7]},"contract":{"properties":{
                "wire":{"not":{"const":"cells"}},"input_bytes":{"minimum":1},"ranges":{"maxItems":0}}}}}
            spec["oneOf"]=[*cells,binary]
        if name=="deployment":
            modes=[]
            for kind,base in (("cells",1),("fixed",1),("u32le",5),("span",9),("packet",17),("stream",49)):
                for vote in (False,True):
                    props={"features":{"const":base+2*vote},"contract":{"properties":{
                        "wire":{"const":kind},"decision":{"type":"object" if vote else "null"}}}}
                    if vote:
                        props["output"]={"const":1}
                    modes.append({"properties":props})
            spec["allOf"]=[{"oneOf":modes}]
        if name=="run":
            spec["oneOf"]=[{"properties":props} for props in [
                dict(progress={"const":"complete"},status={"const":0},guest={"const":"return"},
                     produced={"const":1},result=result),
                dict(progress={"const":"complete"},status={"const":0},guest={"const":"none"},
                     produced={"const":0},result={"type":"null"},final={"const":True},
                     consumed={"const":"0"},frame_index=POSITIVE),
                dict(progress={"enum":["need_input","need_output"]},status={"const":0},
                     guest={"const":"none"},produced={"const":0},result={"type":"null"},final={"const":False}),
                dict(progress={"const":"halted"},status={"minimum":1},guest={"enum":["none","fail","trap","invalid"]},
                     produced={"const":0},result={"type":"null"},final={"const":True})]]
        yield name,spec

def generate(out):
    (out/"include/brownie_v6_tags.h").write_text("enum bc6_tag { " +
        ", ".join("B6_"+s.upper()+"="+str(i) for i,s in enumerate(TAGS,1))+" };\n")
    (out/"schemas").mkdir()
    for name,spec in schemas():
        (out/"schemas"/(name+".schema.json")).write_text(json.dumps(spec,indent=2)+"\n")
    (out/"tags.rs").write_text("#[repr(u32)]\n#[derive(Debug,PartialEq)]\npub enum Tag {"+
        ", ".join(s.title().replace("_","")+"="+str(i) for i,s in enumerate(TAGS,1))+"}\n")
    (out/"brownie.d.ts").write_text("export type Outcome =\n"+" |\n".join(
        "  {tag: '"+s+"'"+("; bits: bigint" if s=="value" else "" if s=="no_match" else "; reason: number")+"}"
        for s in TAGS)+";\nexport type Event = {generation: bigint; fuelUsed: bigint | null} & (\n"
        "  {progress:'complete'; produced:1; result:Outcome} |\n"
        "  {progress:'complete'; produced:0; result:null; final:true} |\n"
        "  {progress:'need_input'|'need_output'|'halted'; produced:0; result:null});\n")
    with (out/"brownie.d.ts").open("a") as ts:
        ts.write("export type Packet = {wire:'packet'; projection:'packet/1'; depth:2; "
                 "items:1|2|3; fields:8|11|14; data_bytes:number; input_bytes:30};\n")
        ts.write("export type Stream = Omit<Packet, 'wire'|'projection'> & "
                 "{wire:'stream'; projection:'body/1'};\n")
        ts.write("export type Length = {format: `u${8|16|32|64}${'le'|'be'}`; unit_bytes: number; "
                 "includes_prefix: boolean; minimum: number; maximum: number};\n"
                 "export type Span = {wire:'span'; prefix:Length; field:(Length & {offset:number}) | null};\n")
    (out/"tags.json").write_text(json.dumps(TAGS)+"\n")
