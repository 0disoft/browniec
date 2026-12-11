# Brownie C for Visual Studio Code

Check saved `.brc` files in a trusted local workspace. Compiler diagnostics
appear in Problems and at their source locations. This extension invokes the
installed Brownie C CLI. It neither runs the source nor needs a language server.

## Install from this checkout on Ubuntu

Install the native `browniec` CLI or build `build/browniec` using the
[development guide](https://github.com/0disoft/browniec/blob/main/DEVELOPMENT.md).
In VS Code User Settings, set
**Brownie C: Executable** (`brownieC.executable`) to the absolute path of the
binary, or make it available on VS Code's `PATH`. From the repository root,
package and install the extension with Node.js, npm, and the `code` command.

```sh
cd editors/vscode
npx --yes @vscode/vsce package --no-dependencies --out brownie-c.vsix
code --install-extension brownie-c.vsix
```

You can also select **Extensions: Install from VSIX** in VS Code.
Use **Brownie C: Check Saved File or Project** to check the active saved file
on demand. **Brownie C: Show Check Output** shows CLI failures and project
cache activity.

## CLI compatibility

On the first check, the extension reads `inspect --release --json-v2` once
per executable. It checks project session and profile availability before
opening a session. Replacing the CLI at the same path refreshes the report
and restarts project sessions on the next check.

For Buffer entries, v0.55.0 and newer CLIs report support directly.
With older builds the extension probes `inspect --route` without opening
the source. If discovery is unavailable, it uses the regular check command.
CLI setup and option failures appear as `check_tool` in Problems and in
**Brownie C: Show Check Output**. Source errors retain their compiler codes.

## Check a Buffer-returning file

Use a CLI build with `--buffer-output` support (v0.52.0 or later). Open the
repository as a trusted folder in VS Code and add these workspace settings to
try `examples/packet-frame.brc`.

```json
{
  "brownieC.bufferOutput": true,
  "brownieC.entryInput": true
}
```

Save `examples/packet-frame.brc` to check its `Buffer` return and shared-byte
input signature. For `fn Buffer main()` with no input parameter, leave
`brownieC.entryInput` off. The Buffer setting defaults to off and applies to
standalone `.brc` files in the workspace folder.

From the repository root, a CLI built at `build/browniec` can check the file
or run it with sample input from stdin:

```sh
./build/browniec check examples/packet-frame.brc --buffer-output 0 --entry-input --json-v2
printf 'payload' | ./build/browniec run examples/packet-frame.brc --buffer-output 65536 --stdin --fuel 16000000 --json-v2
```

If the extension cannot start the CLI, open **Brownie C: Show Check Output**
and check the executable path and permissions. If the CLI rejects
`--buffer-output`, point **Brownie C: Executable** at a build that supports it.

## Projects

Set `brownieC.projectManifest` to the project manifest path relative to its
workspace folder. Saving that manifest or a declared `.brc` or `.fy` member
checks the project through one `check-session` process. Standalone `.brc`
files use `check SOURCE --json-v2`. Each workspace folder can select one project.

Use `brownieC.projectProfile` to select `ordinary`, `expanded`, or `trusted-16k`.
Set `brownieC.entryInput` for a shared-byte entry. The extension checks the local
project shape and source. Configure policy and host catalogs through the CLI
when those checks are needed.

The editor uses saved UTF-8 bytes for diagnostic positions. It drops a result
if a newer check supersedes it or if the relevant saved bytes, manifest, or
editor versions changed while it was running. Save pending changes in project
members before checking the project. A failure without a byte location appears
at the start of the file or manifest with an explicit message.

## Test locally

Run `npm test` for the range and ordering tests. The integration suite uses a
separate VS Code profile and a disposable workspace. It saves real files and
checks Problems entries across `.brc` files, including Hangul, emoji, and CRLF.

```sh
python -B test/run.py --code PATH_TO_VSCODE_EXECUTABLE --browniec PATH_TO_BROWNIEC
```
