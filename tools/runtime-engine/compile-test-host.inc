/* Include after generated.c, bindings.h and bridge.inc in the native fixture.
 * Read scalar counters only; never copy ownership or consume an admission.
 * Each call authenticates the current owner and requires no active operation.
 */
#include <assert.h>
#include <stdint.h>

uint32_t bc_runtime_engine_test_conditional_in_expression(const void *raw, uint32_t expression_kind){
    const bc_engine *e=raw;
    assert(bc_runtime_engine_control_access(raw)==0 && e->f_9.f_3==1 && e->f_11.f_3==1);
    const bc_compile_work *job=e->f_9.f_0;
    const bc_compile_candidate *candidate=e->f_11.f_0;
    assert(job->f_1==6);
    if(expression_kind==29){
        /* An owned field join has emitted its first arm and can still stop. */
        return candidate->f_4.f_2==20 && candidate->f_4.f_15.f_13==34 &&
            candidate->f_15.f_5==12 && candidate->f_16.f_2 &&
            candidate->f_16.f_0.f_6==1 &&
            candidate->f_16.f_0.f_0.data[0].f_13==6;
    }
    if(expression_kind==30){
        return candidate->f_4.f_15.f_3.f_8==5 &&
            candidate->f_14.f_15.f_5==12 && candidate->f_16.f_2 &&
            candidate->f_16.f_0.f_6==1 &&
            candidate->f_16.f_0.f_0.data[0].f_13==6;
    }
    if(expression_kind==31){
        if(candidate->f_4.f_16!=2 || candidate->f_21.f_3<2)return 0;
        const bc_compile_conditional_slot *slots=candidate->f_21.f_0;
        const bc_compile_conditional_level *level=slots[1].f_0.f_0;
        assert(candidate->f_21.f_3==2 && candidate->f_21.f_1==32*sizeof(*slots));
        assert(slots[0].f_0.f_3==1 && slots[1].f_0.f_3==1);
        assert(slots[0].f_0.f_1==sizeof(*level) && slots[1].f_0.f_1==sizeof(*level));
        assert(slots[0].f_0.f_0!=level);
        return level->f_0.f_2 && level->f_0.f_0.f_6==1 &&
            level->f_0.f_0.f_0.data[0].f_13==6;
    }
    if(expression_kind==32){
        return candidate->f_21.f_3==0 && candidate->f_4.f_16==0 &&
            candidate->f_16.f_2 && candidate->f_19.f_5==12;
    }
    if(expression_kind==33){
        if(candidate->f_21.f_3!=1 || candidate->f_4.f_16!=1)return 0;
        const bc_compile_conditional_slot *slots=candidate->f_21.f_0;
        const bc_compile_conditional_level *level=slots[0].f_0.f_0;
        return level->f_0.f_2 && level->f_3.f_5==12;
    }
    if(!candidate->f_16.f_2)return 0;
    if(expression_kind==36){
        const uint8_t kind=candidate->f_17.f_12;
        if(!candidate->f_16.f_4 || (kind!=8 && kind!=9) || candidate->f_17.f_13!=26 ||
           candidate->f_4.f_16!=1 || candidate->f_21.f_3!=1)return 0;
        const bc_compile_conditional_slot *slots=candidate->f_21.f_0;
        const bc_compile_conditional_level *level=slots[0].f_0.f_0;
        return level->f_0.f_2 && level->f_0.f_0.f_6==1 && level->f_0.f_0.f_0.data[0].f_13==6;
    }
    if(expression_kind==34 || expression_kind==35){
        const uint8_t kind=candidate->f_17.f_12;
        const uint8_t phase=candidate->f_17.f_13;
        if(!candidate->f_16.f_4 || (kind!=8 && kind!=9))return 0;
        if(expression_kind==34)return phase==23;
        return phase==28 && candidate->f_18.f_13.f_8!=0;
    }
    if(expression_kind==16){
        const uintptr_t used=candidate->f_20.f_3;
        if(!candidate->f_16.f_8 || used<2 || candidate->f_20.f_7)return 0;
        const uint8_t phase=candidate->f_20.f_0.data[used-1].f_8;
        return phase==82 || phase==83;
    }
    if(expression_kind==17 || expression_kind==18){
        const uint8_t phase=candidate->f_18.f_10.data[0].f_16;
        if(!candidate->f_16.f_3 || !candidate->f_18.f_10.data[0].f_26)return 0;
        if(expression_kind==17)return phase==14;
        const uintptr_t destination=candidate->f_18.f_10.data[0].f_27;
        return destination<16 && candidate->f_18.f_10.data[0].f_5==destination &&
            (phase==11 || phase==19);
    }
    if(expression_kind==19){
        const uintptr_t slot=candidate->f_17.f_3.f_2.data[0].f_7;
        return candidate->f_16.f_3 && candidate->f_17.f_3.f_2.data[0].f_15==94 &&
            slot!=0 && candidate->f_16.f_1.f_3==127+slot;
    }
    if(expression_kind==20 || expression_kind==21){
        const uint8_t phase=candidate->f_18.f_13.f_17;
        return candidate->f_16.f_4 && candidate->f_18.f_13.f_16==8 &&
            candidate->f_18.f_13.f_20==(expression_kind==21) &&
            candidate->f_18.f_13.f_8==0 && (phase==2 || phase==31);
    }
    if(expression_kind==22){
        const uintptr_t slot=candidate->f_17.f_3.f_2.data[0].f_7;
        const uint8_t phase=candidate->f_18.f_0.data[0].f_15;
        return candidate->f_16.f_3 && candidate->f_17.f_3.f_2.data[0].f_15==30 &&
            slot>=145 && candidate->f_16.f_1.f_3==slot-1 && (phase==6 || phase==7 || phase==8);
    }
    if(expression_kind==23){
        return candidate->f_16.f_4 && candidate->f_17.f_13==1 &&
            candidate->f_19.f_0.f_11==2 && candidate->f_17.f_3.f_4>1;
    }
    if(expression_kind==24){
        return candidate->f_16.f_4 && candidate->f_17.f_13==2 &&
            candidate->f_18.f_13.f_0==16 && candidate->f_18.f_13.f_2==1 &&
            candidate->f_18.f_13.f_16==8 && candidate->f_18.f_13.f_17==2;
    }
    if(expression_kind==25){
        /* The constructor has staged one projected leaf and has more to copy. */
        return candidate->f_16.f_4 && candidate->f_17.f_13==1 &&
            candidate->f_19.f_0.f_11==3 && candidate->f_18.f_13.f_16==1 &&
            candidate->f_18.f_13.f_8==1 && candidate->f_18.f_13.f_7==2;
    }
    if(expression_kind==26 || expression_kind==27){
        if(!candidate->f_16.f_4 || candidate->f_17.f_13!=1 || candidate->f_19.f_0.f_11!=3)return 0;
        if(expression_kind==26)return candidate->f_19.f_5==8 && candidate->f_17.f_3.f_4>1;
        return candidate->f_19.f_5==4 && candidate->f_19.f_6 &&
            candidate->f_18.f_13.f_16==1 && candidate->f_18.f_13.f_8==1 && candidate->f_18.f_13.f_7==2;
    }
    if(expression_kind==28){
        return candidate->f_16.f_4 && candidate->f_17.f_13==1 &&
            candidate->f_19.f_5==4 && candidate->f_18.f_13.f_16==3 &&
            candidate->f_18.f_13.f_8!=0;
    }
    if(expression_kind==5){
        return candidate->f_16.f_4 && candidate->f_17.f_12==5 &&
            candidate->f_17.f_13==6 && candidate->f_17.f_10>=2;
    }
    if(expression_kind==10){
        return candidate->f_16.f_4 && candidate->f_17.f_12==8 &&
            candidate->f_17.f_13==13 && candidate->f_16.f_6.f_14==2;
    }
    if(expression_kind==12){
        return candidate->f_16.f_4 && candidate->f_17.f_12==9 &&
            candidate->f_17.f_13==13 && candidate->f_17.f_10!=0 &&
            candidate->f_16.f_6.f_14==2;
    }
    if(expression_kind==14 || expression_kind==15){
        const uint8_t kind=candidate->f_17.f_12;
        if(!candidate->f_16.f_4 || candidate->f_17.f_13!=18)return 0;
        return expression_kind==14 ? kind==8 : kind==9 && candidate->f_17.f_8!=0;
    }
    if(candidate->f_17.f_3.f_7<2)return 0;
    if(expression_kind==0)return candidate->f_16.f_3;
    if(!candidate->f_16.f_4)return 0;
    const uint8_t kind=candidate->f_17.f_12;
    const uint8_t phase=candidate->f_17.f_13;
    if(expression_kind==1)return kind==2;
    if(expression_kind==2)return kind==4 && phase!=34;
    if(expression_kind==3)return kind==4 && phase==34;
    if(expression_kind==6)return kind==6 && phase==9;
    if(expression_kind==7)return kind==6 && phase==2 && candidate->f_16.f_5.f_3!=0;
    if(expression_kind==8)return kind==7 && phase==9;
    if(expression_kind==9)return kind==7 && phase==2 && candidate->f_16.f_5.f_3!=0;
    if(expression_kind==11)return kind==8 && phase==2 && candidate->f_16.f_5.f_3!=0;
    if(expression_kind==13)return kind==9 && phase==2 && candidate->f_16.f_5.f_3!=0;
    return kind==5 && phase==2 && candidate->f_16.f_5.f_3!=0;
}

