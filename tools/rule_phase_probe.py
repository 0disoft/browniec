"""Add timing calls only to a disposable SDK build's copied Fairy sources."""
from pathlib import Path


def instrument(source: Path):
    # Each pair encloses a successful operation. Fail on drift instead of
    # silently attaching a label to a different call site.
    regions = [
        ("runtime_engine", "prepare_eval_scalar", "let run_config::RunConfig run=parse_scalar_run(",
         "let policy_limits::RunLimits limits="),
        ("runtime_engine", "prepare_policy_value_inner", "let Result<usize,u32> staged=prepare_value_owner(",
         "switch(staged)"),
        ("value_invocation", "drive_scalar", "let Result<Option<i64>,errors::Error> advanced=",
         "return switch(advanced)"),
    ]
    modules = {}
    for phase, (module, function, start, end) in enumerate(regions):
        path = source / (module + ".fy")
        if path not in modules:
            modules[path] = path.read_text(encoding="utf-8")
        text = modules[path]
        line = next(line for line in text.splitlines() if line.startswith("fn ") and f" {function}(" in line)
        begin = text.index(line)
        stop = text.index("\n}", begin)
        body = text[begin:stop]
        if body.count(start) != 1 or body.count(end) != 1 or body.index(start) >= body.index(end):
            raise ValueError(f"Review timing boundaries for {function}")
        body = body.replace(start, f"unsafe{{bc_rule_mark({2*phase})}};\n    " + start)
        body = body.replace(end, f"unsafe{{bc_rule_mark({2*phase+1})}};\n    " + end)
        modules[path] = text[:begin] + body + text[stop:]
    for path, text in modules.items():
        path.write_text(text + '\n@link_name("bc_rule_mark") unsafe extern C fn void bc_rule_mark(u32 phase);\n',
                        encoding="utf-8", newline="\n")
