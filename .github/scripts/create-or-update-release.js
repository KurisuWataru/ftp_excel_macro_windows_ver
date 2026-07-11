'use strict';

async function createOrUpdateRelease(deps) {
  const { github, context, fs, env } = deps;

  const tag = env.DATE_TAG;
  const name = env.RELEASE_TITLE;
  const zipPath = env.ZIP_PATH;
  const zipName = env.ZIP_NAME;

  if (!tag) {
    throw new Error('DATE_TAG is required');
  }
  if (!name) {
    throw new Error('RELEASE_TITLE is required');
  }
  if (!zipPath) {
    throw new Error('ZIP_PATH is required');
  }
  if (!zipName) {
    throw new Error('ZIP_NAME is required');
  }
  if (!fs.existsSync(zipPath)) {
    throw new Error(`ZIP file not found: ${zipPath}`);
  }

  const owner = context.repo.owner;
  const repo = context.repo.repo;

  let release;
  let created = false;
  try {
    const existing = await github.rest.repos.getReleaseByTag({
      owner,
      repo,
      tag,
    });
    release = existing.data;
    await github.rest.repos.updateRelease({
      owner,
      repo,
      release_id: release.id,
      name,
      tag_name: tag,
    });
  } catch (error) {
    if (error.status !== 404) {
      throw error;
    }
    const createdRelease = await github.rest.repos.createRelease({
      owner,
      repo,
      tag_name: tag,
      name,
      target_commitish: context.sha,
      generate_release_notes: true,
    });
    release = createdRelease.data;
    created = true;
  }

  const assets = await github.paginate(github.rest.repos.listReleaseAssets, {
    owner,
    repo,
    release_id: release.id,
  });

  for (const asset of assets) {
    if (asset.name === zipName) {
      await github.rest.repos.deleteReleaseAsset({
        owner,
        repo,
        asset_id: asset.id,
      });
    }
  }

  const zipData = fs.readFileSync(zipPath);
  await github.rest.repos.uploadReleaseAsset({
    owner,
    repo,
    release_id: release.id,
    name: zipName,
    data: zipData,
    headers: {
      'content-type': 'application/zip',
      'content-length': zipData.length,
    },
  });

  return { release, created };
}

module.exports = {
  createOrUpdateRelease,
};
