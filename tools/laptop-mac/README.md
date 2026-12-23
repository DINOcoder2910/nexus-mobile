# The laptop app for a Mac

The workflow `.github/workflows/laptop-mac.yml` builds the **laptop** app (the private `nexus` repository, its friends edition) for
a Mac on this repository's free Mac runners, because `nexus` is private and has no Mac minutes. Everything about the build itself
lives in `nexus` (`tools/build-mac.mjs`, `docs/mac.md`); this repository only runs it.

- It publishes nothing: the Community installer and its download page came off this repository on Dec 22 2026 (his word), so this
  only checks that the Mac version builds and what it looks like.
- **A branch build with screenshots** (before a "ship it"): change `build.json` here (`ref`: the nexus branch or commit) and push
  to a `claude/**` branch. The screenshots are printed in the job log as JPEG base64 between `SHOT-BEGIN <name>` / `SHOT-END`.
- **Setup, once**: a read-only deploy key on `nexus` whose private half is this repository's secret `NEXUS_DEPLOY_KEY`
  (nexus `docs/mac.md` has the commands). The log is public: the build prints only error lines, never source or personal strings.
