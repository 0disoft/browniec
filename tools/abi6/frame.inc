/* ABI 6 wire 4. The Fairy helper classifies each span before the host
   copies its payload. Cursor and length survive waits in existing slots. */
extern int64_t fairy_bc6_extent(int64_t,int64_t,int64_t,int64_t,int64_t);
extern int64_t fairy_bc6_check_span(int64_t,int64_t,int64_t,int64_t,int64_t);

static int valid_length(const bc6_length *l) {
    if ((l->width!=1 && l->width!=2 && l->width!=4 && l->width!=8) ||
        (l->order!=B6_LE && l->order!=B6_BE) || !l->unit_bytes ||
        l->unit_bytes>BC5_INPUT_MAX || l->includes_prefix>1 ||
        l->minimum>l->maximum || l->maximum>BC5_INPUT_MAX) return 0;
    uint64_t add=l->includes_prefix?l->width:0;
    uint64_t first=(l->minimum+add+l->unit_bytes-1)/l->unit_bytes;
    uint64_t last=(l->maximum+add)/l->unit_bytes;
    return first<=last && (l->width>=4 || last<(UINT64_C(1)<<(8*l->width)));
}

static int valid_frame(const bc6_frame *f,uint32_t bound) {
    if (f->reserved || !valid_length(&f->prefix) || f->prefix.maximum!=bound) return 0;
    const bc6_length *l=&f->field;
    if (!l->width) return !f->field_offset && !memcmp(l,&(bc6_length){0},sizeof *l);
    if (!valid_length(l) || f->field_offset>bound) return 0;
    /* Prove that at least one payload can satisfy both unit grids.
       Search only the bounded body domain, never a wire-sized integer. */
    uint64_t add=f->prefix.includes_prefix?f->prefix.width:0;
    uint64_t fixed=f->field_offset+l->width;
    uint64_t start=fixed+l->minimum;
    if (start<f->prefix.minimum) start=f->prefix.minimum;
    uint64_t end=fixed+l->maximum;
    if (end>bound) end=bound;
    uint64_t step=f->prefix.unit_bytes;
    for (uint64_t x=(start+add+step-1)/step*step; x<=end+add; x+=step)
        if ((x-add-fixed+(l->includes_prefix?l->width:0))%l->unit_bytes==0) return 1;
    return 0;
}

static uint32_t invalid_span(bc6_session *s,bc6_event *e,uint32_t error,
                             uint64_t at,uint64_t required,uint64_t available) {
    e->relative_offset=at;
    e->absolute_offset=s->bytes+at;
    e->required=required;
    e->available=available;
    e->guest=B6_INVALID;
    e->error=error;
    s->used++; /* terminal diagnostic */
    return B6_INPUT;
}

static int fill_to(bc6_session *s,uint8_t *buf,const uint8_t *in,size_t n,
                   size_t start,size_t end,bc6_event *e) {
    size_t take=end-s->filled;
    if (take>n-e->consumed) take=n-e->consumed;
    if (take) memcpy(buf+s->filled,in+e->consumed,take);
    s->filled+=take;
    e->consumed+=take;
    e->relative_offset=s->filled;
    e->absolute_offset=s->bytes+s->filled;
    e->required=end-start;
    e->available=s->filled-start;
    return s->filled==end;
}

static uint32_t read_frame(bc6_session *s,uint8_t *buf,const uint8_t *in,
                           size_t n,int final,bc6_event *e) {
    const bc6_frame *f=&s->plan->image->frame;
    const size_t head=f->prefix.width;
    size_t start=head;
    for (unsigned i=0;i<=!!f->field.width;i++) {
        const bc6_length *l=i?&f->field:&f->prefix;
        size_t pos=i?head+f->field_offset:0;
        size_t end=pos+l->width;
        e->field_index=i;
        if (i && end>head+s->width) {
            s->used++;
            return invalid_span(s,e,B6_PARENT_END,head+s->width,end-head,s->width);
        }
        start=end;
        if (s->filled>=end) continue;
        if (s->filled<pos && !fill_to(s,buf,in,n,head,pos,e)) goto incomplete;
        if (!fill_to(s,buf,in,n,pos,end,e)) goto incomplete;
        int64_t bits=0;
        memcpy(&bits,buf+pos,l->width);
        int64_t bytes=fairy_bc6_extent(bits,l->width,l->order,l->unit_bytes,
                                        l->includes_prefix?l->width:0);
        uint64_t left=i?head+s->width-end:l->maximum;
        uint32_t error=fairy_bc6_check_span(bytes,l->minimum,l->maximum,left,i);
        s->used++;
        if (error==B6_PARENT_END)
            return invalid_span(s,e,error,head+s->width,bytes,left);
        if (error==B6_TRAILING)
            return invalid_span(s,e,error,end+bytes,bytes,left);
        if (error==B6_BELOW_MIN)
            return invalid_span(s,e,error,pos,l->minimum,bytes);
        if (error)
            return invalid_span(s,e,error,pos,bytes<0?BC6_UNKNOWN:(uint64_t)bytes,l->maximum);
        if (!i) s->width=bytes;
    }
    e->field_index=f->field.width?2:1;
    if (fill_to(s,buf,in,n,start,head+s->width,e)) {
        e->field_index=BC6_UNKNOWN;
        return B6_OK;
    }
incomplete:
    if (final) return invalid_span(s,e,B6_TRUNCATED,s->filled,e->required,e->available);
    e->progress=B6_NEED_INPUT;
    return B6_OK;
}
