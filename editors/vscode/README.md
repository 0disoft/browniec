# Brownie C for Visual Studio Code

Check saved `.brc` files in a trusted local workspace. Compiler diagnostics
appear in Problems and at their source locations. This extension invokes the
installed Brownie C CLI. It neither runs the source nor needs a language server.

## Install from this checkout

Install the native `browniec` CLI and make it available on `PATH`, or set
**Brownie C: Executable** to its absolute path in your user settings. Package
the extension from this directory and install the resulting VSIX.

```sh
npx --yes @vscode/vsce package --no-dependencies
code --install-extension brownie-c-0.50.0.vsix
```

You can also select **Extensions: Install from VSIX** in VS Code.
Use **Brownie C: Check Saved File or Project** to check the active saved file
on demand. **Brownie C: Show Check Output** shows CLI failures and project
cache activity.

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
