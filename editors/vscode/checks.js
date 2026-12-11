'use strict';

const { spawn } = require('node:child_process');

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

function checkFile(executable, file, { entryInput, bufferOutput }, signal) {
  const args = ['check', file, ...(entryInput ? ['--entry-input'] : []), '--json-v2'];
  // Checking a Buffer entry selects the return profile without producing output.
  if (bufferOutput) args.push('--buffer-output', '0');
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
      try {
        if (stderr) throw new Error(stderr.trim());
        const checked = result(JSON.parse(Buffer.concat(stdout).toString('utf8')), code);
        if (bufferOutput && code === 2 && checked.error?.kind === 'usage'
            && checked.error.location?.kind === 'none' && checked.profile !== 'brownie.m2-buffer-output/1') {
          throw new Error(`Brownie C at ${executable} rejected --buffer-output. Set Brownie C: Executable to a v0.52.0 or later build that supports this option.`);
        }
        end(null, checked);
      } catch (error) {
        end(error);
      }
    });
    signal.addEventListener('abort', cancel, { once: true });
    if (signal.aborted) cancel();
  });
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

module.exports = { checkFile, ProjectSession, LatestChecks };
