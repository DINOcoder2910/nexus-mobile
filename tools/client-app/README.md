# An app built for a Mac and Windows

`.github/workflows/client-app.yml` runs `tools/client-ci.mjs` of the private `nexus` repository on this repository's free runners. Change
`build.json` on a `claude/**` branch and push to start it:

- `ref`: the nexus branch or commit, `version`: three numbers, `on`: the runners
- `to`: the public half of a one-off key (`node tools/client-ci.mjs key <file>`), which alone opens the result
- `link`: optional, sealed to the runner (`client-ci.mjs seal`)
- `what`: `starter` for the small first download, `packs` for the app with feature packs all the way (up to two hours), else the app
- `run`: any number, to start the same again

The log is public and names only steps. The result is the artifact `sealed-<os>`, kept for a day; open it with `client-ci.mjs open`.
