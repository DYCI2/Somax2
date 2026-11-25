# Building Somax2 for macOS

This is for maintainers making a release. To only run Somax from source, see [Manual Installation](README.md#manual-installation).

The server app can be built in two ways:

* **[A. Locally](#a-build-locally)**: build and sign in one step
* **[B. On GitHub](#b-build-on-github)**: build with GitHub Actions, then sign locally

Both end with [notarizing and packaging](#notarize-and-package), which is always done locally. All commands are run from the repository root, on an Apple Silicon Mac. The app supports macOS 12.3 and later.

## Setup (once per machine)

### 1. Install the tools

This assumes that [Homebrew](https://brew.sh) is installed.

```sh
xcode-select -p || xcode-select --install   # Xcode command line tools
command -v uv || brew install uv            # path A
command -v gh || brew install gh            # path B (then run `gh auth login`)
command -v create-dmg || brew install create-dmg
```

There's no need to install Python or to create or activate a virtual environment. `make build-venv` does this with uv.

### 2. Install the signing certificate

Import the "Developer ID Application: INST RECHER COORD ACOUST MUSICALE" certificate, including its private key (`.p12`), into your keychain. It should then be listed by:

```sh
security find-identity -v -p codesigning
```

The team ID is the code in parentheses after the name.

### 3. Store the notarization credentials

`make notarize` expects a keychain profile named `repmus`. The following asks for an [app-specific password](https://support.apple.com/102654):

```sh
xcrun notarytool store-credentials repmus --apple-id <APPLE_ID> --team-id <TEAM_ID>
```

## A. Build locally

```sh
make build-venv     # creates .venv-build from the locked requirements
make pyinstaller    # builds and signs dist/somax_server.app
```

Rerun `make build-venv` whenever `python/somax/requirements-pyinstaller.txt` has changed. Then continue with [notarizing and packaging](#notarize-and-package).

To try out a build without having the certificate, use `make pyinstaller CODESIGN_FLAGS=`. Such a build can't be notarized.

## B. Build on GitHub

1. Push the commit to release. A build starts automatically if the push changes `python/somax/`, the Makefile or the workflow, and is named after the last commit of the push. For any other commit, go to [Actions > Build somax_server](https://github.com/DYCI2/Somax2/actions/workflows/build-server.yml), press **Run workflow** and select the branch (the button is only shown once the workflow exists on `master`).

2. When the run has finished, check out the same commit and download its build:

   ```sh
   rm -rf dist/somax_server.app dist/download
   gh run download -n "somax_server-macos-arm64-$(git rev-parse HEAD)" -D dist/download
   ditto -x -k dist/download/somax_server-macos-arm64.zip dist
   ```

   Don't skip the `rm`, as `ditto` merges into an existing app rather than replacing it. If downloading from the browser instead, extract the inner zip with `ditto` in the same way. Builds expire after 90 days.

3. Sign it (takes a few minutes, as each binary gets a timestamp from Apple):

   ```sh
   make codesignature
   ```

Then continue with notarizing and packaging. If the app was downloaded with a browser, macOS refuses to open it ("Apple could not verify...") until it has been notarized, even if it's signed. This doesn't happen when downloading with `gh`.

## Notarize and package

```sh
make notarize       # submits to Apple, waits, then staples the ticket to the app
make max-package    # creates dist/Somax-<version>-macos-arm64.dmg
```

* The version is read from `python/somax/somax/__init__.py`.
* If notarization fails, the reason is shown by `xcrun notarytool log <SUBMISSION_ID> --keychain-profile repmus`.
* Don't rebuild or re-sign the app after notarizing it. If you do, notarize it again.
* Only the app is notarized and stapled. The final dmg isn't.
* `make max-package` copies `max/somax` as it is on disk, so check `git status --ignored max/somax` for local files first. Corpora starting with `_` and saved states are removed automatically.

## Updating dependencies

`python/somax/requirements-pyinstaller.txt` is a generated lockfile, so don't edit it by hand. Edit `requirements.txt` in the same folder, then run:

```sh
make lock-requirements
make build-venv
```

Existing pins are kept as long as they satisfy the requirements. To upgrade everything, delete the contents of the lockfile before locking.

Before upgrading, note that:

* **librosa must stay below 0.11.** 0.11 changes the results of pitch analysis (yin), and 1.0 removes the audioread fallback, which is needed for m4a and for reporting unreadable audio files to Max.
* **A new scipy or numpy may raise the minimum macOS version**, and wheel tags can't be trusted for this. After building, the highest version printed here must not exceed `MACOS_DEPLOYMENT_TARGET` in the Makefile:

  ```sh
  find dist/somax_server.app -type f \( -name '*.so' -o -name '*.dylib' \) -exec vtool -show-build {} \; | awk '/minos/ {print $2}' | sort -uV
  ```

* The GitHub action pins uv, and thereby the patch version of Python. A local build may therefore get a different Python 3.12.x.