uint32_t bc_runtime_engine_test_conditional_between_arms(const void *raw){
    const bc_engine *e=raw;
    assert(bc_runtime_engine_control_access(raw)==0 && e->f_9.f_3==1 && e->f_11.f_3==1);
    const bc_compile_work *job=e->f_9.f_0;
    const bc_compile_candidate *candidate=e->f_11.f_0;
    assert(job->f_1==6);
    if(!candidate->f_16.f_2 || candidate->f_16.f_0.f_6!=1)return 0;
    const uint8_t phase=candidate->f_16.f_0.f_0.data[0].f_13;
    const uintptr_t arm=candidate->f_16.f_0.f_0.data[0].f_12;
    return phase==6 || (phase==24 && arm==1);
}

uintptr_t bc_runtime_engine_test_compile_epoch(const void *raw){
    const bc_engine *e=raw;
    assert(bc_runtime_engine_control_access(raw)==0);
    return e->f_0.f_4;
}

uintptr_t bc_runtime_engine_test_compile_next(const void *raw){
    const bc_engine *e=raw;
    assert(bc_runtime_engine_control_access(raw)==0);
    return e->f_0.f_5;
}

uintptr_t bc_runtime_engine_test_compile_phase(const void *raw){
    const bc_engine *e=raw;
    assert(bc_runtime_engine_control_access(raw)==0 && e->f_9.f_3==1);
    const bc_compile_work *job=e->f_9.f_0;
    return job->f_1;
}

uintptr_t bc_runtime_engine_test_compile_view_cursor(const void *raw){
    const bc_engine *e=raw;
    assert(bc_runtime_engine_control_access(raw)==0 && e->f_9.f_3==1);
    const bc_compile_work *job=e->f_9.f_0;
    assert(job->f_1==9);
    return job->f_14.f_2==4 ? job->f_14.f_1 : 0;
}

uint32_t bc_runtime_engine_test_legacy_verifier_flow(const void *raw){
    const bc_engine *e=raw;
    assert(bc_runtime_engine_control_access(raw)==0 && e->f_9.f_3==1 && e->f_11.f_3==1);
    const bc_compile_work *job=e->f_9.f_0;
    const bc_compile_candidate *candidate=e->f_11.f_0;
    assert(job->f_1==7 && candidate->f_9.f_3==1);
    const bc_compile_proof *proof=candidate->f_9.f_0;
    return proof->f_13 && proof->f_9==5;
}

uintptr_t bc_runtime_engine_test_legacy_reborrow_cursor(const void *raw,uint32_t site){
    const bc_engine *e=raw;
    assert(bc_runtime_engine_control_access(raw)==0 && e->f_9.f_3==1 && e->f_11.f_3==1);
    const bc_compile_work *job=e->f_9.f_0;
    const bc_compile_candidate *candidate=e->f_11.f_0;
    assert(job->f_1==7 && candidate->f_9.f_3==1);
    const bc_compile_proof *proof=candidate->f_9.f_0;
    if(!proof->f_13 || proof->f_9!=3 || proof->f_2.f_8!=9)return 0;
    return site?proof->f_2.f_3.f_4:proof->f_2.f_3.f_3;
}

