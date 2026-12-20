#include "brownie_v5.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

static bc5_api api;
static bc5_pipeline_v1 pipe_api;
static bc5_stream_v1 streams;
static bc5_stage prepare(const char *source,bc5_image **image,bc5_limits limits){
    bc5_descriptor d;
    bc5_result e;
    assert(!api.compile((const uint8_t *)source,strlen(source),image,&d,&e));
    bc5_approval a={.generation=7,.limits=limits};
    memcpy(a.digest,d.digest,64);
    bc5_plan *plan;
    assert(!api.approve(*image,&a,&plan));
    return (bc5_stage){plan,limits};
}

static void pipeline(void){
    bc5_image *first,*second,*wrong;
    bc5_limits l={BC5_FUEL_MAX,5000,8};
    bc5_stage a=prepare("rule inc(x: i32): i32 { return x + 1 }",&first,l);
    bc5_stage b=prepare("rule gate(x: i32): i32 { if x < 0 { fail Negative }\nreturn 12 / x }",&second,l);
    bc5_stage c=prepare("rule other(x: u32): u32 { return x }",&wrong,l);
    bc5_pipeline *p=NULL;
    bc5_stage stages[8];
    for(size_t i=0;i<8;i++)stages[i]=a;
    assert(pipe_api.open(stages,1,&p)==BC5_ARGUMENT);
    assert(pipe_api.open(stages,9,&p)==BC5_ARGUMENT);
    assert(pipe_api.open(stages,2,&p)==BC5_LIMIT && !p);
    for(size_t i=0;i<8;i++)stages[i].limits.fuel=BC5_FUEL_MAX/8;
    assert(!pipe_api.open(stages,8,&p));
    int64_t x=2;
    bc5_pipeline_result r[4];
    assert(!pipe_api.execute(p,(const uint8_t *)&x,8,r));
    assert(r[0].count==8 && r[0].stages[7].value==10);
    bc5_pipeline_stream_v1 frames;
    assert(bc5_query_extension(BC5_EXT_PIPELINE_STREAM,1,sizeof frames-1,&frames)==BC5_LIMIT);
    assert(!bc5_query_extension(BC5_EXT_PIPELINE_STREAM,1,sizeof frames,&frames));
    bc5_stream *reader;
    bc5_progress step;
    assert(!frames.open(p,&reader));
    pipe_api.close(p);
    const uint8_t frame[12]={8,0,0,0,2};
    assert(streams.feed(reader,NULL,0,0,NULL,0,&step)==BC5_ARGUMENT);
    for(size_t i=0;i<sizeof frame;i++){
        assert(!frames.feed(reader,frame+i,1,i==11,NULL,0,&step));
        assert(step.consumed==1 && !step.produced && !step.index);
        assert(step.state==(i==11?BC5_NEED_OUTPUT:BC5_NEED_INPUT));
    }
    assert(!frames.feed(reader,NULL,0,1,NULL,0,&step) && step.state==BC5_NEED_OUTPUT);
    assert(!frames.feed(reader,NULL,0,1,r,1,&step));
    assert(step.produced==1 && step.index==1 && step.state==BC5_COMPLETE);
    assert(r[0].count==8 && r[0].stages[7].value==10);
    assert(!frames.feed(reader,NULL,0,1,r,1,&step) && !step.produced);
    frames.close(reader);
    stages[1]=c;
    stages[1].limits.fuel=100;
    assert(pipe_api.open(stages,2,&p)==BC5_ARGUMENT);
    api.drop_plan(c.plan);
    api.drop_image(wrong);
    stages[1]=b;
    stages[1].limits.fuel=100;
    assert(!pipe_api.open(stages,3,&p));
    api.drop_plan(a.plan);
    api.drop_plan(b.plan);
    api.drop_image(first);
    int64_t values[]={-2,-1,2,4};
    bc5_row rows[4];
    for(size_t i=0;i<4;i++)rows[i]=(bc5_row){(const uint8_t *)&values[i],8};
    size_t done=99;
    assert(pipe_api.execute_batch(p,rows,4,r,3,&done)==BC5_LIMIT && !done);
    assert(!pipe_api.execute_batch(p,rows,4,r,4,&done) && done==4);
    assert(r[0].count==2 && r[0].stages[1].outcome==BC5_FAIL);
    assert(!strcmp(r[0].stages[1].reason,"Negative"));
    assert(r[1].count==2 && r[1].stages[1].error==7);
    assert(r[2].count==3 && r[2].stages[2].value==5);
    assert(r[3].count==3 && r[3].stages[2].value==3);
    rows[1].size=7;
    r[1].count=99;
    assert(pipe_api.execute_batch(p,rows,4,r,4,&done)==BC5_ARGUMENT);
    assert(done==1 && r[1].count==99);
    assert(!frames.open(p,&reader));
    assert(!frames.feed(reader,frame,sizeof frame,1,NULL,0,&step));
    assert(!api.revoke(second,7));
    assert(frames.feed(reader,NULL,0,1,r,1,&step)==BC5_REVOKED);
    assert(step.state==BC5_STOPPED && !step.produced && !step.index);
    frames.close(reader);
    assert(frames.open(p,&reader)==BC5_REVOKED);
    api.drop_image(second);
    r[0].count=77;
    assert(pipe_api.execute(p,(const uint8_t *)&x,8,r)==BC5_REVOKED && r[0].count==77);
    pipe_api.close(p);
}

