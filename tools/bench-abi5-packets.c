/* Linux AMD64. Compare two prepared SDKs on identical packet data.
   The first two rules use stream v1, the projection uses direct execution. */
#define _POSIX_C_SOURCE 200809L
#include "brownie_v5.h"
#include <assert.h>
#include <dlfcn.h>
#include <stdio.h>
#include <string.h>
#include <time.h>

#ifdef NDEBUG
#error This benchmark checks both implementations with assertions
#endif

typedef struct {
    bc5_api api;
    bc5_stream_v1 frames;
    bc5_plan *plan;
    bc5_stream *reader;
    bc5_result event;
} host;

static uint8_t frame[4+BC5_INPUT_MAX];
static const bc5_limits limits={BC5_FUEL_MAX,BC5_MS_MAX,BC5_INPUT_MAX};

static void load(host *h,const char *path){
    void *lib=dlopen(path,RTLD_NOW|RTLD_LOCAL);
    assert(lib);
    uint32_t (*api)(uint32_t,size_t,bc5_api*)=dlsym(lib,"bc_get_api_v5");
    uint32_t (*query)(uint32_t,uint32_t,size_t,void*)=dlsym(lib,"bc5_query_extension");
    assert(api && query && !api(5,sizeof h->api,&h->api));
    assert(!query(BC5_EXT_STREAM,1,sizeof h->frames,&h->frames));
}

static double now(void){
    struct timespec t;
    assert(!clock_gettime(CLOCK_THREAD_CPUTIME_ID,&t));
    return t.tv_sec*1e9+t.tv_nsec;
}

static double measure(host *h,size_t size,unsigned repeats){
    double start=now();
    for(unsigned i=0;i<repeats;i++){
        if(h->reader){
            bc5_progress p;
            assert(!h->frames.feed(h->reader,frame,size+4,0,&h->event,1,&p));
            assert(p.consumed==size+4 && p.produced==1 && p.state==BC5_NEED_INPUT);
        }else{
            assert(!h->api.execute(h->plan,&limits,frame+4,size,&h->event));
        }
    }
    return (now()-start)/repeats;
}

static void compare(host *hosts,const char *name,const char *src,int stream,uint32_t size,unsigned repeats){
    memcpy(frame,&size,4);
    for(unsigned k=0;k<2;k++){
        host *h=hosts+k;
        bc5_descriptor d;
        bc5_image *im;
        assert(!h->api.compile((const uint8_t *)src,strlen(src),&im,&d,&h->event));
        bc5_approval g={.generation=1,.limits=limits};
        memcpy(g.digest,d.digest,64);
        assert(!h->api.approve(im,&g,&h->plan));
        h->api.drop_image(im);
        if(stream)assert(!h->frames.open(h->plan,&limits,&h->reader));
    }
    for(unsigned j=0;j<44;j++){
        double t[2];
        for(unsigned l=0;l<2;l++){
            unsigned k=(l+j)%2;
            t[k]=measure(hosts+k,size,repeats);
        }
        const bc5_result *a=&hosts[0].event,*b=&hosts[1].event;
        assert(a->outcome==BC5_RETURN && b->outcome==BC5_RETURN);
        assert(a->value==b->value && a->fuel_used==b->fuel_used && a->offset==b->offset);
        if(j>=4)printf("%s-%u %.3f %.3f\n",name,size,t[0],t[1]);
    }
    for(unsigned k=0;k<2;k++){
        host *h=hosts+k;
        if(h->reader)h->frames.close(h->reader);
        h->reader=NULL;
        h->api.drop_plan(h->plan);
    }
}

int main(int argc,char **argv){
    assert(argc==3);
    host hosts[2]={0};
    load(hosts,argv[1]);
    load(hosts+1,argv[2]);
    for(size_t i=4;i<sizeof frame;i++)frame[i]=(uint8_t)(i*73+17);
    for(uint32_t size=65536;size<=BC5_INPUT_MAX;size*=16){
        compare(hosts,"header","rule head(x: bytes): u8 { return x[0] }",1,size,16777216/size);
        compare(hosts,"checksum","rule checksum(x: bytes): i32 { return sum(i32,x) % 251 }",1,size,1048576/size);
        compare(hosts,"packed","layout P { id: u16le\nv: i32le\nflags: u16be }\n"
                "rule packed(x: bytes): i64 { return sum(i64, records[P](x).v) }",0,size,1048576/size);
    }
}
