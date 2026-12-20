#define _GNU_SOURCE
#include "brownie_v5.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>
#include <sys/syscall.h>
#include <time.h>
#include <unistd.h>

static size_t completed;
static unsigned second_row_reads;
static int controlled;

// Only this test executable supplies the SDK boot clock. Keep the first
// row at t=100, admit the next at t=100 and hit its cutoff during execution.
int clock_gettime(clockid_t id, struct timespec *out){
    if(!controlled || id!=CLOCK_BOOTTIME)
        return (int)syscall(SYS_clock_gettime,id,out);
    out->tv_sec=100;
    out->tv_nsec=0;
    if(controlled==2){
        if(++second_row_reads>=10)out->tv_sec=101;
        return 0;
    }
    if(completed==1 && second_row_reads++>0)out->tv_sec=101;
    return 0;
}

static void packed_deadline(bc5_api *api){
    const uint8_t src[]="layout P { id: u16le\nv: i32le\nf: u16be }\n"
                        "rule packed(x: bytes): i64 { return sum(i64, records[P](x).v) }";
    uint8_t data[8192]={0};
    bc5_descriptor d;
    bc5_image *im;
    bc5_plan *plan;
    bc5_result event;
    bc5_approval grant={.generation=1,.limits={BC5_FUEL_MAX,1000,sizeof data}};
    assert(!api->compile(src,sizeof src-1,&im,&d,&event));
    memcpy(grant.digest,d.digest,64);
    assert(!api->approve(im,&grant,&plan));
    api->drop_image(im);
    for(unsigned mode=0;mode<=1;mode++){
        second_row_reads=0;
        controlled=2;
        event.value=99;
        assert(bc5_execute_mode(mode,plan,&grant.limits,data,sizeof data,&event)==BC5_DEADLINE);
        controlled=0;
        assert(second_row_reads==10 && event.value==99);
    }
    api->drop_plan(plan);
}

int main(void){
    bc5_api api;
    bc5_execution_v3 timed;
    assert(!bc_get_api_v5(5,sizeof api,&api));
    packed_deadline(&api);
    assert(!bc5_query_extension(BC5_EXT_EXECUTION,3,sizeof timed,&timed));
    const uint8_t source[]="rule next(x: i64): i64 { return x + 1 }";
    bc5_image *image;
    bc5_descriptor d;
    bc5_result ref;
    assert(!api.compile(source,sizeof source-1,&image,&d,&ref));
    bc5_approval grant={.generation=7,.limits={100,5000,8}};
    memcpy(grant.digest,d.digest,64);
    bc5_plan *plan;
    assert(!api.approve(image,&grant,&plan));
    api.drop_image(image);

    int64_t x[]={41,42,43};
    bc5_row rows[3];
    for(size_t i=0;i<3;i++)rows[i]=(bc5_row){(const uint8_t *)&x[i],8};
    assert(!api.execute(plan,&grant.limits,rows[0].data,8,&ref));
    assert(ref.outcome==BC5_RETURN && ref.value==42);

    // Exercise both sides of min(shared deadline, per-row deadline).
    for(int shared=0;shared<2;shared++){
        bc5_limits limits=grant.limits;
        limits.deadline_ms=shared?5000:1000;
        bc5_result results[3],sentinel[2];
        memset(results,0xa5,sizeof results);
        memcpy(sentinel,results+1,sizeof sentinel);
        completed=0;
        second_row_reads=0;
        controlled=1;
        uint64_t deadline=timed.deadline_after(shared?1000:5000);
        uint32_t status=timed.execute_until(0,plan,&limits,rows,3,results,3,&completed,deadline);
        controlled=0;
        assert(status==BC5_DEADLINE && completed==1 && second_row_reads>=2);
        assert(results[0].outcome==BC5_RETURN && results[0].value==42);
        assert(results[0].generation==7 && results[0].fuel_used==ref.fuel_used);
        assert(results[0].error==0 && results[0].offset==0 && !results[0].reason[0]);
        assert(!memcmp(results+1,sentinel,sizeof sentinel));
        assert(!api.execute(plan,&limits,rows[1].data,8,&results[1]));
        assert(results[1].outcome==BC5_RETURN && results[1].value==43);
    }
    bc5_pipeline_v1 pipes;
    bc5_stream_v1 streams;
    assert(!bc5_query_extension(BC5_EXT_PIPELINE,1,sizeof pipes,&pipes));
    assert(!bc5_query_extension(BC5_EXT_STREAM,1,sizeof streams,&streams));
    bc5_stage stages[2]={{plan,grant.limits},{plan,grant.limits}};
    stages[1].limits.deadline_ms=1000;
    bc5_pipeline *pipeline;
    assert(!pipes.open(stages,2,&pipeline));
    bc5_pipeline_result events[3]={0};
    events[1].count=99;
    completed=second_row_reads=0;
    controlled=1;
    assert(pipes.execute_batch(pipeline,rows,3,events,3,&completed)==BC5_DEADLINE);
    assert(completed==1 && events[0].stages[1].value==43 && events[1].count==99);
    bc5_pipeline_stream_v1 frames;
    assert(!bc5_query_extension(BC5_EXT_PIPELINE_STREAM,1,sizeof frames,&frames));
    bc5_stream *chain;
    completed=second_row_reads=0;
    assert(!frames.open(pipeline,&chain));
    pipes.close(pipeline);

    // A paused stream retains its original cutoff across feeds.
    completed=second_row_reads=0;
    bc5_stream *stream;
    bc5_progress progress;
    assert(!streams.open(plan,&stages[1].limits,&stream));
    const uint8_t frame[12]={8,0,0,0,41};
    assert(!frames.feed(chain,frame,sizeof frame,0,events,1,&progress));
    assert(progress.produced==1 && progress.index==1 && events[0].stages[1].value==43);
    assert(!frames.feed(chain,frame,sizeof frame,1,NULL,0,&progress));
    assert(progress.state==BC5_NEED_OUTPUT);
    assert(!streams.feed(stream,frame,sizeof frame,1,NULL,0,&progress));
    assert(progress.state==BC5_NEED_OUTPUT && progress.consumed==sizeof frame);
    completed=second_row_reads=1;
    assert(streams.feed(stream,NULL,0,1,&ref,1,&progress)==BC5_DEADLINE);
    assert(!progress.produced && progress.state==BC5_STOPPED);
    assert(frames.feed(chain,NULL,0,1,events+1,1,&progress)==BC5_DEADLINE);
    assert(!progress.produced && progress.index==1 && events[1].count==99);
    frames.close(chain);
    controlled=0;
    streams.close(stream);
    api.drop_plan(plan);
    puts("PASS shortest pipeline and paused stream deadlines");
    puts("PASS in-flight batch deadlines preserve completed prefix and untouched suffix");
}
