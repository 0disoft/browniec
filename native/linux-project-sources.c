#define _GNU_SOURCE
#include "native/linux-cli-io.h"
#include "native/anchored-source-loader/bridge.h"

#include <fcntl.h>
#include <linux/openat2.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <unistd.h>

enum { DEFAULT_FILES = 16, MAX_FILES = 32, MAX_NAME = 240, MAX_SOURCE = 4096, TRUSTED_SOURCE = 16384 };
enum { AS_OK = 0, AS_ARGUMENT = 1, AS_NAME = 2, AS_LIMIT = 3, AS_IO = 4,
       AS_ALLOCATION = 9, AS_DEADLINE = 11 };
typedef struct {
    char name[MAX_NAME + 1];
    size_t offset, length;
    dev_t device;
    ino_t inode;
} member;
typedef struct {
    int directory;
    size_t count;
    bool attempted, ready;
    member members[MAX_FILES];
    uint8_t bytes[MAX_SOURCE];
    uint8_t *wide;
} project_sources;

static int open_leaf(int dir, const char *path) {
    const struct open_how how = {
        .flags = O_RDONLY | O_NONBLOCK | O_CLOEXEC,
        .resolve = RESOLVE_BENEATH | RESOLVE_NO_SYMLINKS | RESOLVE_NO_XDEV
    };
    return (int)syscall(SYS_openat2, dir, path, &how, sizeof(how));
}

static project_sources *open_root(const char *name, uint32_t *status) {
    *status = AS_IO;
    const int fd = open(name, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW);
    if (fd < 0) return NULL;
    project_sources *owner = calloc(1, sizeof(*owner));
    if (!owner) { close(fd); *status = AS_ALLOCATION; return NULL; }
    owner->directory = fd;
    return owner;
}

void bc_asl_close(void *raw) {
    project_sources *owner = raw;
    if (!owner) return;
    if (owner->directory >= 0) close(owner->directory);
    free(owner->wide);
    free(owner);
}

void *bc_asl_open(const uint8_t *root, size_t length) {
    char name[BC_LINUX_PATH_MAX + 1];
    uint32_t status;
    return bc_linux_path(root, length, name) ? open_root(name, &status) : NULL;
}

static uint32_t read_member(int directory, const char *name, uint8_t *out, size_t capacity,
                            size_t *used, dev_t *device, ino_t *inode) {
    const int fd = open_leaf(directory, name);
    if (fd < 0) return AS_IO;
    struct stat information;
    uint32_t status = AS_IO;
    if (!fstat(fd, &information) && S_ISREG(information.st_mode) && information.st_nlink == 1) {
        const uint32_t read = bc_linux_read(fd, out, capacity, used);
        if (read == BC_LINUX_INPUT_LIMIT) status = AS_LIMIT;
        else if (read == BC_LINUX_INPUT_OK && !fstat(fd, &information) && information.st_nlink == 1) {
            *device = information.st_dev;
            *inode = information.st_ino;
            status = AS_OK;
        }
    }
    if (close(fd)) return AS_IO;
    return status;
}

void *bc_asl_open_project(const uint8_t *path, size_t length, uint8_t *out,
                          size_t capacity, size_t *used, uint32_t *status) {
    char name[BC_LINUX_PATH_MAX + 1];
    *status = AS_NAME;
    if (capacity > 65536 || !bc_linux_path(path, length, name)) return NULL;
    char *leaf = strrchr(name, '/');
    const char *parent = ".";
    if (leaf) { *leaf++ = 0; parent = *name ? name : "/"; } else { leaf = name; }
    if (!*leaf || !strcmp(leaf, ".") || !strcmp(leaf, "..")) return NULL;
    project_sources *owner = open_root(parent, status);
    if (!owner) return NULL;
    dev_t device;
    ino_t inode;
    *status = read_member(owner->directory, leaf, out, capacity, used, &device, &inode);
    if (*status) { bc_asl_close(owner); return NULL; }
    return owner;
}

uint32_t bc_asl_member(void *raw, const uint8_t *name, size_t length) {
    project_sources *owner = raw;
    if (!owner || owner->attempted || owner->count == MAX_FILES) return AS_ARGUMENT;
    if (!name || !length || length > MAX_NAME || memchr(name, 0, length)) return AS_NAME;
    char *saved = owner->members[owner->count].name;
    memcpy(saved, name, length);
    saved[length] = 0;
    for (size_t i = 0; i < owner->count; ++i)
        if (!strcasecmp(saved, owner->members[i].name)) return AS_NAME;
    ++owner->count;
    return AS_OK;
}

uint32_t bc_asl_collect_until(void *raw, size_t limit, size_t deadline) {
    return bc_asl_collect_with_files(raw, limit, deadline, DEFAULT_FILES);
}

static uint32_t collect(project_sources *owner, size_t limit, size_t member_limit, size_t deadline, size_t files) {
    if (!owner || owner->attempted || !owner->count) return AS_ARGUMENT;
    if ((files != DEFAULT_FILES && files != MAX_FILES) || owner->count > files) return AS_LIMIT;
    owner->attempted = true;
    uint8_t *data = owner->bytes;
    if (limit > MAX_SOURCE) {
        owner->wide = malloc(limit);
        if (!owner->wide) return AS_ALLOCATION;
        data = owner->wide;
    }
    size_t offset = 0;
    uint32_t status = AS_OK;
    for (size_t i = 0; i < owner->count && !status; ++i) {
        if (deadline && bc_runtime_engine_monotonic_ticks() >= deadline) { status = AS_DEADLINE; break; }
        member *entry = &owner->members[i];
        entry->offset = offset;
        const size_t remaining = limit - offset;
        status = read_member(owner->directory, entry->name, data + offset, remaining < member_limit ? remaining : member_limit,
                             &entry->length, &entry->device, &entry->inode);
        for (size_t j = 0; !status && j < i; ++j)
            if (entry->device == owner->members[j].device && entry->inode == owner->members[j].inode)
                status = AS_IO;
        offset += entry->length;
    }
    if (!status && deadline && bc_runtime_engine_monotonic_ticks() >= deadline) status = AS_DEADLINE;
    if (close(owner->directory) && !status) status = AS_IO;
    owner->directory = -1;
    owner->ready = status == AS_OK;
    return status;
}

uint32_t bc_asl_collect_with_files(void *raw, size_t limit, size_t deadline, size_t files) {
    if (limit > MAX_SOURCE) return AS_ARGUMENT;
    return collect(raw, limit, limit, deadline, files);
}

uint32_t bc_asl_collect_wide(void *raw, size_t limit, size_t member_limit, size_t deadline) {
    if (limit > TRUSTED_SOURCE) return AS_ARGUMENT;
    return collect(raw, limit, member_limit, deadline, DEFAULT_FILES);
}

uint32_t bc_asl_collect(void *raw, size_t limit) {
    return bc_asl_collect_until(raw, limit, 0);
}

size_t bc_asl_copy(void *raw, size_t index, uint32_t part, uint8_t *out, size_t capacity) {
    project_sources *owner = raw;
    if (!owner || !owner->ready || index >= owner->count || part > 1) return SIZE_MAX;
    const member *entry = &owner->members[index];
    const uint8_t *payload = owner->wide ? owner->wide : owner->bytes;
    const void *data = part ? (const void *)(payload + entry->offset) : (const void *)entry->name;
    const size_t used = part ? entry->length : strlen(entry->name);
    if (used > capacity || (!out && used)) return SIZE_MAX;
    if (used) memcpy(out, data, used);
    return used;
}
