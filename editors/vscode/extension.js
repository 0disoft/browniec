'use strict';

const vscode = require('vscode');
const fs = require('node:fs/promises');
const { constants } = require('node:fs');
const path = require('node:path');
const { checkFile, ProjectSession, LatestChecks } = require('./checks');
const { sourceRange } = require('./positions');

const manifestLimit = 65536;
const sourceLimit = 16384;
const windows = process.platform === 'win32';
const origin = new vscode.Range(0, 0, 0, 0);

function fileKey(file) { return windows ? file.toLowerCase() : file; }

function relativeName(value) {
  return typeof value === 'string' && /\.(brc|fy)$/.test(value) && value.length <= 240
    && value.split('/').every(part => /^[\w.-]+$/.test(part) && !part.endsWith('.')
      && !/^(con|prn|aux|nul|com[1-9]|lpt[1-9])(?:\.|$)/i.test(part));
}

function configuredManifest(folder, value) {
  if (!folder || !value || path.isAbsolute(value)) return null;
  const root = folder.uri.fsPath;
  const full = path.resolve(root, value);
  const relative = path.relative(root, full);
  return relative && relative !== '..' && !relative.startsWith(`..${path.sep}`) && !path.isAbsolute(relative)
    ? full : null;
}

async function fileSnapshot(file, limit) {
  let handle;
  try {
    handle = await fs.open(file, constants.O_RDONLY | (constants.O_NONBLOCK ?? 0));
    const stat = await handle.stat({ bigint: true });
    const stamp = `${stat.dev}:${stat.ino}:${stat.size}:${stat.mtimeNs}:${stat.ctimeNs}`;
    if (!stat.isFile() || stat.size > limit) return { stamp, bytes: null };
    const bytes = Buffer.alloc(Number(stat.size) + 1);
    let read = 0;
    while (read < bytes.length) {
      const { bytesRead } = await handle.read(bytes, read, bytes.length - read);
      if (bytesRead === 0) break;
      read += bytesRead;
    }
    return { stamp, bytes: read === Number(stat.size) ? bytes.subarray(0, read) : null };
  } catch (error) {
    return { stamp: error.code, bytes: null };
  } finally {
    if (handle) await handle.close();
  }
}

function matches(before, after) {
  return before.stamp === after.stamp
    && (before.bytes === null ? after.bytes === null : after.bytes !== null && before.bytes.equals(after.bytes));
}

function membersOf(manifest, bytes) {
  try {
    const { sources } = JSON.parse(bytes?.toString('utf8') ?? 'null') ?? {};
    if (!Array.isArray(sources) || sources.length > 32) return [];
    return sources.map(row => relativeName(row?.path) ? path.join(path.dirname(manifest), row.path) : null);
  } catch {
    return [];
  }
}

async function executablePath(setting) {
  if (path.isAbsolute(setting)) return setting;
  if (setting !== 'browniec') throw new Error('Set Brownie C: Executable to an absolute path.');
  const name = windows ? 'browniec.exe' : 'browniec';
  for (const directory of (process.env.PATH ?? '').split(path.delimiter)) {
    if (!path.isAbsolute(directory)) continue;
    const candidate = path.join(directory, name);
    try {
      const stat = await fs.stat(candidate);
      if (!stat.isFile()) continue;
      await fs.access(candidate, constants.X_OK);
      return candidate;
    } catch { /* Keep searching the host PATH. */ }
  }
  throw new Error("Brownie C was not found on VS Code's PATH. Set Brownie C: Executable in User Settings to the absolute path of browniec.");
}

function rangeOf(snapshot, location) {
  if (!snapshot?.bytes || location?.kind !== 'source_byte') return null;
  const range = sourceRange(snapshot.bytes, location);
  return range && new vscode.Range(range[0].line, range[0].character, range[1].line, range[1].character);
}

