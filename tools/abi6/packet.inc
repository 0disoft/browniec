/* Closed packet/1 profile. The Fairy selector owns the branch graph.
   The transport owns cursor positions and the bounded projection. */
extern int64_t fairy_bc6_advance(int64_t,int64_t,int64_t,int64_t,int64_t,int64_t,int64_t);

enum packet_field { VERSION=1, KIND, FLAGS, SEQUENCE, STATUS, COUNT, TAG, LENGTH, DATA };
typedef struct {
    uint8_t field, start, index;
} packet_state;

enum {
    PROJ_VERSION=0, PROJ_KIND, PROJ_FLAGS, PROJ_HAS_SEQUENCE,
    PROJ_SEQUENCE, PROJ_STATUS=PROJ_SEQUENCE+2, PROJ_COUNT=PROJ_STATUS+2,
    PROJ_TOTAL, PROJ_ITEMS,
    ITEM_TAG=0, ITEM_LENGTH, ITEM_DATA, ITEM_CAPACITY=6, ITEM_STRIDE=ITEM_DATA+ITEM_CAPACITY,
    PACKET_ITEMS=3, PROJECTION_BYTES=PROJ_ITEMS+PACKET_ITEMS*ITEM_STRIDE,
    PACKET_WIRE_BYTES=32, PACKET_V42_BYTES=69
};
_Static_assert(PROJECTION_BYTES==34,"packet/1 projection size");

static unsigned projected_item(unsigned index) {
    return PROJ_ITEMS+ITEM_STRIDE*index;
}

_Static_assert(PACKET_WIRE_BYTES+sizeof(packet_state)+PROJECTION_BYTES==PACKET_V42_BYTES,
               "preserve the wire 5 proof");

static int packet_wire(uint32_t wire) {
    return wire==B6_PACKET || wire==B6_STREAM;
}

static int valid_packet(const bc6_packet *limits) {
    /* Bound operands before deriving counts, strides or storage. */
    return limits->depth==2 && limits->items>=1 && limits->items<=PACKET_ITEMS &&
           limits->data_bytes<=ITEM_CAPACITY && limits->fields==5+3*limits->items;
}

/* Borrow only if the entire body can be consumed in this call. A split
   body is itself the live VM input for B6_STREAM. No address escapes. */
static uint32_t read_packet(bc6_session *s,const bc6_packet *limits,int project,
                            uint8_t *buf,const uint8_t *in,
                            size_t n,int final,bc6_event *e,const uint8_t **input) {
    packet_state *state=(packet_state *)(buf+PACKET_WIRE_BYTES);
    uint8_t *v=project?buf+PACKET_WIRE_BYTES+sizeof *state:NULL;
    if (s->filled<2) {
        e->field_index=0;
        if (!fill_to(s,buf,in,n,0,2,e)) goto incomplete;
        s->used++;
        s->width=((unsigned)buf[0]<<8)|buf[1];
        if (s->width<3) return invalid_span(s,e,B6_BELOW_MIN,0,3,s->width);
        if (s->width>30) return invalid_span(s,e,B6_ABOVE_MAX,0,s->width,30);
        *state=(packet_state){.field=VERSION,.start=2};
        /* After prefix validation its two bytes hold count and field length. */
        buf[0]=buf[1]=0;
        if (v) memset(v,0,PROJECTION_BYTES);
    }
    const size_t end=2+s->width;
    const int borrow=s->filled==2 && n-e->consumed>=s->width;
    const uint8_t *body=borrow?in+e->consumed:buf+2;
    while (state->field) {
        unsigned field=state->field;
        size_t start=state->start;
        size_t slot=projected_item(state->index);
        size_t width=field==DATA?buf[1]:(field==SEQUENCE || field==STATUS?2:1);
        e->field_index=field<TAG?field:field+3*state->index;
        if (width>end-start) {
            s->used++;
            return invalid_span(s,e,B6_PARENT_END,end,width,end-start);
        }
        const uint8_t *part;
        size_t have=s->filled-start;
        if (borrow || (v && !have && width && n-e->consumed>=width)) {
            part=in+e->consumed;
            s->filled+=width;
            e->consumed+=width;
            e->relative_offset=s->filled;
            e->absolute_offset=s->bytes+s->filled;
            e->required=e->available=width;
        } else if (v) {
            /* Only the unfinished field is live outside the projection. */
            size_t take=width-have;
            if (take>n-e->consumed) take=n-e->consumed;
            if (take) memcpy(buf+2+have,in+e->consumed,take);
            s->filled+=take;
            e->consumed+=take;
            e->relative_offset=s->filled;
            e->absolute_offset=s->bytes+s->filled;
            e->required=width;
            e->available=have+take;
            if (have+take<width) goto incomplete;
            part=buf+2;
        } else {
            if (!fill_to(s,buf,in,n,start,start+width,e)) goto incomplete;
            part=body+(start-2);
        }
        s->used++;
        uint8_t value=width?part[0]:0;
        const uint8_t *header=v?v:body;
        uint8_t kind=field==VERSION?0:field==KIND?value:header[1];
        int64_t next=fairy_bc6_advance(field,value,header[0],kind,
            state->index+1<buf[0],limits->items,limits->data_bytes);
        if (next>=101) {
            uint64_t bound=field==COUNT?limits->items:field==LENGTH?limits->data_bytes:
                           field==FLAGS?1:2;
            return invalid_span(s,e,next,start,value,bound);
        }
        if (field==COUNT) buf[0]=value;
        if (field==LENGTH) buf[1]=value;
        if (v) switch (field) {
            case VERSION: v[PROJ_VERSION]=value; break;
            case KIND: v[PROJ_KIND]=value; break;
            case FLAGS: v[PROJ_FLAGS]=value; break;
            case SEQUENCE: v[PROJ_HAS_SEQUENCE]=1; memcpy(v+PROJ_SEQUENCE,part,2); break;
            case STATUS: v[PROJ_STATUS]=part[1]; v[PROJ_STATUS+1]=value; break;
            case COUNT: v[PROJ_COUNT]=value; break;
            case TAG: v[slot+ITEM_TAG]=value; break;
            case LENGTH: v[slot+ITEM_LENGTH]=value; break;
            case DATA: memcpy(v+slot+ITEM_DATA,part,width); v[PROJ_TOTAL]+=width; break;
        }
        if (field==DATA) state->index++;
        state->start=s->filled;
        state->field=next;
    }
    if (s->filled!=end) {
        e->field_index=16;
        return invalid_span(s,e,B6_TRAILING,s->filled,0,end-s->filled);
    }
    *input=v?v:body;
    e->field_index=BC6_UNKNOWN;
    return B6_OK;
incomplete:
    if (final) return invalid_span(s,e,B6_TRUNCATED,s->filled,e->required,e->available);
    e->progress=B6_NEED_INPUT;
    return B6_OK;
}
