/* The index records only proven misses. Every bit starts clear, including
   rules with an absent or incorrect hint and rules too costly to certify. */
typedef struct {
    uint64_t skip[BP_TAGS][BP_TAGS/64];
    uint64_t miss[BP_TAGS];
} tag_index;
typedef struct {
    uint32_t id,equals;
    char digest[64];
} tag_entry;
struct bt_image {
    _Atomic size_t refs;
    bt_proof proof;
    tag_entry keys[BP_TAGS];
    bc6_image *rules[BP_TAGS];
};
struct bt_plan {
    bt_image *image;
    bt_grant grant;
    bc6_plan *rules[BP_TAGS];
    pthread_mutex_t gate;
    _Atomic int revoked;
    tag_index *index;
};
static int tag_candidate(const bt_image *im,unsigned i) {
    return im->keys[i].equals<BP_TAGS && im->rules[i]->proof.frame_fuel<=64;
}
static void table_drop_image(bt_image *im) {
    if (!im || atomic_fetch_sub(&im->refs,1)!=1) return;
    for (unsigned i=0;i<im->proof.count;i++) release_image(im->rules[i]);
    free(im);
}
static void table_drop_plan(bt_plan *p) {
    if (!p) return;
    for (unsigned i=0;i<p->image->proof.count;i++) release_plan(p->rules[i]);
    pthread_mutex_destroy(&p->gate);
    table_drop_image(p->image);
    free(p->index);
    free(p);
}
static uint32_t table_compile(const bt_rule *rules,size_t count,bt_image **out,bt_proof *proof) {
    if (!out || !proof || !rules) return B6_ARGUMENT;
    *out=NULL;
    *proof=(bt_proof){0};
    if (!count || count>BP_TAGS) return B6_LIMIT;
    unsigned order[BP_TAGS];
    for (unsigned i=0;i<count;i++) {
        unsigned j=i;
        proof->culprit=rules[i].id;
        if (!rules[i].id || rules[i].equals>BP_ALWAYS || !rules[i].source ||
            !rules[i].bytes || rules[i].bytes>BC5_SOURCE_MAX) return B6_ARGUMENT;
        while (j && rules[order[j-1]].id>rules[i].id) {
            order[j]=order[j-1];
            j--;
        }
        if (j && rules[order[j-1]].id==rules[i].id) return BP_DUPLICATE;
        order[j]=i;
    }
    bt_image *im=calloc(1,sizeof *im);
    if (!im) return B6_LIMIT;
    atomic_init(&im->refs,1);
    im->proof.count=proof->count=count;
    proof->fuel=count+2; /* input, ordered reduction and final publication */
    proof->image=sizeof *im+sizeof(bt_plan);
    proof->index_bytes=sizeof(tag_index);
    uint32_t rc=B6_LIMIT;
    for (unsigned i=0;i<count;i++) {
        const bt_rule *r=rules+order[i];
        proof->culprit=r->id;
        bc6_contract c={.size=sizeof c,.abi=6,.fuel_version=5,.target=BC6_LINUX_AMD64,
            .features=3,.wire=B6_CELLS,.input_bytes=8,.decision=1,
            .allow_reason=r->allow,.deny_reason=r->deny};
        rc=compile6(r->source,r->bytes,&c,&im->rules[i]);
        if (rc) goto fail;
        bc6_image *rule=im->rules[i];
        const bc6_proof *info=&rule->proof;
        if (info->count!=1 || info->types[0]!=BP_U8) { rc=BP_TYPE; goto fail; }
        tag_entry *key=im->keys+i;
        key->id=r->id;
        key->equals=r->equals;
        memcpy(key->digest,info->digest,64);
        /* freeze() stores the source last in its single owned allocation. */
        proof->image+=sizeof *rule+sizeof(bc6_plan)+sizeof(bc5_plan)+
            ((uintptr_t)rule->engine->source-(uintptr_t)rule->engine)+rule->engine->source_size;
        if (proof->memory<info->session_bytes) proof->memory=info->session_bytes;
        proof->fuel+=info->frame_fuel;
        if (tag_candidate(im,i)) proof->cert_fuel+=(BP_TAGS-1)*info->frame_fuel;
    }
    proof->culprit=0;
    struct {
        char domain[16];
        bt_proof proof;
        tag_entry keys[BP_TAGS];
    } identity={.domain="tag-table/1",.proof=*proof};
    memcpy(identity.keys,im->keys,sizeof identity.keys);
    bp_proof hash={0};
    if (!policy_digest(&identity,sizeof identity,&hash)) { rc=B6_LIMIT; goto fail; }
    memcpy(proof->digest,hash.digest,64);
    im->proof=*proof;
    *out=im;
    return B6_OK;
fail:
    table_drop_image(im);
    return rc;
}

