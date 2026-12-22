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
- To test a core from a PR checkout, link it over the preinstalled core. It then reuses the preinstalled toolchains:
  `ln -sfn "$GITHUB_WORKSPACE" "$ARDUINO_DIRECTORIES_USER/hardware/infineon/psoc6"`.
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
2. **release-please**: optionally add a `RELEASE_PLEASE_TOKEN` secret (PAT or App token) so the release PR also gets the PR check.
   Allow Actions to create pull requests in *Settings > Actions > General*.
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

### Day-to-day

- **Commit messages must follow [Conventional Commits](https://www.conventionalcommits.org/)** (`feat:`, `fix:`, `feat!:`
  or a `BREAKING CHANGE:` footer). They decide the next image version:

  | Change | Commit type | Image version |
  | :--- | :--- | :--- |
  | Tool or core bump, bug fix | `fix:` | patch |
  | New tool, new default core, new feature | `feat:` | minor |
  | Changed paths or env vars, removed tool, removed default core | `feat!:` | major |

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
| Release PR is not created | No `feat:`/`fix:` commits since the last release, or commits are not Conventional Commits |
| Image not published after merging the release PR | The `publish-native` job in the *Release* workflow failed; check the `packages: write` permission |

## Using the image in a consumer repository

### 1. Run your jobs in the container

Pin an immutable version tag (there is no `latest`):

```yaml
jobs:
  test:
    runs-on: [self-hosted, hil]
    container:
      image: ghcr.io/<owner>/arduino-ci-native:1.0.0
      # Only needed for on-target (HIL) jobs: pass the USB probes through
      options: --privileged -v /dev/bus/usb:/dev/bus/usb
    steps:
      - uses: actions/checkout@v7
      - run: arduino-cli core list
```

The Arduino cores, `arduino-cli`, `ottu` and the `arduino-devops` scripts (`arduino-ci.py`, ...) are already available.
For private packages, add `credentials: { username: ${{ github.actor }}, password: ${{ secrets.GITHUB_TOKEN }} }` under `container:`.

### 2. Test the PR sources of a core

To test the core in the PR instead of the released one, link the checkout over the preinstalled core. It keeps using the
preinstalled compiler and OpenOCD, so nothing is downloaded:

```yaml
- name: Link PR sources over the preinstalled core
  run: |
    mkdir -p "$ARDUINO_DIRECTORIES_USER/hardware/infineon"
    ln -sfn "$GITHUB_WORKSPACE" "$ARDUINO_DIRECTORIES_USER/hardware/infineon/psoc6"   # or xmc, zephyr
    arduino-cli core list
```

### 3. Serialize access to the hardware

Prevent two jobs from flashing the same board at once:

```yaml
concurrency:
  group: hil-rig-${{ github.workflow }}-${{ matrix.board }}
  cancel-in-progress: false
```

### 4. Keep the image up to date (optional, recommended)

Consumers own their update automation. With Renovate, the built-in `github-actions` manager detects the
`container.image` tag, so a minimal `renovate.json` in the consumer repo is enough:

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