function presentation(error, route, snapshots) {
  const location = error.location;
  const primary = location?.kind === 'source_byte' && route.project
    ? route.members[location.source_index] : route.file;
  const located = primary && (!route.project
    || (typeof location?.path === 'string' && primary === path.join(path.dirname(route.file), location.path)));
  const range = located ? rangeOf(snapshots.get(primary), location) : null;
  const completeTypes = typeof error.expected_type === 'string' && typeof error.actual_type === 'string';
  let message = error.kind.replaceAll('_', ' ');
  if (completeTypes) message += ` (expected ${error.expected_type}, got ${error.actual_type})`;
  if (Number.isSafeInteger(error.limit?.maximum) && Number.isSafeInteger(error.limit?.actual)) {
    message += ` (${error.limit.kind}, maximum ${error.limit.maximum}, actual ${error.limit.actual})`;
  }
  if (!range) message += ' (no source location)';
  const diagnostic = new vscode.Diagnostic(range ?? origin, message, vscode.DiagnosticSeverity.Error);
  diagnostic.source = 'Brownie C';
  diagnostic.code = error.kind;
  // The CLI describes scalar related locations for the single-file route.
  if (!route.project && range && completeTypes) {
    const related = rangeOf(snapshots.get(primary), error.related_location);
    if (related) {
      diagnostic.relatedInformation = [new vscode.DiagnosticRelatedInformation(
        new vscode.Location(vscode.Uri.file(primary), related), `Expected type ${error.expected_type}`)];
    }
  }
  return { uri: vscode.Uri.file(range ? primary : route.file), diagnostic };
}

class Diagnostics {
  constructor(collection, output) {
    this.collection = collection;
    this.output = output;
    this.latest = new LatestChecks();
    this.sessions = new Map();
    this.displayed = new Map();
    this.sequence = 0;
    this.epoch = 0;
    this.controller = new AbortController();
  }

  publish(scope, dependencies, item) {
    const previous = this.displayed.get(scope);
    if (item) this.displayed.set(scope, { dependencies, ...item });
    else this.displayed.delete(scope);
    for (const uri of [previous?.uri, item?.uri]) {
      if (!uri) continue;
      const values = [...this.displayed.values()].filter(value => value.uri.toString() === uri.toString());
      if (values.length === 0) this.collection.delete(uri);
      else this.collection.set(uri, values.map(value => value.diagnostic));
    }
  }

  changed(document) {
    if (document.uri.scheme !== 'file') return;
    const key = fileKey(document.uri.fsPath);
    for (const [scope, { dependencies }] of this.displayed) {
      if (dependencies.has(key)) this.publish(scope, dependencies, null);
    }
  }

  reset() {
    ++this.epoch;
    this.controller.abort();
    this.controller = new AbortController();
    for (const session of this.sessions.values()) session.dispose();
    this.sessions.clear();
    this.latest.clear();
    this.displayed.clear();
    this.collection.clear();
  }

  async check(document) {
    if (!vscode.workspace.isTrusted || document?.uri.scheme !== 'file' || document.isDirty) return;
    const file = document.uri.fsPath;
    const ticket = ++this.sequence;
    const epoch = this.epoch;
    const folder = vscode.workspace.getWorkspaceFolder(document.uri);
    const config = vscode.workspace.getConfiguration('brownieC', folder?.uri ?? document.uri);
    const manifest = configuredManifest(folder, config.get('projectManifest', ''));
    const suffix = path.extname(file).toLowerCase();
    const isSource = suffix === '.brc';
    const isManifest = manifest && fileKey(file) === fileKey(manifest);
    if (!isSource && !isManifest && !(manifest && suffix === '.fy')) return;
    const manifestSnapshot = manifest ? await fileSnapshot(manifest, manifestLimit) : null;
    const members = manifestSnapshot ? membersOf(manifest, manifestSnapshot.bytes) : [];
    const project = Boolean(isManifest || members.some(member => member && fileKey(member) === fileKey(file)));
    if ((!project && !isSource) || epoch !== this.epoch) return;
    const route = project ? { file: manifest, project, members, manifest, manifestSnapshot }
      : { file, project, manifest, manifestSnapshot,
          bufferOutput: Boolean(folder) && config.get('bufferOutput', false) === true };
    const scope = `${project ? 'project' : 'file'}:${fileKey(route.file)}`;
    return this.latest.submit(scope, ticket, current => this.perform(scope, route, config, current));
  }

