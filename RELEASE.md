# RELEASE — Release / Tag Conventions

This repository is a rename-republish mirror of upstream `symbol/symbol`, and the
monorepo hosts multiple artifacts side by side. This document defines the tag /
GitHub Release conventions. Tags and Releases are created **automatically by the
publish workflows**; the manual procedure below remains as a recovery fallback.

## Published artifacts

| Path | Package name | License | Published to |
| --- | --- | --- | --- |
| `sdk/javascript` | `@nemtus/symbol-sdk` | MIT | npm |
| `openapi` | `@nemtus/symbol-openapi` | Apache-2.0 | npm |
| `sdk/python` | `nemtus-symbol-sdk` (import module `symbolchain`) | MIT | PyPI |
| `catbuffer/parser` | `nemtus-catparser` (import module `catparser`) | MIT | PyPI |
| `sdk/java` | `com.nemtus:symbol-sdk` (Java package `org.symbol.sdk`) | MIT | Maven Central — **wired, not yet live** (see below) |
| `client/rest` | `symbol-api-rest` | LGPL family | **Not published** (no tag) |

> PyPI has no scopes, so the distribution names are flat. Upstream is
> `symbol-sdk-python` / `catparser`; nemtus republishes them as `nemtus-symbol-sdk`
> / `nemtus-catparser`. Only the **distribution** name changes — the import module
> name (`symbolchain` / `catparser`) is unchanged. The SDK drops the redundant
> `-python` suffix so it reads alongside `@nemtus/symbol-sdk` on npm; the two are
> different artifacts on different registries (PyPI/Python vs npm/JavaScript).

## Principles

- **Each artifact is versioned independently with semver.** A bump in the SDK
  does not require bumping openapi. The `version` field in each package manifest
  is the source of truth for that package — `package.json` for the npm packages
  (`sdk/javascript`, `openapi`), `pyproject.toml` for the PyPI packages
  (`sdk/python`, `catbuffer/parser`).
- **Tags do NOT trigger publishing.** Publishing is driven by the following
  workflows, which compare the `version` in the relevant manifest against what is
  already on the registry (npm or PyPI) whenever `dev` is pushed (*version-diff
  driven*):
  - `.github/workflows/publish.yml` — `@nemtus/symbol-sdk`
  - `.github/workflows/openapi-publish.yml` — `@nemtus/symbol-openapi`
  - `.github/workflows/pypi-sdk-publish.yml` — `nemtus-symbol-sdk` (PyPI)
  - `.github/workflows/pypi-catparser-publish.yml` — `nemtus-catparser` (PyPI)
  - `.github/workflows/maven-sdk-publish.yml` — `com.nemtus:symbol-sdk` (Maven
    Central) — **`workflow_dispatch` only, not version-diff driven yet**; see
    "Java SDK (Maven Central)" below

  The npm workflows publish through the `npm-production` environment; the PyPI
  workflows publish through `pypi-production`; the Maven workflow through
  `maven-production`. All three environments require reviewer approval and accept
  deployments only from `dev`. npm uses npm Trusted Publishing (OIDC); PyPI uses PyPI
  Trusted Publishing (OIDC) — neither uses a long-lived token. **Maven Central has no
  OIDC equivalent and is the one exception**: it needs a Sonatype user token plus a PGP
  signing key, held as `maven-production` environment secrets. See
  `.github/SUPPLY-CHAIN-SECURITY.md`.

  > First-time PyPI setup (one-off, manual): register each package as a PyPI
  > **pending publisher** (repository `nemtus/symbol`, the workflow filename above,
  > environment `pypi-production`) before the first run, and create the
  > `pypi-production` GitHub environment with required reviewers.

  **All four publish paths tag automatically.** After a successful publish, a
  separate `tag` job creates the package-coordinate tag
  (`@nemtus/symbol-sdk@<version>`, `@nemtus/symbol-openapi@<version>`,
  `nemtus-symbol-sdk@<version>`, `nemtus-catparser@<version>`) and a matching
  GitHub Release. That job is the only place `contents: write` is granted, and it
  runs **no build and no third-party code** (just the `gh` CLI), so the
  `contents: read` build/publish job is never exposed to a write token. The job
  is idempotent (skips if the release exists).
- Therefore **tags / Releases are not the publish trigger; they are record-keeping
  markers** that pin "which commit corresponds to which version of which artifact."
