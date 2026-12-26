/* The retained reference engine reports the next logical source site on
   Fuel exhaustion. Probe only pure, already completed test sessions. Never
   infer a PC by decoding the opaque Fairy image or parsing source text. */
static int reviewable(const bp_session *s) {
    return s && s->done && !s->status && s->report.known && s->report.produced &&
           !s->report.truncated && s->report.details==s->plan->graph->key.nodes;
}

static uint32_t review_path(bp_session *s,uint32_t limit,bp_path *out) {
    if (!out || !s || limit>BP_PROBES) return B6_ARGUMENT;
    *out=(bp_path){0};
    if (!reviewable(s)) return BP_REVIEW;
    bp_plan *p=s->plan;
    pthread_mutex_lock(&p->gate);
    uint32_t rc=p->revoked?B6_STALE:B6_OK;
    for (unsigned i=0;!rc && i<s->report.details;i++) {
        const bp_trace *trace=s->report.trace+i;
        bc6_plan *node=p->nodes[i];
        bc5_limits limits=node->engine->grant.limits;
        uint64_t cells[BP_ARGS];
        node_cells(s,i,cells);
        out->counts[i]=node->image->proof.count;
        memcpy(out->bindings[i],p->graph->key.order[i].args,sizeof out->bindings[i]);
        /* Strip staging, publication and optional vote conversion. */
        uint64_t vm=trace->fuel-2-node->image->contract.decision;
        uint64_t previous=UINT64_MAX;
        for (uint64_t fuel=1+node->image->proof.count;fuel<vm;fuel++) {
            if (out->probes==limit) { out->truncated=1; goto done; }
            limits.fuel=fuel;
            bc5_result stop={0};
            uint32_t status=run_row(1,node->engine,&limits,(const uint8_t *)cells,
                node->image->proof.count*8,&stop,s->scratch,s->deadline);
            if (status || stop.outcome!=BC5_TRAP || stop.error!=8 || stop.fuel_used>fuel) {
                rc=status==BC5_DEADLINE?B6_DEADLINE:BP_REVIEW;
                goto done;
            }
            out->probes++;
            out->fuel+=stop.fuel_used;
            if (previous==stop.fuel_used) continue;
            previous=stop.fuel_used;
            out->sites[out->count++]=(bp_site){trace->id,stop.offset,stop.fuel_used};
        }
    }
done:
    pthread_mutex_unlock(&p->gate);
    return rc;
}
static uint32_t review_changes(const bp_session *a,const bp_session *b,uint32_t *mask) {
    if (!mask) return B6_ARGUMENT;
    *mask=0;
    if (!reviewable(a) || !reviewable(b)) return BP_REVIEW;
    for (unsigned i=0;i<a->report.details && i<b->report.details;i++) {
        if (a->values[i]!=b->values[i] ||
            a->plan->graph->images[i]->proof.output!=b->plan->graph->images[i]->proof.output)
            *mask|=1u<<i;
    }
    return B6_OK;
}
uint32_t bc_get_review_v1(uint32_t version,size_t capacity,bp_review_api *out) {
    if (!out || version!=1 || capacity<sizeof *out) return B6_UNSUPPORTED;
    *out=(bp_review_api){1,sizeof *out,review_path,review_changes};
    return B6_OK;
}