  async perform(scope, route, config, current) {
    const files = route.project ? [route.file, ...route.members.filter(Boolean)]
      : route.manifest ? [route.file, route.manifest] : [route.file];
    const dependencies = new Set(files.map(fileKey));
    const documents = () => vscode.workspace.textDocuments.filter(doc => doc.uri.scheme === 'file'
      && dependencies.has(fileKey(doc.uri.fsPath)));
    const versions = new Map(documents().map(doc => [doc, doc.version]));
    const live = () => current() && documents().every(doc => !doc.isDirty && (versions.get(doc) ?? doc.version) === doc.version);
    const snapshot = () => Promise.all(files.map(file => fileSnapshot(file,
      file === route.manifest ? manifestLimit : sourceLimit)));
    try {
      const before = await snapshot();
      if (!live() || (route.manifest && !matches(route.manifestSnapshot, before[route.project ? 0 : 1]))) return;
      const executable = await executablePath(config.get('executable', 'browniec'));
      if (!live()) return;
      const entryInput = config.get('entryInput', false);
      let checked;
      if (route.project) {
        let session = this.sessions.get(scope);
        if (!session || session.closed) {
          session = new ProjectSession(executable, route.file);
          this.sessions.set(scope, session);
        }
        const reply = await session.request({ profile: config.get('projectProfile', 'ordinary'), entry_input: entryInput });
        checked = reply.checked;
        this.output.appendLine(`${route.file}: project check (${reply.cache})`);
      } else {
        checked = await checkFile(executable, route.file,
          { entryInput, bufferOutput: route.bufferOutput }, this.controller.signal);
      }
      const after = await snapshot();
      if (!live() || !before.every((previous, i) => matches(previous, after[i]))) return;
      for (const member of route.members?.filter(Boolean) ?? []) {
        this.publish(`file:${fileKey(member)}`, dependencies, null);
      }
      const snapshots = new Map(files.map((file, i) => [file, after[i]]));
      this.publish(scope, dependencies, checked.error ? presentation(checked.error, route, snapshots) : null);
    } catch (error) {
      if (!live()) return;
      let message = error.message;
      if (error.path && error.code === 'ENOENT') {
        message = `Could not start Brownie C at ${error.path}. Check that the binary exists and set its absolute path in Brownie C: Executable.`;
      } else if (error.path && error.code === 'EACCES') {
        message = `Could not execute Brownie C at ${error.path}. Check that the configured path points to an executable file.`;
      }
      this.output.appendLine(`${route.file}: ${message}`);
      const diagnostic = new vscode.Diagnostic(origin, message, vscode.DiagnosticSeverity.Error);
      diagnostic.source = 'Brownie C';
      diagnostic.code = 'check_tool';
      this.publish(scope, dependencies, { uri: vscode.Uri.file(route.file), diagnostic });
    }
  }
}

function activate(context) {
  const collection = vscode.languages.createDiagnosticCollection('brownie-c');
  const output = vscode.window.createOutputChannel('Brownie C');
  const engine = new Diagnostics(collection, output);
  context.subscriptions.push(
    { dispose: () => engine.reset() }, collection, output,
    vscode.workspace.onDidSaveTextDocument(document => engine.check(document)),
    vscode.workspace.onDidChangeTextDocument(event => {
      if (event.contentChanges.length > 0) engine.changed(event.document);
    }),
    vscode.workspace.onDidChangeConfiguration(event => {
      if (event.affectsConfiguration('brownieC')) engine.reset();
    }),
    vscode.workspace.onDidChangeWorkspaceFolders(() => engine.reset()),
    vscode.commands.registerCommand('brownieC.check', () => engine.check(vscode.window.activeTextEditor?.document)),
    vscode.commands.registerCommand('brownieC.showOutput', () => output.show()),
  );
}

module.exports = { activate };