uintptr_t bc_runtime_engine_test_compile_fuel(const void *raw){
    const bc_engine *e=raw;
    assert(bc_runtime_engine_control_access(raw)==0 && e->f_9.f_3==1);
    const bc_compile_work *job=e->f_9.f_0;
    return job->f_13;
}
void bc_runtime_engine_test_set_compile_fuel(void *raw,uintptr_t fuel){
    bc_engine *e=raw;
    assert(bc_runtime_engine_control_access(raw)==0 && e->f_9.f_3==1);
    bc_compile_work *job=e->f_9.f_0;
    assert(job->f_0!=0 && job->f_1==0 && job->f_13==UINTPTR_MAX);
    job->f_13=fuel;
}
uint32_t bc_runtime_engine_test_output_reborrow(const void *raw){
    const bc_engine *e=raw;
    assert(bc_runtime_engine_control_access(raw)==0 && e->f_9.f_3==1 && e->f_11.f_3==1);
    const bc_compile_work *job=e->f_9.f_0;
    const bc_compile_candidate *candidate=e->f_11.f_0;
    assert(job->f_1==7 && candidate->f_11.f_3==1);
    const bc_compile_output_proof *proof=candidate->f_11.f_0;
    if(proof->f_0.f_6!=4 || proof->f_0.f_3.f_9!=3 || proof->f_0.f_3.f_2.f_8!=9)return 0;
    return proof->f_0.f_3.f_2.f_3.f_3 ? 2 : 1;
}

uintptr_t bc_runtime_engine_test_loop_patch_cursor(const void *raw,uint8_t phase){
    const bc_engine *e=raw;
    assert(bc_runtime_engine_control_access(raw)==0 && e->f_9.f_3==1 && e->f_11.f_3==1);
    const bc_compile_work *job=e->f_9.f_0;
    const bc_compile_candidate *candidate=e->f_11.f_0;
    assert(job->f_1==6);
    const uintptr_t used=candidate->f_8.f_3;
    if(candidate->f_4.f_2!=2 || !used)return 0;
    return candidate->f_8.f_0.data[used-1].f_8==phase ? candidate->f_8.f_0.data[used-1].f_7 : 0;
}

uintptr_t bc_runtime_engine_test_body_bindings(const void *raw){
    const bc_engine *e=raw;
    assert(bc_runtime_engine_control_access(raw)==0 && e->f_9.f_3==1 && e->f_11.f_3==1);
    const bc_compile_work *job=e->f_9.f_0;
    const bc_compile_candidate *candidate=e->f_11.f_0;
    assert(job->f_1==6);
    return candidate->f_4.f_2==10 ? 1+candidate->f_6.f_4 : 0;
}

uintptr_t bc_runtime_engine_test_post_rewind(const void *raw){
    const bc_engine *e=raw;
    assert(bc_runtime_engine_control_access(raw)==0 && e->f_9.f_3==1 && e->f_11.f_3==1);
    const bc_compile_work *job=e->f_9.f_0;
    const bc_compile_candidate *candidate=e->f_11.f_0;
    assert(job->f_1==6);
    return candidate->f_4.f_2==9 ? 1+candidate->f_0.f_0.f_3-candidate->f_4.f_13.f_0 : 0;
}

uintptr_t bc_runtime_engine_test_body_token_visits(const void *raw,uint8_t phase){
    const bc_engine *e=raw;
    assert(bc_runtime_engine_control_access(raw)==0 && e->f_9.f_3==1 && e->f_11.f_3==1);
    const bc_compile_work *job=e->f_9.f_0;
    const bc_compile_candidate *candidate=e->f_11.f_0;
    assert(job->f_1==6);
    return candidate->f_4.f_2==phase ? 1+candidate->f_8.f_1.f_0.f_6 : 0;
}

uintptr_t bc_runtime_engine_test_body_operand_visits(const void *raw,uint8_t request){
    const bc_engine *e=raw;
    assert(bc_runtime_engine_control_access(raw)==0 && e->f_9.f_3==1 && e->f_11.f_3==1);
    const bc_compile_work *job=e->f_9.f_0;
    const bc_compile_candidate *candidate=e->f_11.f_0;
    assert(job->f_1==6);
    const uint8_t phase=candidate->f_4.f_2;
    const int evaluating_statement=phase==20 && candidate->f_4.f_15.f_20;
    return (phase==15 || phase==19 || phase==24 || evaluating_statement) && candidate->f_8.f_6==request
        ? 1+candidate->f_4.f_15.f_3.f_7 : 0;
}

uintptr_t bc_runtime_engine_test_declaration_header_visits(const void *raw,uint8_t request){
    const bc_engine *e=raw;
    assert(bc_runtime_engine_control_access(raw)==0 && e->f_9.f_3==1 && e->f_11.f_3==1);
    const bc_compile_work *job=e->f_9.f_0;
    const bc_compile_candidate *candidate=e->f_11.f_0;
    assert(job->f_1==6);
    const uint8_t phase=candidate->f_4.f_15.f_13;
    return candidate->f_4.f_2==20 && candidate->f_8.f_6==request && (phase==12 || phase==20)
        ? candidate->f_4.f_15.f_23.f_0.f_0.f_6 : 0;
}

