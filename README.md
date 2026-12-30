# Codex Notch

**English** · [简体中文](README.zh-CN.md) · [Download for Apple silicon](https://github.com/TongRenAI/CodexNotch/releases/latest)

See how much of your weekly Codex limit is left and which threads need you, without switching windows. Codex Notch is an independent macOS companion built with Swift, AppKit and Metal.

<p align="center"><img src="Docs/running.gif" width="352" alt="A fixed weekly percentage on the left and a spinning blue task counter on the right"></p>

**English** · Weekly usage and upcoming resets on the left, recent threads on the right.

![English panels showing a possible reset, a pending question and an unread reply](Docs/panels-en.png)

**简体中文** · 左侧查看额度和重置预告，右侧查看任务进度、待处理提问和未读回复。[中文使用说明](README.zh-CN.md)

![中文版效果图，左侧显示尚未确认的未来重置，右侧可忽略本次提问](Docs/panels-zh.png)

*Both previews use fictional threads, dates and usage. 两张效果图均使用模拟数据。*

## Get started

Codex Notch follows your Mac’s preferred language. It uses Simplified Chinese for Chinese settings and English for all other languages. Reopen the app after changing the language.

1. Start the Codex desktop app and sign in. Codex Notch looks for the local desktop process (`com.openai.codex`) and a compatible Codex CLI. It quits if the desktop app isn’t running.
2. On **Apple silicon with macOS 13 or later**, download `CodexNotch-1.15.0-macOS-arm64.zip` from [Releases](https://github.com/TongRenAI/CodexNotch/releases), unzip it and move `CodexNotch.app` to your Applications folder.
3. Open Codex Notch. Click the **left number** for usage, alerts and effects. Click the **right number** for recent threads. On a display without a camera cutout, look just below the menu bar.

The download uses an ad hoc signature and has not been notarized by Apple. macOS may block it on first launch. Verify the download and follow [Apple’s guidance](https://support.apple.com/en-us/102445) if you trust the source. You can also build locally.

```sh
shasum -a 256 ~/Downloads/CodexNotch-1.15.0-macOS-arm64.zip
```

The SHA-256 for the 1.15.0 app archive is `ea25afb83db2cee6f722d8a68f33be34c0a93af4c0498d181f8fae43b36d0767`.

## Hide, restore or quit

Click the **crossed-out eye** just left of Refresh in either panel.

- **Hide notch** hides both numbers and pauses completion effects. A small eye appears in the macOS menu bar. Click the eye once to restore the numbers without opening the thread list. Your notification settings stay the same.
- **Quit Codex Notch** stops the companion and its helper for this Codex session. Codex and your tasks keep running. The original Quit button at the bottom still works.
- For a quick **10-second break**, right-click either number or click **Hide 10s**. The numbers return automatically.

**To reopen after quitting**, keep Codex running and double-click `CodexNotch.app` in Finder. This also restores a hidden notch if the eye is hard to find. If you installed it in your personal Applications folder, press **⇧⌘G** in Finder and enter `~/Applications`. You can make a Finder alias for easier access. The app has no Dock icon.

## Automatic recovery

If the notch disappears while the same Codex desktop session is still running, a small helper reopens it in the background. This also covers an unexpected exit that macOS reports as successful. The helper waits for the app to exit without polling. It reads no chats and adds no login item.

- **Hidden stays hidden** during recovery. Only the menu bar eye returns. A deliberate quit also stays in effect if the launch rule fires again during the same session.
- **Quitting Codex** closes the notch and its helper. If you enabled the optional launch rule, the notch returns the next time you start Codex.
- **Repeated exits** trigger delays of 1, 3 and 8 seconds. After three attempts in 60 seconds, the helper stops retrying. Reopen the app manually to reset the limit.

## Read the indicators

**The left side shows weekly usage. The right side shows thread activity.** Click an orange number and choose **Pending** to find a request. A gold dot points to **Unread**.

![Weekly limits, reset credits and public news on the left. Running, waiting, unread, idle and unknown states on the right.](Docs/indicators-en.png)

### Left · Weekly limit and alerts

| Number, ring or light | Meaning |
| --- | --- |
| White number and mint ring | 26% to 100% left. A longer arc means more remaining. The dark gray track shows the portion used. |
| Amber number and ring | 11% to 25% left. A refresh error or a reading over 7 minutes old also turns a still-valid value amber, regardless of the percentage. |
| Coral number and ring | 0% to 10% left. At zero, only the track and the coral number remain. |
| White or amber `—` with a gray track | White while waiting for a reading, amber for stale data or an error. A reading disappears at its reset time or when it reaches 30 minutes old. |
| Mint, amber or coral dot | A new reset credit briefly shows a mint dot. The dot turns amber when the first credit enters its last 7 days and coral in the last 3 days. Used and expired credits drop out. |
| Solid or hollow blue light | With reset news enabled, a solid blue light marks an unread public post. It becomes hollow after the post is visible in the left panel for at least a second or you open the original. It disappears when the post expires. |

Thread activity leaves this side still. With motion enabled and the left panel closed, new credits, crossings of the 7-day and 3-day thresholds and new posts can each trigger three pulses. A credit dot sits above the news light when both appear. Credit markers work independently of system notifications. Check your own usage to confirm a public reset reached your account.

### Right · Activity, requests and unread replies

The number counts all unfinished threads, including those waiting for you. Each counts once, up to `99+`. **The number’s color tells you whether you’re needed. The ring tells you whether work is continuing.**

| Number, ring or light | Meaning |
| --- | --- |
| Blue number and spinning blue ring | Work is running. Both pulse from light to deep blue every 3.6 seconds. The ring turns once every 1.8 seconds. Seven tapering dashes follow the leading arc, leaving a 1/16-turn gap. |
| Orange number and stationary orange ring | All unfinished threads are waiting for input or approval. Choose **Pending** to find one. |
| Orange number and spinning blue ring | A request is pending while work continues. A single thread can ask a question and keep going. A reply may take a moment to sync. |
| Gold dot at the top right | Codex reports an unread thread. The dot can sit beside a blue or orange number. |
| Gold `0` with a gold dot | Idle with unread replies. The number stays still. |
| Gray `0` | Idle with no known unread replies. The gold dot stays off if sidebar read status is unavailable. |
| Gray or amber `—` | Gray while loading, amber when thread status is unavailable. |

A new request makes the orange number blink three times, then pulse every 4.8 seconds. If the request is still pending after 5 minutes, the number blinks three more times. A browser permission prompt may leave the number blue if Codex records no recognizable waiting event.

Solid blue and gold lights pulse every 3 seconds. A new unread reply sends out three gold ripples. If the thread remains unread and you haven’t checked **Recent** in 30 minutes, the ripples repeat once. Opening the list acknowledges the reminder. Codex controls the read status.

### Recent threads and motion controls

- **Recent** initially shows up to ten rows. Scroll for older threads. **Pending** and **Unread** locate the next match. Click a title to open that thread. The counter checks resumed threads against desktop activity, including follow-up messages sent during a turn. A blue globe marks SSH threads. Their status comes from the Mac’s local index and desktop activity records. Codex Notch never opens an SSH connection.
- **Ignore question** hides one reminder while the task continues. Right-click the thread and choose **Restore reminder** to undo. This only changes the notch. It leaves the question unanswered and keeps blocking requests, approvals and future questions visible.
- In the list, a blue spinner means work is running. An orange speech bubble or hand means input or approval is pending. Gold dots mark unread rows. Gray checks and squares mean completed and interrupted. **A coral exclamation mark means the thread failed.**
- The amber **Last command failed** message applies to a single step. It clears about 5 seconds after that step ended, or sooner if another action arrives. The timer beside it shows total elapsed time for the turn.
- Click the **sparkles** button at the top of the left panel to pause indicator motion. With motion off or macOS Reduce Motion on, running threads show a static blue number, blocked threads keep the orange number and ring, and mixed activity keeps an orange number and a still segmented blue ring. Persistent lights remain visible. The button leaves notification and playback settings unchanged. Right-click either number to hide the notch for ten seconds.

<details>
<summary>Exact colors on both sides (sRGB)</summary>

| Element | Colors |
| --- | --- |
| Regular quota number and track | `#F5F7FB` and `#3C4044` |
| Mint, amber and coral | `#65E3BE`, `#FFD080` and `#FF897D` |
| Blue light, core and static blue number | `#83BEFF` with a `#D0E9FF` core. Static numbers use `#83BEFF`. |
| Running pulse | `#9EDBFF` ↔ `#1471E6` |
| Waiting pulse and static orange | `#FFB553` ↔ `#DB5610`, static `#FF903C`, orange ring at 84% opacity |
| Unread gold and core | `#FFC060` and `#FFF1B2` |
| Idle and loading gray | `#989DAA` |

</details>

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

Autoplay is on by default. Each completed turn can trigger one effect. Completions close together share one playback within a 20-second window. The transparent overlay passes clicks through and respects Reduce Motion.

For SSH threads, the app checks completion events on the Mac. If the desktop app omits an event, Codex Notch looks for matching progress, follow-up and thread records. Short replies can still finish without enough evidence to play an effect, especially when desktop completion notifications are off.

## Alerts and privacy

Both notification switches start **off**. Grant notification permission only if you want alerts.

- **Reset credit reminders** use the available credits and expiry dates reported by the client. While running, Codex Notch checks at 10:10 and 14:10 local time and schedules reminders 7 and 3 days before expiry. It never redeems credits.
- **Upcoming resets** checks [Codex Reset](https://codex-reset.com/) about every ten minutes and [Codex Radar](https://codexradar.com/) about every thirty minutes for [Tibo posts](https://x.com/thsottiaux). The blue light clears at the forecast time. A future hint is labeled **Possible reset**. A report that a button was already pressed, a propagation delay or a completed reset stays silent.
- **Timing** uses the Pacific date of the original post for “today” and “tomorrow.” Specific times appear in your Mac’s time zone. A date-only “tomorrow” forecast shows the Pacific date and clears when that day begins. Public feeds can lag. Check your own allowance in [usage settings](https://chatgpt.com/settings/usage).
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

To test recovery, run `python3 -B Tests/VerifyRecovery.py` from a logged-in Mac desktop. It creates two temporary test apps and a disposable user LaunchAgent, tests both launch modes, then removes the fixtures. It does not quit your desktop app or your installed notch.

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
