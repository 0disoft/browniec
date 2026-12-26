extern int64_t fairy_bc6_slot_present(int64_t,int64_t,int64_t,int64_t,int64_t,int64_t,int64_t,int64_t);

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
        if (slot==9 || slot>=BP_ITEM_BASE+8*limits->items ||
            (slot>=BP_ITEM_BASE && (slot-BP_ITEM_BASE)%8>=2+limits->data_bytes))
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
    static const unsigned fields[]={0,VERSION,KIND,FLAGS,FLAGS,SEQUENCE,STATUS,COUNT,COUNT};
    if (slot<BP_ITEM_BASE) e->field_index=fields[slot];
    else {
        unsigned part=slot-BP_ITEM_BASE;
        e->field_index=TAG+3*(part/8)+(part%8<2?part%8:2);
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
        unsigned item=pos_in_items/8, length=v[11+8*item];
        const bp_field *f=g->key.schema+i;
        if (!fairy_bc6_slot_present(slot,v[0],v[1],v[3],v[8],length,item,(int)(pos_in_items%8)-2))
            return binding_error(e,slot,B6_MISSING_SLOT);
        static const unsigned offsets[]={0,0,1,2,3,4,6,8,9};
        unsigned pos=slot>=BP_ITEM_BASE?slot:offsets[slot];
        uint64_t bits=v[pos];
        if (f->type==BP_U16) bits|=(uint64_t)v[pos+1]<<8;
        if (bits-f->min>f->max-f->min) return binding_error(e,slot,B6_SLOT_RANGE);
        s->facts[i]=bits;
    }
    memset(parser,0,sizeof *parser+PACKET_V42_BYTES);
    return direct_ranges(s,g,e);
}
