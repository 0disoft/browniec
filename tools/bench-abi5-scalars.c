/* Linux AMD64. Pass two SDK library files, then the three example paths
   (shipping, checkout, ratio). The eight-cell case is generated here. */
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
    bc5_analysis_v3 proof;
    bc5_execution_v2 execution;
    bc5_plan *plan;
    bc5_result events[BC5_BATCH_MAX];
} host;

static host hosts[2];
static bc5_row rows[BC5_BATCH_MAX];
static const uint64_t cells[]={41000,1,50,3,4,5,6,7};

static double now(void){
    struct timespec t;
    assert(!clock_gettime(CLOCK_THREAD_CPUTIME_ID,&t));
    return t.tv_sec*1e9+t.tv_nsec;
}

static void load(host *h,const char *path){
    void *lib=dlopen(path,RTLD_NOW|RTLD_LOCAL);
    assert(lib);
    uint32_t (*api)(uint32_t,size_t,bc5_api*)=dlsym(lib,"bc_get_api_v5");
    uint32_t (*query)(uint32_t,uint32_t,size_t,void*)=dlsym(lib,"bc5_query_extension");
    assert(api && query && !api(5,sizeof h->api,&h->api));
    assert(!query(BC5_EXT_ANALYSIS,3,sizeof h->proof,&h->proof));
    assert(!query(BC5_EXT_EXECUTION,2,sizeof h->execution,&h->execution));
}

static double measure(host *h,bc5_limits limits,int batch){
    double start=now();
    if(batch){
        size_t done;
        assert(!h->execution.execute_batch(0,h->plan,&limits,rows,BC5_BATCH_MAX,
                                           h->events,BC5_BATCH_MAX,&done));
        assert(done==BC5_BATCH_MAX);
    }else{
        for(size_t i=0;i<BC5_BATCH_MAX;i++)
            assert(!h->api.execute(h->plan,&limits,rows[i].data,rows[i].size,h->events+i));
    }
    return (now()-start)/BC5_BATCH_MAX;
}

static void compare(const uint8_t *src,size_t len,int ranged){
    bc5_descriptor d;
    bc5_approval g={.generation=1,.limits={BC5_FUEL_MAX,5000,0}};
    for(size_t k=0;k<2;k++){
        host *h=hosts+k;
        bc5_image *im;
        bc5_result e;
        assert(!h->api.compile(src,len,&im,&d,&e));
        assert(d.count && d.count<=8 && d.fields[0].type!=BC5_BYTES);
        g.limits.input_bytes=8*d.count;
        memcpy(g.digest,d.digest,64);
        if(ranged){
            bc5_range ranges[8];
            for(size_t j=0;j<d.count;j++)
                ranges[j]=(bc5_range){j,0,d.fields[j].type==BC5_BOOL?1:50000};
            assert(!h->proof.approve_ranges(im,&g,ranges,d.count,&h->plan));
        }else{
            assert(!h->api.approve(im,&g,&h->plan));
        }
        h->api.drop_image(im);
    }
    for(size_t i=0;i<BC5_BATCH_MAX;i++)
        rows[i]=(bc5_row){(const uint8_t *)cells,g.limits.input_bytes};
    for(int batch=0;batch<2;batch++){
        for(int j=0;j<44;j++){
            double t[2];
            for(int l=0;l<2;l++){
                int k=(l+j)%2;
                t[k]=measure(hosts+k,g.limits,batch);
            }
            for(size_t i=0;i<BC5_BATCH_MAX;i++){
                const bc5_result *a=hosts[0].events+i,*b=hosts[1].events+i;
                assert(a->outcome==BC5_RETURN && b->outcome==BC5_RETURN);
                assert(a->value==b->value && a->fuel_used==b->fuel_used && a->offset==b->offset);
                assert(a->generation==b->generation && a->error==b->error && !strcmp(a->reason,b->reason));
            }
            if(j>=4)printf("%s-%d-%d %.3f %.3f\n",d.rule,ranged,batch,t[0],t[1]);
        }
    }
    for(int k=0;k<2;k++)hosts[k].api.drop_plan(hosts[k].plan);
}

int main(int argc,char **argv){
    assert(argc==6);
    load(hosts,argv[1]);
    load(hosts+1,argv[2]);
    for(int i=3;i<argc;i++){
        uint8_t src[BC5_SOURCE_MAX+1];
        FILE *f=fopen(argv[i],"rb");
        assert(f);
        size_t len=fread(src,1,sizeof src,f);
        assert(!ferror(f) && len<=BC5_SOURCE_MAX);
        fclose(f);
        for(int r=0;r<2;r++)compare(src,len,r);
    }
    const uint8_t eight[]="rule eight(a: i64, b: i64, c: i64, d: i64, e: i64, f: i64, g: i64, h: i64): i64 {\n"
                          "    return a+b+c+d+e+f+g+h\n}\n";
    for(int r=0;r<2;r++)compare(eight,sizeof eight-1,r);
}
