# arduino-ci-containers

CI container images for Infineon Arduino repositories.

| Directory | Image | Contents |
| :--- | :--- | :--- |
| [`native/`](native/) | `arduino-ci-native` | `arduino-cli`, Python + pip, [`ottu`](https://pypi.org/project/ottu/), [`ottu-target`](https://github.com/Infineon/arduino-ottu-target) Arduino library, [`arduino-devops`](https://github.com/Infineon/arduino-devops) scripts, and the preinstalled Arduino cores (released packages) |
| `zephyr/` | `arduino-ci-zephyr` | Planned: `FROM arduino-ci-native` plus `west` and the Zephyr SDK build environment |

## Build `native`

```sh
docker build -t arduino-ci-native native/
```

Build arguments:

| Argument | Default | Description |
| :--- | :--- | :--- |
| `ARDUINO_CLI_VERSION` | `1.6.1` | `arduino-cli` release (checksum verified) |
| `ARDUINO_DEVOPS_REF` | `0.17.1` | `arduino-devops` tag or commit |
| `OTTU_VERSION` | `0.5.2` | `ottu` version from PyPI |
| `OTTU_TARGET_VERSION` | `0.2.1` | `ottu-target` Arduino library version (Library Manager) |
| `CORES_FILE` | `cores.yml` | YAML file (relative to the build context) listing the cores to preinstall |

Use another core list with `--build-arg CORES_FILE=my-cores.yml` (the file must be inside `native/`),
following the format of [`native/cores.yml`](native/cores.yml). Each core's `version` is pinned by default
(and bumped by Renovate); without a `version`, the latest release in the index is installed.

## Image layout

- `arduino-cli` data and user directories are fixed through `ARDUINO_DIRECTORIES_DATA=/opt/arduino/data` and
  `ARDUINO_DIRECTORIES_USER=/opt/arduino/user`, so the baked cores are found even when a CI runner overrides `$HOME`
  (GitHub Actions container jobs set `HOME=/github/home`).
- `ci-setup-asset <fqbn> [link|package] [package-dir]` makes the core or library checked out in the current directory the
  one `arduino-cli` builds with (see [Test the PR sources](#2-test-the-pr-sources)).
- Git accepts any repository (`safe.directory`), as CI workspaces are not owned by the container's root user.
- Python tools live in the venv `/opt/venv` (first on `PATH`).
- `arduino-devops` scripts (`arduino-ci.py`, `arduino-packager.py`, ...) are on `PATH`; the repository is in `/opt/arduino-devops`.
- `/opt/arduino/installed-cores.txt` lists the core versions baked into the image.
- The `ottu-target` library is installed in `$ARDUINO_DIRECTORIES_USER/libraries`, so sketches can `#include <ottu.hpp>` without extra setup.
- The image runs as root and targets `linux/amd64`.

## Release and update flow

```text
upstream release -> Renovate PR (this repo) -> PR check (build + smoke tests) -> auto-merge
  -> release-please release PR (a maintainer merges it) -> tag vX.Y.Z -> image pushed to GHCR
  -> Renovate PR in consumer repos -> consumer CI runs inside the new image
```

- **Renovate** ([`renovate.json`](renovate.json)) bumps `arduino-cli`, `arduino-devops`, `ottu`, `ottu-target`, the Ubuntu base image and
  the core versions in `native/cores.yml`, using the `# renovate:` comment next to each pinned version.
  Patch and minor bumps auto-merge once the [PR check](.github/workflows/pr-check.yml) passes; majors need a human.
  Core bumps use the `feat(deps)` commit type (minor image release), other bumps `fix(deps)` (patch).
- **release-please** ([`release.yml`](.github/workflows/release.yml)) keeps a release PR open that computes the next
  semver from the commit messages. Merging it creates the tag and publishes
  `ghcr.io/<owner>/arduino-ci-native:<X.Y.Z>` and `:sha-<short>` with SBOM and provenance. There is no `:latest` tag.

## Maintainers guide

### One-time repository setup

1. **Renovate**: either install the Mend Renovate GitHub App on the repository, or use the self-hosted
   [`renovate.yml`](.github/workflows/renovate.yml) workflow (and delete it if the app is used). The workflow needs a
   `RENOVATE_TOKEN` secret (PAT or GitHub App token with `contents`, `pull requests` and `workflows` write access).
   `GITHUB_TOKEN` is not enough: PRs it opens do not trigger the PR check.
2. **release-please**: add a `RELEASE_PLEASE_TOKEN` secret (PAT or App token with `contents`, `pull requests` and
   `workflows` write access). The release PR updates the default image tag in the reusable workflows, which
   `GITHUB_TOKEN` is not allowed to push. Allow Actions to create pull requests in *Settings > Actions > General*.
3. **Branch protection on `main`**: require the `build-native` status check from the *PR check* workflow and the
   `commitlint` check. Without them, Renovate auto-merge does not wait for the build and invalid commit messages can
   merge.
4. **Package visibility**: after the first publish, set the GHCR package visibility (and, for private packages, grant
   the consumer repositories access to it).
5. **First version**: release-please starts from `0.0.0`. To release `1.0.0` as the first version, merge a commit with a
   `Release-As: 1.0.0` footer.
6. **Local commit linting**: install the `pre-commit` CLI (for example, `pipx install pre-commit`), run `npm ci`, then
   `pre-commit install --hook-type commit-msg` in each clone. The hook rejects messages that do not follow the same
   Conventional Commits rules as the *Commit lint* workflow.
7. **Workflow access**: while this repository is private, allow other repositories to call its workflows in
   *Settings > Actions > General > Access*. Public repositories cannot call workflows of a private repository.

### Day-to-day

- **Commit messages must follow [Conventional Commits](https://www.conventionalcommits.org/)** (`feat:`, `fix:`, `feat!:`
  or a `BREAKING CHANGE:` footer). They decide the next image version:

  | Change | Commit type | Image version |
  | :--- | :--- | :--- |
  | Tool or core bump, bug fix | `fix:` | patch |
  | New tool, new default core, new feature | `feat:` | minor |
  | Changed paths or env vars, removed tool, removed default core, removed or renamed workflow input | `feat!:` | major |

- The *Commit lint* workflow checks every pull request commit with `commitlint` and the Conventional Commits rules.
- **Dependency bumps** arrive as Renovate PRs. Patch and minor ones merge themselves when the PR check is green; review
  and merge major ones (`arduino-cli`, Ubuntu base) manually. If the PR check fails, the build or a smoke test caught a
  real problem. Fix it on the Renovate branch, or close the PR to skip that version.
- **Releasing**: release-please opens or updates a "release PR" with the changelog and next version after each merge to
  `main`. Merge it when you want to publish; several dependency bumps can be batched into one image version.
  Merging creates the `vX.Y.Z` tag and the publish job pushes the image.
- **Adding a core**: add an entry to [`native/cores.yml`](native/cores.yml) with `id`, `version`, `index_url` and the
  `# renovate: datasource=github-releases depName=<owner>/<repo>` comment, then commit with `feat:`.
- **Changing a tool version by hand**: edit the `ARG` in [`native/Dockerfile`](native/Dockerfile) and keep its
  `# renovate:` comment above it.
- **Testing locally**: `docker build -t arduino-ci-native native/` runs the same smoke tests as the PR check, then
  `docker run --rm -it arduino-ci-native` to inspect the image. Core versions are in `/opt/arduino/installed-cores.txt`.
- **Validating Renovate config** after editing `renovate.json`: `npx --package renovate -- renovate-config-validator renovate.json`.

### Troubleshooting

| Symptom | Likely cause |
| :--- | :--- |
| Renovate PRs have no checks running | Renovate runs with `GITHUB_TOKEN` instead of `RENOVATE_TOKEN` or the App |
| Renovate PRs never auto-merge | `build-native` is not a required status check, or the PR is a major bump |
| Release PR is not created | No `feat:`/`fix:` commits since the last release, commits are not Conventional Commits, or `RELEASE_PLEASE_TOKEN` is missing or lacks `workflows` write access |
| Image not published after merging the release PR | The `publish-native` job in the *Release* workflow failed; check the `packages: write` permission |

## Reusable workflows

Container-based replacements for the [`arduino-devops`](https://github.com/Infineon/arduino-devops) workflows of the same
name, for Arduino cores and libraries:

| Workflow | What it does |
| :--- | :--- |
| [`compile-examples.yml`](.github/workflows/compile-examples.yml) | Compiles the sketches for every board in the CI matrix |
| [`test-on-target.yml`](.github/workflows/test-on-target.yml) | Runs the `ottu` test plan for every board on a self-hosted runner with the boards connected |

```yaml
jobs:
  compile-examples:
    uses: Infineon/arduino-ci-containers/.github/workflows/compile-examples.yml@v1.1.0
    with:
      core-setup-script: bash ./tools/dev-setup.sh                            # cores only
      ci-setup-script: git submodule update --init extras/arduino-examples

  test-on-target:
    needs: compile-examples
    uses: Infineon/arduino-ci-containers/.github/workflows/test-on-target.yml@v1.0.0
    with:
      runner-group: <runner group>
```

The version after `@` also selects the image: each release of a workflow defaults to the image of the same version.

| Input | Workflows | Default | Description |
| :--- | :--- | :--- | :--- |
| `runner-group` | on-target | required | Group of self-hosted runners with the boards connected |
| `runner` | compile | `ubuntu-latest` | Linux runner with Docker |
| `image` | both | image of the same release | Container image, on `ghcr.io` |
| `core-under-test` | both | compile: `package`, on-target: `link` | Cores only, see below |
| `core-setup-script` | both | | Prepares the core sources, for example submodules |
| `ci-setup-script` | both | | Runs before compiling or testing |
| `plan` | on-target | `tests/plan.yml` | `ottu` test plan |
| `dev-list` | on-target | `tests/<hostname>-devs.yml` | `ottu` device list of the runner |

The scripts run inside the container, which has no `sudo`.

**Cores.** `package` builds the release package with `arduino-packager.py` and installs it, so it also checks what the
package contains and which tool versions its index template requests. Tool versions preinstalled in the image are reused,
so their download URLs and checksums are not checked. `link` compiles the checkout with the toolchains preinstalled in the
image: no toolchain is downloaded, but tool version changes in the PR are not tested.

**Libraries.** The boards of preinstalled cores use the core version pinned in the image. Other cores of the CI matrix are
installed during the job.

**Repository requirements.** The same as for `arduino-devops`: `ci-matrix-config.yml` (optional for libraries) and, for
cores, the `package/` directory. On-target tests also need the `ottu` project configuration, plan and device list.

**On-target runners.** A Linux runner with Docker, in the given runner group, with the labels `self-hosted`, `linux` and
`hostname:<hostname>`. The test container is privileged and sees the host `/dev`, so do not run it for untrusted pull
requests. The workflow does not lock the boards: use one runner per host.

**Differences from `arduino-devops`.** Linux only (no Windows or macOS compile for cores). `os` is replaced by `runner`,
and `called-ref` by `image`.

## Using the image in a consumer repository

To write your own jobs instead of calling the reusable workflows:

### 1. Run your jobs in the container

Pin an immutable version tag (there is no `latest`):

```yaml
jobs:
  test:
    runs-on: [self-hosted, hil]
    container:
      image: ghcr.io/<owner>/arduino-ci-native:1.0.0
      # Only needed for on-target (HIL) jobs: pass the USB probes and serial ports through, including re-enumerated ones
      options: --privileged -v /dev:/dev
    steps:
      - uses: actions/checkout@v7
      - run: arduino-cli core list
```

The Arduino cores, `arduino-cli`, `ottu` and the `arduino-devops` scripts (`arduino-ci.py`, ...) are already available.
For private packages, add `credentials: { username: ${{ github.actor }}, password: ${{ secrets.GITHUB_TOKEN }} }` under `container:`.

### 2. Test the PR sources

To test the core or library in the PR instead of the released one, run `ci-setup-asset` from the checkout:

```yaml
- name: Set up the PR sources
  run: ci-setup-asset infineon:psoc6:cy8ckit_062s2_ai
```

For a core, it removes the preinstalled release and links the checkout in the sketchbook, keeping the preinstalled
compiler and OpenOCD. Linking alone is not enough: the preinstalled release takes precedence, and the PR sources would be
silently ignored.

`ci-setup-asset` also removes all the board manager URLs from the `arduino-cli` configuration, so that an unreachable
index cannot fail the job. Libraries declare the URLs of their third-party cores in `ci-matrix-config.yml`.

### 3. Serialize access to the hardware

Prevent two jobs from flashing the same board at once:

```yaml
concurrency:
  group: hil-rig-${{ github.workflow }}-${{ matrix.board }}
  cancel-in-progress: false
```

### 4. Keep the image up to date (optional, recommended)

Consumers own their update automation. With Renovate, the built-in `github-actions` manager detects the
`container.image` tag and the `@<version>` of the reusable workflows, so a minimal `renovate.json` in the consumer repo is
enough (for the reusable workflows, match the package name `Infineon/arduino-ci-containers`):

```json
{
  "extends": ["config:recommended"],
  "packageRules": [
    {
      "matchPackageNames": ["ghcr.io/<owner>/arduino-ci-native"],
      "matchUpdateTypes": ["patch", "minor"],
      "automerge": true
    }
  ]
}
```

Renovate opens a PR when a new image tag is published, your CI runs inside the new image, and (with the rule above)
patch and minor updates merge only if it passes. Major image versions (breaking changes such as moved paths) need a manual
review. Require your CI check in branch protection so auto-merge waits for it, and make sure Renovate can read the
package if it is private (a `hostRules` entry for `ghcr.io`). Without Renovate, bump the tag by hand.