- **A republished version ships the UPSTREAM tree tagged with that version, not the
  dev tree.** See "Publishing from the upstream release tag" below.

## Publishing from the upstream release tag

The publish workflows are triggered by a push to `dev` and check out
`${{ github.sha }}` — the merged dev commit. `dev` is a running merge of
`upstream/dev`, so whenever a mirror-sync PR sits unmerged for a while, that tree is
already **past** the upstream tag that introduced the version bump. Publishing
straight from it would ship a version number whose content upstream never released
under that number, breaking the mirror's only contract: *same content, different
package name*.

`.github/scripts/pin-upstream-tag.sh` closes that gap. In the `publish` job, before
`apply-nemtus-patch.sh` runs, it replaces the package directory with the upstream
tree at `<pkg_dir>/v<version>` (e.g. `sdk/javascript/v3.3.3`) — so the rename layer
is re-applied on top of exactly the tree upstream released. The `check` job runs the
same resolution with `--verify-only`, so an unpinnable version fails **before** the
`npm-production` / `pypi-production` approval prompt is raised, and the `tag` job
records the upstream tag in the GitHub Release notes.

It never pins a tree it could not verify. A missing tag, an unreadable manifest at
the tag, and a manifest declaring a different version all take the same path; only
`PIN_MODE` decides what that path does:

| Package | `PIN_MODE` | Why |
| --- | --- | --- |
| `sdk/javascript` | `strict` | Upstream tags `sdk/javascript/v*` at the bump commit; real dependents install this. Unverifiable tag → **publish fails.** |
| `sdk/python` | `strict` | Same, for `sdk/python/v*`. |
| `sdk/java` | `strict` | Upstream tags no `sdk/java/v*` **at all** yet, so strict is what keeps `maven-sdk-publish.yml` inert until it does. |
| `openapi` | `warn` | Upstream's tagging cannot support pinning (below). Unverifiable tag → publishes the dev tree, with the divergence in the run summary and release notes. |
| `catbuffer/parser` | `warn` | Same. |

The script reads the version from `package.json` (npm), `pyproject.toml` (poetry) or
`build.gradle.kts` (gradle). For the Kotlin DSL there is no parser, so it matches a
top-level `version = "..."` line anchored at line start — `build.gradle.kts` also
carries `id("...") version "0.37.0"` plugin pins and `group:artifact:version`
dependency coordinates, and none of those begin a line with `version = `.

The two `warn` packages are not an oversight — upstream's tags for them are
unusable as release markers:

- `openapi` 1.0.5 and `catparser` 3.2.0 were released with **no upstream tag at
  all** (both were published from dev HEAD for exactly that reason);
- `openapi/v1.0.4` points at a commit whose `openapi/package.json` already says
  **1.0.5** — the tag was pushed after the next bump;
- `catbuffer/parser/v3.1.0` predates `catbuffer/parser/pyproject.toml`, so there is
  no manifest at the tag to verify against.

`strict` on those would freeze both packages permanently. If upstream's tagging for
them ever becomes reliable, flip `PIN_MODE` to `strict` in the two workflows —
nothing else needs to change.

Two consequences worth knowing:

- **`sdk/javascript` re-locks after the pin.** The pin restores upstream's
  lockfile, which resolves the real `symbol-crypto-wasm-node`, while the rename
  layer repoints `package.json` at the `@nemtus` alias. `relock-sdk.sh` runs right
  after to reconcile them, or `npm ci` would fail (or silently install upstream's
  package).
- **A nemtus `.postN` version still pins.** The suffix is a nemtus-only repackage of
  the same upstream source, so it is stripped for the tag lookup
  (`3.3.2.post1` → `sdk/python/v3.3.2`) and restored in the manifest afterwards.

When a `strict` publish fails because upstream has not tagged yet, nothing is
broken — the merge to `dev` stands, and the package simply is not published. Once
upstream pushes the tag, re-run the workflow via `workflow_dispatch`.

## Java SDK (Maven Central)

`sdk/java` is **wired but deliberately not live.** Upstream added the Java SDK but has
not published it to Maven Central (`org.symbol` does not exist on repo1) and has never
pushed an `sdk/java/v*` tag. Republishing a version number upstream never released
would invent a release rather than mirror one, so the publish path exists and is tested
while being held shut by two independent gates:

1. **No `push: dev` trigger.** `maven-sdk-publish.yml` is `workflow_dispatch` only, so a
   mirror sync that bumps `sdk/java/build.gradle.kts` does nothing. Every other publish
   workflow here is version-diff driven on push.
