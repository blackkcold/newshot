<h1 align="center">NewShot</h1>

<p align="center">
  <strong>Beyond a screenshot. Capture, create, and share.</strong><br>
  <sub>Source-available screenshot, scrolling capture, OCR, barcode, screen &amp; audio recording for macOS.<br>Offline-first · No telemetry · On-device Apple Vision</sub>
</p>

<p align="center">
  <a href="README.md">简体中文</a> ·
  <a href="https://blackkcold.github.io/newshot/en/">Website</a> ·
  <a href="https://github.com/blackkcold/newshot/releases/latest">Download</a> ·
  <a href="CHANGELOG.md">Changelog</a> ·
  <a href="Docs/PRIVACY.md">Privacy</a>
</p>

<p align="center">
  <a href="https://github.com/blackkcold/newshot/releases/latest">
    <img src="https://img.shields.io/github/v/release/blackkcold/newshot?style=flat-square&label=release" alt="Latest release">
  </a>
  <a href="https://github.com/blackkcold/newshot/releases">
    <img src="https://img.shields.io/github/downloads/blackkcold/newshot/total?style=flat-square&label=downloads" alt="Downloads">
  </a>
  <a href="https://github.com/blackkcold/newshot/actions">
    <img src="https://img.shields.io/github/actions/workflow/status/blackkcold/newshot/ci.yml?style=flat-square&label=CI" alt="CI">
  </a>
  <a href="LICENSE">
    <img src="https://img.shields.io/badge/license-MITNC--1.0-blue?style=flat-square" alt="MITNC-1.0 License">
  </a>
  <a href="https://www.apple.com/macos/">
    <img src="https://img.shields.io/badge/macOS-13.0%2B-blue?style=flat-square" alt="macOS 13.0+">
  </a>
  <a href="https://swift.org">
    <img src="https://img.shields.io/badge/Swift-6.0-orange?style=flat-square" alt="Swift 6">
  </a>
</p>

<p align="center">
  <a href="https://github.com/blackkcold/newshot/releases/latest">
    <img src="https://img.shields.io/badge/Download-DMG%20%C2%B7%20Universal-blue?style=for-the-badge&logo=apple" alt="Download NewShot">
  </a>
</p>

---

<p align="center">
  <img src="Docs/images/readme/shelf.png" alt="NewShot shelf: recent screenshots wait at the screen edge, ready to drag out as files" width="860">
</p>

<p align="center"><sub>Capture → the shot lands on the <strong>shelf</strong>, the action bar appears beside the selection → drag it into a chat or Finder. No folder hunting.</sub></p>

---

