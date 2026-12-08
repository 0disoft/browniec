#include "native/cli-console.h"
#include <string.h>

/* This state belongs to one synchronous CLI command. The terminal and the C
 * SDK never install a scenario. Neither file is opened by the guest. */
enum { SCENARIO_FILE_BYTES = 4096 };
static struct {
    uint8_t input[SCENARIO_FILE_BYTES], expected[SCENARIO_FILE_BYTES];
    size_t input_size, input_at, expected_size, output_at;
    bool active, different;
} scenario;

size_t bc_cli_scenario_limit(void) { return SCENARIO_FILE_BYTES; }

uint32_t bc_cli_scenario_begin(const uint8_t *input, size_t input_size,
                               const uint8_t *expected, size_t expected_size) {
    if (scenario.active || input_size > SCENARIO_FILE_BYTES ||
        expected_size > SCENARIO_FILE_BYTES) return 0;
    if (input_size) memcpy(scenario.input, input, input_size);
    if (expected_size) memcpy(scenario.expected, expected, expected_size);
    scenario.input_size = input_size;
    scenario.expected_size = expected_size;
    scenario.input_at = scenario.output_at = 0;
    scenario.different = false;
    scenario.active = true;
    return 1;
}

uint32_t bc_cli_scenario_active(void) { return scenario.active; }

static uint32_t scenario_next(void *context, uint8_t *byte) {
    (void)context;
    if (scenario.input_at == scenario.input_size) return BC_CONSOLE_EOF;
    *byte = scenario.input[scenario.input_at++];
    return BC_CONSOLE_OK;
}

uint32_t bc_cli_scenario_read(uint8_t *data, size_t capacity, size_t *length) {
    return bc_console_line(scenario_next, NULL, data, capacity, length);
}

uint32_t bc_cli_scenario_write(const uint8_t *data, size_t length) {
    for (size_t i = 0; i < length && !scenario.different; ++i) {
        if (scenario.output_at == scenario.expected_size ||
            scenario.expected[scenario.output_at] != data[i]) {
            scenario.different = true;
        } else {
            ++scenario.output_at;
        }
    }
    return BC_CONSOLE_OK;
}

uint32_t bc_cli_scenario_end(size_t *offset) {
    scenario.active = false;
    if (scenario.different || scenario.output_at != scenario.expected_size) {
        *offset = scenario.output_at;
        return 1;
    }
    if (scenario.input_at != scenario.input_size) {
        *offset = scenario.input_at;
        return 2;
    }
    return 0;
}
