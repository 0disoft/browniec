extern int64_t fairy_bc6_slot_present(int64_t,int64_t,int64_t,int64_t,int64_t,int64_t,int64_t,int64_t);

_Static_assert((unsigned)BP_ITEM_BASE==PROJ_ITEMS,"item slots are projection offsets");
static const struct { unsigned offset,field; } packet_slots[BP_ITEM_BASE]={
    [BP_VERSION]={PROJ_VERSION,VERSION}, [BP_KIND]={PROJ_KIND,KIND},
    [BP_FLAGS]={PROJ_FLAGS,FLAGS}, [BP_HAS_SEQUENCE]={PROJ_HAS_SEQUENCE,FLAGS},
    [BP_SEQUENCE]={PROJ_SEQUENCE,SEQUENCE}, [BP_STATUS]={PROJ_STATUS,STATUS},
    [BP_COUNT]={PROJ_COUNT,COUNT}, [BP_TOTAL]={PROJ_TOTAL,COUNT}
};

static uint32_t frame_compile(const bp_spec *spec,const bc6_packet *limits,
                              const uint32_t *sources,size_t count,bp_graph **out,bp_proof *proof) {
    if (!out || !proof) return B6_ARGUMENT;
    *out=NULL;
    *proof=(bp_proof){0};
    if (!spec || spec->size!=sizeof *spec || !limits || !valid_packet(limits) ||
        !sources || count!=spec->field_count || count>BP_MAX) return B6_ARGUMENT;
    unsigned bound=0;
    for (unsigned i=0;i<count;i++) {
        unsigned slot=sources[i];
        if (!slot) continue;
        proof->argument=i;
        if ((slot<BP_ITEM_BASE && !packet_slots[slot].field) || slot>=projected_item(limits->items) ||
            (slot>=BP_ITEM_BASE && (slot-BP_ITEM_BASE)%ITEM_STRIDE>=ITEM_DATA+limits->data_bytes))
            return BP_BINDING;
        unsigned type=slot==BP_HAS_SEQUENCE?BP_BOOL:
                      slot==BP_SEQUENCE || slot==BP_STATUS?BP_U16:BP_U8;
        if (spec->fields[i].type!=type) return BP_TYPE;
        bound++;
    }
    if (!bound) return BP_BINDING;
    bp_graph *g;
    uint32_t rc=graph_compile(spec,&g,proof);
    if (rc) return rc;
    /* The parser and the node workspace have disjoint lifetimes. */
    size_t parsing=sizeof(bp_session)+sizeof(bc6_session)+PACKET_V42_BYTES;
    if (proof->memory<parsing) proof->memory=parsing;
    uint64_t extra=1+limits->fields+1; /* prefix, fields, terminal diagnostic */
    if (proof->fuel>UINT64_MAX-extra) { graph_drop(g); return B6_LIMIT; }
    proof->fuel+=extra;
    g->frame.limits=*limits;
    memcpy(g->frame.sources,sources,count*sizeof *sources);
    struct {
        char domain[16],graph[64];
        frame_binding binding;
        uint64_t fuel,memory;
    } key={.domain="frame-policy/1",.binding=g->frame,.fuel=proof->fuel,.memory=proof->memory};
    memcpy(key.graph,proof->digest,64);
    if (!policy_digest(&key,sizeof key,proof)) { graph_drop(g); return B6_LIMIT; }
    g->proof=*proof;
    *out=g;
    return B6_OK;
}

static uint32_t binding_error(bc6_event *e,unsigned slot,unsigned error) {
    if (slot<BP_ITEM_BASE) e->field_index=packet_slots[slot].field;
    else {
        unsigned part=slot-BP_ITEM_BASE;
        unsigned member=part%ITEM_STRIDE;
        e->field_index=TAG+3*(part/ITEM_STRIDE)+(member<ITEM_DATA?member:ITEM_DATA);
    }
    e->guest=B6_INVALID;
    e->error=error;
    e->absolute_offset=e->relative_offset=e->required=e->available=BC6_UNKNOWN;
    return B6_INPUT;
}

static uint32_t bind_packet(bp_session *s,const uint8_t *in,size_t n,unsigned final,bc6_event *e) {
    const bp_graph *g=s->plan->graph;
    bc6_session *parser=(bc6_session *)s->scratch;
    const uint8_t *v=NULL;
    uint64_t before=parser->used;
    uint32_t rc=read_packet(parser,&g->frame.limits,1,(uint8_t *)parser->storage,in,n,final,e,&v);
    s->report.spent+=parser->used-before;
    if (rc || !v) return rc;
    for (unsigned i=0;i<g->key.fields;i++) {
        unsigned slot=g->frame.sources[i];
        if (!slot) continue;
        unsigned pos_in_items=slot<BP_ITEM_BASE?0:slot-BP_ITEM_BASE;
        unsigned item=pos_in_items/ITEM_STRIDE, length=v[projected_item(item)+ITEM_LENGTH];
        const bp_field *f=g->key.schema+i;
        if (!fairy_bc6_slot_present(slot,v[PROJ_VERSION],v[PROJ_KIND],v[PROJ_HAS_SEQUENCE],
                                   v[PROJ_COUNT],length,item,(int)(pos_in_items%ITEM_STRIDE)-ITEM_DATA))
            return binding_error(e,slot,B6_MISSING_SLOT);
        unsigned pos=slot>=BP_ITEM_BASE?slot:packet_slots[slot].offset;
        uint64_t bits=v[pos];
        if (f->type==BP_U16) bits|=(uint64_t)v[pos+1]<<8;
        if (bits-f->min>f->max-f->min) return binding_error(e,slot,B6_SLOT_RANGE);
        s->facts[i]=bits;
    }
    memset(parser,0,sizeof *parser+PACKET_V42_BYTES);
    return direct_ranges(s,g,e);
}