static void framing(void){
    bc5_image *image;
    bc5_stage s=prepare("rule add(x: bytes): i32 { return sum(i32,x) }",&image,(bc5_limits){100,5000,8});
    uint8_t data[]={2,0,0,0,3,4, 0,0,0,0, 1,0,0,0,9};
    bc5_result events[3];
    bc5_progress p;
    bc5_stream *stream;
    for(size_t i=0;i<=sizeof data;i++){
        assert(!streams.open(s.plan,&s.limits,&stream));
        assert(!streams.feed(stream,data,i,0,events,3,&p));
        assert(p.consumed==i && p.state==BC5_NEED_INPUT);
        size_t prefix=p.produced;
        assert(!streams.feed(stream,data+i,sizeof data-i,1,events+prefix,3-prefix,&p));
        assert(p.consumed==sizeof data-i && p.produced+prefix==3);
        assert(p.state==BC5_COMPLETE && p.index==3);
        assert(events[0].value==7 && !events[1].value && events[2].value==9);
        assert(!streams.feed(stream,NULL,0,1,NULL,0,&p) && !p.produced);
        streams.close(stream);
    }
    assert(!streams.open(s.plan,&s.limits,&stream));
    // The first row can borrow. The next row must survive a caller overwrite.
    uint8_t pair[]={2,0,0,0,3,4, 2,0,0,0,5,6};
    assert(!streams.feed(stream,pair,sizeof pair,1,events,1,&p));
    assert(p.consumed==sizeof pair && p.produced==1 && p.state==BC5_NEED_OUTPUT);
    memset(pair,0,sizeof pair);
    assert(!streams.feed(stream,NULL,0,1,events+1,1,&p));
    assert(p.produced==1 && p.state==BC5_COMPLETE && p.index==2);
    assert(events[0].value==7 && events[1].value==11);
    streams.close(stream);
    assert(!streams.open(s.plan,&s.limits,&stream));
    assert(!streams.feed(stream,data,sizeof data,1,NULL,0,&p));
    assert(p.state==BC5_NEED_OUTPUT && p.consumed==6 && !p.produced);
    size_t offset=p.consumed;
    data[4]=99; /* The retained frame must not borrow caller memory. */
    for(size_t i=0;i<3;i++){
        assert(!streams.feed(stream,data+offset,sizeof data-offset,1,events+i,1,&p));
        assert(p.produced==1 && p.index==i+1);
        offset+=p.consumed;
    }
    assert(offset==sizeof data && p.state==BC5_COMPLETE);
    assert(events[0].value==7 && !events[1].value && events[2].value==9);
    streams.close(stream);
    const size_t ends[]={7,14,15};
    const unsigned details[]={BC5_SHORT_HEADER,BC5_SHORT_PAYLOAD,BC5_OVERSIZED};
    for(size_t i=0;i<3;i++){
        if(i==2)data[10]=9;
        assert(!streams.open(s.plan,&s.limits,&stream));
        uint32_t status=streams.feed(stream,data,ends[i],1,events,3,&p);
        assert(status==(i==2?BC5_LIMIT:BC5_ARGUMENT));
        assert(p.state==BC5_STOPPED && p.detail==details[i] && p.produced==(i?2:1));
        assert(streams.feed(stream,NULL,0,1,events,3,&p)==status && !p.produced && !p.consumed);
        streams.close(stream);
    }
    assert(!streams.open(s.plan,&s.limits,&stream));
    api.drop_plan(s.plan);
    assert(!streams.feed(stream,data,6,0,events,3,&p) && p.produced==1);
    assert(!api.revoke(image,7));
    api.drop_image(image);
    assert(streams.feed(stream,NULL,0,1,events,3,&p)==BC5_REVOKED && p.index==1);
    streams.close(stream);
}

int main(void){
    assert(!bc_get_api_v5(5,sizeof api,&api));
    assert(bc5_query_extension(BC5_EXT_PIPELINE,1,sizeof pipe_api-1,&pipe_api)==BC5_LIMIT);
    assert(!pipe_api.open);
    assert(!bc5_query_extension(BC5_EXT_PIPELINE,1,sizeof pipe_api,&pipe_api));
    assert(!bc5_query_extension(BC5_EXT_STREAM,1,sizeof streams,&streams));
    pipeline();
    framing();
    puts("PASS retained pipelines, stage outcomes, prefix, frame splits and backpressure");
}