uintptr_t bc_runtime_engine_test_initializer_probe_visits(const void *raw,uint8_t phase){
    const bc_engine *e=raw;
    assert(bc_runtime_engine_control_access(raw)==0 && e->f_9.f_3==1 && e->f_11.f_3==1);
    const bc_compile_work *job=e->f_9.f_0;
    const bc_compile_candidate *candidate=e->f_11.f_0;
    assert(job->f_1==6);
    if(phase==108) {
        /* A selected record copy must validate its two ranges before STORE. */
        return candidate->f_4.f_2==40 ? job->f_4+1 : 0;
    }
    if(phase>=95 && phase<=107) {
        static const uint8_t phases[]={98,105,114,125,148,150,151,152,155,162,189,184,184};
        const uint8_t operand_phase=phases[phase-95];
        const int returning=candidate->f_4.f_2==20 && candidate->f_4.f_15.f_12==2;
        const uintptr_t used=candidate->f_4.f_15.f_3.f_4;
        return returning && used!=0 && candidate->f_4.f_15.f_3.f_2.data[used-1].f_15==operand_phase ? job->f_4+1 : 0;
    }
    if(phase>=92 && phase<=94) {
        const uint8_t operand_phase=phase==92 ? 66 : phase==93 ? 11 : 14;
        const int body=candidate->f_4.f_2==45 && candidate->f_4.f_15.f_12==15 &&
            candidate->f_4.f_15.f_13==operand_phase;
        const int arm=candidate->f_16.f_4 && candidate->f_17.f_12==15 &&
            candidate->f_17.f_13==operand_phase;
        return body || arm ? job->f_4+1 : 0;
    }
    if(phase==91) {
        const uint8_t kind=candidate->f_17.f_12;
        return candidate->f_16.f_4 && (kind==6 || kind==7) && candidate->f_17.f_17 &&
            candidate->f_17.f_13==9 ? job->f_4+1 : 0;
    }
    if(phase==90) {
        return candidate->f_16.f_8 && candidate->f_16.f_18==1 &&
            candidate->f_17.f_13==2 ? job->f_4+1 : 0;
    }
    if(phase==89) {
        const int body=candidate->f_4.f_2==45 && candidate->f_4.f_15.f_13==3;
        const int arm=candidate->f_16.f_8 && candidate->f_16.f_4 &&
            (candidate->f_17.f_12==13 || candidate->f_17.f_12==14) && candidate->f_17.f_13==3;
        return body || arm ? job->f_4+1 : 0;
    }
    if(phase==88) {
        const uintptr_t depth=candidate->f_4.f_16;
        if(depth!=2 || candidate->f_21.f_3<depth) return 0;
        const bc_compile_conditional_slot *slots=candidate->f_21.f_0;
        const bc_compile_conditional_level *level=slots[depth-1].f_0.f_0;
        return level->f_0.f_12==1 ? job->f_4+1 : 0;
    }
    if(phase==87) {
        /* The conditional's record owner is ready and its field cursor has started. */
        return candidate->f_16.f_12==10 ? job->f_4+1 : 0;
    }
    if(phase==60 || phase==61) {
        const uint8_t endpoint=phase==60 ? 45 : 49;
        return candidate->f_4.f_2==20 && candidate->f_4.f_15.f_13==endpoint
            ? 1+candidate->f_4.f_15.f_3.f_7 : 0;
    }
    if(phase==62 || phase==63) {
        if(candidate->f_4.f_2!=20) return 0;
        const uint8_t semantic=candidate->f_4.f_15.f_13;
        const int finishing=semantic==54 && candidate->f_4.f_15.f_3.f_4==1 &&
            candidate->f_4.f_15.f_3.f_2.data[0].f_15==85;
        return (phase==62 ? finishing : semantic==55) ? 1+candidate->f_14.f_17.f_9.f_21 : 0;
    }
    if(phase>=64 && phase<=66) {
        if(candidate->f_4.f_2!=20) return 0;
        const uint8_t semantic=candidate->f_4.f_15.f_13;
        if(phase==64) {
            const uintptr_t groups=candidate->f_4.f_15.f_10;
            /* Wait for the atom's token scan before observing the first closer. */
            if(groups==3 && candidate->f_4.f_15.f_18) return 0;
            return semantic==58 && groups>0 && groups<=3 ? 4-groups : 0;
        }
        if(phase==65) {
            const int finishing=semantic==60 && candidate->f_4.f_15.f_3.f_4==1 &&
                candidate->f_4.f_15.f_3.f_2.data[0].f_15==87;
            return finishing ? 1+candidate->f_14.f_17.f_10.f_14 : 0;
        }
        return semantic==61 ? 1+candidate->f_14.f_17.f_10.f_0.f_6 : 0;
    }
    if(phase>=67 && phase<=69) {
        if(candidate->f_4.f_2!=20) return 0;
        const uint8_t semantic=candidate->f_4.f_15.f_13;
        if(phase==69) return semantic==68 ? 1+candidate->f_14.f_17.f_10.f_14 : 0;
        const uint8_t endpoint=candidate->f_14.f_21.f_12;
        return semantic==66 && endpoint==(phase==67 ? 2 : 5)
            ? 1+candidate->f_4.f_15.f_3.f_7 : 0;
    }
    if(phase==70) {
        if(candidate->f_4.f_2!=20) return 0;
        const uint8_t semantic=candidate->f_4.f_15.f_13;
        if(semantic==73 && !candidate->f_4.f_15.f_18) return 1;
        return semantic==77 ? 2 : 0;
    }
    if(phase>=71 && phase<=74) {
        const uint8_t kind=phase<=72 ? 10 : phase-62;
        if(candidate->f_4.f_2!=20 || candidate->f_4.f_15.f_12!=kind) return 0;
        const uint8_t semantic=candidate->f_4.f_15.f_13;
        if(phase==72) return semantic==66 ? 1+candidate->f_4.f_15.f_3.f_7 : 0;
        const uintptr_t left=candidate->f_4.f_15.f_10;
        return semantic==80 && left<=64 ? 65-left : 0;
    }
    if(phase>=75 && phase<=77) {
        if(candidate->f_4.f_2!=20 || candidate->f_4.f_15.f_12!=11 ||
           candidate->f_4.f_15.f_13!=76) return 0;
        const uint8_t array_phase=candidate->f_14.f_10.data[0].f_16;
        if(phase==75) return array_phase==14 ? 1+candidate->f_14.f_10.data[0].f_9 : 0;
        if(phase==77) {
            const uintptr_t groups=candidate->f_14.f_10.data[0].f_2;
            const uintptr_t left=candidate->f_14.f_10.data[0].f_3;
            return array_phase==22 && groups==2 ? 1+groups-left : 0;
        }
        if(array_phase==7 && !candidate->f_4.f_15.f_3.f_10) return 1;
        return array_phase==32 ? 2 : 0;
    }
    if(phase==78 || phase==79) {
        /* One scalar Pratt step while the enclosing aggregate-result CALL is live. */
        const uint8_t kind=phase==78 ? 11 : 12;
        if(candidate->f_4.f_2!=20 || candidate->f_4.f_15.f_12!=kind ||
           candidate->f_4.f_15.f_13!=74) return 0;
        const uintptr_t used=candidate->f_4.f_15.f_3.f_4;
        if(used!=2) return 0;
        const uint8_t operand=candidate->f_4.f_15.f_3.f_2.data[1].f_15;
        return operand==1 || operand==2 ? 1+candidate->f_4.f_15.f_3.f_7 : 0;
    }
    if(phase==80 || phase==81) {
        /* The conditional head emits its branch before either arm is lowered. */
        const uint8_t kind=phase==80 ? 11 : 12;
        if(candidate->f_4.f_2!=20 || candidate->f_4.f_15.f_12!=kind ||
           candidate->f_4.f_15.f_13!=70 || candidate->f_16.f_0.f_18) return 0;
        const uint8_t root=candidate->f_16.f_0.f_0.data[0].f_13;
        return root==4 && candidate->f_16.f_0.f_6==1 ? 1 :
               root==5 && candidate->f_16.f_0.f_6==2 ? 2 : 0;
    }
    if(phase>=82 && phase<=84) {
        if(candidate->f_4.f_2!=20 || candidate->f_4.f_15.f_12!=12) return 0;
        const uint8_t semantic=candidate->f_4.f_15.f_13;
        if(phase==82 && semantic==68 && candidate->f_22.f_0.f_14==0) {
            /* The path cursor starts scanning the first selector. */
            return candidate->f_22.f_0.f_16 ? 2 : 1;
        }
        if(phase>=83 && semantic==69 && candidate->f_14.f_13.f_17==31 &&
           candidate->f_14.f_13.f_8==0 && candidate->f_14.f_13.f_20==(phase==83)) {
            /* The first typed leaf read completes before the copy advances. */
            return candidate->f_14.f_13.f_18==2 ? 1 : 2;
        }
        return 0;
    }
    if(phase==85 || phase==86) {
        if(candidate->f_4.f_2!=20 || candidate->f_4.f_15.f_12!=12) return 0;
        const uint8_t semantic=candidate->f_4.f_15.f_13;
        if(phase==85 && semantic==64 && candidate->f_14.f_15.f_0.f_11<=5) {
            /* One constructor field store, still before the result site exists. */
            const uint8_t field=candidate->f_14.f_15.f_0.f_10;
            return field==5 ? 1 : field==6 ? 2 : 0;
        }
        if(phase==86 && semantic==69 && !candidate->f_4.f_15.f_18 &&
           candidate->f_14.f_13.f_16==2 && candidate->f_14.f_13.f_17==2) {
            /* Materialization reads just one staged scalar slot per batch. */
            const uintptr_t row=candidate->f_14.f_13.f_8;
            return row<=1 ? row+1 : 0;
        }
        return 0;
    }
    if(phase==58) {
        const uint8_t field_phase=candidate->f_14.f_15.f_0.f_10;
        return candidate->f_4.f_2==38 && candidate->f_14.f_15.f_0.f_6 != 0 &&
            candidate->f_14.f_15.f_0.f_11 == 0 && (field_phase == 6 || field_phase == 2)
            ? candidate->f_14.f_15.f_0.f_8 : 0;
    }
    if(phase==59) {
        return candidate->f_4.f_2==39 && candidate->f_14.f_13.f_17==2 &&
            candidate->f_14.f_13.f_8<candidate->f_14.f_13.f_7 ? candidate->f_14.f_13.f_14 : 0;
    }
    if(phase==57) {
        return candidate->f_4.f_2==37 && candidate->f_14.f_0.data[0].f_20 &&
            candidate->f_14.f_0.data[0].f_15==1 ? candidate->f_4.f_15.f_3.f_3.f_0.f_6 : 0;
    }
    if(phase==56) {
        return candidate->f_4.f_2==31 ? 1+candidate->f_4.f_18.f_6 : 0;
    }
    if(phase==55) {
        return candidate->f_4.f_2==28 ? 1+candidate->f_4.f_15.f_3.f_7 : 0;
    }
    if(phase==54) {
        if(candidate->f_4.f_2!=20 || candidate->f_4.f_15.f_13!=32 ||
           candidate->f_4.f_15.f_3.f_4!=1 || candidate->f_4.f_15.f_3.f_2.data[0].f_15!=75 ||
           candidate->f_14.f_15.f_5!=4) return 0;
        return candidate->f_14.f_13.f_16==3 && candidate->f_14.f_13.f_8!=0
            ? candidate->f_14.f_13.f_14 : 0;
    }
    if(phase==51 || phase==52 || phase==53) {
        const uintptr_t used=phase==53 ? 2 : 1;
        if(candidate->f_4.f_2!=20 || candidate->f_4.f_15.f_13!=32 ||
           candidate->f_4.f_15.f_3.f_4!=used || candidate->f_4.f_15.f_3.f_2.data[used-1].f_15!=75 ||
           candidate->f_14.f_15.f_5!=4 || candidate->f_14.f_15.f_6!=(phase!=51)) return 0;
        if(phase==53 && candidate->f_4.f_15.f_3.f_2.data[0].f_15!=76) return 0;
        /* One leaf is staged; the slot allocation and store for the next leaf are separate. */
        const uint8_t copy_phase=candidate->f_14.f_13.f_17;
        return candidate->f_14.f_13.f_16==1 && candidate->f_14.f_13.f_8==1 &&
            (copy_phase==3 || copy_phase==4) ? candidate->f_14.f_13.f_14 : 0;
    }
    if(phase==50) {
        if(candidate->f_4.f_2!=20 || candidate->f_4.f_15.f_13!=32 ||
           candidate->f_4.f_15.f_3.f_4!=1) return 0;
        return candidate->f_4.f_15.f_3.f_2.data[0].f_15==92 &&
            candidate->f_14.f_14.f_18==1 ? 1+candidate->f_14.f_15.f_2.f_4 : 0;
    }
    if(phase==49) {
        if(candidate->f_4.f_2!=20 || candidate->f_4.f_15.f_13!=32 ||
           candidate->f_4.f_15.f_3.f_4!=1) return 0;
        if(candidate->f_4.f_15.f_3.f_2.data[0].f_15!=90) return 0;
        const uintptr_t groups=candidate->f_4.f_15.f_3.f_2.data[0].f_8;
        return groups<=2 ? 3-groups : 0;
    }
    if(phase==47 || phase==48) {
        if(candidate->f_4.f_2!=20 || candidate->f_4.f_15.f_13!=32) return 0;
        const uintptr_t used=candidate->f_4.f_15.f_3.f_4;
        if(used!=(phase==47 ? 2u : 1u)) return 0;
        const uint8_t frame_phase=candidate->f_4.f_15.f_3.f_2.data[used-1].f_15;
        return frame_phase==(phase==47 ? 87 : 88) ? candidate->f_14.f_17.f_10.f_0.f_6 : 0;
    }
    if(phase==45 || phase==46) {
        /* Track visits in returned-view dependency finishing and publication. */
        if(candidate->f_4.f_2!=20 || candidate->f_4.f_15.f_13!=32) return 0;
        const uintptr_t used=candidate->f_4.f_15.f_3.f_4;
        if(used!= (phase==45 ? 2u : 1u)) return 0;
        const uint8_t frame_phase=candidate->f_4.f_15.f_3.f_2.data[used-1].f_15;
        return frame_phase==(phase==45 ? 85 : 86) ? candidate->f_14.f_17.f_9.f_21 : 0;
    }
    if(phase==44) {
        /* Observe pause after the inner CALL and before acquiring its slice. */
        if(candidate->f_4.f_2!=20 || candidate->f_4.f_15.f_13!=32 ||
           candidate->f_4.f_15.f_3.f_4!=1) return 0;
        const uint8_t frame_phase=candidate->f_4.f_15.f_3.f_2.data[0].f_15;
        return frame_phase==84 ? 1 : frame_phase==80 ? 2 : 0;
    }
    if(phase==42 || phase==43) {
        if(candidate->f_4.f_2!=20 || candidate->f_4.f_15.f_13!=32 ||
           candidate->f_4.f_15.f_3.f_4!=1) return 0;
        const uint8_t frame_phase=candidate->f_4.f_15.f_3.f_2.data[0].f_15;
        if(phase==42) {
            const uint8_t capture_phase=candidate->f_14.f_17.f_4.f_16;
            return frame_phase==82 && (capture_phase==31 || capture_phase==32)
                ? capture_phase-30 : 0;
        }
        const uint8_t endpoint_phase=candidate->f_14.f_17.f_5.f_12;
        return frame_phase==81 ? 1 : frame_phase==80 && endpoint_phase==2 ? 2 : 0;
    }
    if(phase==40 || phase==41) {
        /* Observe outer constructor staging independently of nested CALLs. */
        if(candidate->f_4.f_2!=20 || candidate->f_4.f_15.f_13!=32 ||
           candidate->f_4.f_15.f_3.f_12!=0) return 0;
        if(phase==40) return candidate->f_14.f_14.f_16==2 && candidate->f_14.f_14.f_17==2
            ? 1+candidate->f_14.f_14.f_8 : 0;
        const uint8_t field_phase=candidate->f_14.f_15.f_0.f_10;
        return field_phase==5 || field_phase==6 ? candidate->f_14.f_15.f_0.f_8 : 0;
    }
    if(phase==38 || phase==39) {
        /* Observe materialization of an array literal inside a captured CALL. */
        if(candidate->f_4.f_2!=20 || candidate->f_4.f_15.f_13!=32 ||
           (candidate->f_14.f_10.data[0].f_24==0 && !candidate->f_14.f_10.data[0].f_25)) return 0;
        const uint8_t array_phase=candidate->f_14.f_10.data[0].f_16;
        if(phase==38) return array_phase==14 ? 1+candidate->f_14.f_10.data[0].f_9 : 0;
        if(!candidate->f_14.f_10.data[0].f_19) return 0;
        return array_phase==11 ? 1 : array_phase==19 ? 2 : 0;
    }
    if(phase==37) {
        const uint8_t statement_phase=candidate->f_4.f_15.f_13;
        /* An argument capture has reserved its private destination. */
        return candidate->f_4.f_2==20 && (statement_phase==32 || statement_phase==36)
            ? candidate->f_14.f_14.f_14 : 0;
    }
    if(candidate->f_4.f_2!=20 || candidate->f_4.f_15.f_13!=phase) return 0;
    if(phase==21) return candidate->f_14.f_8.f_3.f_0.f_6;
    if(phase==31 || phase==33) return candidate->f_14.f_13.f_14;
    if(phase==35) {
        /* Observe the transition after the first projected read was emitted. */
        const uint8_t copy_phase=candidate->f_14.f_13.f_17;
        const uintptr_t row=candidate->f_14.f_13.f_8;
        return candidate->f_14.f_13.f_18==0 &&
            ((copy_phase==31 && row==0) || (copy_phase==2 && row==1))
            ? candidate->f_14.f_13.f_14 : 0;
    }
    if(phase==34) {
        /* A field value has been stored and its separator consumed. */
        const uint8_t field_phase=candidate->f_15.f_0.f_10;
        return candidate->f_15.f_0.f_6 != 0 && candidate->f_15.f_0.f_11 == 0 &&
            (field_phase == 6 || field_phase == 2) ? candidate->f_15.f_0.f_8 : 0;
    }
    if(phase==32 || phase==36) {
        /* Count token scans inside the captured CALL, after classification. */
        return candidate->f_14.f_0.data[0].f_20 && candidate->f_14.f_0.data[0].f_15==1
            ? candidate->f_4.f_15.f_3.f_3.f_0.f_6 : 0;
    }
    if(phase==30) {
        /* Count the private list operand copies before the lexical owner exists. */
        return candidate->f_14.f_10.data[0].f_16==14
            ? 1+candidate->f_14.f_10.data[0].f_9 : 0;
    }
    if(phase==29) {
        /* Observe a call argument or range endpoint, after any prefix scans. */
        const uint8_t resume=candidate->f_14.f_12.f_12;
        return candidate->f_14.f_12.f_13 && (resume==16 || resume==21)
            ? candidate->f_14.f_12.f_0.f_0.f_6 : 0;
    }
    /* The named initializer first peeks past the name. Watch the argument scan. */
    if(phase==28 && (!candidate->f_14.f_9.f_38 || candidate->f_14.f_9.f_36!=11)) return 0;
    return candidate->f_14.f_9.f_6.f_0.f_6;
}