2. **`PIN_MODE=strict` with no upstream tag in existence.** Even a manual dispatch fails
   in the `check` job — before the `maven-production` approval prompt is raised — because
   `pin-upstream-tag.sh` cannot identify the tree upstream released as this version.

### Going live

When upstream starts tagging and publishing `sdk/java`, add the trigger and nothing
else — gate 2 then becomes the real guard, exactly as for the other two SDKs:

```yaml
on:
  push:
    branches: [dev]
    paths:
      - 'sdk/java/build.gradle.kts'
  workflow_dispatch:
```

### Coordinate

Only the **groupId** changes; `artifactId` and the Java package namespace do not:

| | upstream | nemtus mirror |
| --- | --- | --- |
| groupId | `org.symbol` | **`com.nemtus`** (DNS-verified on the Central Portal via a `nemtus.com` TXT record) |
| artifactId | `symbol-sdk` | `symbol-sdk` (unchanged — from `settings.gradle.kts` `rootProject.name`) |
| Java package | `org.symbol.sdk` | `org.symbol.sdk` (unchanged — `import org.symbol.sdk.*` keeps working) |

`developers` in the POM stays "Symbol Contributors": they wrote the code, and a POM has
no maintainer field to move nemtus into, so the republishing party is stated in
`description` and the `sdk/java/README.md` mirror notice instead of overwriting
authorship. This matches leaving `authors` alone in the PyPI packages.

The `publish` job asserts the resolved `groupId:artifactId:version` before contacting
the Central Portal, so a tree that somehow still said `org.symbol` fails locally rather
than attempting a publish into a namespace that is not ours.

### Credentials (the one non-OIDC path)

Maven Central has no Trusted Publishing, so this is the only publish path in the repo
that holds long-lived credentials. All five live as **`maven-production` environment
secrets** — never repository secrets — so they are decrypted only for a job that cleared
that environment's required-reviewer approval, and only from `dev`:

| Secret | What it is |
| --- | --- |
| `MAVEN_CENTRAL_USERNAME` / `MAVEN_CENTRAL_PASSWORD` | Sonatype Central Portal **user token** (not the login password) |
| `MAVEN_GPG_PRIVATE_KEY` | ASCII-armored private key, `-----BEGIN PGP PRIVATE KEY BLOCK-----` and all |
| `MAVEN_GPG_KEY_ID` | **8-character short key id.** Gradle's `PgpKeyId` accepts only 8 chars (or `0x` + 8) — a 16-character long id or a full fingerprint throws |
| `MAVEN_GPG_PASSPHRASE` | passphrase for that key |

