'use strict';

const assert = require('assert');
const path = require('path');
const { createOrUpdateRelease } = require('../.github/scripts/create-or-update-release.js');

const BODY_PATH = path.join('/tmp', 'release-body.md');
const SUMMARY = '## 改修内容\n\n- fix: FTP接続を修正\n\n## 変更ファイル\n\n- `ftp_func.ps1`';

function createMockFs(zipPath, zipBytes, summary) {
  return {
    existsSync(target) {
      return target === zipPath || target === BODY_PATH;
    },
    readFileSync(target, encoding) {
      if (target === BODY_PATH) {
        assert.strictEqual(encoding, 'utf-8');
        return summary;
      }
      assert.strictEqual(target, zipPath);
      return zipBytes;
    },
  };
}

function createMockGithub(handlers) {
  const calls = [];
  const github = {
    rest: {
      git: {
        async updateRef(args) {
          calls.push({ method: 'updateRef', args });
          return handlers.updateRef(args);
        },
      },
      repos: {
        async generateReleaseNotes(args) {
          calls.push({ method: 'generateReleaseNotes', args });
          return handlers.generateReleaseNotes(args);
        },
        async getReleaseByTag(args) {
          calls.push({ method: 'getReleaseByTag', args });
          return handlers.getReleaseByTag(args);
        },
        async createRelease(args) {
          calls.push({ method: 'createRelease', args });
          return handlers.createRelease(args);
        },
        async updateRelease(args) {
          calls.push({ method: 'updateRelease', args });
          return handlers.updateRelease(args);
        },
        async listReleaseAssets(args) {
          calls.push({ method: 'listReleaseAssets', args });
          return handlers.listReleaseAssets(args);
        },
        async deleteReleaseAsset(args) {
          calls.push({ method: 'deleteReleaseAsset', args });
          return handlers.deleteReleaseAsset(args);
        },
        async uploadReleaseAsset(args) {
          calls.push({ method: 'uploadReleaseAsset', args });
          return handlers.uploadReleaseAsset(args);
        },
      },
    },
    async paginate(method, args) {
      const result = await method(args);
      return Array.isArray(result) ? result : result.data;
    },
  };
  return { github, calls };
}

const AUTO_NOTES = "## What's Changed\n\n**Full Changelog**: https://example/compare/a...b";

function defaultNotesHandler(args) {
  assert.strictEqual(args.tag_name, '2026_03_13');
  assert.strictEqual(args.target_commitish, 'abc123');
  return { data: { name: 'notes', body: AUTO_NOTES } };
}

function indexOfCall(calls, method) {
  return calls.findIndex((call) => call.method === method);
}

