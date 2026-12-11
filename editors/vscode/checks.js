'use strict';

const { spawn } = require('node:child_process');
const fs = require('node:fs/promises');

const responseLimit = 65536;
const timeout = 10000;

function result(value, exit) {
  if (!value || value.schema !== 'browniec.result/v2' || value.command !== 'check'
      || !Number.isInteger(exit) || exit < 0 || exit > 7
      || (exit === 0 ? value.status !== 'checked' || value.error !== null
        : value.status !== 'error' || typeof value.error?.kind !== 'string')) {
    throw new Error('Invalid Brownie C check response');
  }
  return value;
}

function open(executable, args, input) {
  return spawn(executable, args, { windowsHide: true, stdio: [input, 'pipe', 'pipe'] });
}

function invoke(executable, args, signal) {
  signal.throwIfAborted();
  return new Promise((resolve, reject) => {
    const child = open(executable, args, 'ignore');
    const stdout = [];
    let size = 0;
    let stderr = '';
    let settled = false;
    const end = (error, value) => {
      if (settled) return;
      settled = true;
      clearTimeout(timer);
      signal.removeEventListener('abort', cancel);
      if (error) {
        child.kill();
        reject(error);
      } else {
        resolve(value);
      }
    };
    const cancel = () => end(new Error('Check cancelled'));
    const timer = setTimeout(() => end(new Error('Brownie C check timed out')), timeout);
    child.on('error', error => end(error));
    child.stdout.on('data', chunk => {
      size += chunk.length;
      if (size > responseLimit) end(new Error('Brownie C check output exceeded its limit'));
      else stdout.push(chunk);
    });
    child.stderr.on('data', chunk => { stderr = (stderr + chunk.toString()).slice(0, 512); });
    child.on('close', code => {
      if (!settled) end(null, { code, stderr: stderr.trim(), stdout: Buffer.concat(stdout).toString('utf8') });
    });
    signal.addEventListener('abort', cancel, { once: true });
    if (signal.aborted) cancel();
  });
}

function readJson(reply) {
  if (reply.stderr) throw new Error(reply.stderr);
  try {
    return JSON.parse(reply.stdout);
  } catch {
    throw new Error('Invalid JSON from Brownie C. Check Brownie C: Executable in User Settings.');
  }
}

async function discover(executable, signal) {
  const reply = await invoke(executable, ['inspect', '--release', '--json-v2'], signal);
  // Older CLIs can still check ordinary files without release discovery.
  if (reply.code === 2) return null;
  const report = readJson(reply);
  if (reply.code !== 0 || report?.schema !== 'browniec.release/v2'
      || report.capabilities?.schema !== 'browniec.capabilities/v1'
      || !Array.isArray(report.package?.commands) || !Array.isArray(report.project_profiles)) {
    throw new Error('Invalid Brownie C release report from ' + executable);
  }
  return report;
}

async function probeBuffer(executable, signal) {
  const reply = await invoke(executable, ['inspect', '--route', '--', 'check', 'sample.brc',
    '--json-v2', '--buffer-output', '0'], signal);
  // When route discovery itself is unavailable, let the real check decide.
  if (reply.code === 2 && !reply.stdout.trim().startsWith('{')) return undefined;
  const route = readJson(reply);
  if (route?.schema !== 'browniec.route/v1') return undefined;
  if (reply.code === 2 && route.status === 'rejected') return false;
  if (reply.code === 0 && route.status === 'accepted') return route.route === 'buffer-output';
  throw new Error('Invalid Brownie C Buffer route report from ' + executable);
}

function unsupportedBuffer(executable) {
  return new Error(`Brownie C at ${executable} rejected --buffer-output. Select a CLI with Buffer support (v0.52.0+) or disable Brownie C: Buffer Output.`);
}

async function checkFile(executable, file, { entryInput, bufferOutput }, signal) {
  const args = ['check', file, ...(entryInput ? ['--entry-input'] : []), '--json-v2'];
  // Checking a Buffer entry selects the return profile without producing output.
  if (bufferOutput) args.push('--buffer-output', '0');
  const reply = await invoke(executable, args, signal);
  const checked = result(readJson(reply), reply.code);
  if (reply.code === 2 && checked.error?.kind === 'usage' && checked.error.location?.kind === 'none') {
    if (bufferOutput && checked.profile !== 'brownie.m2-buffer-output/1') throw unsupportedBuffer(executable);
    throw new Error(`Brownie C at ${executable} rejected the check options. Review Brownie C: Entry Input and the CLI version.`);
  }
  return checked;
}

async function executableIdentity(executable) {
  const stat = await fs.stat(executable, { bigint: true });
  return [executable, stat.dev, stat.ino, stat.size, stat.mtimeNs, stat.ctimeNs].join(':');
}

// One machine-scoped executable serves all workspace folders. Share discovery
// across concurrent saves and keep each project session tied to that binary.
class WorkspaceCli {
  constructor(executable, identity) {
    this.executable = executable;
    this.identity = identity;
    this.controller = new AbortController();
    this.sessions = new Map();
  }

