#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include "native/cli-console.h"

typedef struct {
    HANDLE handle;
    bool terminal;
    volatile LONG stop;
    uint8_t pending[4];
    int at, count;
    bool have_input;
    uint8_t *input;
    size_t capacity, used;
    const uint8_t *output;
    size_t length;
} console_job;

static bool stopping(console_job *job) {
    return InterlockedCompareExchange(&job->stop, 0, 0) != 0;
}

static uint32_t next_byte(void *context, uint8_t *byte) {
    console_job *job = context;
    DWORD count;
    if (stopping(job)) return BC_CONSOLE_CANCELLED;
    if (!job->terminal) {
        if (!ReadFile(job->handle, byte, 1, &count, NULL)) {
            const DWORD error = GetLastError();
            return error == ERROR_BROKEN_PIPE || error == ERROR_HANDLE_EOF
                ? BC_CONSOLE_EOF : BC_CONSOLE_IO;
        }
        return count ? BC_CONSOLE_OK : BC_CONSOLE_EOF;
    }
    if (job->at == job->count) {
        WCHAR units[2];
        if (!ReadConsoleW(job->handle, units, 1, &count, NULL)) return BC_CONSOLE_IO;
        if (!count || (!job->have_input && units[0] == 0x1a)) return BC_CONSOLE_EOF;
        int width = 1;
        if (units[0] >= 0xd800 && units[0] <= 0xdbff) {
            if (stopping(job)) return BC_CONSOLE_CANCELLED;
            if (!ReadConsoleW(job->handle, units + 1, 1, &count, NULL) || !count) return BC_CONSOLE_IO;
            width = 2;
        }
        job->count = WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, units, width,
            (char *)job->pending, sizeof job->pending, NULL, NULL);
        if (!job->count) return BC_CONSOLE_IO;
        job->at = 0;
        job->have_input = true;
    }
    *byte = job->pending[job->at++];
    return BC_CONSOLE_OK;
}

static DWORD WINAPI read_line(void *context) {
    console_job *job = context;
    return bc_console_line(next_byte, job, job->input, job->capacity, &job->used);
}

static DWORD WINAPI write_output(void *context) {
    console_job *job = context;
    WCHAR units[4096];
    const size_t length = job->length;
    if (length > sizeof units / sizeof units[0]) return BC_CONSOLE_IO;
    if (!length) return BC_CONSOLE_OK;
    DWORD total = (DWORD)length, offset = 0;
    if (job->terminal) {
        const int converted = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS,
            (const char *)job->output, (int)length, units, (int)(sizeof units / sizeof units[0]));
        if (!converted) return BC_CONSOLE_IO;
        total = (DWORD)converted;
    }
    while (offset < total) {
        if (stopping(job)) return BC_CONSOLE_CANCELLED;
        DWORD count;
        const BOOL written = job->terminal
            ? WriteConsoleW(job->handle, units + offset, total - offset, &count, NULL)
            : WriteFile(job->handle, job->output + offset, total - offset, &count, NULL);
        if (!written || !count) return BC_CONSOLE_IO;
        offset += count;
    }
    return BC_CONSOLE_OK;
}

static uint32_t interruption(uintptr_t deadline) {
    if (bc_cli_cancel_requested()) return BC_CONSOLE_CANCELLED;
    if (deadline && bc_runtime_engine_monotonic_ticks() >= deadline) return BC_CONSOLE_DEADLINE;
    return BC_CONSOLE_OK;
}

/* Console handles and redirected anonymous pipes both use synchronous I/O.
 * Cancel the exact thread and join before returning its stack-owned buffers. */
static uint32_t perform(console_job *job, DWORD handle_id, LPTHREAD_START_ROUTINE operation, uintptr_t deadline) {
    uint32_t status = interruption(deadline);
    if (status) return status;
    job->handle = GetStdHandle(handle_id);
    if (!job->handle || job->handle == INVALID_HANDLE_VALUE) return BC_CONSOLE_IO;
    DWORD mode;
    job->terminal = GetConsoleMode(job->handle, &mode) != 0;
    HANDLE thread = CreateThread(NULL, 0, operation, job, 0, NULL);
    if (!thread) return BC_CONSOLE_IO;
    DWORD waited;
    do {
        waited = WaitForSingleObject(thread, 10);
        status = interruption(deadline);
    } while (waited == WAIT_TIMEOUT && status == BC_CONSOLE_OK);
    if (waited == WAIT_OBJECT_0 && status == BC_CONSOLE_OK) {
        DWORD result;
        status = GetExitCodeThread(thread, &result) ? result : BC_CONSOLE_IO;
    } else if (waited != WAIT_OBJECT_0) {
        if (!status) status = BC_CONSOLE_IO;
        InterlockedExchange(&job->stop, 1);
        do {
            CancelSynchronousIo(thread);
            waited = WaitForSingleObject(thread, 10);
        } while (waited == WAIT_TIMEOUT);
    }
    CloseHandle(thread);
    return status;
}

uint32_t bc_cli_console_read(uint8_t *data, size_t capacity, size_t *length, uintptr_t deadline) {
    console_job job = {.input = data, .capacity = capacity};
    const uint32_t status = perform(&job, STD_INPUT_HANDLE, read_line, deadline);
    *length = job.used;
    return status;
}

uint32_t bc_cli_console_write(const uint8_t *data, size_t length, uintptr_t deadline) {
    console_job job = {.output = data, .length = length};
    return perform(&job, STD_OUTPUT_HANDLE, write_output, deadline);
}
