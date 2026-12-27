# An app built for a Mac and Windows

`.github/workflows/client-app.yml` runs `tools/client-ci.mjs` of the private `nexus` repository on this repository's free runners. Nexus on the
laptop starts it by itself (`workflow_dispatch`, from nexus's `tools/client-ready.mjs`, the same words as below). By hand: change `build.json`
on a `claude/**` branch and push.

- `ref`: the nexus branch or commit, `version`: three numbers, `on`: the runners, `what`: `app`, `packs`, `starter` or `try`
- `to`: the public half of a key (`node tools/client-ci.mjs key <file>`), which alone opens the result
- `link`: optional, sealed to the runner (`client-ci.mjs seal`)
- `name`: optional. With it the result is a version to send: `<name>-macos` and `<name>-windows`, kept 30 days, and nothing but the reason when
  its try-out failed. Without it: `sealed-<runner>`, kept a day. It never says whose app it is.
  With `what: packs` two Macs share the work (`<name>-macos-try` and `<name>-macos-make`, kept a day) and the last job makes `<name>-macos` of them.
- `run`: any number, to start the same again

`node tools/client-ready.mjs make … --inputs build.json` (nexus) writes this file. The log is public and names only steps. Open a result with
`client-ci.mjs open`.
