# Paper Prompter

**Read two openings. Keep the better one.** A native Mac teleprompter for people who write, perform and record their own videos. Bring a plain text script, choose your camera and microphone separately, and record clean audio or video without the words burned in.

[Get the Mac preview](https://github.com/abwhb/paper-prompter/releases/latest) · [Someplace on the App Store](https://apps.apple.com/app/id6851833848) · [Mobile source](Mobile/) · [Try Sticky Notes](https://github.com/abwhb/sticky-notes) · [Report a problem](https://github.com/abwhb/paper-prompter/issues)

![The Take panel alongside a centered reading stage with a highlighted phrase](docs/take.png)

## Bring an idea from your phone to your Mac

Paper Prompter 2.2.1 receives links, notes and scripts from builds of Someplace that include **Send to Mac**. Check for **Pair Mac** on your iPhone or Android phone before you start. Older versions can still export a script as a file.

1. Connect both devices to the same trusted local network. On the Mac, open **Phone inbox** (⌘I) and choose **Enable receiving**. Allow local network access if prompted.
2. In Someplace, choose **Pair Mac** (in **More** on iPhone) and scan the private code. On supported Macs, **AirDrop code to my iPhone** lets you choose your own phone and import the QR image in Someplace instead. Delete the image afterward. Anyone who has this code can send to your inbox.
3. Open a note or a saved link and tap **Send to Mac** (in **Share** on iPhone). Keep Paper Prompter running. Once the Mac saves the idea, open **Phone inbox** to review it.
4. **Copy for ChatGPT** copies the visible text to this Mac. Paste it into the conversation you choose. **Copy link** takes just the URL. **Use in prompter** opens the script or note and backs up your previous draft.

Receiving is off by default. Once enabled, it stays available from the menu bar when you close the idle window. Quit to stop receiving or use **Phone inbox → Receiver settings (…) → Turn off and revoke pairing** to invalidate the code for all phones. Your saved ideas stay on the Mac. Delete individual copies with the trash button.

Transfers are encrypted over your local network. Only the selected title, source URL, notes and script travel to the Mac. Video, audio and other ideas stay on the phone. The copies do not sync. Received text is stored in your user's Application Support folder alongside your drafts. Review private information before pasting into another app. The inbox never sends a message to ChatGPT on your behalf.

See the [mobile notebook](Mobile/), [Android setup and troubleshooting](Mobile/Android/LOCAL_SHARING.md) and [sample idea](Mobile/Examples/first-take.paper.json).

## Try it before turning on a camera

1. Open **Take**. Read the first hook, then click the second one. Select **Read every hook back to back** and **Hooks only** to compare them in one pass.
2. Open **Reading**. Narrow the column until your eyes move comfortably. Place the yellow arrow near your camera. Set the text size, face, line spacing and speed. **Mirror** flips the words for prompter glass.
3. Press **Play** to rehearse. The timer estimates reading time from words, longer numbers and beats. It does not listen to your voice. Pause or jump a line whenever you need to.
4. Open **Inputs**. Select **Video + voice** or **Voice only**, select your devices, then **Connect & test**. Check the displayed microphone name and meter while speaking. Choose the camera panel or a preview behind the words.
5. Press **Record**. With automatic scrolling on, the count-in happens inside the take for editing room. Press **Stop** to finish even if the text has already stopped. Play the saved take or reveal it in Finder. **Disconnect** releases the devices.

Video takes use QuickTime MOV. Voice-only takes use M4A. The default destination is `~/Movies/Paper Prompter`. Choose a different folder in **Inputs**. Recording goes to disk. Test a short take with your actual equipment before a long session.

You can switch cameras and microphones between takes. While connected, choosing a new input releases the old one and reconnects automatically. Changing between voice and video modes disconnects both inputs until you press **Connect & test**. If permission is pending, check the macOS prompt or use **Cancel connection**. During recording and saving the selectors stay locked. Wait for **Saved** before switching.

If the iPhone disconnects during a take, wait for the save message. Use **Play take** to check where the recording ended. If the iPhone disappears from the camera list, [plug it into the Mac, lock it and mount it again](https://support.apple.com/en-us/102546). In **Inputs**, check the camera and mic, click **Connect & test** and confirm the preview before recording again.

## Frame your shot

In **Inputs → Video + voice**, select your camera. Choose **Resolution** and **Frame rate** before connecting or between takes. Paper Prompter starts at 1080p and 30 fps when available and remembers your choices for each camera. For faster movement, try 60 fps in good light. Only cameras that offer a 4K feed show a 4K option. The status below the reader shows the active camera format.

- **Wider iPhone shot** — Select the iPhone, then **Connect & test → 0.5× & iPhone framing**. This clears the app’s digital crop and opens macOS camera controls. Turn off Center Stage and hover over the preview in the green Video menu. Drag the zoom control toward 0.5× where available. You can also pan by dragging the picture. [Apple’s manual framing guide](https://support.apple.com/en-us/105117) covers compatible devices.
- **Tighter shot** — Choose 1×, 1.5×, 2× or 3×, or fine-tune the slider. Digital zoom crops the centre of the feed macOS supplies. Both previews show the crop. At 2× on a 1920 × 1080 feed, the crop uses 960 × 540 source pixels, then scales back to the chosen frame size. For the sharpest result, try the camera controls first and leave digital zoom at 1×.
- **Saving** — At 1× the app saves one movie directly. Above 1× it records the full feed in an **Originals** subfolder and exports the framed take after you press Stop. Allow space for both. The original may include things outside your preview. Click **Original** to find it in Finder. If the export fails, the full take stays in Originals.

## Install from source

Requires macOS 14 or later, Xcode 16 or newer or equivalent Apple command line tools, and a Mac desktop session for UI tests. No package downloads or accounts are needed to build.

```sh
git clone https://github.com/abwhb/paper-prompter.git
cd paper-prompter
make test
make install
open -a "Paper Prompter"
```

The [universal ZIP](https://github.com/abwhb/paper-prompter/releases/latest/download/PaperPrompter-macOS.zip) is an **unnotarized, ad hoc signed preview** for Apple silicon and Intel. macOS may block downloaded builds. Build locally if you prefer. [Apple explains its checks](https://support.apple.com/en-us/102445). Compare the downloaded ZIP with the release’s SHA256SUMS using `shasum -a 256 -c SHA256SUMS` in the same directory.

## Write one script with alternatives

Plain text works as-is. **Open script** edits a local copy of a UTF-8 text or Markdown file up to 512 KB. The previous script goes into **File → Previous Drafts**. Use **Export** to save a separate copy.

```text
# HOOK: Confession
I recorded the same intro / **seven times.**
# HOOK: Question
Would you watch your own first five seconds?
# BLOCK: Try it
[smile] Record both openings.
[show: two takes side by side]
(optional) Play them to a friend.
# ENDING: Ask
Which one would you keep?
```

Use one heading per section. Pick one ending and include or skip blocks individually. A standalone slash marks a beat. Double asterisks highlight words. Bracketed delivery notes can be hidden. Lines starting with `[show:` stay in the editor.

![The local script editor and reading preview](docs/script.png)

| Key | While the reader has focus |
| --- | --- |
| Space | Play, pause or cancel the countdown |
| ← / → | Previous or next line |
| ↑ / ↓ | Change speed by 5 words per minute |
| R | Return to the beginning |
| F / Escape | Toggle focus view or exit it |
| Control Command F | Toggle macOS full screen |
| C | Go to inputs or start and stop a connected recording |

Click the reader or press Escape after typing. Drag or scroll to move manually. The recording continues while scrolling is paused.

## Updates and privacy

**Check for Updates** contacts the public GitHub Releases API only on request. It compares versions and opens the release page on your click. The optional phone inbox listens for paired devices on your local network while Paper Prompter is running. There is no background updater, analytics or automatic cloud upload. Quit the app before replacing it. For a source install, run the following in the checkout.

```sh
git pull --ff-only
make test && make install
```

The installer uses `~/Applications` or an existing copy in `/Applications`. It backs up the previous app in `build/previous`. Drafts stay under `~/Library/Application Support/Paper Prompter`. macOS may ask for permissions again after a local rebuild.

## Contribute

Try `make run` for development and `make release` for a universal preview. See [release and device checks](RELEASE.md). Please use a made-up script in issue reports and omit recordings and personal device names.

[MIT license](LICENSE)