  dispose() {
    this.controller.abort();
    for (const session of this.sessions.values()) session.dispose();
    this.sessions.clear();
  }

  async check(route, entryInput, profile) {
    const { signal } = this.controller;
    this.discovery ??= discover(this.executable, signal).catch(error => {
      this.discovery = undefined;
      throw error;
    });
    const report = await this.discovery;
    signal.throwIfAborted();
    if (route.project) {
      if (report && !report.package.commands.includes('check-session')) {
        throw new Error(`Brownie C at ${this.executable} lacks check-session. Select a newer CLI for project checks.`);
      }
      if (report && !report.project_profiles.some(row => row.id === profile)) {
        throw new Error(`Unsupported Brownie C project profile "${profile}". Review Brownie C: Project Profile.`);
      }
      let session = this.sessions.get(route.manifest);
      if (!session || session.closed) {
        session = new ProjectSession(this.executable, route.manifest);
        this.sessions.set(route.manifest, session);
      }
      return session.request({ profile, entry_input: entryInput });
    }
    if (report && !report.package.commands.includes('check')) {
      throw new Error(`Brownie C at ${this.executable} lacks check. Review Brownie C: Executable.`);
    }
    if (route.bufferOutput) {
      let supported = report?.capabilities.buffer_output?.check;
      if (supported === undefined) {
        this.bufferProbe ??= probeBuffer(this.executable, signal).catch(error => {
          this.bufferProbe = undefined;
          throw error;
        });
        supported = await this.bufferProbe;
      }
      if (supported === false) throw unsupportedBuffer(this.executable);
    }
    const options = { entryInput, bufferOutput: route.bufferOutput };
    const checked = await checkFile(this.executable, route.file, options, signal);
    return { checked };
  }
}

class ProjectSession {
  constructor(executable, manifest) {
    this.child = open(executable, ['check-session', '--project', manifest, '--cache-entries', '2'], 'pipe');
    this.chunks = [];
    this.size = 0;
    this.closed = false;
    this.stderr = '';
    this.pending = null;
    this.child.stdout.on('data', chunk => this.receive(chunk));
    this.child.stderr.on('data', chunk => { this.stderr = (this.stderr + chunk.toString()).slice(0, 512); });
    this.child.stdin.on('error', error => this.dispose(error));
    this.child.on('error', error => this.dispose(error));
    this.child.on('close', code => this.dispose(new Error(this.stderr.trim() || `Check session exited (${code})`)));
  }

  request(options) {
    if (this.closed || this.pending) return Promise.reject(new Error('Check session is unavailable'));
    return new Promise((resolve, reject) => {
      const timer = setTimeout(() => this.dispose(new Error('Brownie C check session timed out')), timeout);
      this.pending = { resolve, reject, timer };
      this.child.stdin.write(`${JSON.stringify(options)}\n`);
    });
  }

  receive(chunk) {
    if (this.closed) return;
    this.size += chunk.length;
    const newline = chunk.indexOf(10);
    if (!this.pending || this.size > responseLimit || (newline >= 0 && newline !== chunk.length - 1)) {
      this.dispose(new Error('Unexpected Brownie C check session output'));
      return;
    }
    this.chunks.push(chunk);
    if (newline < 0) return;
    try {
      const reply = JSON.parse(Buffer.concat(this.chunks).toString('utf8'));
      if (reply.schema !== 'browniec.check-session/v1' || !['hit', 'miss', 'bypass'].includes(reply.cache)) {
        throw new Error('Invalid Brownie C check session response');
      }
      const checked = result(reply.result, reply.exit_code);
      const { resolve, timer } = this.pending;
      this.pending = null;
      this.chunks = [];
      this.size = 0;
      clearTimeout(timer);
      resolve({ checked, cache: reply.cache });
    } catch (error) {
      this.dispose(error);
    }
  }

  dispose(error = new Error('Check session closed')) {
    if (this.closed) return;
    this.closed = true;
    if (this.pending) {
      clearTimeout(this.pending.timer);
      this.pending.reject(error);
      this.pending = null;
    }
    this.child.kill();
  }
}

// Keep a single in-flight request for each scope. Later saves supersede both
// an in-flight reply and intermediate saves queued behind it.
class LatestChecks {
  constructor() { this.jobs = new Map(); }

  submit(scope, ticket, run) {
    const previous = this.jobs.get(scope);
    if (previous && previous.ticket >= ticket) return;
    const next = { ticket };
    this.jobs.set(scope, next);
    const current = () => this.jobs.get(scope) === next;
    next.finished = (previous?.finished ?? Promise.resolve()).catch(() => {}).then(() => {
      if (current()) return run(current);
    });
    return next.finished;
  }

  clear() { this.jobs.clear(); }
}

module.exports = { checkFile, executableIdentity, WorkspaceCli, ProjectSession, LatestChecks };