/* No parser heuristics. On the closed u8 domain a pure single-argument
   vote has only 255 off-key inputs. All must finish with the same cost. */
static uint32_t certify_table(bt_plan *p) {
    const bt_image *im=p->image;
    p->index=calloc(1,sizeof *p->index);
    if (!p->index) return B6_LIMIT;
    void *scratch=malloc(im->proof.memory);
    if (!scratch) return B6_LIMIT;
    uint64_t deadline=deadline_after(p->grant.deadline_ms);
    for (unsigned i=0;i<im->proof.count;i++) {
        if (!tag_candidate(im,i)) continue;
        uint64_t miss=0;
        for (uint64_t x=0;x<BP_TAGS;x++) {
            if (x==im->keys[i].equals) continue;
            bc6_event event={.fuel_known=1,.source_offset=BC6_UNKNOWN};
            bc6_output result={0};
            uint64_t fuel=0;
            uint32_t rc=run_policy_cells(p->rules[i],scratch,deadline,&x,0,&event,&result,&fuel);
            if (rc==B6_DEADLINE) { free(scratch); return rc; }
            if (rc || result.tag!=B6_NO_MATCH || !event.fuel_known ||
                fuel>im->rules[i]->proof.frame_fuel || (miss && miss!=fuel)) {
                miss=0;
                break;
            }
            miss=fuel;
        }
        if (!miss) continue;
        p->index->miss[i]=miss;
        for (unsigned x=0;x<BP_TAGS;x++) if (x!=im->keys[i].equals)
            p->index->skip[x][i/64]|=UINT64_C(1)<<(i%64);
    }
    free(scratch);
    return B6_OK;
}

