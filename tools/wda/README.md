# Phone helper: Claude using the iPhone from the G14

As of 2026-12-17 (Roadmap ijh2x430, thread "Let Claude use my iPhone"). Claude taps, types, reads the screen and takes
screenshots on the real iPhone (or iPad) while it is connected to the G14, through three pieces:

| Piece | What it is | Where it comes from |
|---|---|---|
| WebDriverAgent ("Phone helper") | small XCTest app on the phone that takes taps and gives the screen's elements | `.github/workflows/wda.yml` builds it unsigned; release `phone-helper`; Sideloadly signs it with his free Apple ID (one of the 3 app slots, re-signed every 7 days like Nexus) |
| go-ios | talks to the phone over USB/Wi-Fi from Windows: iOS 17+ tunnel, starts WDA, forwards port 8100 | `npm install -g go-ios` (or its release zip, no installer) |
| mobile-mcp | the MCP server Claude Code uses (`mobile_take_screenshot`, `mobile_list_elements_on_screen`, `mobile_click_on_screen_at_coordinates`, `mobile_type_keys`, `mobile_launch_app` …) | `claude mcp add mobile-mcp -- npx -y @mobilenext/mobile-mcp@latest` on the G14 |

## Rules (his, Dec 14-17)

- Nothing may get his WhatsApp or Claude account banned or blocked. WhatsApp bans follow behaviour, not the device: reply only in
  chats with two-way history, a normal pace, no identical text to many chats, no new numbers (Brain "Apple devices and builds
  research", 2026-12-14). The phone route is the real WhatsApp app, so it adds no client risk of its own.
- The MCP stays on the G14 (localhost). Never expose port 8100 or the MCP to the internet: whoever reaches it can tap anything.
- The phone has to be unlocked and awake while Claude uses it, and it takes over the screen.

## Start order on the G14

```
ios list                                   # the phone shows (trusted, Developer Mode on)
ios image auto                             # mount the developer disk image
ios tunnel start --userspace               # iOS 17+; keep running (the non-userspace tunnel needs admin + wintun.dll)
ios runwda --bundleid=<id>.xctrunner --testrunnerbundleid=<id>.xctrunner --xctestconfig=WebDriverAgentRunner.xctest
ios forward 8100 8100
```

`<id>` is the bundle id Sideloadly installed it under (`ios apps --list` shows it).
