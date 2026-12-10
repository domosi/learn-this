# Learn this

Select a word or phrase anywhere, hit "Learn this", and it lands in your collection with its
sentence and source. A few seconds later it has a translation and an explanation; a few minutes
later examples, a short conversation, word partners and recordings you can listen to.

There is no shared server. **You run your own small backend on Firebase**, so your words stay
yours. It normally costs nothing or a few cents a month.

## Get started

### 1. Make your backend (about 20 minutes, once)

You need a Google account, a card for Firebase's Blaze plan, and a
[Gemini API key](https://aistudio.google.com/apikey).

```bash
git clone https://github.com/domosi/learn-this.git
```

```bash
learn-this/firebase/setup.sh
```

The script asks a few questions, opens the three pages where you have to click yourself, and ends
by showing your **server address** and **token**. Prefer to be guided by an AI assistant, or on
Windows? Use the prompt in **[SETUP-WITH-AI.md](SETUP-WITH-AI.md)**. By hand: [FIREBASE.md](FIREBASE.md).

### 2. Install the apps

Downloads are on the **[Releases page](https://github.com/domosi/learn-this/releases/latest)**.
Type the server address and the token into each app's settings.

| Device | Get it | Notes |
|---|---|---|
| Mac | `Learn-this-VERSION.dmg` | Drag to Applications. macOS 14 or later, Apple silicon and Intel. |
| Windows | `Learn-this-Setup-VERSION.exe` | Not code-signed: on the SmartScreen notice choose **More info › Run anyway**. |
| Linux | `learn-this_VERSION_all.deb`, or the `.tar.gz` and `./install.sh` | Bind a keyboard shortcut to `learn-this selection` (the `.tar.gz` installer does it on GNOME). |
| Android | Google Play, or `Learn-this-VERSION.apk` | Address: `https://PROJECT.web.app/ingest`. |
| iPhone, iPad | Build it yourself with Xcode, see [below](#iphone-and-ipad-app-ios) | Apple allows no plain download for iOS apps. |
| Chrome, Edge, Brave, Arc | `Learn-this-chrome-extension-VERSION.zip` | Unzip, then `chrome://extensions` › Developer mode › **Load unpacked**. |
| Any browser | `https://PROJECT.web.app` | The word list; nothing to install. |

Publishing a new version: [RELEASING.md](RELEASING.md). License: [MIT](LICENSE).

---

# Everything in detail

Every hook sends to one address (see [API.md](API.md)). **The server side runs on Firebase:**
Firestore, Storage, Cloud Functions and Hosting, in `firebase/` ([FIREBASE.md](FIREBASE.md)).
The Mac app, the iOS app and the web panel read Firestore live; nothing polls.

| Hook | Where it appears | Folder |
|------|------------------|--------|
| Mac Quick Actions | Right-click → Services in native Mac apps; global hotkey ⌃⌥⌘L in **every** app | `mac-quick-action/` |
| Apple Shortcut | iPad/iPhone Share Sheet, Shortcuts app on Mac | `shortcut/` |
| Browser extension | Chrome / Chromium right-click menu, `Alt+Shift+L` | `browser-extension/` |
| Android app | Play button that walks through the words with their recordings, word list with search, plus capture: text-selection toolbar ("Learn this"), Share sheet, Quick Settings tile to type a word | `android/` |
| iPhone/iPad app | Share-sheet button, a "Learn this" button next to selected text in Safari, "Add a word" for the Action button / Back Tap | `ios/` |
| Mac panel app | Floating side panel + two menu bar icons: the book shows/hides the panel (right-click: menu), the one beside it adds the text selected in any app (needs the Accessibility permission) | `mac-app/` |
| Windows tray | Two tray icons (panel, add selected text) and Ctrl+Alt+L | `windows/` |
| Linux tool | Keyboard shortcut that adds the selection, tray menu, type-a-word box | `linux/` |
| Web panel | The word list in any browser: `https://PROJECT.web.app` | `firebase/public/` |
| Firebase backend | Stores captures, translates them with Gemini, makes the recordings | `firebase/` |

Every hook and app has two settings, **server URL** (the Firebase site,
`https://PROJECT.web.app`) and **token**.

## Install from source on a Mac

Besides the panel app from the Releases page, a Mac can have the two Quick Actions
(right-click › Services, and the ⌃⌥⌘L hotkey) and the Shortcut. This installs all of them and
builds the panel app from source (needs the Command Line Tools: `xcode-select --install`):

```bash
./install.sh --url https://PROJECT.web.app --token TOKEN
```

A second Mac signed in to the same iCloud needs no arguments, because the address and token
are shared (below):

```bash
./install.sh
```

Re-running `install.sh` is safe; it rebuilds and keeps existing settings.

## One server address for every device

The server address and token live in one file in iCloud Drive:
**iCloud Drive › Shortcuts › learn-this.json**

```json
{ "server": "https://PROJECT.web.app", "token": "..." }
```

The Mac panel app, the Mac Quick Actions and the "Learn this" Shortcut on Mac,
iPad and iPhone read it every time they run, so changing it moves all of them.
Change it with `set-server.sh`:

```bash
./set-server.sh                                  # show the current setting
./set-server.sh https://PROJECT.web.app TOKEN    # the Firebase site
```

Android and the Chrome extension keep their own setting. `set-server.sh`
prints the exact URL to type into each.

---

## Mac panel app

`mac-app/` is a small native app (Swift, built with the Command Line Tools,
no Xcode needed): a floating panel docked at the right edge of the screen,
visible on every Space, plus a menu bar icon. Its list is live: it comes from
Firestore through a hidden page of the Firebase site (`Sources/Bridge.swift`),
so a word captured anywhere appears without a refresh.

```bash
mac-app/build.sh --install     # builds and puts "Learn this.app" in ~/Applications
```

- New words appear within a few seconds, highlighted until you click them.
- **Add a word** by hand in the field at the top (`word | sentence` also stores the sentence).
- Each card: word, translation, part of speech, short explanation.
  Click to expand the deep section: meaning, explained examples, the
  conversation, word partners, similar words, common mistakes.
- **Audio:** the speaker button says the word; each section has its own play
  button, and **Play all** reads the whole card. Voices come from the server.
  A filled speaker means the recording is ready; an outlined one is not made
  yet, and pressing it records it on the spot in a few seconds. Without the
  server the Mac voice says the word.
- While the deep section waits, the card shows when it is scheduled, with
  **Make it now** to move it to the front.
- Card buttons: regenerate (redo translation and deep section), delete (with
  five seconds to undo).
- **Full screen:** the expand button, ⌃⌘F or the menu bar menu; Esc returns
  to the side panel.
- Right-click a card: copy, open source page, regenerate, delete.
- Menu bar icon: show/hide, full screen, refresh, read latest aloud, Settings, Quit.
- Settings: server URL, token, refresh interval, open at login.
  Server and token come from the shared `learn-this.json` (see above); the refresh interval stays in `~/Library/Application Support/LearnThis/config.json`.

## Mac Quick Actions (Automator)

Two Automator services, generated and installed into `~/Library/Services`:

```bash
python3 mac-quick-action/build_quick_actions.py --install
```

They read the server and token from `learn-this.json` on every run. The
address given at build time is only a fallback for when that file is missing.

- **Learn this** receives the selected text. It appears under right-click →
  **Services → Learn this** in apps with native text views: Safari, Mail,
  Books, Preview, Notes, TextEdit, Chrome.
- **Learn this (clipboard)** takes no input and reads the clipboard, so it
  works from any app, including Electron apps such as Antigravity, VS Code,
  Slack, which draw their own right-click menus without a Services entry.
  Workflow: select the text, **⌘C**, then **⌃⌥⌘L**. The hotkey is registered
  by the build script; change it in System Settings → Keyboard → Keyboard
  Shortcuts → Services → General.

Both record the frontmost app name as `source_app` and show a
"Saved for learning" notification. The first run may ask to allow
automation of System Events; allow it.

Test without clicking:

```bash
echo -n "ephemeral" | automator -i - "$HOME/Library/Services/Learn this.workflow"
```

## iPad Shortcut (also runs on the Mac)

Build:

```bash
python3 shortcut/build_shortcut.py
```

Nothing is baked in: the shortcut reads `learn-this.json` from its own iCloud
folder each time, then posts to `<server>/ingest`.

Install: double-click `shortcut/Learn this.shortcut` → **Add Shortcut**
(choose **Replace** if an older copy exists).
It syncs to your iPad and iPhone through iCloud automatically.

What it does: takes the selected text (or the clipboard when run with no
input), POSTs it with the device model, shows a "Saved for learning"
notification.

Where it shows up:

- **iPad / iPhone:** select text → **Share** → **Learn this**. If missing,
  open the shortcut's details panel → **Show in Share Sheet**.
- **Mac:** run it from the Shortcuts app or Siri; it then uses the clipboard.
  For the right-click menu on the Mac use the Automator Quick Actions above,
  which register reliably (the imported Shortcut did not register as a
  Service on this Mac).

### Learn clipboard (triple tap, Control Center, Action button)

The same build also writes `shortcut/Learn clipboard.shortcut`. It takes no
input: it sends whatever is on the clipboard, and asks you to type the word
when the clipboard is empty. Install it the same way (double-click →
**Add Shortcut**), then on the iPhone:

- **Triple tap:** Settings → Accessibility → Touch → Back Tap → Triple Tap →
  **Learn clipboard**.
- **Control Center:** edit Control Center → add a **Shortcut** control →
  **Learn clipboard** (this also works on the iPad, which has no Back Tap).
- First run: answer **Always Allow** when it asks about the clipboard.

iOS does not let a shortcut started this way see what is selected in another
app, so the word has to be copied first. For selection without copying use
**Share** → **Learn this**.

To change the URL or token later: `./set-server.sh ...`. No re-import needed.

Test from the terminal:

```bash
echo -n "ubiquitous" > /tmp/w.txt && shortcuts run "Learn this" --input-path /tmp/w.txt
```

## Browser extension (Chrome, Edge, Brave, Arc)

1. Open `chrome://extensions`, enable **Developer mode**.
2. **Load unpacked** → choose the `browser-extension/` folder.
3. Click the extension's toolbar icon (or right-click → Options), enter the
   API URL and token, **Save**, then **Send test**.
4. On any page: select a word → right-click → **Learn this: "word"**.
   Or press `Alt+Shift+L`.

It sends the selection, the sentence containing it, the surrounding
paragraph, the page URL and title. This is the richest capture, so prefer
it over the Shortcut when reading in the browser.

**Safari:** Safari runs the same code, but it has to be wrapped in a Mac app
with Xcode:

```bash
xcrun safari-web-extension-converter browser-extension/ --macos-only --project-location /tmp/LearnThisSafari
```

Then open the generated Xcode project, Run, and enable the extension in
Safari → Settings → Extensions. Needs Xcode installed.

## Android app

Open `android/` in Android Studio and Run, or from the terminal:

```bash
cd android && JAVA_HOME="$HOME/Applications/Android Studio.app/Contents/jbr/Contents/Home" ./gradlew assembleDebug
```

```bash
adb install -r android/app/build/outputs/apk/debug/app-debug.apk
```

Then open **Learn this** from the launcher, tap **Settings**, enter the API URL
(`https://PROJECT.web.app/ingest`) and the token, **Save**, **Send test**.

**Listening.** The main screen has one big play button. A press moves to the
next word, plays it and shows it large in English and Hungarian. While it
plays, the button is an oval of two halves: the orange left half pauses and
resumes, the red right half stops. (A recording resumes where it was held; a
text said by the phone's own voice starts again.) The menu under the button sets what a press does:

- **Play one word** or **Play all, one by one** (goes on by itself to the end
  of the list; the screen stays on meanwhile).
- **Word + Hungarian** or **Word + Hungarian + explanations** (also the
  recordings of the explanation, the examples, the dialogue and the notes, as
  far as they are made).

The English parts are the server's recordings. The Hungarian translation is
said by the phone's own Hungarian voice (Settings › System › Languages ›
Text-to-speech; without a Hungarian voice it is passed over).

While something plays, the sentence being said is shown under the word, with
the word of the moment highlighted. For the phone's own voice that is exact;
the recordings carry no word timings, so there the place is estimated from the
recording's length and the text (`Script.kt`), which follows the voice closely
but can run a word or two ahead or behind.

Three buttons act on the word shown: **Not needed** leaves it out of the
playlist from then on (press again to bring it back), **Again** repeats it,
**Delete** moves it to the archive, where it is removed for good after 30 days
and can be restored until then in the web panel or the Mac app.

The playlist runs in the order the words were collected, so new words join at
the end of the round in progress, and the app remembers where you are.
**List** shows every word (newest first) with a search box, how often and when
each was played; tap a word to play it and continue from there, tap it again
to stop, hold it for "not needed", its listening history and delete.

The list is live: like the Mac and iOS apps, the app runs the site's
`app.js` in a web view nobody sees (`Words.kt`), signed in with the same
token.
The last list and every recording already played are kept on the phone and
work offline; a word without a recording is said by the phone's own voice.
Position, play counts, times and "not needed" marks are kept on the phone only
(`files/progress.json`), not on the server.

To try it against the local Firebase emulators (`firebase/emulate.sh`) from an
Android emulator, forward the ports and use `http://127.0.0.1:5005/ingest`
with the token `test-token`:

```bash
for p in 5005 5001 8080 9099 9199; do adb reverse tcp:$p tcp:$p; done
```

Use it: select text in any app → the selection toolbar shows **Learn this**
(sometimes behind the **⋮** overflow). Also available as a Share target.
A toast confirms "Saved: …". The source app's package name is recorded.

The settings screen also accepts the values via adb, handy for emulators:

```bash
adb shell am start -n dev.domosi.learnthis/.SettingsActivity --es api_url http://127.0.0.1:5005/ingest --es token test-token
```

Simulate a capture without touching the screen:

```bash
adb shell am start -a android.intent.action.PROCESS_TEXT -t text/plain --es android.intent.extra.PROCESS_TEXT "meticulous" -n dev.domosi.learnthis/.ProcessTextActivity
```

Watch the app's log with `adb logcat -s LearnThis`.

Requires AGP 9.5 / Gradle 9.6 (wrapper downloads it), compileSdk 37, minSdk 26.

---

## Next steps (not in this folder yet)

1. Mobile review app / PWA with listen mode and spaced repetition.

## iPhone and iPad app (`ios/`)

Apple offers no plain download for iOS apps, so you build this one yourself. It takes a Mac
with Xcode (free from the App Store) and an Apple ID.

1. Xcode › Settings › Accounts: sign in with your Apple ID.
2. Tell the project who you are. With a paid developer membership, the team ID is at
   developer.apple.com/account › Membership details; with a free Apple ID, this shows it:

   ```bash
   ios/setup.sh --teams
   ```

   ```bash
   ios/setup.sh TEAM_ID
   ```

   It writes `ios/Config/Local.xcconfig` (your team and an app identifier of your own; git
   ignores it) and opens the project.
3. Plug in the iPhone or iPad, pick it at the top of the Xcode window, press Run (⌘R). The first
   time, the device asks you to turn on Developer Mode and to trust your certificate under
   Settings › General › VPN & Device Management.

With a free Apple ID the app stops opening after 7 days; press Run again to renew it. A paid
membership makes that a year.

Then in the app: type the server address and token under Settings, or use
**Import from iCloud Drive** › Shortcuts › `learn-this.json`.

- **Any app, no copying:** select text → Share → **Learn this**. In the share
  sheet, **Edit Actions** pins it to the top.
- **Safari:** Settings › Apps › Safari › Extensions › Learn this → on, allow
  on all websites. A **Learn this** button then appears under selected text;
  it also sends the sentence, page address and title.
- **A word that is not on screen:** the app's own field, or the **Add a word**
  action in Shortcuts (Action button, Back Tap, Control Center).

iOS never lets an app add an item to the selection menu of other apps, so
Share is the shortest route outside Safari.

## Android: a word that is not on screen

Add the **Learn this** tile to Quick Settings (the app's screen has an
**Add the tile** button). It opens a small box to type a word; a short copied
word or phrase is filled in already.

Android always lists its own actions (Copy, Share, Select all…) before those
of installed apps, and ignores an app's request to come first, so "Learn
this" cannot be moved into the first three. The steady two-tap route is
Share → Learn this: long-press **Learn this** in the share sheet and choose
**Pin**.

## Web panel (any computer)

Open `https://PROJECT.web.app` in a browser and enter the token once (that
browser then stays signed in). It lists your words, adds new ones, archives and
restores them, and plays the word. Windows and Linux use it as their panel.

## Windows (`windows/`)

Nothing to install: copy the `windows` folder to the PC and double-click
**Learn this.cmd**. The first start asks for the server address and token.

- **Ctrl+Alt+L** adds the text selected in the app in front.
- **Plus icon** in the tray does the same for the app you were just in;
  with nothing selected it opens a box to type a word.
- **L icon** opens the panel in a narrow window on the right.
- Right-click either icon: type a word, **Start with Windows**, settings, quit.

Windows may hide new tray icons under the **^** arrow; drag them onto the
taskbar to keep them visible. Change the hotkey with `"hotkey"` in
`%APPDATA%\LearnThis\config.json` (for example `"Alt+Shift+L"`), then
restart it. Reading the selection presses Ctrl+C for you and puts your
earlier clipboard text back.

## Linux (`linux/`)

```bash
./linux/install.sh
```

It installs the `learn-this` command, a menu entry and the tray icon, asks
for the server address and token, and on GNOME sets **Super+Shift+L** to add
the selected text (another one: `LEARN_THIS_SHORTCUT='<Ctrl><Alt>k' ./linux/install.sh`).
On other desktops, bind `learn-this selection` to a key in the keyboard settings.

Linux hands over highlighted text without copying, so nothing touches the
clipboard. That needs `wl-clipboard` on Wayland or `xclip` on X11; the
type-a-word box needs `zenity` (or `kdialog`). The tray icon has one menu
(add selected text, type a word, open panel); on GNOME it only shows with
the AppIndicator extension, so the keyboard shortcut is the main route.