The signing key is RSA-4096, **OpenPGP v4** format. Verify any replacement key with
`gpg --export <id> | gpg --list-packets | grep -m1 -A1 'public key packet'` and require
`version 4, algo 1`: GnuPG 2.5+ can emit LibrePGP v5 keys, which Bouncy Castle (and
therefore Gradle's signing plugin) does not reliably handle. The public key must be
distributed to `keyserver.ubuntu.com` and/or `keys.openpgp.org` or Sonatype cannot
validate the signature.

> A leaked token cannot rewrite an existing version — Maven Central is immutable — but it
> could publish a **new** `com.nemtus:*` version signed with an attacker's own key, since
> Central only checks that a signature is valid, not that it is *ours*. The
> `maven-production` approval gate is the only control preventing that. Do not remove it,
> and do not move these secrets to the repository scope.

### Verifying the signing chain without touching Maven Central

Because this path is dormant, a broken secret would otherwise surface only at go-live.
Run the **dry-run** instead — `maven-sdk-publish.yml` with `dry_run: true`:

```sh
gh workflow run maven-sdk-publish.yml --ref dev -f dry_run=true
```

It uses the same five `maven-production` secrets, the same `ORG_GRADLE_PROJECT_*` env
var form and the same Gradle plugin as a real publish, but points the Maven repository
at a local `file:` URL, so **nothing is uploaded**. It asserts:

1. **Gradle actually picks the signing key up.** `build.gradle.kts` gates signing on
   `providers.gradleProperty("signingInMemoryKey").isPresent`, so an env-var typo would
   otherwise silently produce *unsigned* artifacts; here it fails.
2. **The artifact set Maven Central requires is complete** — jar + sources jar + javadoc
   jar + pom, each with a `.asc`.
3. **Every signature verifies against the public key fetched from a keyserver**, not
   from the private key we hold. That is the same lookup Sonatype performs, so a key
   that was never propagated fails here rather than at publish time.

It still needs one `maven-production` approval click — that is the point: it exercises
the real credential path. Re-run it after any key or token rotation.

Fully local alternative (needs a JDK 21 and does *not* exercise the GitHub secrets):

```sh
cd sdk/java
./gradlew publishInternal \
  -PmavenRepoUrl=file:///tmp/maven-verify \
  -PsigningInMemoryKey="$(gpg --armor --export-secret-keys <KEY_ID>)" \
  -PsigningInMemoryKeyId=<8-CHAR-ID> \
  -PsigningInMemoryKeyPassword='<passphrase>'

find /tmp/maven-verify -type f | sort
gpg --verify /tmp/maven-verify/**/symbol-sdk-*.jar.asc
```

`.jar`, `-sources.jar`, `-javadoc.jar` and `.pom`, each with `.asc`/`.md5`/`.sha1`, is
exactly what Maven Central requires.

## Tag naming convention

Use the **published package coordinate** as the tag name — the npm package name
for npm artifacts, the PyPI distribution name for PyPI artifacts, the Maven
`groupId:artifactId` for Maven artifacts:

```text
@nemtus/<package>@<version>        # npm artifacts
<dist-name>@<version>              # PyPI artifacts
<groupId>:<artifactId>@<version>   # Maven artifacts
```

Examples:

```text
@nemtus/symbol-sdk@3.3.2       → @nemtus/symbol-sdk@3.3.2 on npm
@nemtus/symbol-openapi@1.0.6   → @nemtus/symbol-openapi@1.0.6 on npm
nemtus-symbol-sdk@3.3.2        → nemtus-symbol-sdk 3.3.2 on PyPI
nemtus-catparser@3.2.0         → nemtus-catparser 3.2.0 on PyPI
com.nemtus:symbol-sdk@3.3.1    → com.nemtus:symbol-sdk 3.3.1 on Maven Central
```

(PyPI distribution names have no `@scope`, so the tag is just
`<dist-name>@<version>`. It still lives in a namespace upstream never uses, so it
cannot collide with upstream's `sdk/python/v*` / `catbuffer/parser/v*` tags. The Maven
form keeps the `com.nemtus:` groupId precisely so it cannot be confused with a future
upstream `org.symbol:symbol-sdk`, which would carry the same version numbers.)

- **Do NOT use a `<package path>/v<semver>` scheme** (e.g. `sdk/javascript/v3.3.2`,
  `openapi/v1.0.6`). This repository is a mirror, so it inherits upstream
  `symbol/symbol`'s own tag namespace, which already uses `sdk/javascript/v*`,
  `openapi/v*`, etc. Because nemtus republishes the **same upstream version
  numbers**, a path-based tag collides with the upstream tag (e.g.
  `sdk/javascript/v3.3.1` already exists and points to an upstream commit).
- The `@nemtus/<package>@<version>` form matches the artifact's npm identity
  exactly and lives in a namespace upstream never uses, so it cannot collide.
  It also matches the de-facto monorepo convention (changesets / Lerna).
- The tag name contains `@` and `/`, so **quote it in the shell** (e.g.
  `git tag '@nemtus/symbol-sdk@3.3.2'`).
- Bare `v3.0.x` tags and any `sdk/*` / `openapi/*` tags are legacy / upstream
  tags. Do not add new ones, and do not push the inherited upstream tags to
  `origin` as tags. (Upstream tags ARE preserved on the fork automatically —
  outside the tag namespace; see "Upstream tag archive" below.)
- Do not tag the non-published `client/rest`.
- Container images are the exception to the package-coordinate form: they are tagged
  `catapult-image-v<upstream>` / `rest-image-v<upstream>`, plus `.post<N>` for a NEMTUS
  re-release of the same upstream version (`rest-image-v2.5.2.post1`) — see "Container
  images".

## Container images

`ghcr.io/nemtus/catapult-server` and `ghcr.io/nemtus/symbol-rest` are built from upstream
release tags (`client/catapult/v*`, `rest/v*`) by `catapult-image.yml` / `rest-image.yml`.
Unlike the npm/PyPI packages they are **not** version-diff driven: a release is started by
pushing a `catapult-image-v<X>` / `rest-image-v<Y>` tag on the `dev` commit that carries
the upstream release (the mirror-sync merge of that upstream tag).

### Releasing a new upstream version

```sh
git tag -a catapult-image-v1.0.3.10 -m "catapult-server self-contained image v1.0.3.10" <dev-merge-sha>
git tag -a rest-image-v2.5.2        -m "symbol-rest image v2.5.2"                        <dev-merge-sha>
git push origin catapult-image-v1.0.3.10 rest-image-v2.5.2
```

Each tag push then, with no further manual step:

1. builds and publishes the image as `:v<X>`, `:latest`, `:sha-<sha>` **and the immutable
   dated tag `:v<X>-<YYYYMMDD>`** (UTC date of the build);
2. creates the GitHub Release `catapult-image-v<X>` / `rest-image-v<Y>` (`release` job,
   `.github/scripts/image-release.sh`): pull command, a **Builds** table (dated tag,
   digest, source commit, run), and the upstream CHANGELOG section of that version. It is
   created with `--latest=false`, so the repository's "Latest" badge stays on the SDK.

Then pin the new dated tags in `nemtus/symbol-networks`
(`.github/network-config/versions.env`) — that bump stays a human step there, per its
"only bump after the image is actually published" contract.

As with the npm/PyPI `tag` jobs, `contents: write` is granted **only** to the `release`
job, which runs nothing but that script and the `gh` CLI (taken from the workflow's own
commit, never from the released tree); the build/publish job never holds a repository
write token.

### Security rebuilds

> **A published image rots even when upstream ships nothing.** Its baked `ubuntu:24.04`
> and NodeSource layers stop receiving patches the moment it is built. An image sitting
> at the same version for months accumulates unpatched OS CVEs with no upstream release
> to trigger a rebuild.

So both image workflows accept a **security rebuild** dispatch:

```sh
gh workflow run rest-image.yml     --repo nemtus/symbol --ref dev -f push=true -f release_tag=rest-image-v2.5.2
gh workflow run catapult-image.yml --repo nemtus/symbol --ref dev -f push=true -f release_tag=catapult-image-v1.0.3.10
```

This checks out **that tag** — byte-identical upstream source — and rebuilds it, so the
Dockerfile's `apt-get update && apt-get upgrade -y` picks up everything published since.
**Zero divergence from upstream**: only the base layers move. (The one sanctioned
exception is a `.postN` re-release — see "NEMTUS re-releases" below.) (The workflow logic itself
comes from the dispatched ref, so you get current build/publish logic with the released
source.) The rebuild publishes a new dated tag and the `release` job appends a row to the
Release's Builds table (a hand-written Release without one gets a Builds section added).
Bump `versions.env` in `nemtus/symbol-networks` to the new dated tag so existing nodes
pick it up.

> **A security rebuild is forced to `--no-cache`, and this is load-bearing.** The whole
> point is to rebuild source that has NOT changed — which is exactly the condition under
> which every layer, `apt-get update && apt-get install` included, is a cache hit. With
> the cache on, rebuilding `catapult-image-v1.0.3.9` would reproduce the identical image
> and apply no patches whatsoever, while reporting success. Passing `release_tag`
> therefore switches the build to `--no-cache`; a normal release keeps the cache, since
> its source differs and the layers that matter rebuild anyway.
>
> Both image builds also pass `--pull` unconditionally. Without it buildx may reuse an
> already-resolved `ubuntu:<X>` instead of re-checking the registry, which would pin the
> image to whatever base was seen first rather than tracking it — silently defeating the
> same goal.

### NEMTUS re-releases (`.postN`)

A security rebuild cannot fix a vulnerability **inside the application's dependencies**:
it rebuilds the release tag's source, and `npm install --omit=dev` installs exactly what
that tag's `package-lock.json` pins. When the fix exists only in a newer commit of this
mirror (e.g. upstream's dependency updates merged by mirror-sync after the release) and
upstream has not released it, the image is re-released from that commit under the same
upstream version plus a **`.postN`** suffix — the same convention as the PyPI packages
(`3.3.2.post1`, see "Publishing from the upstream release tag" above):

```sh
git tag -a rest-image-v2.5.2.post1 <dev-sha> -m "symbol-rest image v2.5.2.post1

Re-release from dev lockfile: ws 8.22.0 -> 8.23.1 (GHSA-37g9-w4hg-h9qr, high)."
git push origin rest-image-v2.5.2.post1
```

**When this exception to "zero divergence" is allowed** — all of:

1. the **published** image has a vulnerability with a real impact on it (reachable in
   how the component is run — not merely reported by a scanner), and a security rebuild
   does not fix it;
2. upstream has **no release** that contains the fix (if it has one, release that
   version instead);
3. the commit to release is a `dev` commit whose only differences from the release tag
   in the component are upstream's own changes merged by mirror-sync (typically lockfile
   updates) — the re-release brings upstream code forward, it never carries
   nemtus-authored changes to the component;
4. the reason is written in the **annotated** tag message (it goes into the Release).

Everything else works as for a normal release:

- images `:v2.5.2.post1`, `:v2.5.2.post1-<YYYYMMDD>`, `:latest`, `:sha-<sha>`; pin the
  dated tag in `versions.env` of `nemtus/symbol-networks` as usual;
- the Release `rest-image-v2.5.2.post1` (`image-release.sh`) strips `.postN` for the
  upstream tag (`rest/v2.5.2`) and the CHANGELOG section (2.5.2), and states that it is
  a NEMTUS re-release, with a compare link to the previous release
  (`rest-image-v2.5.2`, or `.post<N-1>`) and the tag message as the reason;
- later security rebuilds dispatch `release_tag=rest-image-v2.5.2.post1`;
- `upstream-release-watch.yml` orders `2.5.2 < 2.5.2-<date> < 2.5.2.post1 <
  2.5.2.post1-<date> < 2.5.3`: the re-release raises no "new upstream" action, an old
  pin raises "bump `versions.env`", and upstream 2.5.3 is still detected.

`N` starts at 1 and counts per upstream version (`.post1`, `.post2`, …). The next upstream
release (`rest-image-v2.5.3`) has no suffix again. Use **only** `.postN`: a four-number
version is ambiguous (catapult's upstream versions already have four numbers,
`1.0.3.11`), and any other suffix is rejected by `image-release.sh` and ignored by the
watch.

### What the tags do

| tag | behaviour | why |
| --- | --- | --- |
| `:v2.5.1-YYYYMMDD` | **new on every publish, never moves** | The immutable handle for one exact build, and what `versions.env` in `nemtus/symbol-networks` pins: a moved mutable tag never reaches nodes that already cached it (Compose's default `pull_policy: missing`), so changing the pinned string is what delivers a rebuild. Also keeps "which base did v2.5.1 have in October" answerable. |
| `:v2.5.1` | **moves** to the newest build | Moving a version tag to a patched rebuild of identical source is the container-ecosystem norm (official images do it); the immutable identifiers are the digest and the dated tag. |
| `:latest` | **moves** | newest build |
| `:sha-<sha>` | moves | same commit, newest build of it |

**One publish per release per UTC day.** Because the dated tag carries only the date, a
second publish of the same release on the same UTC day would move it. Both workflows
therefore check the registry right after logging in and **fail before building** if the
dated tag already exists; re-run on a later UTC day. (Deliberately simple; revisit — e.g.
with a same-day suffix — only if same-day rebuilds become a real need.)

The dated tag is deliberately invisible to `upstream-release-watch.yml`'s tag lists: that
workflow filters git tags through `^[0-9]+(\.[0-9]+)*(\.post[0-9]+)?$` after stripping the
prefix. Dated **pins** in `versions.env` are compared with their own ordering (number,
then `.postN`, then date — not `sort -V`, which ranks `2.5.2.post1` below
`2.5.2-20261114`); a pin newer than the newest image tag is checked against the registry.

### Dispatch without `release_tag`

Publishes **only** `:sha-<sha>` and touches no Release. This is a guard, not a limitation:
dispatching from `dev` used to tag the image `:dev` **and move `:latest`** to an
unreleased build, because the tag logic assumed `github.ref_name` was always a release
tag.

## Upstream tag archive

Every upstream `symbol/symbol` tag is mirrored into this fork's
`refs/upstream/tags/*` namespace (append-only). Archived refs deliberately do NOT
appear in `git tag` or the Releases UI — the visible tag namespace stays 100%
NEMTUS release coordinates — but every upstream release point and its objects are
preserved on the fork for disaster recovery / hard-fork readiness.

Division of labor (GitHub constraint: GITHUB_TOKEN cannot create refs whose trees
contain workflow files — a `workflows` permission it can never be granted — and
most upstream tags contain upstream's `.github/workflows/*`):

- **Archiving (push)** happens from the **maintainer lane**, whose fine-grained
  PAT carries Workflows RW: `nemtus-ops sync-local` pushes
  `refs/remotes/upstream/tags/* -> refs/upstream/tags/*` (no force — a rejected
  push means the archived value differs; investigate before overriding).
- **Verification (tamper alarm)** is `mirror-sync.yml`'s `upstream-tags` job:
  a credential-free ls-remote comparison of upstream vs the archive on every
  scheduled run. A **moved** tag (archived value != upstream value) fails the run
  and pages Discord — investigate upstream intent before re-archiving. New
  not-yet-archived tags are reported in the run summary (not a failure).

Reference:

- List the archive: `git ls-remote origin 'refs/upstream/tags/*'`
- Local clones with the standard fetch-only `upstream` remote already carry the
  same tags as `refs/remotes/upstream/tags/*`, fetched directly from upstream.
- Hard-fork promotion: create a NEMTUS-named tag/branch pointing at the archived
  ref (e.g. `git tag catapult-fork-base <sha>`); never republish bare upstream
  tag names.

## Manual procedure (fallback)

Normally unnecessary — the `tag` jobs create the tag + Release automatically after
every successful publish. Use this only for recovery (e.g. a deleted tag, or a
publish that predates the automation). Create the tag / Release **after npm
publishing has completed.**

1. A mirror-sync PR is merged into `dev`.
2. `publish.yml` / `openapi-publish.yml` completes the npm publish
   (including the `npm-production` approval).
3. Once you have confirmed the publish succeeded, create the tag and Release.
   Tag the commit the artifact was actually built from — for a CI publish this is
   the `dev` commit that carried the published `package.json`; for a manual
   `npm publish` it is recorded as the package's `gitHead` on npm
   (`npm view @nemtus/symbol-sdk@<version> gitHead`).

```bash
# Example: after publishing @nemtus/symbol-sdk at 3.3.2
git checkout dev && git pull
git tag '@nemtus/symbol-sdk@3.3.2'
git push origin '@nemtus/symbol-sdk@3.3.2'

gh release create '@nemtus/symbol-sdk@3.3.2' --repo nemtus/symbol \
  --title '@nemtus/symbol-sdk v3.3.2' \
  --notes 'Mirror of upstream symbol/symbol. Published @nemtus/symbol-sdk@3.3.2.'
```

```bash
# Example: after publishing @nemtus/symbol-openapi at 1.0.6
git checkout dev && git pull
git tag '@nemtus/symbol-openapi@1.0.6'
git push origin '@nemtus/symbol-openapi@1.0.6'

gh release create '@nemtus/symbol-openapi@1.0.6' --repo nemtus/symbol \
  --title '@nemtus/symbol-openapi v1.0.6' \
  --notes 'Mirror of upstream symbol/symbol. Published @nemtus/symbol-openapi@1.0.6.'
```

## Checklist / notes

- [ ] Tag the commit the artifact was built from: the `dev` commit carrying the
      published `package.json` for a CI publish, or the npm `gitHead` for a manual
      `npm publish` (`npm view @nemtus/<package>@<version> gitHead`).
- [ ] Always follow the order **npm publish → tag / Release**. Reversing it leaves
      a tag that predates the publish.
- [ ] Include the package name in the Release title (e.g. `@nemtus/symbol-sdk
      v3.3.2`) to keep the Releases list readable.
- [ ] If you need to re-tag the same version, delete the existing tag first
      (`git push origin ':@nemtus/symbol-sdk@3.3.2'` removes it on the remote).
- [ ] **Always pass `--repo nemtus/symbol` to `gh`** (e.g. `gh pr create`,
      `gh release create`). This clone also has the upstream `symbol/symbol`
      remote, so `gh` resolves the default repo to `symbol/symbol` and would
      otherwise target the wrong repository.

## Automation status

Implemented: all four publish workflows (npm and PyPI) auto-create the tag +
Release via an isolated `tag` job — `contents: write` is granted only there, and
the job runs no build, no third-party code, and no checkout. The manual procedure
above remains as a recovery fallback.

The two container-image workflows create (or, on a security rebuild, extend) the
`catapult-image-v*` / `rest-image-v*` Release the same way, from an isolated `release`
job — see "Container images". The git tag itself is still pushed by hand: it is what
starts the image release.
