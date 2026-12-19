#include "brownie_v5.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

static bc5_api api;
static bc5_analysis_v2 ext;
static size_t rows;

static void compare(const char *src, int unknown){
    bc5_image *image;
    bc5_descriptor d;
    bc5_result event;
    uint32_t status=api.compile((const uint8_t *)src,strlen(src),&image,&d,&event);
    if(status)fprintf(stderr,"compile error %u at %llu in %s\n",event.error,(unsigned long long)event.offset,src);
    assert(!status);
    bc5_explanation details;
    bc5_cost_node nodes[128];
    assert(d.instructions<=128);
    assert(ext.explain(image,8,&details,nodes,d.instructions-1)==BC5_LIMIT);
    assert(!ext.explain(image,8,&details,nodes,128));
    const uint64_t bound=details.proof.fuel_upper;
    assert(unknown ? bound==BC5_UNKNOWN_BOUND : bound<BC5_OVER_BUDGET);
    bc5_approval a={.generation=1,.limits={BC5_FUEL_MAX,1000,8}};
    memcpy(a.digest,d.digest,64);
    bc5_plan *full,*strict=NULL;
    assert(!api.approve(image,&a,&full));
    if(unknown){
        assert(ext.approve_proven(image,&a,&strict)==BC5_DENIED);
    }else{
        a.limits.fuel=bound-1;
        assert(ext.approve_proven(image,&a,&strict)==BC5_DENIED);
        a.limits.fuel=bound;
        assert(!ext.approve_proven(image,&a,&strict));
    }
    for(uint64_t x=0;x<96;x++){
        bc5_limits large={BC5_FUEL_MAX,1000,8};
        const uint8_t *row=(const uint8_t *)&x;
        assert(!api.execute(full,&large,row,8,&event));
        assert(event.error!=8);
        if(!unknown){
            bc5_result checked;
            assert(event.fuel_used<=bound);
            assert(!api.execute(strict,&a.limits,row,8,&checked));
            assert(event.fuel_used==checked.fuel_used && event.offset==checked.offset);
            assert(event.error==checked.error && event.outcome==checked.outcome);
            assert(event.value==checked.value);
        }
        rows++;
    }
    if(strict)api.drop_plan(strict);
    api.drop_plan(full);
    api.drop_image(image);
}

int main(void){
    assert(!bc_get_api_v5(5,sizeof api,&api));
    assert(!bc5_query_extension(BC5_EXT_ANALYSIS,2,sizeof ext,&ext));
    assert(ext.header.version==2 && ext.header.size==sizeof ext);
    char src[512];
    for(unsigned k=0;k<=64;k+=4){
        for(unsigned variant=0;variant<4;variant++){
            const char *guards[]={"n > %u","n >= %u","cap < n","cap <= n"};
            char test[48];
            snprintf(test,sizeof test,guards[variant],k);
            snprintf(src,sizeof src,"rule check(n: index): index { cap: index = %u\nif %s { return 0 }\n"
                "var x: index = 0\nfor i in 1..n * 2 + 1 { if i < 4 { x += i } else { x += 1 } }\nreturn x }",k,test);
            compare(src,0);
        }
    }
    compare("rule f(n: index): index { if n != 4 { fail Wrong }\nfor i in 0..n {}\nreturn n }",0);
    compare("rule f(n: index): index { if n < 32 { if n > 8 { fail Big } }\nfor i in 0..n {}\nreturn n }",1);
    compare("rule f(n: index): index { var m := n\nif m > 8 { fail Big }\nm = 40\nfor j in 0..m {}\nreturn m }",1);
    compare("rule f(n: index): index { for i in 0..n {}\nif n > 8 { fail Big }\nreturn n }",1);
    compare("rule f(n: index): index { for i in 0..min(n, 16) { for j in 0..5 {} }\nreturn n }",0);
    printf("PASS guard, mutation, branch and nested Fuel checks on %zu rows\n",rows);
}