uintptr_t bc_runtime_engine_test_body_finish_cursor(const void *raw){
    const bc_engine *e=raw;
    assert(bc_runtime_engine_control_access(raw)==0 && e->f_9.f_3==1 && e->f_11.f_3==1);
    const bc_compile_work *job=e->f_9.f_0;
    const bc_compile_candidate *candidate=e->f_11.f_0;
    assert(job->f_1==6);
    if(candidate->f_4.f_2==7) return candidate->f_4.f_4;
    if(candidate->f_4.f_2==20 && candidate->f_4.f_15.f_12==3 && candidate->f_4.f_15.f_13==36)
        return candidate->f_4.f_15.f_10;
    return 0;
}

uintptr_t bc_runtime_engine_test_aggregate_cursor(const void *raw,uint8_t phase){
    const bc_engine *e=raw;
    assert(bc_runtime_engine_control_access(raw)==0 && e->f_9.f_3==1 && e->f_11.f_3==1);
    const bc_compile_work *job=e->f_9.f_0;
    const bc_compile_candidate *candidate=e->f_11.f_0;
    assert(job->f_1==6 && candidate->f_4.f_2==0);
    if(phase==7){
        if(candidate->f_4.f_7!=5 || !candidate->f_4.f_10)return 0;
        return candidate->f_4.f_12.f_4;
    }
    if(candidate->f_4.f_7!=phase)return 0;
    if(phase==4)return candidate->f_4.f_10 ? candidate->f_4.f_6.f_6.f_13.f_0.f_17 : 0;
    if(phase==5)return candidate->f_4.f_9>1 ? candidate->f_4.f_9-1 : 0;
    if(phase!=3)return candidate->f_4.f_9;
    if(candidate->f_4.f_8.f_17!=20 || candidate->f_4.f_8.f_22)return 0;
    return candidate->f_4.f_8.f_9;
}

