# The laptop app for a Mac

The workflow `.github/workflows/laptop-mac.yml` builds the **laptop** app (the private `nexus` repository, its friends edition) for
a Mac on this repository's free Mac runners, because `nexus` is private and has no Mac minutes. Everything about the build itself
lives in `nexus` (`tools/build-mac.mjs`, `docs/mac.md`); this repository only runs it.

- **Release**: `node tools/release-friends.mjs --publish --mac` on the PC that holds the release key starts the workflow by hand
  (`workflow_dispatch`, from `main`), which uploads `Nexus_<version>_aarch64.dmg` and the packed app to the `laptop-friends`
  release; the PC signs the packed app and lists it in `latest.json`. A release goes first: while its Mac build waits for
  one of the account's 5 Macs, `make_room.py` (a Linux job beside it) cancels iPad UI check runs to free one, those only
  waiting first, then the one holding a Mac that started last (a pull request's run, such as a merge train, only when
  nothing else holds one), and re-runs them once the build has its Mac.
- **A branch build with screenshots** (before a "ship it"): change `build.json` here (`ref`: the nexus branch or commit) and push
  to a `claude/**` branch. The screenshots are printed in the job log as JPEG base64 between `SHOT-BEGIN <name>` / `SHOT-END`.
- **Setup, once**: a read-only deploy key on `nexus` whose private half is this repository's secret `NEXUS_DEPLOY_KEY`
  (nexus `docs/mac.md` has the commands). The log is public: the build prints only error lines, never source or personal strings.
