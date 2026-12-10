'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs/promises');
const path = require('node:path');
const vscode = require('vscode');
const { ProjectSession } = require('../checks');

const diagnostic = uri => vscode.languages.getDiagnostics(uri).find(item => item.source === 'Brownie C');

async function waitFor(predicate, description) {
  const deadline = Date.now() + 12000;
  while (Date.now() < deadline) {
    const value = predicate();
    if (value) return value;
    await new Promise(resolve => setTimeout(resolve, 40));
  }
  throw new Error(`Timed out waiting for ${description}`);
}

async function replace(editor, from, to, save = true) {
  const doc = editor.document;
  const start = doc.getText().indexOf(from);
  assert(start >= 0);
  assert(await editor.edit(builder => builder.replace(
    new vscode.Range(doc.positionAt(start), doc.positionAt(start + from.length)), to)));
  if (save) assert(await doc.save());
}

async function run() {
  const workspace = vscode.workspace.workspaceFolders[0];
  const root = workspace.uri.fsPath;
  const executable = process.env.BROWNIE_EDITOR_TEST_CLI;
  assert(executable && vscode.workspace.isTrusted);
  await vscode.extensions.getExtension('0disoft.brownie-c').activate();
  const config = vscode.workspace.getConfiguration('brownieC', workspace.uri);
  await config.update('executable', executable, vscode.ConfigurationTarget.Global);

  const open = async file => vscode.window.showTextDocument(await vscode.workspace.openTextDocument(vscode.Uri.file(file)));
  const lines = ['module main;', 'fn i32 main(){let ref u8[] a=text::bytes("한😀");return 77;}', ''];
  const solo = path.join(root, 'single.brc');
  await fs.writeFile(solo, lines.join('\r\n'));
  const editor = await open(solo);
  assert.equal(editor.document.languageId, 'brownie-c');
  assert.equal(editor.document.eol, vscode.EndOfLine.CRLF);
  await replace(editor, '77;', 'missing;');
  const first = await waitFor(() => diagnostic(editor.document.uri), 'standalone diagnostic after save');
  assert.equal(first.code, 'type');
  assert.deepEqual([first.range.start.line, first.range.start.character], [1, lines[1].indexOf('77')]);
  assert.equal(first.range.end.character, first.range.start.character + 1);
  await replace(editor, 'missing;', '77;', false);
  await waitFor(() => !diagnostic(editor.document.uri), 'stale diagnostic removal after edit');
  assert(await editor.document.save());
  await vscode.commands.executeCommand('brownieC.check');
  assert.equal(diagnostic(editor.document.uri), undefined);

  const packageRoot = path.join(root, 'project');
  await fs.mkdir(path.join(packageRoot, 'lib'), { recursive: true });
  const app = path.join(packageRoot, 'app.brc');
  const helper = path.join(packageRoot, 'lib', 'helper.fy');
  const helperUri = vscode.Uri.file(helper);
  const manifest = path.join(packageRoot, 'project.json');
  const appSource = 'module app; import helper as h; pub fn i32 start(){return h::answer();}\r\n';
  const helperLines = ['module helper;', 'pub fn i32 answer(){let ref u8[] a=text::bytes("한😀");return missing;}', ''];
  await fs.writeFile(app, appSource);
  await fs.writeFile(helper, helperLines.join('\r\n'));
  await fs.writeFile(manifest, JSON.stringify({ schema: 'brownie.project/0.3', name: 'editor-test',
    entry: { module: 'app', function: 'start' }, sources: [
      { module: 'app', path: 'app.brc' }, { module: 'helper', path: 'lib/helper.fy' },
    ], requires: [] }));
  await config.update('projectManifest', 'project/project.json', vscode.ConfigurationTarget.WorkspaceFolder);
  const entry = await open(app);
  await replace(entry, 'return h', 'return  h');
  const crossFile = await waitFor(() => diagnostic(helperUri), 'diagnostic on an unopened project member');
  assert.equal(crossFile.code, 'type');
  assert.deepEqual([crossFile.range.start.line, crossFile.range.start.character], [1, helperLines[1].indexOf('missing')]);
  assert.equal(diagnostic(entry.document.uri), undefined);

  const session = new ProjectSession(executable, manifest);
  try {
    const miss = await session.request({});
    assert.equal(miss.cache, 'miss');
    assert.equal(miss.checked.error.location.path, 'lib/helper.fy');
    const hit = await session.request({});
    assert.equal(hit.cache, 'hit');
    assert.deepEqual(hit.checked, miss.checked);
    const other = await open(helper);
    await replace(other, 'missing;', '88;');
    await vscode.commands.executeCommand('brownieC.check');
    assert.equal(diagnostic(helperUri), undefined);
    const fixed = await session.request({});
    assert.equal(fixed.cache, 'miss');
    assert.equal(fixed.checked.error, null);
    await replace(other, '88;', 'missing;');
    const savedLegacyMember = await waitFor(() => diagnostic(helperUri), 'project check after saving a .fy member');
    assert.equal(savedLegacyMember.code, 'type');
    await replace(other, 'missing;', '88;');
  } finally {
    session.dispose();
  }
  const manifestEditor = await open(manifest);
  await replace(manifestEditor, 'brownie.project/0.3', 'brownie.project/invalid');
  const invalidManifest = await waitFor(() => diagnostic(manifestEditor.document.uri), 'manifest diagnostic after save');
  assert.equal(invalidManifest.code, 'usage');
  assert(invalidManifest.range.isEmpty && invalidManifest.range.start.line === 0);
  await replace(manifestEditor, 'brownie.project/invalid', 'brownie.project/0.3');
  await vscode.commands.executeCommand('brownieC.check');
  assert.equal(diagnostic(manifestEditor.document.uri), undefined);
  await fs.writeFile(process.env.BROWNIE_EDITOR_TEST_RECEIPT,
    'PASS VS Code save diagnostics, Hangul, emoji, CRLF, cross-file location, edit clearing and native session reuse\n');
}

module.exports = { run };
