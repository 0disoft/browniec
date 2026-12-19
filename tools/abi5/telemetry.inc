struct meter {
    pthread_mutex_t mutex;
    bc5_counters stats;
};
static void meter_drop(struct meter *m){
    if(m){pthread_mutex_destroy(&m->mutex);free(m);}
}
static uint32_t telemetry_enable(bc5_plan *p){
    if(!p)return BC5_ARGUMENT;
    if(atomic_load(&p->meter))return BC5_OK;
    struct meter *m=calloc(1,sizeof *m);
    if(!m || pthread_mutex_init(&m->mutex,NULL)){free(m);return BC5_LIMIT;}
    m->stats.generation=p->grant.generation;
    struct meter *empty=NULL;
    if(!atomic_compare_exchange_strong(&p->meter,&empty,m))meter_drop(m);
    return BC5_OK;
}
static uint32_t telemetry_read(const bc5_plan *p,bc5_counters *out){
    if(!p || !out)return BC5_ARGUMENT;
    struct meter *m=atomic_load(&p->meter);
    if(!m)return BC5_DENIED;
    pthread_mutex_lock(&m->mutex);
    *out=m->stats;
    pthread_mutex_unlock(&m->mutex);
    return BC5_OK;
}
static void record_event(struct meter *m,uint32_t status,const bc5_result *event){
    pthread_mutex_lock(&m->mutex);
    bc5_counters *s=&m->stats;
    s->executions++;
    if(status==BC5_DEADLINE)s->deadlines++;
    else if(status==BC5_REVOKED)s->revoked++;
    else if(status)s->rejected++;
    else{
        s->fuel+=event->fuel_used;
        if(event->outcome==BC5_RETURN)s->returned++;
        else if(event->outcome==BC5_FAIL)s->failed++;
        else s->trapped++;
    }
    pthread_mutex_unlock(&m->mutex);
}
