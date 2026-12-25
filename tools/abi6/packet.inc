/* Closed packet/1 profile. The Fairy selector owns the branch graph.
   The transport owns cursor positions and the bounded projection. */
extern int64_t fairy_bc6_advance(int64_t,int64_t,int64_t,int64_t,int64_t,int64_t,int64_t);

enum packet_field { VERSION=1, KIND, FLAGS, SEQUENCE, STATUS, COUNT, TAG, LENGTH, DATA };
typedef struct {
    uint8_t field, start, index;
    uint8_t projection[34];
} packet_state;

static int valid_packet(const bc6_packet *limits) {
    /* Bound operands before deriving counts, strides or storage. */
    return limits->depth==2 && limits->items>=1 && limits->items<=3 &&
           limits->data_bytes<=6 && limits->fields==5+3*limits->items;
}

static uint32_t read_packet(bc6_session *s,uint8_t *buf,const uint8_t *in,
                            size_t n,int final,bc6_event *e) {
    const bc6_packet *limits=&s->plan->image->packet;
    packet_state *state=(packet_state *)(buf+32);
    uint8_t *v=state->projection;
    if (s->filled<2) {
        e->field_index=0;
        if (!fill_to(s,buf,in,n,0,2,e)) goto incomplete;
        s->used++;
        s->width=((unsigned)buf[0]<<8)|buf[1];
        if (s->width<3) return invalid_span(s,e,B6_BELOW_MIN,0,3,s->width);
        if (s->width>30) return invalid_span(s,e,B6_ABOVE_MAX,0,s->width,30);
        *state=(packet_state){.field=VERSION,.start=2};
    }
    const size_t end=2+s->width;
    while (state->field) {
        unsigned field=state->field;
        size_t start=state->start;
        size_t slot=10+8*state->index;
        size_t width=field==DATA?v[slot+1]:(field==SEQUENCE || field==STATUS?2:1);
        e->field_index=field<TAG?field:field+3*state->index;
        if (width>end-start) {
            s->used++;
            return invalid_span(s,e,B6_PARENT_END,end,width,end-start);
        }
        if (!fill_to(s,buf,in,n,start,start+width,e)) goto incomplete;
        s->used++;
        uint8_t value=width?buf[start]:0;
        int64_t next=fairy_bc6_advance(field,value,v[0],field==KIND?value:v[1],
            state->index+1<v[8],limits->items,limits->data_bytes);
        if (next>=101) {
            uint64_t bound=field==COUNT?limits->items:field==LENGTH?limits->data_bytes:
                           field==FLAGS?1:2;
            return invalid_span(s,e,next,start,value,bound);
        }
        switch (field) {
            case VERSION: v[0]=value; break;
            case KIND: v[1]=value; break;
            case FLAGS: v[2]=value; break;
            case SEQUENCE: v[3]=1; memcpy(v+4,buf+start,2); break;
            case STATUS: v[6]=buf[start+1]; v[7]=value; break;
            case COUNT: v[8]=value; break;
            case TAG: v[slot]=value; break;
            case LENGTH: v[slot+1]=value; break;
            case DATA:
                memcpy(v+slot+2,buf+start,width);
                v[9]+=width;
                state->index++;
                break;
        }
        state->start=s->filled;
        state->field=next;
    }
    if (s->filled!=end) {
        e->field_index=16;
        return invalid_span(s,e,B6_TRAILING,s->filled,0,end-s->filled);
    }
    e->field_index=BC6_UNKNOWN;
    return B6_OK;
incomplete:
    if (final) return invalid_span(s,e,B6_TRUNCATED,s->filled,e->required,e->available);
    e->progress=B6_NEED_INPUT;
    return B6_OK;
}