NewShot is the current project name (formerly SnapGlass). See the [rename history](CHANGELOG.md). For scrolling webpage capture, on-device OCR, annotation or recording on macOS, visit the [official website](https://blackkcold.github.io/newshot/en/) or follow the steps below.

## Why NewShot

The system screenshot gives you an image. NewShot gives you a finished workflow:

- **Screenshot shelf**: recent shots wait at the edge of your screen. Reorder them, or drag one out as a real file straight into Finder, a browser upload area, WeChat / Feishu / Slack — no saving to the Desktop first.
- **OCR that takes the next step**: recognition runs on-device. When it finds a verification code, link, or email address, the banner offers "Copy code / Open link / Compose email" directly.
- **Share-ready look**: background, padding, corner radius, shadow, and stroke preview live on the editor canvas. What you copy is ready to post.
- **Your data stays here**: Apple Vision runs offline, history is encrypted with AES-256-GCM, and there is no telemetry or background upload.

---

## 30-second start

1. Download the DMG and drag **NewShot** into Applications.
2. If macOS blocks the first launch: **System Settings → Privacy & Security → Open Anyway**.
3. Grant **Screen Recording** — screenshots, scrolling capture, screen recording, and system audio depend on it.
4. Press <kbd>⌘</kbd>+<kbd>⇧</kbd>+<kbd>1</kbd> and drag a region. On mouse-up, the action bar offers copy, edit, pin, and barcode recognition.

> **Try it**: drag [`Docs/demo/ocr-sample.png`](Docs/demo/ocr-sample.png) into NewShot. It contains a pickup code, a link, and an email address; OCR should offer "Copy verification code" and friends.

<p align="center">
  <img src="Docs/images/readme/action-bar.png" alt="Selection action bar: copy image, recognize barcode, edit screenshot, pin image" width="760">
</p>

<p align="center"><sub>The action bar after a selection: four common destinations, each with a shortcut.</sub></p>

---

## Features

### The quick menu: eight actions, right where the pointer is

Press <kbd>⌃</kbd> + <kbd>⌥</kbd> + <kbd>Space</kbd> and the menu opens on the display the pointer is on:

<p align="center">
  <img src="Docs/images/readme/quick-menu.en.png" alt="Illustration of the quick menu: eight actions arranged in a ring over a blurred desktop" width="860">
</p>
<p align="center"><sub>Illustration: eight actions in a ring around a dead zone. The live backdrop is a real-time blur of the desktop.</sub></p>

- **Eight actions around the ring**: area, window, fullscreen, screen recording, audio recording, OCR from clipboard, the shelf, and history. Every one reuses an existing entry point, and the old shortcuts stay.
- **Direction highlights, centre is dead**: the pointed-at action lights up, the rest dim, and the centre names it. Parking the pointer in the middle selects nothing.
- **Close first, then act**: the panel is ordered out and settles for a frame before the action runs, so captures and recordings never include the menu itself.
- **Real-time backdrop blur**: the desktop behind the panel is blurred directly — no screenshot, no Screen Recording permission. Where the system does not allow it, the menu falls back to a system material with a one-line notice.
- **Size and blur are adjustable**: compact, standard, and large ring presets, plus a continuous 10–36 blur radius. Small displays converge automatically.
- **Mouse, keyboard, and VoiceOver all work**: arrow keys change direction, Return confirms, number keys jump straight in; Esc or a click on empty space closes without running anything.

### Capture and scrolling capture

- Rectangular region, freeform lasso, window, full screen, all displays, and manual scrolling capture — primarily on ScreenCaptureKit.
- Live crosshair; the action bar appears on mouse-up, while the selection stays movable, resizable in eight directions, and nudgeable with arrow keys.
- Multi-display and mixed scaling; Retina pixels by default, optional 1x.
- PNG / JPEG output with adjustable JPEG quality; transparency forces PNG.
- **Scrolling capture**: pick a window or region, scroll, then choose "Capture Next Scroll Frame". If nothing changed, NewShot asks you to scroll again; at the size limit you can finish and keep what was captured.
- **All-display capture**: compact horizontal / vertical or physical arrangement, 0–64 pt gap, merged into one image or one per display.

### The shelf

Recent screenshots wait at the screen edge in completion order:

- **Reorder**: drag left or right inside the shelf, release to drop.
- **Drag out as a file**: dragging a card out of the shelf becomes a native file drag for Finder, browser upload areas, and chat apps.
- **Keyboard mode**: <kbd>←</kbd><kbd>→</kbd> select, <kbd>↵</kbd> copy, <kbd>Space</kbd> edit, <kbd>⌘</kbd>+<kbd>S</kbd> save as, <kbd>⌫</kbd> remove, <kbd>Esc</kbd> exit.
- **Follows your pointer across displays**, collapses to a slim handle when idle, and offers adjustable count, card height, opacity, and edge position.
- <kbd>⌘</kbd>+<kbd>B</kbd> opens the share-appearance panel; <kbd>⇧</kbd>+<kbd>B</kbd> switches templates.

<p align="center">
  <img src="Docs/images/readme/shelf-drag.png" alt="Reordering inside the shelf, with a dashed drop zone" width="760">
</p>

<p align="center"><sub>Reordering inside the shelf; drag a card out and it becomes a native file drag.</sub></p>

<p align="center">
  <img src="Docs/images/readme/shelf-keyboard.png" alt="Shelf keyboard mode highlighting the selected screenshot" width="760">
</p>

<p align="center"><sub>Keyboard mode: arrows to select, Return to copy, Space to edit.</sub></p>

### Annotation editor and share appearance

- Eight tools: arrow, rectangle, text, pen, highlight, blur, crop, color picker.
- Full undo / redo; rectangles are outlined by default and can be filled explicitly.
- With the selection tool, select OCR text directly, copy it, or turn it into an annotation.
- Crop supports move, resize, and confirm.
- Color picker shows hex and RGB on hover; click copies one color, drag samples the average and dominant colors; color history lives in the History window's "Colors" grid with hex filtering.
- **Share appearance**: background templates, padding, corner radius, shadow, stroke width and color; the canvas draws it live; export preview and large preview; the copy menu separates "share image" from "original".
- <kbd>⌘</kbd>+<kbd>1</kbd> returns to 1:1 image pixels; zoom keeps the point under the cursor.

<p align="center">
  <img src="Docs/images/readme/share-appearance.png" alt="Editor share appearance: background, padding, radius, shadow, and stroke preview live on the canvas" width="860">
</p>

<p align="center"><sub>Share appearance previews live on the canvas; adjust the background, padding, radius, shadow, and stroke.</sub></p>

### Window capture styling

Window captures get **rounded corners and a soft shadow** by default, so pasting into a document or chat looks finished without opening an editor.

- Shadow and radius scale with the display.
- Can be disabled in **Settings → Capture → Image**.
- Window captures only; region, full-screen, and scrolling captures keep their original pixels.

<p align="center">
  <img src="Docs/images/readme/window-styled.png" alt="Window capture with rounded corners and a soft shadow" width="620">
</p>

<p align="center"><sub>Window captures come with rounded corners and a shadow.</sub></p>

### OCR and smart actions

- Apple Vision recognition, fully offline; very large images are tiled and coordinates merged.
- Developer mode can compare Vision and Tesseract side by side.
- One-click copy; enabling "store complete OCR text" makes history full-text searchable.
- **Smart actions**: when the text contains a link, email address, or six-digit code, the banner offers "Open / Compose email / Copy code" without manual selection.

<p align="center">
  <img src="Docs/images/readme/ocr-actions.png" alt="OCR banner offering to copy a verification code" width="560">
</p>

<p align="center"><sub>A verification code, link, or email address gets a direct action.</sub></p>

### Barcodes and QR codes

- QR / Code128 / EAN / PDF417 / Aztec / DataMatrix.
- Press <kbd>S</kbd> in the selection action bar to scan without opening the editor or writing history.
- The result overlay copies one or all codes and opens http(s) links; <kbd>R</kbd> recaptures for animated codes.
- Optional automatic detection after a capture, with one-click copy.

### Pin

- <kbd>⌘</kbd>+<kbd>P</kbd> during selection, or "Pin Image" in the action bar.
- Drag to move; resize from the bottom-right corner; scroll or pinch to zoom; <kbd>⌥</kbd>+scroll for opacity.
- Hover toolbar: opacity, logarithmic zoom (10%–800%), 1:1, and fit-to-screen.
- Right-click to copy the image, copy text (OCR), fit to screen, or close all.
- Double-click, <kbd>Esc</kbd>, or <kbd>⌘</kbd>+<kbd>W</kbd> closes; pinned content is excluded from recordings and later captures.

### Screen and audio recording

- **Screen recording**: one display, one window, or a region; optional system audio; MP4 output.
- **Audio recording**: system sound, microphone, or both; single-track mix or per-source tracks; M4A output.
- **Atomic publish**: write to a temporary file, move into place only on success, never overwrite an existing file with the same name.
- **Recording HUD**: separate states for countdown, elapsed time, saving, failure, and "no frames received"; adjustable opacity, hover restore, recording border, and reveal in Finder when done.
- **Recoverable**: a checkpoint every 10 seconds, so a crash loses at most about 10 seconds; each segment tops out at 59 minutes; failed or cancelled material can be registered for recovery.
- **No infinite recording**: first-frame, first-sample, and audio-liveness leases plus a main-thread watchdog stop and save when the UI stops responding.
- The menu bar shows a static recording indicator; quitting asks about unsaved recordings.

<p align="center">
  <img src="Docs/images/readme/recording-hud.png" alt="Recording HUD: red recording frame and capsule controls" width="860">
</p>

<p align="center"><sub>The recording frame stays out of the capture; the capsule shows elapsed time and stop.</sub></p>

> [!NOTE]
> Recording output and recovery media are **not encrypted**. Choose the output folder with that in mind and manage sync or backup yourself.

### History and privacy

- History is encrypted locally with **AES-256-GCM**; the key stays on this Mac in a `0600` file.
- Default retention: screenshots 7 days / 100 items; OCR text 30 days / 500 items; thumbnails 90 days / 1000 items.
- Complete OCR text is **not stored by default**; history export can redact emails, phone numbers, and ID numbers.
- No background network requests. NewShot only connects when you check for updates, download a Tesseract language pack, or explicitly enable automatic update checks (at most once a day).
- No keychain access, no telemetry; pinned panels live in memory and are excluded from recordings and later captures.

## On-device Intelligence

> [!IMPORTANT]
> This section documents the on-device Intelligence available in the public core. Every choice defaults to off and activates only when the user turns it on; real screen, permission, localization, and long-running checks remain for manual acceptance.

In one sentence: a confirmed capture can be lifted as a temporary copy, the same area can be reused on the next page, and saved recordings and screenshots can be titled and searched on this Mac. Every choice defaults to off, and neither cloud service nor a purchase flow exists in this public core build.

**Where to turn it on**

Settings (<kbd>⌘</kbd> + <kbd>,</kbd>) → **Intelligence** (shown as 智能截图增强 in Simplified Chinese) in the sidebar. The page is grouped into Local, Cloud and Experiment sections, all off by default; every card pairs its switches with a small illustration and concise copy. **Quick Actions** uses local recognition on the current screenshot to show only the options that matched (table, QR/barcode, verification code, link, email, or text); no extra options appear when nothing is recognized. **Find similar images by appearance** remains an unavailable experiment shown only in developer mode/test builds. The two Cloud choices need a configured hosted service (see below). Table automation is locked/unavailable by default in this public build and needs an installed capability extension plus authorization; other local enhancements stay free.

| Turn this on | To use |
|---|---|
| Lift a capture without saving it | Lift, plus Reuse Area, parts, and groups |
| Search inside this library | Content search, plus persisted text |
| Name new recordings on this Mac | On-device automatic titles |
| Use speech recognition on this Mac | On-device speech (macOS asks only when you turn it on) |

**Turn off all enhancements** at the bottom turns every choice off at once. It does not delete files, recordings, or names you wrote. The index and automatic titles that depended on those choices are cleared; names you typed or kept from a suggestion stay.

**Lift**

- After a region capture, the action bar gains **Lift** at its end. It reads only the selection you just confirmed: no shelf entry, no history entry, no clipboard write, no automatic OCR. When it cannot extend in place without covering a selection handle, the action falls back into the existing menu rather than moving the old buttons.
- **Collect a Group** in the menu takes the capture directly: it starts a temporary group, or adds to the open one. With a group open, the card's primary action reads **Add to Group**.
- A shelf card shows **Lift** on hover when the card is large enough, and its context menu always offers it. It lifts the version the card currently shows; removing or re-rendering the card revokes that copy.
- Temporary content lives in memory only. Closing the card, quitting, locking the screen, or display sleep clears it; switching Space only hides the surface, keeps the content, and can be recalled from the menu bar's current lift / group item. 15 minutes idle or 60 minutes from creation also expire it. **There is no recovery file.**
- One group holds at most 8 captures: ≤64 MiB of encoded content, ≤8 MiB of thumbnails, and ≤16 Mpx per decoded member. At a limit, new members are refused rather than old ones dropped.
- A drag starts only when the preview is ready. It publishes a re-encoded PNG, or plain text for a text payload, with no original path, EXIF, or hidden text. **A copy already handed to another app or the system clipboard cannot be recalled.**
- Lifting is unavailable while an audio or screen recording runs. Before any still capture (snapshot pre-capture, live area, full screen, window, all displays, scrolling, or barcode recapture), the shelf, lift card, and review board are hidden and verified off-screen; if that cannot be confirmed, the capture is abandoned rather than taken anyway. Snapshot mode then shows "Static snapshot failed. Try again or switch to Live screen in Settings."; live mode simply has no color sample.

**Temporary group and review board**

- The first collected capture creates a strip: `N items · Reuse Area · View · More`. It is independent of the shelf: hiding the shelf does not clear the group, and clearing the group does not touch the shelf.
- **Reuse Area** reuses the last confirmed rectangle only on the same display, with unchanged screen geometry and while still visible. It does not pre-capture, pick colors, or scan barcodes; **Add to Group** is what takes a new capture. A different display or changed geometry asks you to draw the area again; it never recaptures silently.
- **View** opens the review board: sources on the left, columns and values on the right, doubts before results. Clicking a cell goes back to the original row. It exports only checked values by default; "Only checked" leaves gaps empty instead of inventing a value.
- **Ask About Selection** has no usable host in this public core build, so it is not shown.

**Library content search**

- The menu beside the library search field switches between **Titles** (the existing behavior, default) and **Content**.
- Turn on **Content Search** first, then switch to Content. The index is on this Mac, matches only the current legal scope, and never goes online.
- After you enable it, only **new finished products** are processed automatically. Earlier screenshots and recordings need an explicit rebuild range in **Index status** (this library, selected items, last 7 days, last 30 days).
- Screenshot text comes from OCR stored by history; with "store complete OCR text" off, older screenshots usually have no searchable body. Protected screenshots and offline or unfinished recordings stay out.
- The status sheet states how many items are searchable, not processed yet, or excluded. An empty result means no match in this scope, not that the event never happened.
- **Index status → Clear index** removes only on-device derived data. Screenshots, recordings, and names typed into the library name field stay. It does remove the derived title overlay, including a suggestion you kept; that can be rebuilt.
- Turning Content Search off hides and clears the text and index it produced; titles may remain while automatic naming is still on.

**On-device titles**

- A new recording or screen recording may get a short title on this Mac only after it has been saved successfully. Failures, cancellations, and recovery material do not participate.
- Your own name wins. An automatic title lives in a **separate encrypted overlay**, never in `recording-library.json`, and never renames the file, the folder, or a field you typed.
- ✨ marks an on-device suggestion, ✏️ a name you kept or wrote. The menu offers **Why this name**, **Keep this name**, **Reset name to date**, and **Don't suggest a name**.
- **Why this name** quotes only passages this Mac stored. When there is nothing to quote, it says so rather than inventing evidence.

**Speech**

- macOS is asked for Speech Recognition only after you turn the switch on; never at launch, after a recording stops, or because a stored switch came back.
- Only on-device recognition is used. If the language or offline model is unavailable, the speech path stops; it does not silently switch to a server or download a large model in the background.
- Turning the switch off **does not** revoke the system permission. Revoke it in **System Settings → Privacy & Security → Speech Recognition**; if you do, the app turns its switch off.

**Cloud and subscription**

- This public core build has **no hosted service**: no endpoint, region, account, sign-in, purchase, restore, or charging. Both Cloud switches are unavailable, the Subscription card says "Hosted service is not connected", and Purchase / Restore are disabled.
- Other local features need no subscription. Since 1.20.0 table automation (the capture-time table action, table recognition/review board, inline and full editing, column management, copy/export/drag, and the engine setting) is gated through the generic capability extension; this public build is locked/unavailable by default, the Settings card shows neutral copy and disables the engine picker, and no purchase or unlock control is shown. Capture, OCR, annotations, barcodes, library, naming/search, Lift and local Flow remain free, on-device and offline.
- If one is connected later, the code accepts only "quote first, then dispatch": you choose the evidence, at most five images per job, and only `none` / `ephemeral` retention classes. None of that path runs in this public core build.

**Known gaps (not finished)**

- **Compare images by appearance** and **Suggest a next step after a capture** are unavailable in this build and cannot be turned on: the former has no visual feature producer or matcher, the latter has no independent suggestion engine. The entries remain only so a future build can recognise a stored choice; they do not mean this build analyzes captures or creates similarity search.
- No automatic whole-library indexing; older material needs a manual rebuild.
- Reuse Area is same-display and same-geometry only; it does not track window movement.
- When derived data reaches 256 MiB, the oldest derived records are reclaimed; originals are untouched.
- Real permissions, long recordings, drops into real target apps, all four languages, and the full test suite are still unverified.

---

## Use cases

- Extract text from **PDFs with no selectable text**, shared screens in video calls, or online courses.
- **Annotate a screenshot** and send it to a group, or **style a window capture** for a document.
- Scan a **QR code or barcode** from the screen and open its link.
- **Drag recent screenshots into a chat** without saving them to the Desktop first.
- Keep a long article, chat log, or code diff with **scrolling capture**.
- Record a demo with **screen + system audio**, or capture meeting notes with **audio recording**.

---

## Shortcuts

| Action | Shortcut |
|--------|----------|
| Region capture | <kbd>⌘</kbd> + <kbd>⇧</kbd> + <kbd>1</kbd> |
| Window capture | <kbd>⌘</kbd> + <kbd>⇧</kbd> + <kbd>2</kbd> |
| Full-screen capture | <kbd>⌘</kbd> + <kbd>⇧</kbd> + <kbd>3</kbd> |
| OCR | <kbd>⌘</kbd> + <kbd>⇧</kbd> + <kbd>O</kbd> |
| Pin current selection | <kbd>⌘</kbd> + <kbd>P</kbd> |
| Scan barcode in selection | <kbd>S</kbd> |
| Recapture barcode | <kbd>R</kbd> |
| Shelf share appearance | <kbd>⌘</kbd> + <kbd>B</kbd> |
| Cycle share-appearance templates | <kbd>⇧</kbd> + <kbd>B</kbd> |

Shelf keyboard mode (enable it from the shelf menu):

| Action | Key |
|--------|-----|
| Previous / next item | <kbd>←</kbd> / <kbd>→</kbd> |
| Copy | <kbd>↵</kbd> |
| Open editor | <kbd>Space</kbd> |
| Save as | <kbd>⌘</kbd> + <kbd>S</kbd> |
| Remove | <kbd>⌫</kbd> |
| Exit keyboard mode | <kbd>Esc</kbd> |

Global capture and OCR shortcuts are configurable in **Settings → Shortcuts**. Pin is a selection-context shortcut, not a global hotkey. Audio recording has no default shortcut; assign one in Settings.

---

## Download, verify, update

Get the latest build from [Releases](https://github.com/blackkcold/newshot/releases/latest):

| File | Purpose |
|------|---------|
| `NewShot-vX.Y.Z.dmg` | Installer (Universal: Apple Silicon + Intel) |
| `NewShot-vX.Y.Z.dmg.sha256` | SHA-256 checksum |
| `appcast.xml` | Sparkle update feed; the app reads it automatically |

```bash
# Verify the downloaded DMG
shasum -a 256 -c NewShot-*.dmg.sha256
```

> [!WARNING]
> NewShot uses a fixed self-signed certificate, not an Apple Developer ID, so the first launch needs approval in **System Settings → Privacy & Security**.
> The fixed identity lets later versions update in place through Sparkle without repeating that step. Upgrading from 1.4.x to 1.5.0 resets Screen Recording permission once.
> Screenshots, scrolling capture, screen recording, and system audio all need Screen Recording permission.

---

## FAQ

<details>
<summary><strong>macOS says it cannot verify the developer. What do I do?</strong></summary>

Open **System Settings → Privacy & Security**, click **Open Anyway** in the security section, and confirm. NewShot has no Apple Developer ID; this is the normal first-run flow for a self-signed app. The fixed certificate means later automatic updates do not repeat it.

</details>

<details>
<summary><strong>Which permissions does it need?</strong></summary>

- **Screen Recording**: screenshots, scrolling capture, screen recording, and system audio.
- **Microphone**: only when the microphone is selected as an audio source.
- **Speech Recognition** (public core, unreleased): only after you enable the on-device speech switch in **Settings → Intelligence / 智能截图增强**; audio is transcribed on this Mac and is not uploaded.

Denying a permission disables only the related feature. Turning the on-device speech switch off does not revoke the system permission; revoke that separately in System Settings.

</details>

<details>
<summary><strong>Are my screenshots or text uploaded?</strong></summary>

No. Capture uses ScreenCaptureKit locally, OCR uses Apple Vision on-device, and barcodes use the local Vision barcode framework. There is no telemetry and no background network request.

The the public core's on-device Intelligence is also offline: titles, content search, and speech all run here, and speech uses the on-device model. The two Cloud switches have no configured service in this public core build, cannot be turned on, and cannot upload or charge. The current app connects only when you check for updates, download a Tesseract language pack, or explicitly enable automatic update checks (at most once a day). Update packages and the feed are verified with EdDSA signatures.

</details>

<details>
<summary><strong>Where are history and recordings stored?</strong></summary>

- Screenshots: `~/Library/Application Support/SnapGlass/History/v2/images/` (AES-256-GCM)
- OCR text: `~/Library/Application Support/SnapGlass/History/v2/entries/` (AES-256-GCM)
- Thumbnails: `~/Library/Application Support/SnapGlass/History/v2/thumbs/` (unencrypted)
- History key: `~/Library/Application Support/SnapGlass/Security/history-v2.key` (`0600`)
- On-device Intelligence derived data : `~/Library/Application Support/SnapGlass/Intelligence/Derived/v1/` (AES-256-GCM; derived metadata only: titles, passages, locators, coverage and sizes)
- On-device Intelligence key : `~/Library/Application Support/SnapGlass/Security/derived-v1.key` (`0600`)
- Lift card and temporary group : memory only; cleared on close or expiry
- Screen / audio recordings: the folder you choose in Settings (**unencrypted**)
- Crash logs: `~/Library/Logs/SnapGlass/`

Only the sources marked above are encrypted (history `History/v2` images / entries, color history, and derived records). Thumbnails, recording products, recovery media, the plaintext cache used for shelf drags, and preferences are not encrypted. See the [Privacy Statement](Docs/PRIVACY.md) for details.

</details>

<details>
<summary><strong>Where is the Intelligence page, and why is it missing from the release?</strong></summary>

On-device Intelligence is part of this public core: **Settings → Intelligence / 智能截图增强**, with every enhancement off by default. Quick Actions, when enabled, shows only locally recognized options at capture time and shows nothing when nothing matches; appearance similarity remains an unavailable experiment. Even in a source build you must turn each choice on yourself; read "In development: on-device Intelligence" and the [Privacy Statement](Docs/PRIVACY.md) first.

Cloud text / image requests and the subscription UI are unavailable in this public core build: there is no service address, account, or purchase flow, and Purchase / Restore are disabled. Do not pay for these entries, and there is no plan to buy. Table automation is likewise locked/unavailable by default in this public build with no fake purchase or unlock flow; other local features are unaffected.

</details>

<details>
<summary><strong>Does it run on Intel Macs?</strong></summary>

Yes. Releases are Universal binaries (arm64 + x86_64) and require macOS 13.0 or later. macOS 26 and later automatically use Liquid Glass; older versions fall back gracefully.

</details>

<details>
<summary><strong>Which languages are supported?</strong></summary>

Simplified Chinese, English, Japanese, and Korean. The UI follows the system language.

</details>

<details>
<summary><strong>How do I uninstall it completely?</strong></summary>

1. Quit NewShot and move the app to the Trash.
2. To remove local data, delete `~/Library/Application Support/SnapGlass/`, `~/Library/Preferences/com.snapglass.app.plist`, and `~/Library/Logs/SnapGlass/`.
3. Screen and audio recordings live in the folder you chose; delete them separately.
4. Remove NewShot from **System Settings → Privacy & Security → Screen Recording / Microphone** if you no longer use it; if you used the public core build's on-device speech, remove it under **Speech Recognition** too.

</details>

<details>
<summary><strong>How do automatic updates work?</strong></summary>

NewShot uses Sparkle 2 to read `appcast.xml`; both the feed and the update package are verified with EdDSA signatures. Manual checks are allowed by default; automatic checking and automatic installation must be enabled explicitly. Installation is postponed while annotations are unsaved or a recording is running.

</details>

<details>
<summary><strong>Why is there no audio in my screen recording?</strong></summary>

Check that the recording source is a display, window, or region and that system audio is enabled; system audio needs Screen Recording permission. If system audio fails to start, NewShot keeps recording video and tells you after saving that the video was saved without system audio, rather than discarding the whole recording.

</details>

<details>
<summary><strong>How is this different from the system screenshot tool?</strong></summary>

If you only need a capture that lands on the clipboard, the system tool is enough. Use NewShot when you want the **shelf workflow, scrolling capture, OCR with next-step actions, share appearance, or screen/audio recording**. They coexist without shortcut conflicts.

</details>

---

## Requirements

- macOS 13.0+
- Universal binary (Apple Silicon / Intel)
- Screen Recording permission for capture, scrolling capture, screen recording, and system audio
- The public core's on-device speech (unreleased) also needs Speech Recognition permission and on-device resources for that language
- Building requires Xcode 16+ and Swift 6.0

---

## Build from source

<details>
<summary>Expand: local build, tests, and project layout</summary>

```bash
# Build tools
brew install xcodegen swiftlint

# Generate the Xcode project
xcodegen generate

# Release build signed with the fixed certificate
./scripts/build.sh --version 1.9.1 --sign

# Local debug build (ad-hoc, no auto-update)
./scripts/build.sh --no-sign

# Experimental local package: a unique directory every time, never overwritten
./scripts/build.sh --experimental

# Reveal the product in Finder (output goes to release/vX.Y.Z/)
./scripts/build.sh --open

# Run the full test suite
./scripts/test.sh
```

Products are archived under `release/vX.Y.Z/`; there is no `output/` directory. See [`Docs/RELEASE.md`](Docs/RELEASE.md).

```
SnapGlass/
├── App/SnapGlass/           # macOS GUI app
├── Packages/                # Core modules (SPM)
│   ├── SharedKit/            # Preferences, image encoding, crypto, logging
│   ├── CaptureCore/          # Capture, screen and audio recording
│   ├── OCRCore/              # OCR (Vision + Tesseract fallback)
│   ├── BarcodeCore/          # Barcode recognition
│   ├── AnnotationCore/       # Annotation tools
│   ├── ScrollCore/           # Scrolling capture stitching
│   ├── HistoryCore/          # Encrypted local history
│   └── AutomationCore/       # Automation source, not in the product build
├── Docs/                     # Documentation
├── scripts/                  # Build and test scripts
└── release/                  # Release archives
```

</details>

---

## Documentation

| Document | Contents |
|----------|----------|
| [Architecture](Docs/ARCHITECTURE.md) | Protocol layers and module design |
| [Privacy](Docs/PRIVACY.md) | Data handling and privacy |
| [Security](Docs/SECURITY.md) | Security boundaries and vulnerability reporting |
| [Contributing](Docs/CONTRIBUTING.md) | Code style and pull requests |
| [Release](Docs/RELEASE.md) | Build and release process |
| [Testing](Docs/TESTING.md) | Test layers, offscreen canvas rendering, agent scenarios |
| [CI](Docs/CI.md) | GitHub Actions workflows |
| [Changelog](CHANGELOG.md) | Version history |

---

## Contributing

Contributions are welcome. Please read the [Contributing Guide](Docs/CONTRIBUTING.md) first.

- **Pull requests**: follow [Conventional Commits](https://www.conventionalcommits.org/)
- **Bug reports**: use [GitHub Issues](https://github.com/blackkcold/newshot/issues)
- **Security issues**: report privately through GitHub Issues, not in public

---

## License

[MITNC-1.0](LICENSE) © SnapGlass Contributors

Project-owned material that the maintainers may relicense is under `LicenseRef-MITNC-1.0`, an MIT-style source-available license with an Anthropic exclusion (not an OSI-approved open-source license). Eligible licensees may use, modify and redistribute it, including commercially; distributions keep `LICENSE` and [NOTICE](NOTICE). Third-party components keep their own licenses; see [TRADEMARK.md](TRADEMARK.md) for the project name and icon.

Versions up to v1.11.0 were published under MIT; later copies already published under Apache-2.0 retain those grants. Neither prior grant is revoked by this migration. First-time contributors agree to the [CLA](Docs/CLA.md), and every commit needs a `Signed-off-by` line.