uintptr_t bc_runtime_engine_test_origin_cursor(const void *raw){
    const bc_engine *e=raw;
    assert(bc_runtime_engine_control_access(raw)==0 && e->f_9.f_3==1 && e->f_11.f_3==1);
    const bc_compile_work *job=e->f_9.f_0;
    const bc_compile_candidate *candidate=e->f_11.f_0;
    assert(job->f_1==6 && candidate->f_4.f_2==0);
    return candidate->f_4.f_6.f_1;
}

uintptr_t bc_runtime_engine_test_origin_statements(const void *raw){
    const bc_engine *e=raw;
    assert(bc_runtime_engine_control_access(raw)==0 && e->f_9.f_3==1 && e->f_11.f_3==1);
    const bc_compile_work *job=e->f_9.f_0;
    const bc_compile_candidate *candidate=e->f_11.f_0;
    assert(job->f_1==6 && candidate->f_4.f_2==0);
    return candidate->f_4.f_6.f_5 ? candidate->f_4.f_6.f_6.f_4 : 0;
}

uint32_t bc_runtime_engine_test_origin_in_range(const void *raw){
    const bc_engine *e=raw;
    assert(bc_runtime_engine_control_access(raw)==0 && e->f_9.f_3==1 && e->f_11.f_3==1);
    const bc_compile_work *job=e->f_9.f_0;
    const bc_compile_candidate *candidate=e->f_11.f_0;
    assert(job->f_1==6 && candidate->f_4.f_2==0);
    return candidate->f_4.f_6.f_5 && candidate->f_4.f_6.f_6.f_5.f_3==2 &&
        candidate->f_4.f_6.f_6.f_6.f_1==2 && candidate->f_4.f_6.f_6.f_6.f_2;
}

