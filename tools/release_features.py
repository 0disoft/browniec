"""Feature records carried by the v0.39+ native archives."""

import json
import re
import subprocess


SDK_HEADERS = ("brownie_compile_session.h", "brownie_scalar_entry.h")
TABLE_DECLARATION = re.compile(
    rb"BC_API uint32_t BC_CALL (bc_get_\w+_api_v(\d+))\(uint32_t requested_revision,"
    rb"\s*uint32_t out_capacity, (bc_\w+) \*out\);"
)


def enabled(version):
    return tuple(map(int, version.split("."))) >= (0, 39, 0)


def source_literal(read, name):
    # This mirrors the source version check. Read only these declared JSON
    # byte literals from the selected release, including when verifying older archives.
    source = read("src/cli_release.fy").decode("utf-8")
    pattern = rf'^pub fn ref u8\[\] {name}\(\){{return b("(?:[^"\\]|\\.)*");}}$'
    match = re.search(pattern, source, re.MULTILINE)
    if not match:
        raise ValueError(f"Missing release discovery source literal: {name}")
    return json.loads(json.loads(match[1]))


def verified_runtimes(read, target):
    return source_literal(read, target.split("/")[0] + "_runtimes")


def require_runtimes(rows):
    if not isinstance(rows, list) or not rows or any(
        not isinstance(row, dict) or not all(isinstance(row.get(key), str) and row[key]
                                            for key in ("os", "environment"))
        for row in rows
    ):
        raise ValueError("Release features require named, verified runtime environments")


def check_cli(info, read=None):
    if not enabled(info["version"]):
        return
    report = info["features"]
    system = info["target"].split("/")[0]
    package = report["package"]
    commands = package["commands"]
    if (report["schema"] != "browniec.release/v2" or report["version"] != info["version"]
            or package["id"] != system + "-cli" or package["target"] != info["target"]
            or report["capabilities"]["platform"] != system or report["c_sdk"]["abi_revision"] != 2
            or not isinstance(commands, list) or not all(isinstance(command, str) for command in commands)
            or not commands or commands != sorted(set(commands))):
        raise ValueError("CLI feature report does not match the archive")
    require_runtimes(report["verified_runtimes"])
    if tuple(map(int, info["version"].split("."))) >= (0, 55, 0):
        buffer = report["capabilities"].get("buffer_output")
        if (not isinstance(buffer, dict) or buffer.get("check") is not True or buffer.get("run") is not True
                or buffer.get("scope") != "trusted-single-file" or buffer.get("option") != "--buffer-output"
                or any(type(buffer.get(key)) is not int or buffer[key] <= 0 for key in
                       ("max_source_bytes", "max_input_bytes", "max_output_bytes", "max_storage_bytes"))):
            raise ValueError("Missing or invalid CLI Buffer output capabilities")
        if tuple(map(int, info["version"].split("."))) >= (0, 57, 0):
            limits = ("max_compile_fuel", "max_compile_types", "max_compile_depth",
                      "max_compile_working_bytes", "compile_deadline_ms")
            if any(type(buffer.get(key)) is not int or buffer[key] <= 0 for key in limits):
                raise ValueError("Missing or invalid CLI Buffer compile limits")
        if tuple(map(int, info["version"].split("."))) >= (0, 59, 0):
            project = report["capabilities"].get("project_buffer_output")
            if (not isinstance(project, dict) or project.get("scope") != "trusted-project"
                    or any(project.get(key) is not True for key in ("check", "run", "input_required"))
                    or any(type(project.get(key)) is not int or project[key] <= 0
                           for key in ("max_source_files", "max_source_bytes"))):
                raise ValueError("Missing or invalid project Buffer output capabilities")
            if tuple(map(int, info["version"].split("."))) >= (0, 60, 0):
                if project.get("isolated_run") is not (system == "linux"):
                    raise ValueError("Invalid isolated Buffer project availability")
    if read and (commands != source_literal(read, "commands")
                 or report["verified_runtimes"] != verified_runtimes(read, info["target"])):
        raise ValueError("CLI feature report does not match the selected source")


def live_cli(exe, environment):
    def read(flag):
        result = subprocess.run([exe, "inspect", "--release", flag], cwd=exe.parent, env=environment,
                                check=True, capture_output=True, timeout=15)
        if result.stderr:
            raise ValueError(f"Release discovery wrote to stderr: {result.stderr!r}")
        return json.loads(result.stdout)

    report = read("--json-v2")
    legacy = read("--json")
    common = {key: value for key, value in report.items()
              if key not in {"schema", "package", "verified_runtimes"}}
    expected = {key: value for key, value in legacy.items() if key != "schema"}
    if legacy["schema"] != "browniec.release/v1" or common != expected:
        raise ValueError("Release discovery changed the v1 payload")
    return report


def sdk_tables(headers, *, older=False):
    declarations = []
    for header in SDK_HEADERS:
        raw = headers.get(header, b"") if older else headers[header]
        matches = TABLE_DECLARATION.findall(raw)
        declared = re.findall(rb"\b(bc_get_\w+_api_v\d+)\(", raw)
        if [match[0] for match in matches] != declared:
            raise ValueError(f"Unrecognized optional ABI declaration in {header}")
        declarations.extend((symbol.decode("ascii"), int(revision), kind.decode("ascii"))
                            for symbol, revision, kind in matches)
    if (not declarations and not older) or len({symbol for symbol, _, _ in declarations}) != len(declarations):
        raise ValueError("Missing or duplicate SDK feature table declarations")
    return sorted(declarations)


def sdk_report(identity, headers, runtimes):
    target = identity["target"]
    return {
        "schema": "browniec.sdk-features/v1", "version": identity["version"],
        "package": {"id": target.split("/")[0] + "-sdk", "target": target},
        "verified_runtimes": runtimes,
        "abi_revision": 2,
        "optional_tables": [{"symbol": symbol, "revision": revision}
                            for symbol, revision, _ in sdk_tables(headers)],
    }


def check_sdk(report, identity, headers, read=None):
    require_runtimes(report["verified_runtimes"])
    runtimes = (verified_runtimes(read, identity["target"]) if read
                else report["verified_runtimes"])
    if report != sdk_report(identity, headers, runtimes):
        raise ValueError("SDK feature report does not match the archive")
