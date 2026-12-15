# Codex Notch

**English** · [简体中文](README.zh-CN.md) · [Download for Apple silicon](https://github.com/TongRenAI/CodexNotch/releases/latest)

See how much of your weekly Codex limit is left and which threads need you, without switching windows. Codex Notch is an independent macOS companion built with Swift, AppKit and Metal.

<p align="center"><img src="Docs/running.gif" width="352" alt="A fixed weekly percentage on the left and a spinning blue task counter on the right"></p>

![The usage panel and the Recent list, rendered in English with fictional threads](Docs/panels-en.png)

*Two views of the same notch. All screenshots use sample data.*

## Get started

1. Start the Codex desktop app and sign in. Codex Notch looks for the local desktop process (`com.openai.codex`) and a compatible Codex CLI. It quits if the desktop app isn’t running.
2. On **Apple silicon with macOS 13 or later**, download `CodexNotch-1.13-macOS-arm64.zip` from [Releases](https://github.com/TongRenAI/CodexNotch/releases), unzip it and move `CodexNotch.app` to your Applications folder.
3. Open Codex Notch. Click the **left number** for usage, alerts and effects. Click the **right number** for recent threads. On a display without a camera cutout, look just below the menu bar.

The download uses an ad hoc signature and has not been notarized by Apple. macOS may block it on first launch. Verify the download and follow [Apple’s guidance](https://support.apple.com/en-us/102445) if you trust the source. You can also build locally.

```sh
shasum -a 256 ~/Downloads/CodexNotch-1.13-macOS-arm64.zip
```

The SHA-256 for the 1.13 app archive is `d8eacf9db281267fa9002f3430208d0d28d685e5b3b7336b91f6a72a1fde20da`.

## Read the indicators

| Signal | Meaning |
| --- | --- |
| Left number | Weekly percentage remaining. Yellow at 25% or less, red at 10% or less. A stale reading can also turn yellow. |
| Left dots | A newly detected credit briefly flashes green. Yellow and red mark 7 and 3 days to expiry. A blue dot marks public reset news. A hollow blue dot means you’ve seen it. |
| Blue number and moving ring | A task is running. The number counts unfinished threads, including any waiting for you. |
| Orange number | Check **Pending**. A stationary orange ring means every active thread is blocked. A moving blue ring means work can continue, including a thread with an asynchronous question. A reply may take a moment to sync. |
| Gold dot | An unread thread. When nothing is running, a gold zero means unread and a gray zero means all read. |

**Recent** initially shows up to ten rows. Scroll for older threads. **Pending** and **Unread** locate the next matching row without opening it. Click a title to open its thread in Codex. Local and indexed SSH threads share one list. Remote activity depends on the local desktop index.

Click the **sparkles** button at the top of the left panel to pause indicator motion. This leaves static markers, alerts and completion playback independent. Right-click a number to hide the panel for ten seconds.

## Completion effects

Swipe, use the wheel, drag the cards or scrub the bar. The strip stops wherever you leave it. Click a card to select it, press ▶ for an eight-second preview, or choose **Shuffle**. Right-click a card to hide or restore effects.

<table>
  <tr>
    <td align="center"><img width="240" src="Assets/Thumbnails/fireworks.png" alt="Fireworks"><br>Fireworks</td>
    <td align="center"><img width="240" src="Assets/Thumbnails/aurora.png" alt="Aurora"><br>Aurora</td>
    <td align="center"><img width="240" src="Assets/Thumbnails/orbit.png" alt="Orbit"><br>Orbit</td>
  </tr>
  <tr>
    <td align="center"><img width="240" src="Assets/Thumbnails/blossom.png" alt="Moonflower"><br>Moonflower</td>
    <td align="center"><img width="240" src="Assets/Thumbnails/lycoris.png" alt="Ember Lily"><br>Ember Lily</td>
    <td align="center"><img width="240" src="Assets/Thumbnails/sakura.png" alt="Ink Sakura"><br>Ink Sakura</td>
  </tr>
  <tr>
    <td align="center"><img width="240" src="Assets/Thumbnails/sword.png" alt="Cloudbreaker"><br>Cloudbreaker</td>
    <td align="center"><img width="240" src="Assets/Thumbnails/convergence.png" alt="Convergence"><br>Convergence</td>
    <td align="center"><img width="240" src="Assets/Thumbnails/thunder.png" alt="Thunderbolt"><br>Thunderbolt</td>
  </tr>
  <tr>
    <td align="center"><img width="240" src="Assets/Thumbnails/landscape.png" alt="Ink Landscape"><br>Ink Landscape</td>
    <td align="center"><img width="240" src="Assets/Thumbnails/rainbow.png" alt="After the Rain"><br>After the Rain</td>
    <td align="center">⤨ &nbsp; Shuffle<br>One of each per cycle</td>
  </tr>
</table>

Autoplay is on by default. Completions close together share one playback within a 20-second window. The transparent overlay passes clicks through and respects Reduce Motion. The UI uses Simplified Chinese for Chinese language settings and English otherwise. Relaunch to pick up a language change.

## Alerts and privacy

Both notification switches start **off**. Grant notification permission only if you want alerts.

- **Reset credits** uses the available credits and expiry dates reported by the client. It checks at 10:10 and 14:10 local time while running and schedules local reminders 7 and 3 days before expiry. It never redeems credits.
- **Reset news** checks [Codex Reset](https://codex-reset.com/) about every ten minutes and [Codex Radar](https://codexradar.com/) about every thirty minutes for identifiable [Tibo posts](https://x.com/thsottiaux). Public news can be late or incomplete. Confirm your own allowance in [usage settings](https://chatgpt.com/settings/usage).
- **Local data** includes read-only Codex indexes under `~/.codex`, recent titles, active-turn event records, sidebar read markers and desktop completion logs. Usage comes from `account/rateLimits/read` through the signed-in local CLI. No extra API key is needed. The optional public-feed requests carry no account, usage or thread data. There is no analytics service.
- This tool depends on internal desktop formats. If they change, indicators may be incomplete or unavailable. A dash indicates unknown data. If you share a screenshot, remove real thread names and project details first.

## Build and run

Install a current Xcode or Command Line Tools with the macOS SDK, Swift and Python 3 for the tests. No package manager is required.

```sh
git clone https://github.com/TongRenAI/CodexNotch.git
cd CodexNotch
./build.sh
open ./CodexNotch.app
```

Run `./test.sh` for offline checks with synthetic records. In a logged-in macOS GUI session, `./preview.sh` exercises controls and `./screenshots.sh` renders both languages. Use `./verify-indicators.sh` and `./verify-fireworks.sh` for animation checks. The latter plays effects on connected displays.

<details>
<summary>Optional launch alongside Codex</summary>

By default, start the utility manually after launching Codex. For automatic startup, put the app at `~/Applications/CodexNotch.app`. Run these commands from the source directory once.

```sh
mkdir -p "$HOME/Library/LaunchAgents"
job="$HOME/Library/LaunchAgents/io.github.codexnotch.app.follow.plist"
python3 Tools/MakeFollowJob.py "$job"
launchctl bootstrap "gui/$(id -u)" "$job"
```

The user LaunchAgent watches desktop startup files. It works only when Codex is running. If you quit the utility manually, open it again or restart Codex. To remove automatic startup, run the following.

```sh
job="$HOME/Library/LaunchAgents/io.github.codexnotch.app.follow.plist"
launchctl bootout "gui/$(id -u)" "$job"
mv "$job" "$HOME/.Trash/"
```

</details>

## License and credits

[MIT](LICENSE) covers the project code. The bundled moon map comes from [NASA’s Scientific Visualization Studio](https://svs.gsfc.nasa.gov/4720/) and retains its own [attribution and usage terms](Assets/SOURCE.txt). This independent project is unaffiliated with OpenAI or NASA.
