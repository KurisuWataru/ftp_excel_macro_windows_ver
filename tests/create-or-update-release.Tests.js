'use strict';

const assert = require('assert');
const path = require('path');
const { createOrUpdateRelease } = require('../.github/scripts/create-or-update-release.js');

function createMockFs(zipPath, zipBytes) {
  return {
    existsSync(target) {
      return target === zipPath;
    },
    readFileSync(target) {
      assert.strictEqual(target, zipPath);
      return zipBytes;
    },
  };
}

function createMockGithub(handlers) {
  const calls = [];
  const github = {
    rest: {
      repos: {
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
  };
  const fs = createMockFs(zipPath, zipBytes);

  {
    const { github, calls } = createMockGithub({
      getReleaseByTag() {
        const error = new Error('Not Found');
        error.status = 404;
        throw error;
      },
      createRelease(args) {
        assert.strictEqual(args.tag_name, '2026_03_13');
        assert.strictEqual(args.name, 'ver 2026_03_13');
        assert.strictEqual(args.target_commitish, 'abc123');
        assert.strictEqual(args.generate_release_notes, true);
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
  }

  {
    const { github, calls } = createMockGithub({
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
  }

  {
    const { github, calls } = createMockGithub({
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
    assert.ok(calls.some((call) => call.method === 'updateRelease'));
    assert.ok(calls.some((call) => call.method === 'deleteReleaseAsset'));
    assert.ok(calls.some((call) => call.method === 'uploadReleaseAsset'));
    assert.strictEqual(
      calls.filter((call) => call.method === 'deleteReleaseAsset').length,
      1
    );
  }

  {
    const { github, calls } = createMockGithub({
      getReleaseByTag() {
        return { data: { id: 303 } };
      },
      createRelease() {
        throw new Error('unused');
      },
      updateRelease(args) {
        assert.strictEqual(args.generate_release_notes, undefined);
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

  console.log('ALL_RELEASE_JS_CHECKS_PASSED');
}

run().catch((error) => {
  console.error(error);
  process.exit(1);
});
