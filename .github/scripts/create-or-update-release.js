'use strict';

async function buildAutoNotes(github, owner, repo, tag, sha, previousTag) {
  // GitHub's auto-generated notes (the "Full Changelog" section) are appended
  // after the Japanese summary. Generating them here keeps the create and
  // update paths identical — the update endpoint has no generate_release_notes
  // flag. On an existing tag, generate-notes derives the range from the tag's
  // own commit (target_commitish is ignored), which is why the update path
  // moves the tag to HEAD before calling this.
  try {
    const generated = await github.rest.repos.generateReleaseNotes({
      owner,
      repo,
      tag_name: tag,
      target_commitish: sha,
      ...(previousTag ? { previous_tag_name: previousTag } : {}),
    });
    return generated && generated.data && generated.data.body
      ? generated.data.body.trim()
      : '';
  } catch (error) {
    return '';
  }
}

async function createOrUpdateRelease(deps) {
  const { github, context, fs, env } = deps;

  const tag = env.DATE_TAG;
  const name = env.RELEASE_TITLE;
  const zipPath = env.ZIP_PATH;
  const zipName = env.ZIP_NAME;
  const bodyPath = env.RELEASE_BODY_PATH;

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
  if (!bodyPath) {
    throw new Error('RELEASE_BODY_PATH is required');
  }
  if (!fs.existsSync(zipPath)) {
    throw new Error(`ZIP file not found: ${zipPath}`);
  }
  if (!fs.existsSync(bodyPath)) {
    throw new Error(`Release body file not found: ${bodyPath}`);
  }

  const owner = context.repo.owner;
  const repo = context.repo.repo;

  const summary = fs.readFileSync(bodyPath, 'utf-8').trim();
  const previousTag = env.PREVIOUS_TAG ? env.PREVIOUS_TAG.trim() : '';

  let existing = null;
  try {
    const found = await github.rest.repos.getReleaseByTag({ owner, repo, tag });
    existing = found.data;
  } catch (error) {
    if (error.status !== 404) {
      throw error;
    }
    existing = null;
  }

  let release;
  let created;
  if (existing) {
    // Same-day update: move the date tag onto the latest commit so the release
    // target and the auto-generated notes reflect every commit pushed today.
    await github.rest.git.updateRef({
      owner,
      repo,
      ref: `tags/${tag}`,
      sha: context.sha,
      force: true,
    });
    const notes = await buildAutoNotes(github, owner, repo, tag, context.sha, previousTag);
    const body = notes ? `${summary}\n\n${notes}` : summary;
    await github.rest.repos.updateRelease({
      owner,
      repo,
      release_id: existing.id,
      name,
      tag_name: tag,
      body,
    });
    release = existing;
    created = false;
  } else {
    const notes = await buildAutoNotes(github, owner, repo, tag, context.sha, previousTag);
    const body = notes ? `${summary}\n\n${notes}` : summary;
    const createdRelease = await github.rest.repos.createRelease({
      owner,
      repo,
      tag_name: tag,
      name,
      target_commitish: context.sha,
      body,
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
