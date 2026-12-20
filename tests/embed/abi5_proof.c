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

static void wide_ranges(void){
    const char *src="fn walk(a: index,b: index): index { var x: index = 0\n"
                    "for i in a..b { x += 1 }\nreturn x }\n"
                    "rule f(a: index,b: index): index { return walk(a,b) }";
    bc5_analysis_v3 v3;
    assert(!bc5_query_extension(BC5_EXT_ANALYSIS,3,sizeof v3,&v3));
    bc5_descriptor d;
    bc5_image *im;
    bc5_result e;
    assert(!api.compile((const uint8_t *)src,strlen(src),&im,&d,&e));
    bc5_report report;
    bc5_range r[]={{0,0,0},{1,0,UINT64_MAX}};
    bc5_approval grant={.generation=1,.limits={BC5_FUEL_MAX,1000,16}};
    memcpy(grant.digest,d.digest,64);
    bc5_plan *plan;
    for(unsigned i=0;i<2;i++){
        r[1].maximum=UINT64_MAX-i;
        assert(!v3.analyze_ranges(im,16,r,2,&report,NULL,0));
        assert(report.summary.proof.fuel_upper==(i?BC5_OVER_BUDGET:BC5_UNKNOWN_BOUND));
        assert(v3.approve_ranges(im,&grant,r,2,&plan)==BC5_DENIED);
    }
    const uint64_t starts[]={0,UINT32_MAX-2,INT64_MAX-2,UINT64_MAX-5};
    uint64_t bound=0;
    for(size_t i=0;i<sizeof starts/sizeof *starts;i++){
        uint64_t a=starts[i];
        r[0]=(bc5_range){0,a,a};
        r[1]=(bc5_range){1,a,a+5};
        assert(!v3.analyze_ranges(im,16,r,2,&report,NULL,0));
        if(!i)bound=report.summary.proof.fuel_upper;
        assert(bound<BC5_OVER_BUDGET && report.summary.proof.fuel_upper==bound);
        grant.limits.fuel=bound;
        assert(!v3.approve_ranges(im,&grant,r,2,&plan));
        for(unsigned j=0;j<=5;j++){
            uint64_t row[]={a,a+j};
            assert(!api.execute(plan,&grant.limits,(const uint8_t *)row,16,&e));
            assert(e.outcome==BC5_RETURN && e.value==j && e.fuel_used<=bound);
        }
        api.drop_plan(plan);
    }
    api.drop_image(im);
}

static void ranges(void){
    const char *src="fn walk(x: index): index { for i in 0..x {}\nreturn x }\n"
                    "fn relay(x: index): index { return walk(x) }\n"
                    "rule f(n: index): index { return relay(n) + relay(3) }";
    bc5_analysis_v3 v3;
    assert(bc5_query_extension(BC5_EXT_ANALYSIS,3,sizeof v3-1,&v3)==BC5_LIMIT);
    assert(!bc5_query_extension(BC5_EXT_ANALYSIS,3,sizeof v3,&v3));
    bc5_descriptor d;
    bc5_image *im;
    bc5_result e;
    assert(!api.compile((const uint8_t *)src,strlen(src),&im,&d,&e));
    bc5_range r={0,2,8};
    bc5_context nodes[64];
    bc5_report report;
    assert(v3.analyze_ranges(im,8,&r,1,&report,nodes,d.instructions-1)==BC5_LIMIT);
    assert(!v3.analyze_ranges(im,8,NULL,0,&report,nodes,64));
    assert(report.summary.proof.fuel_upper==BC5_UNKNOWN_BOUND);
    assert(nodes[0].field==1 && nodes[0].depth==2);
    assert(nodes[0].calls[0]==(size_t)(strstr(src,"relay(n)")-src));
    assert(nodes[0].calls[1]==(size_t)(strstr(src,"walk(x)")-src));
    assert(!v3.analyze_ranges(im,8,&r,1,&report,nodes,64));
    assert(nodes[0].node.count==8 && report.specializations==4 && !report.fallbacks);
    bc5_approval grant={.generation=3,.limits={report.summary.proof.fuel_upper,1000,8}};
    memcpy(grant.digest,d.digest,64);
    bc5_plan *plan;
    grant.limits.fuel--;
    assert(v3.approve_ranges(im,&grant,&r,1,&plan)==BC5_DENIED);
    grant.limits.fuel++;
    assert(!v3.approve_ranges(im,&grant,&r,1,&plan));
    r.maximum=1;
    assert(v3.analyze_ranges(im,8,&r,1,&report,NULL,0)==BC5_ARGUMENT);
    for(uint64_t n=0;n<=10;n++){
        uint32_t status=api.execute(plan,&grant.limits,(const uint8_t *)&n,8,&e);
        if(n<2 || n>8)assert(status==BC5_DENIED);
        else assert(!status && !e.error && e.value==n+3 && e.fuel_used<=grant.limits.fuel);
    }
    bc5_execution_v2 batch;
    assert(!bc5_query_extension(BC5_EXT_EXECUTION,2,sizeof batch,&batch));
    const uint64_t values[]={8,9,2};
    bc5_row inputs[3];
    for(size_t i=0;i<3;i++)inputs[i]=(bc5_row){(const uint8_t *)&values[i],8};
    bc5_result outputs[3]={{0},{.value=99},{.value=98}};
    size_t done=0;
    assert(batch.execute_batch(0,plan,&grant.limits,inputs,3,outputs,3,&done)==BC5_DENIED);
    assert(done==1 && outputs[0].value==11 && outputs[1].value==99 && outputs[2].value==98);
    api.drop_plan(plan);
    api.drop_image(im);
}

int main(void){
    assert(!bc_get_api_v5(5,sizeof api,&api));
    assert(!bc5_query_extension(BC5_EXT_ANALYSIS,2,sizeof ext,&ext));
    assert(ext.header.version==2 && ext.header.size==sizeof ext);
    wide_ranges();
    ranges();
    const char *walk="fn walk(x: index): index { for i in 0..x {}\nreturn x }\n";
    char src[512];
    const char *bodies[]={
        "return walk(7)", "return walk(min(n, 9))",
        "if n > 12 { fail Limit }\nreturn walk(n)",
        "return walk(3) + walk(8) + walk(3)",
        "return walk(n)","x := walk(n)\nif n > 2 { fail Late }\nreturn x",
    };
    for(size_t i=0;i<sizeof bodies/sizeof bodies[0];i++){
        snprintf(src,sizeof src,"%srule f(n: index): index { %s }",walk,bodies[i]);
        compare(src,i>=4);
    }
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
