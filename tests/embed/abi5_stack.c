/* Linux measurement only. Run one phase per fresh process with the default
   pthread stack. Lowest resident page estimates depth, not exact live bytes. */
#define _GNU_SOURCE
#include "brownie_v5.h"
#include <assert.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>

static bc5_api api;
static bc5_descriptor descriptor;
static bc5_image *image;
static uint8_t source[BC5_SOURCE_MAX];
static size_t length;

static void compile_rule(void) {
    bc5_result error;
    assert(!api.compile(source, length, &image, &descriptor, &error));
}

static size_t depth(void *base, size_t size, size_t page, unsigned char *pages) {
    assert(!mincore(base, size, pages));
    size_t i = 0;
    while (i < size / page && !(pages[i] & 1)) ++i;
    return size - i * page;
}

static void *measure(void *phase) {
    pthread_attr_t attr;
    void *base;
    size_t size;
    assert(!pthread_getattr_np(pthread_self(), &attr));
    assert(!pthread_attr_getstack(&attr, &base, &size));
    assert(!pthread_attr_destroy(&attr));
    long page = sysconf(_SC_PAGESIZE);
    assert(page > 0 && size % page == 0);
    unsigned char *pages = malloc(size / page);
    assert(pages);
    size_t before = depth(base, size, page, pages);
    if (image) {
        bc5_proof proof;
        assert(!bc5_analyze(image, descriptor.count * BC5_CELL_BYTES, &proof));
    } else {
        compile_rule();
    }
    size_t after = depth(base, size, page, pages);
    printf("%s instructions=%u functions=%u stack=%zu page=%ld before=%zu after=%zu\n",
           (char *)phase, descriptor.instructions, descriptor.functions, size, page, before, after);
    free(pages);
    return NULL;
}

int main(int argc, char **argv) {
    assert(argc == 3 && (!strcmp(argv[1], "compile") || !strcmp(argv[1], "analyze")));
    assert(!bc_get_api_v5(5, sizeof api, &api));
    FILE *file = fopen(argv[2], "rb");
    assert(file);
    length = fread(source, 1, sizeof source, file);
    assert(length && !ferror(file) && fgetc(file) == EOF);
    fclose(file);
    if (!strcmp(argv[1], "analyze")) compile_rule();
    pthread_t thread;
    assert(!pthread_create(&thread, NULL, measure, argv[1]));
    assert(!pthread_join(thread, NULL));
    api.drop_image(image);
}
