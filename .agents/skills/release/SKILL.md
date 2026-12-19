---
name: Release
description: Cut a Chemical release end to end - bump the version, create the GitHub release, dispatch the release and debug builds, verify the assets, then push the multi-arch Docker images
---

# Release

Automates a Chemical release using GitHub Actions **workflow dispatch** (not the
`releaseIt` push trigger). Read the whole skill before running anything; every
step is idempotent-friendly but some are hard to undo (a pushed tag, a published
release, Docker Hub tags).

Repository: `chemicallang/chemical` (debug builds go to `chemicallang/chemical-debug`).

## Inputs to agree on first

- `VERSION` - the new tag, e.g. `v0.6.7`. Default: next patch after the latest tag.
- Whether to bump `CMakeLists.txt` (see step 1).
- Whether to run the Docker step (it publishes public images).

Preconditions:

```bash
cd chemical
git status --short                 # must be clean
git branch --show-current          # main
git fetch origin --tags
git rev-list --left-right --count origin/main...HEAD   # must be 0 0
gh auth status                    # needs repo + workflow scopes
```

`gh` must be authenticated for `wakaztahir`/the release account; the workflows
themselves use `GITHUB_TOKEN`, `CHEMICAL_DEBUG_TOKEN`, and the Docker Hub secrets
(`DOCKERHUB_USERNAME`, `DOCKERHUB_TOKEN`).

## 0. Determine the version

```bash
LATEST=$(git tag --sort=-v:refname | head -n1)   # e.g. v0.6.6
# next patch = v0.6.7
```

Confirm the latest **release** too (`gh release list --repo chemicallang/chemical --limit 5`).
If `CMakeLists.txt` and the latest tag disagree, say so and ask before bumping.

## 1. Bump the version and push

`CMakeLists.txt` holds the compiler version:

```cmake
project("chemical" VERSION 0.6.6)
```

Edit it to the new version (without the `v`), then:

```bash
git add CMakeLists.txt
git commit -m "release: bump version to 0.6.7"
git push origin main
```

Do **not** put `releaseIt` in the message when using dispatch style - that would
also trigger the push-based release path.

## 2. Create the GitHub release (must exist before dispatch)

`build-and-release.yml` always attaches assets to the **most recent non-draft
release** (`listReleases()[0]`); it has no tag input. Create the release first,
targeting `main`:

```bash
cat > /tmp/opencode/$VERSION-notes.md <<'EOF'
## v0.6.7

...
EOF

gh release create "$VERSION" \
  --repo chemicallang/chemical \
  --target main \
  --title "$VERSION" \
  --notes-file /tmp/opencode/$VERSION-notes.md \
  --prerelease
```

- All historical releases are marked **pre-release**; keep that unless told otherwise.
- Write notes from `git log --no-merges --format='%s' <previous-tag>..HEAD`, grouped
  into Highlights / Compiler & backends / Libraries / UI & GPU / Tests & CI, and
  end with a compare link:
  `https://github.com/chemicallang/chemical/compare/<prev>...<new>`.
- Drafts are invisible to the workflow. The release must be published/pre-release.
- Verify it is the newest non-draft release before dispatching:
  `gh release list --repo chemicallang/chemical --limit 3`.

## 3. Dispatch the release and debug builds

Dispatch both right after the release exists - they run in parallel and the
debug build blocks nothing downstream.

```bash
# release build
gh workflow run "Build and Release" --repo chemicallang/chemical --ref main -f config=Release

# debug build (chemical-debug)
gh workflow run "Build and Release" --repo chemicallang/chemical --ref main \
  -f config=RelWithDebInfo -f publish_release=true

sleep 5
gh run list --repo chemicallang/chemical --workflow "Build and Release" \
  --limit 2 --json databaseId,status,createdAt --jq '.[] | [.databaseId,.status,.createdAt] | @tsv'
```

- `config=Release` builds Windows (MSVC, MinGW UCRT, MinGW MSVCRT), Linux,
  Alpine and macOS, each x64 + arm64, then attaches zips to the latest release.
- `config=RelWithDebInfo` + `publish_release=true` publishes the debug zips to
  `chemical-debug` under the same tag (without it the release is drafted under
  the commit SHA). It needs the `CHEMICAL_DEBUG_TOKEN` secret and deletes any
  existing debug release for the tag first, so re-runs are safe.

Wait for the **release** run only (the debug run is independent):

```bash
RUN_ID=<release run id>
gh run watch "$RUN_ID" --repo chemicallang/chemical --exit-status --interval 60
```

