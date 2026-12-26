#include "segment_source.h"
extern int64_t fairy_bc6_segment_width(int64_t,int64_t,int64_t,int64_t);

static int segment_profile(const bc6_image *im) {
    return im->contract.wire==B6_FIXED && !im->contract.decision &&
           im->engine->source_size==sizeof segment_source &&
           !memcmp(im->engine->source,segment_source,sizeof segment_source);
}

/* Packed lanes return independent low and high byte sums. The 1 MiB
   maximum keeps the combined unsigned sum below 2^36. */
static uint64_t segment_pair(unsigned tag,uint64_t first,uint64_t second) {
    return tag==1?first+256ULL*second:256ULL*first+second;
}

/* B6_FIXED has no width prefix. A nonzero width stores 1 + the running
   total so even a zero sum stays in segmented mode across API changes.
   Only the tag and a possible unpaired byte survive in the input buffer. */
static uint32_t segment_feed(bc6_session *s,uint8_t *buf,const uint8_t *in,size_t n,
                             uint32_t flags,bc6_segment_stats *stats) {
    size_t pos=0;
    if (!s->filled) {
        buf[0]=in[pos++];
        s->width=1;
        if (flags&B6_BORROW) stats->copied++;
    }
    if (!(flags&B6_BORROW) && n) {
        memcpy(buf+s->filled,in,n);
        in=buf+s->filled;
        stats->copied+=n;
    }
    const unsigned tag=buf[0];
    if (s->filled && !(s->filled&1) && n) {
        s->width+=segment_pair(tag,buf[1],in[pos++]);
        stats->scalar_bytes+=2;
        if (flags&B6_BORROW) stats->borrowed++;
    }
    const unsigned w=fairy_bc6_segment_width(tag,n-pos,bc5_width(),flags&B6_LANES);
    if (!w) return B6_INPUT;
    size_t start=pos;
    if (w>1) {
        uint64_t lo=0,hi=0;
        while (n-pos>=w) {
            if ((pos-start)%256==0 && bc_runtime_engine_monotonic_ticks()>=s->deadline)
                return B6_DEADLINE;
            uint64_t packed=w==32?bc5_lane32(in,pos,5,0):bc5_lane16(in,pos,5,0);
            lo+=packed&65535;
            hi+=packed>>16;
            pos+=w;
        }
        s->width+=segment_pair(tag,lo,hi);
        stats->vector_bytes+=pos-start;
    }
    size_t tail=pos;
    while (n-pos>=2) {
        if ((pos-tail)%256==0 && bc_runtime_engine_monotonic_ticks()>=s->deadline)
            return B6_DEADLINE;
        s->width+=segment_pair(tag,in[pos],in[pos+1]);
        pos+=2;
    }
    stats->scalar_bytes+=pos-tail;
    if (flags&B6_BORROW) stats->borrowed+=pos-start;
    if (pos<n) {
        buf[1]=in[pos];
        if (flags&B6_BORROW) stats->copied++;
    }
    return B6_OK;
}