uint32_t bc_runtime_engine_test_origin_inside_nested_scope(const void *raw){
    const bc_engine *e=raw;
    assert(bc_runtime_engine_control_access(raw)==0 && e->f_9.f_3==1 && e->f_11.f_3==1);
    const bc_compile_work *job=e->f_9.f_0;
    const bc_compile_candidate *candidate=e->f_11.f_0;
    assert(job->f_1==6 && candidate->f_4.f_2==0);
    return candidate->f_4.f_6.f_5 && candidate->f_4.f_6.f_6.f_7==2;
}

uint32_t bc_runtime_engine_test_origin_between_cases(const void *raw){
    const bc_engine *e=raw;
    assert(bc_runtime_engine_control_access(raw)==0 && e->f_9.f_3==1 && e->f_11.f_3==1);
    const bc_compile_work *job=e->f_9.f_0;
    const bc_compile_candidate *candidate=e->f_11.f_0;
    assert(job->f_1==6 && candidate->f_4.f_2==0);
    // Depth 1: switch in the if block, with one merged arm and the next case pending.
    if(!candidate->f_4.f_6.f_5 || candidate->f_4.f_6.f_6.f_7!=1)return 0;
    return candidate->f_4.f_6.f_6.f_9.data[1].f_5 &&
        candidate->f_4.f_6.f_6.f_9.data[1].f_6==5;
}

uint32_t bc_runtime_engine_test_origin_binding_range(const void *raw){
    const bc_engine *e=raw;
    assert(bc_runtime_engine_control_access(raw)==0 && e->f_9.f_3==1 && e->f_11.f_3==1);
    const bc_compile_work *job=e->f_9.f_0;
    const bc_compile_candidate *candidate=e->f_11.f_0;
    assert(job->f_1==6 && candidate->f_4.f_2==0);
    if(!candidate->f_4.f_6.f_5 || candidate->f_4.f_6.f_6.f_6.f_1!=2 ||
        !candidate->f_4.f_6.f_6.f_6.f_2)return 0;
    const uint8_t target=candidate->f_4.f_6.f_6.f_5.f_3;
    const uintptr_t visible=candidate->f_4.f_6.f_6.f_1.f_5;
    if(target==4){assert(visible==1);return 1;}
    if(target==5){assert(visible==2);return 2;}
    return 0;
}

uint32_t bc_runtime_engine_test_origin_argument(const void *raw){
    const bc_engine *e=raw;
    assert(bc_runtime_engine_control_access(raw)==0 && e->f_9.f_3==1 && e->f_11.f_3==1);
    const bc_compile_work *job=e->f_9.f_0;
    const bc_compile_candidate *candidate=e->f_11.f_0;
    assert(job->f_1==6 && candidate->f_4.f_2==0);
    if(!candidate->f_4.f_6.f_5)return 0;
    const uintptr_t depth=candidate->f_4.f_6.f_6.f_7;
    if(candidate->f_4.f_6.f_6.f_12.data[0].f_1!=2)return 0;
    if(depth==2 && candidate->f_4.f_6.f_6.f_12.data[1].f_1==1 &&
        candidate->f_4.f_6.f_6.f_6.f_1==2 && candidate->f_4.f_6.f_6.f_6.f_2)return 1;
    if(depth==1 && candidate->f_4.f_6.f_6.f_12.data[0].f_0.f_1==1 &&
        candidate->f_4.f_6.f_6.f_6.f_1==0)return 2;
    return 0;
}

uint32_t bc_runtime_engine_test_origin_nested_operator(const void *raw){
    const bc_engine *e=raw;
    assert(bc_runtime_engine_control_access(raw)==0 && e->f_9.f_3==1 && e->f_11.f_3==1);
    const bc_compile_work *job=e->f_9.f_0;
    const bc_compile_candidate *candidate=e->f_11.f_0;
    assert(job->f_1==6 && candidate->f_4.f_2==0);
    if(!candidate->f_4.f_6.f_5)return 0;
    const uintptr_t depth=candidate->f_4.f_6.f_6.f_7;
    const uint8_t branch=candidate->f_4.f_6.f_6.f_9.data[0].f_6;
    if(branch==1 && depth==3 && candidate->f_4.f_6.f_6.f_12.data[0].f_1==4 &&
        candidate->f_4.f_6.f_6.f_6.f_1==2 && candidate->f_4.f_6.f_6.f_6.f_2)return 1;
    if(branch==3 && depth==4 && candidate->f_4.f_6.f_6.f_12.data[1].f_1==5 &&
        candidate->f_4.f_6.f_6.f_12.data[2].f_1==1 && candidate->f_4.f_6.f_6.f_12.data[3].f_1==2 &&
        candidate->f_4.f_6.f_6.f_12.data[3].f_0.f_1==1 && candidate->f_4.f_6.f_6.f_6.f_1==0)return 2;
    return 0;
}