## 4. Verify the release assets

Required for the Docker step (Linux/Alpine):

```
linux-x64.zip              linux-x64-tcc.zip
linux-arm64.zip            linux-arm64-tcc.zip
linux-alpine-x64.zip       linux-alpine-x64-tcc.zip
linux-alpine-arm64.zip     linux-alpine-arm64-tcc.zip
```

Also expected for a complete release:

```
windows-x64.zip            windows-x64-tcc.zip            windows-x64-lsp.zip
windows-arm64.zip          windows-arm64-tcc.zip          windows-arm64-lsp.zip
windows-mingw-x64.zip      windows-mingw-x64-tcc.zip      windows-mingw-x64-lsp.zip
windows-mingw-arm64.zip    windows-mingw-arm64-tcc.zip    windows-mingw-arm64-lsp.zip
windows-mingw-msvcrt-x64.zip  windows-mingw-msvcrt-x64-tcc.zip  windows-mingw-msvcrt-x64-lsp.zip
linux-x64-lsp.zip          linux-arm64-lsp.zip
macos-x64.zip              macos-x64-tcc.zip              macos-x64-lsp.zip
macos-arm64.zip            macos-arm64-tcc.zip            macos-arm64-lsp.zip
```

Check with:

```bash
gh release view "$VERSION" --repo chemicallang/chemical --json assets --jq '.assets[].name' | sort
```

**Gotcha:** for each platform the workflow only checks whether *any* of its three
zips already exists. If one does, it uploads the freshly built zips as workflow
artifacts instead of attaching them - so a partial earlier run can leave a
release permanently incomplete on re-runs. If assets are missing, either delete
the existing platform assets from the release and re-dispatch, or upload the
artifacts manually with `gh release upload "$VERSION" <file>`.
Do not proceed to Docker until the Linux/Alpine assets are present.

## 5. Dispatch the Docker multi-arch build & push

Only after the **release** workflow completed and the new Windows/Linux assets
are on the release. The debug run is independent - do not wait for it:

```bash
gh workflow run "CI Docker multi-arch build & push" --repo chemicallang/chemical \
  --ref main -f version="$VERSION"
sleep 5
RUN_ID=$(gh run list --repo chemicallang/chemical \
  --workflow "CI Docker multi-arch build & push" --limit 1 \
  --json databaseId --jq '.[0].databaseId')
gh run watch "$RUN_ID" --repo chemicallang/chemical --exit-status --interval 60
```

Notes:

- The workflow downloads `scripts/docker/*.Dockerfile` and `scripts/download.sh`
  from `main`, so Dockerfile changes must already be pushed.
- The Dockerfile resolves the release zips for `VERSION` from GitHub, which is
  why the Linux/Alpine assets must exist first.
- It pushes 6 multi-arch image families to Docker Hub:
  `latest` / `latest-ubuntu` / `<version>-ubuntu`, `latest-tcc-ubuntu` /
  `<version>-tcc-ubuntu`, `latest-alpine` / `<version>-alpine`,
  `latest-tcc-alpine` / `<version>-tcc-alpine`, `latest-alpine-glibc` /
  `<version>-alpine-glibc`, `latest-tcc-alpine-glibc` / `<version>-tcc-alpine-glibc`.

Verify:

```bash
docker manifest inspect chemicallang/chemical:$VERSION-ubuntu >/dev/null && echo ok
```

## Failure handling

- **Workflow failed**: inspect with
  `gh run view "$RUN_ID" --repo chemicallang/chemical --log-failed`.
  Re-dispatch after fixing; the release already exists, so no need to recreate it.
- **Asset already attached**: the workflow will not overwrite it. Delete it from
  the release (`gh release delete-asset "$VERSION" <name> --repo ...`) and re-dispatch,
  or upload the new artifact manually.
- **Docker ran too early**: it fails downloading assets; re-dispatch once the
  release assets are complete.
- **Wrong release got the assets**: the workflow targets the newest non-draft
  release. If a newer one exists, delete/retarget it before re-running.

## Final checklist

- [ ] `CMakeLists.txt` version equals the tag (without `v`)
- [ ] Version-bump commit pushed to `main`
- [ ] GitHub release `VERSION` exists (pre-release) with notes
- [ ] Release and debug builds both dispatched
- [ ] Release build run succeeded
- [ ] Windows and Linux assets present on the release
- [ ] Docker multi-arch workflow succeeded (independent of the debug run)
- [ ] Debug build published to `chemical-debug` with `commit.json`
