/* Linux/glibc. Load one source per process. The optional population run
   keeps distinct digests live and records heap plus mapped allocations. */
#include "brownie_v5.h"
#include <assert.h>
#include <malloc.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static size_t allocated(void){
    struct mallinfo2 m=mallinfo2();
    return m.uordblks+m.hblkhd;
}
static size_t resident(void){
    FILE *f=fopen("/proc/self/statm","r");
    unsigned long pages;
    assert(f && fscanf(f,"%*u %lu",&pages)==1);
    fclose(f);
    return pages*(size_t)sysconf(_SC_PAGESIZE);
}
int main(int argc,char **argv){
    assert(argc==2 || argc==3);
    const size_t count=argc==3?strtoul(argv[2],NULL,10):32;
    assert(count && count<=10000);
    bc5_api api;
    assert(!bc_get_api_v5(5,sizeof api,&api));
    FILE *f=fopen(argv[1],"rb");
    char src[BC5_SOURCE_MAX];
    assert(f);
    size_t n=fread(src,1,sizeof src,f);
    assert(feof(f) && n+32<sizeof src);
    fclose(f);
    bc5_image **images=calloc(count,sizeof *images);
    assert(images);
    bc5_descriptor d;
    bc5_result e;
    assert(!api.compile((uint8_t *)src,n,images,&d,&e));
    api.drop_image(images[0]);
    size_t rss=resident(),before=allocated();
    char previous[64]={0};
    for(size_t i=0;i<count;i++){
        int suffix=snprintf(src+n,sizeof src-n,"\n//%06zu\n",i);
        assert(suffix==10);
        assert(!api.compile((uint8_t *)src,n+suffix,images+i,&d,&e));
        assert(memcmp(d.digest,previous,sizeof previous));
        memcpy(previous,d.digest,sizeof previous);
    }
    size_t retained=allocated()-before,after=resident();
    printf("images=%zu instructions=%u allocated=%zu bytes/image=%zu rss_delta=%zu\n",
           count,d.instructions,retained,retained/count,after>rss?after-rss:0);
    // Input storage can be reused as soon as compilation returns. The
    // shipping fixture exercises independent plans after dropping the image.
    if(!strcmp(d.rule,"shipping")){
        memset(src,0,sizeof src);
        bc5_plan *plans[2];
        bc5_approval approval={.generation=1,.limits={100,5000,8}};
        memcpy(approval.digest,d.digest,64);
        for(size_t k=0;k<2;k++)assert(!api.approve(images[count-1],&approval,&plans[k]));
        api.drop_image(images[count-1]);
        images[count-1]=NULL;
        for(size_t k=0;k<2;k++){
            int64_t x=29999+(int64_t)k;
            assert(!api.execute(plans[k],&approval.limits,(const uint8_t *)&x,8,&e));
            assert(!e.outcome && e.value==(k?0:3000));
            api.drop_plan(plans[k]);
        }
    }
    for(size_t i=0;i<count;i++)api.drop_image(images[i]);
    free(images);
}