uint32_t bc_runtime_engine_test_origin_array_operand(const void *raw){
    const bc_engine *e=raw;
    assert(bc_runtime_engine_control_access(raw)==0 && e->f_9.f_3==1 && e->f_11.f_3==1);
    const bc_compile_work *job=e->f_9.f_0;
    const bc_compile_candidate *candidate=e->f_11.f_0;
    assert(job->f_1==6 && candidate->f_4.f_2==0);
    if(!candidate->f_4.f_6.f_5 || candidate->f_4.f_6.f_6.f_12.data[0].f_1!=6)return 0;
    const uintptr_t depth=candidate->f_4.f_6.f_6.f_7;
    if(depth==4 && candidate->f_4.f_6.f_6.f_12.data[1].f_1==7 &&
        candidate->f_4.f_6.f_6.f_12.data[2].f_1==1 && candidate->f_4.f_6.f_6.f_12.data[3].f_1==2 &&
        candidate->f_4.f_6.f_6.f_12.data[3].f_0.f_1==1 && candidate->f_4.f_6.f_6.f_6.f_1==0)return 1;
    if(depth==1 && candidate->f_4.f_6.f_6.f_5.f_3==8 &&
        candidate->f_4.f_6.f_6.f_0.f_4==1)return 2;
    return 0;
}

uintptr_t bc_runtime_engine_test_borrowed_return_count(const void *raw){
    const bc_engine *e=raw;
    assert(bc_runtime_engine_control_access(raw)==0 && e->f_9.f_3==1 && e->f_11.f_3==1);
    const bc_compile_work *job=e->f_9.f_0;
    const bc_compile_candidate *candidate=e->f_11.f_0;
    assert(job->f_1==6);
    return candidate->f_4.f_3.f_3;
}

uintptr_t bc_runtime_engine_test_finalization_cursor(const void *raw,uint32_t phase){
    const bc_engine *e=raw;
    assert(bc_runtime_engine_control_access(raw)==0 && e->f_9.f_3==1 && e->f_11.f_3==1);
    const bc_compile_work *job=e->f_9.f_0;
    const bc_compile_candidate *candidate=e->f_11.f_0;
    assert(job->f_1==6);
    return candidate->f_4.f_2==phase ? candidate->f_4.f_4 : 0;
}

uintptr_t bc_runtime_engine_test_compile_copied(const void *raw){
    const bc_engine *e=raw;
    assert(bc_runtime_engine_control_access(raw)==0 && e->f_9.f_3==1);
    const bc_compile_work *job=e->f_9.f_0;
    assert(job->f_1>=16 && job->f_1<=18);
    if(job->f_12==0){
        assert(e->f_11.f_3==1);
        const bc_compile_candidate *candidate=e->f_11.f_0;
        assert(candidate->f_10.f_3==(job->f_1!=18));
        if(job->f_11){
            assert(candidate->f_12.f_3==1 && candidate->f_13.f_3==0);
            const bc_input_program *owner=candidate->f_12.f_0;
            assert(owner->f_0.f_3==(job->f_1==18));
        }else{
            assert(candidate->f_13.f_3==1 && candidate->f_12.f_3==0);
            const bc_ordinary_program *owner=candidate->f_13.f_0;
            assert(owner->f_0.f_3==(job->f_1==18));
        }
    }else{
        assert(e->f_13.f_3==1);
        const bc_output_program *owner=e->f_13.f_0;
        assert(owner->f_0.f_3==(job->f_1==18));
    }
    return job->f_20;
}
uintptr_t bc_runtime_engine_test_compile_copy_bytes(void){
    return BC_OUTPUT_RETENTION_BYTES;
}
uintptr_t bc_runtime_engine_test_plain_compile_copy_bytes(uint32_t input){
    return input ? BC_INPUT_RETENTION_BYTES : BC_ORDINARY_RETENTION_BYTES;
}

static uintptr_t direct_retention_deadline, direct_retention_cursor;
static size_t direct_retention_attempts;
static uint32_t direct_retention_mode, direct_retention_stopped;

static uint32_t direct_retention_stop_probe(void){return direct_retention_stopped?2:0;}

void bc_runtime_engine_test_begin_direct_retention(uintptr_t deadline,uint32_t mode){
    assert(!direct_retention_mode && mode>=1 && mode<=3);
    direct_retention_deadline=deadline;
    direct_retention_cursor=0;
    direct_retention_stopped=0;
    direct_retention_mode=mode;
    if(mode==3)bc_runtime_engine_compile_stop_begin(direct_retention_stop_probe);
}

void bc_runtime_engine_test_direct_retention_copy(uintptr_t copied){
    if(!direct_retention_mode)return;
    assert(!direct_retention_stopped && copied>direct_retention_cursor && copied-direct_retention_cursor<=1024);
    if(direct_retention_cursor==0)direct_retention_attempts=probe_attempts();
    assert(probe_attempts()==direct_retention_attempts);
    const size_t source_width=sizeof(((bc_output_stored *)0)->f_0);
    assert(direct_retention_cursor>=source_width || copied<=source_width);
    direct_retention_cursor=copied;
    if((direct_retention_mode==1 && copied==1024) ||
       (direct_retention_mode!=1 && copied>source_width)){
        if(direct_retention_mode!=3)bc_runtime_engine_test_set_clock(direct_retention_deadline);
        direct_retention_stopped=1;
    }
}

void bc_runtime_engine_test_end_direct_retention(void){
    assert(direct_retention_stopped && probe_attempts()==direct_retention_attempts);
    if(direct_retention_mode==3)assert(bc_runtime_engine_compile_stop_end()==2);
    direct_retention_mode=0;
}

uintptr_t bc_runtime_engine_test_freeze_position(const void *raw,uint32_t cursor){
    const bc_engine *e=raw;
    assert(bc_runtime_engine_control_access(raw)==0 && e->f_9.f_3==1);
    const bc_compile_work *job=e->f_9.f_0;
    assert(job->f_1==7);
    return cursor?job->f_21.f_2:job->f_21.f_0;
}