static uint32_t table_approve(bt_image *im,const bt_grant *grant,bt_plan **out) {
    if (!im || !grant || !out) return B6_ARGUMENT;
    *out=NULL;
    bt_grant a=*grant;
    const bt_proof *q=&im->proof;
    if (!a.generation || a.indexed>1 || memcmp(a.digest,q->digest,64)) return B6_DENIED;
    if (a.details>BP_TAGS || !a.deadline_ms || a.deadline_ms>BC5_MS_MAX ||
        a.memory<q->memory || a.fuel<q->fuel || a.image<q->image+a.indexed*q->index_bytes ||
        (a.indexed && a.cert_fuel<q->cert_fuel)) return B6_LIMIT;
    bt_plan *p=calloc(1,sizeof *p);
    if (!p) return B6_LIMIT;
    if (pthread_mutex_init(&p->gate,NULL)) { free(p); return B6_LIMIT; }
    p->image=im;
    atomic_fetch_add(&im->refs,1);
    atomic_init(&p->revoked,0);
    p->grant=a;
    for (unsigned i=0;i<q->count;i++) {
        const bc6_proof *info=&im->rules[i]->proof;
        bc6_approval inner={.size=sizeof inner,.abi=6,.generation=a.generation,
            .frame_fuel=info->frame_fuel,.total_fuel=info->frame_fuel,.memory=info->session_bytes,
            .frames=1,.feeds=1,.deadline_ms=a.deadline_ms};
        memcpy(inner.digest,info->digest,64);
        uint32_t rc=approve6(im->rules[i],&inner,&p->rules[i]);
        if (rc) { table_drop_plan(p); return rc; }
    }
    if (a.indexed) {
        uint32_t rc=certify_table(p);
        if (rc) { table_drop_plan(p); return rc; }
    }
    *out=p;
    return B6_OK;
}
static uint32_t table_revoke(bt_plan *p) {
    if (!p) return B6_ARGUMENT;
    pthread_mutex_lock(&p->gate);
    atomic_store(&p->revoked,1);
    pthread_mutex_unlock(&p->gate);
    return B6_OK;
}
static uint32_t table_run(bt_plan *p,uint64_t generation,uint32_t tag,uint32_t indexed,
                          uint64_t ceiling,void *scratch,size_t bytes,bt_result *out,bt_report *r) {
    if (!p || !scratch || (uintptr_t)scratch%8 || !out || !r || indexed>1) return B6_ARGUMENT;
    const bt_image *im=p->image;
    *r=(bt_report){.generation=p->grant.generation,.known=1};
    if (generation!=p->grant.generation || atomic_load(&p->revoked)) return B6_STALE;
    if (tag>=BP_TAGS) return B6_INPUT;
    if (bytes<im->proof.memory) return B6_LIMIT;
    if (indexed && !p->index) return B6_DENIED;
    /* A reduced VM ceiling can interrupt any logical instruction. */
    const uint64_t *skip=indexed && !ceiling?p->index->skip[tag]:NULL;
    if (skip) {
        unsigned word=0;
        while (word<BP_TAGS/64 && !skip[word]) word++;
        if (word==BP_TAGS/64) skip=NULL;
    }
    uint64_t deadline=deadline_after(p->grant.deadline_ms),cell=tag;
    bt_result result={.decision.tag=B6_NO_MATCH};
    r->spent=1+im->proof.count;
    for (unsigned i=0;i<im->proof.count;i++) {
        uint32_t id=im->keys[i].id;
        r->node=id;
        if (atomic_load(&p->revoked)) return B6_STALE;
        if (bc_runtime_engine_monotonic_ticks()>=deadline) return B6_DEADLINE;
        bp_trace trace={.id=id,.tag=B6_NO_MATCH,.guest=B6_RETURN,.offset=BC6_UNKNOWN};
        if (skip && (skip[i/64]&(UINT64_C(1)<<(i%64)))) {
            trace.fuel=p->index->miss[i];
            r->skipped++;
        } else {
            bc6_event e={.fuel_known=1,.source_offset=BC6_UNKNOWN};
            bc6_output vote={0};
            uint32_t rc=run_policy_cells(p->rules[i],scratch,deadline,&cell,ceiling,&e,&vote,&trace.fuel);
            if (!e.fuel_known || trace.fuel>im->rules[i]->proof.frame_fuel) {
                r->known=0;
                return rc?rc:B6_LIMIT;
            }
            trace.tag=vote.tag;
            trace.reason=vote.reason;
            if (rc) {
                trace.guest=e.guest;
                trace.error=e.error;
                trace.offset=e.source_offset;
                r->stop=trace;
                r->spent+=trace.fuel;
                memcpy(r->failure,e.reason,sizeof r->failure);
                return rc;
            }
            if (fairy_bc6_policy_wins(result.decision.tag,result.winner,vote.tag,id)) {
                result.decision=vote;
                result.winner=id;
            }
        }
        r->spent+=trace.fuel;
        if (r->details<p->grant.details) r->trace[r->details++]=trace;
        else r->truncated=1;
        r->completed++;
    }
    r->node=0;
    pthread_mutex_lock(&p->gate);
    uint32_t rc=B6_OK;
    if (atomic_load(&p->revoked)) rc=B6_STALE;
    else if (bc_runtime_engine_monotonic_ticks()>=deadline) rc=B6_DEADLINE;
    else {
        r->spent++;
        *out=result;
        r->produced=1;
    }
    pthread_mutex_unlock(&p->gate);
    return rc;
}
uint32_t bc_get_tag_table_v1(uint32_t version,size_t capacity,bt_api *out) {
    if (!out || version!=1 || capacity<sizeof *out) return B6_UNSUPPORTED;
    *out=(bt_api){1,sizeof *out,table_compile,table_approve,table_run,table_revoke,
        table_drop_plan,table_drop_image};
    return B6_OK;
}