async function run() {
  const zipPath = path.join('/tmp', 'release_2026_03_13.zip');
  const zipName = 'release_2026_03_13.zip';
  const zipBytes = Buffer.from('zip-bytes');
  const context = {
    repo: { owner: 'acme', repo: 'demo' },
    sha: 'abc123',
  };
  const env = {
    DATE_TAG: '2026_03_13',
    RELEASE_TITLE: 'ver 2026_03_13',
    ZIP_PATH: zipPath,
    ZIP_NAME: zipName,
    RELEASE_BODY_PATH: BODY_PATH,
    PREVIOUS_TAG: '2026_03_12',
  };
  const fs = createMockFs(zipPath, zipBytes, SUMMARY);

  // Create path: summary prepended, auto notes appended, no tag move.
  {
    const { github, calls } = createMockGithub({
      updateRef() {
        throw new Error('updateRef must not be called on create path');
      },
      generateReleaseNotes(args) {
        assert.strictEqual(args.previous_tag_name, '2026_03_12');
        return defaultNotesHandler(args);
      },
      getReleaseByTag() {
        const error = new Error('Not Found');
        error.status = 404;
        throw error;
      },
      createRelease(args) {
        assert.strictEqual(args.tag_name, '2026_03_13');
        assert.strictEqual(args.name, 'ver 2026_03_13');
        assert.strictEqual(args.target_commitish, 'abc123');
        assert.strictEqual(args.generate_release_notes, undefined);
        assert.strictEqual(args.body, `${SUMMARY}\n\n${AUTO_NOTES}`);
        assert.ok(args.body.startsWith('## 改修内容'));
        assert.ok(args.body.includes('Full Changelog'));
        return { data: { id: 101 } };
      },
      updateRelease() {
        throw new Error('updateRelease must not be called on create path');
      },
      listReleaseAssets() {
        return [];
      },
      deleteReleaseAsset() {
        throw new Error('deleteReleaseAsset must not be called without matching asset');
      },
      uploadReleaseAsset(args) {
        assert.strictEqual(args.release_id, 101);
        assert.strictEqual(args.name, zipName);
        assert.deepStrictEqual(args.data, zipBytes);
        return { data: { id: 1 } };
      },
    });

    const result = await createOrUpdateRelease({ github, context, fs, env });
    assert.strictEqual(result.created, true);
    assert.strictEqual(result.release.id, 101);
    assert.ok(calls.some((call) => call.method === 'createRelease'));
    assert.ok(calls.some((call) => call.method === 'uploadReleaseAsset'));
    assert.ok(!calls.some((call) => call.method === 'updateRelease'));
    assert.ok(!calls.some((call) => call.method === 'updateRef'));
  }

  // Non-404 from getReleaseByTag propagates before any mutation.
  {
    const { github, calls } = createMockGithub({
      updateRef() {
        throw new Error('unused');
      },
      generateReleaseNotes() {
        throw new Error('generateReleaseNotes must not run after a non-404 lookup error');
      },
      getReleaseByTag() {
        const error = new Error('Server Error');
        error.status = 500;
        throw error;
      },
      createRelease() {
        throw new Error('createRelease must not be called on non-404');
      },
      updateRelease() {
        throw new Error('updateRelease must not be called on non-404');
      },
      listReleaseAssets() {
        return [];
      },
      deleteReleaseAsset() {
        throw new Error('unused');
      },
      uploadReleaseAsset() {
        throw new Error('unused');
      },
    });

    await assert.rejects(
      () => createOrUpdateRelease({ github, context, fs, env }),
      (error) => error.status === 500
    );
    assert.ok(calls.some((call) => call.method === 'getReleaseByTag'));
    assert.ok(!calls.some((call) => call.method === 'createRelease'));
    assert.ok(!calls.some((call) => call.method === 'updateRef'));
  }

  // Update path: tag is moved to HEAD BEFORE notes are generated, then body set.
  {
    const { github, calls } = createMockGithub({
      updateRef(args) {
        assert.strictEqual(args.ref, 'tags/2026_03_13');
        assert.strictEqual(args.sha, 'abc123');
        assert.strictEqual(args.force, true);
        return {};
      },
      generateReleaseNotes: defaultNotesHandler,
      getReleaseByTag() {
        return { data: { id: 202 } };
      },
      createRelease() {
        throw new Error('createRelease must not be called on update path');
      },
      updateRelease(args) {
        assert.strictEqual(args.release_id, 202);
        assert.strictEqual(args.name, 'ver 2026_03_13');
        assert.strictEqual(args.tag_name, '2026_03_13');
        assert.strictEqual(args.generate_release_notes, undefined);
        assert.strictEqual(args.body, `${SUMMARY}\n\n${AUTO_NOTES}`);
        return { data: { id: 202 } };
      },
      listReleaseAssets() {
        return [
          { id: 11, name: zipName },
          { id: 12, name: 'other.txt' },
        ];
      },
      deleteReleaseAsset(args) {
        assert.strictEqual(args.asset_id, 11);
        return {};
      },
      uploadReleaseAsset(args) {
        assert.strictEqual(args.release_id, 202);
        assert.strictEqual(args.name, zipName);
        return { data: { id: 13 } };
      },
    });

    const result = await createOrUpdateRelease({ github, context, fs, env });
    assert.strictEqual(result.created, false);
    assert.strictEqual(result.release.id, 202);
    // Tag must be moved before notes are generated so the notes see the new HEAD.
    const refIndex = indexOfCall(calls, 'updateRef');
    const notesIndex = indexOfCall(calls, 'generateReleaseNotes');
    const updateIndex = indexOfCall(calls, 'updateRelease');
    assert.ok(refIndex >= 0, 'updateRef must be called on update path');
    assert.ok(refIndex < notesIndex, 'updateRef must precede generateReleaseNotes');
    assert.ok(notesIndex < updateIndex, 'generateReleaseNotes must precede updateRelease');
    assert.ok(calls.some((call) => call.method === 'deleteReleaseAsset'));
    assert.strictEqual(
      calls.filter((call) => call.method === 'deleteReleaseAsset').length,
      1
    );
  }

  // Assets that do not match the release zip name are left untouched.
  {
    const { github, calls } = createMockGithub({
      updateRef() {
        return {};
      },
      generateReleaseNotes: defaultNotesHandler,
      getReleaseByTag() {
        return { data: { id: 303 } };
      },
      createRelease() {
        throw new Error('unused');
      },
      updateRelease() {
        return { data: { id: 303 } };
      },
      listReleaseAssets() {
        return [{ id: 21, name: 'other.txt' }];
      },
      deleteReleaseAsset() {
        throw new Error('deleteReleaseAsset must not run for non-matching names');
      },
      uploadReleaseAsset() {
        return { data: { id: 22 } };
      },
    });

    await createOrUpdateRelease({ github, context, fs, env });
    assert.ok(!calls.some((call) => call.method === 'deleteReleaseAsset'));
    assert.ok(calls.some((call) => call.method === 'uploadReleaseAsset'));
  }

  // Notes generation failure falls back to the summary alone.
  {
    const { github, calls } = createMockGithub({
      updateRef() {
        throw new Error('updateRef must not be called on create path');
      },
      generateReleaseNotes() {
        const error = new Error('notes failed');
        error.status = 422;
        throw error;
      },
      getReleaseByTag() {
        const error = new Error('Not Found');
        error.status = 404;
        throw error;
      },
      createRelease(args) {
        assert.strictEqual(args.body, SUMMARY);
        return { data: { id: 404 } };
      },
      updateRelease() {
        throw new Error('unused');
      },
      listReleaseAssets() {
        return [];
      },
      deleteReleaseAsset() {
        throw new Error('unused');
      },
      uploadReleaseAsset() {
        return { data: { id: 41 } };
      },
    });

    const result = await createOrUpdateRelease({ github, context, fs, env });
    assert.strictEqual(result.created, true);
    assert.ok(calls.some((call) => call.method === 'generateReleaseNotes'));
    assert.ok(calls.some((call) => call.method === 'createRelease'));
  }

  // Missing body file is rejected before any release call.
  {
    const brokenFs = {
      existsSync(target) {
        return target === zipPath;
      },
      readFileSync() {
        throw new Error('readFileSync must not be reached');
      },
    };
    const { github, calls } = createMockGithub({
      updateRef() {
        throw new Error('unused');
      },
      generateReleaseNotes() {
        throw new Error('unused');
      },
      getReleaseByTag() {
        throw new Error('unused');
      },
      createRelease() {
        throw new Error('unused');
      },
      updateRelease() {
        throw new Error('unused');
      },
      listReleaseAssets() {
        throw new Error('unused');
      },
      deleteReleaseAsset() {
        throw new Error('unused');
      },
      uploadReleaseAsset() {
        throw new Error('unused');
      },
    });

    await assert.rejects(
      () => createOrUpdateRelease({ github, context, fs: brokenFs, env }),
      /Release body file not found/
    );
    assert.strictEqual(calls.length, 0);
  }

  console.log('ALL_RELEASE_JS_CHECKS_PASSED');
}

run().catch((error) => {
  console.error(error);
  process.exit(1);
});
