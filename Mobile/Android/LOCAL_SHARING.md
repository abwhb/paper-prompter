# Send to Mac

Someplace on Android 12 or later can send text to Paper Prompter 2.2 on macOS 14 or later. This is a local preview. You need both apps and a Wi-Fi network that lets devices talk to each other. The Mac can use Ethernet on the same LAN.

## Install the local preview

The companion APK is a local Android debug build with Whisper Base included for offline voice notes. It supports 64-bit ARM phones and x86_64 emulators. If Android reports a signing conflict, keep your existing installation and export your notebook before making any changes. An APK download code, if provided, is different from the private Mac pairing code.

## Pair once

1. On the Mac, open **Phone inbox** in Paper Prompter or press **⌘I**. Click **Enable receiving**. Allow local network access and incoming connections if macOS asks.
2. On Android, open **Someplace → Pair Mac → Scan code**. Allow camera access to scan the QR shown on your Mac. Keep the code private. Anyone who scans it can send to this inbox.
3. Click **Hide code** or **Done** on the Mac. The inbox icon appears in the Mac menu bar. Leave Paper Prompter running. When idle with receiving enabled, closing the window leaves the receiver available. Quitting the app stops it.

## Try one link and one thought

On Android, use **Share → Someplace** from a browser or social app. Add a note such as “Compare these two openings” or tap **Record**. Wait for the transcript, then tap **Send to Mac**. You can also use **+ New idea** to send a note without a URL. Only the title, source link, note and script are sent. Videos, audio, other ideas and the shot list stay on the phone.

Wait for the phone to confirm that the Mac saved your idea. In **Phone inbox**, choose the item and review its text.

- **Copy for ChatGPT** copies the visible fields together. Paste with **⌘V** in your chosen conversation. Sending to a chat is a separate action. A private social link may still require a login.
- **Copy link** copies just the URL.
- **Use in prompter** opens a copy of the script, or the note if the script is empty. It backs up the previous draft first. Receiving alone never changes your open script.

These are independent copies. Editing or deleting a note on one device does not update the other.

## If delivery waits

- Check the Mac is awake, the app is running and **Phone inbox** shows receiving is on. Avoid guest Wi-Fi or access point isolation. The apps use a directly connected private IPv4 network and TCP port 48571. Service discovery uses Bonjour. There is no internet relay.
- Android keeps unsent items on the phone. It tries again in the background when Android allows it and on reopening the app. For an immediate retry tap **Mac · queued → Retry**. You can resume after a phone restart by opening Someplace.
- If the network changed, open **Phone inbox → Pair phone → Refresh network**. Select the Mac’s Wi-Fi address if there are multiple options. On the phone use **Mac settings → Change local address**, or scan the same Mac’s code again. Retry the queue.
- Each delivery is limited to 1 MiB including framing overhead inside the encrypted payload, with a 512 KiB limit each on note and script, 8 KiB for the URL and 2 KiB for the title. The phone queues up to 100 items. The Mac limits the saved inbox to 64 MiB. Remove older ideas if it fills.
- To disconnect, use the **…** menu in the Mac inbox and revoke the pairing. This invalidates the old code for every phone. **Forget Mac** on Android clears any pending sends and the local pairing. It preserves the original notebook.

## Privacy

The pairing code carries a random secret. The Android app stores that key in Android Keystore. The Mac stores it in an owner-only file under `~/Library/Application Support/Paper Prompter/Phone Inbox`. The Android queue and network messages use AES-GCM. The Mac stores received text locally in your user account, like your other drafts. A retry carries the same ID. The receiver acknowledges only saved items or known IDs, including items you have since removed. Removing an idea leaves an empty file named with its ID to prevent late retries from restoring it.

The apps do not automatically open links, read your clipboard, contact ChatGPT or send your notebook to a server. Review any private details before pasting them into a chat. Copy for ChatGPT requests a Mac-only pasteboard. Your OS backup and local clipboard history settings still apply.

## Build and test

Follow the [Android build and test instructions](README.md#build). The Robolectric tests substitute hardware key storage and the LAN. The end-to-end editor test checks that a shared post and an appended transcript travel together, and only after the user chooses Send. The native voice test uses the bundled model separately.

In a Paper Prompter checkout with the receiver and integration tests, use `make test` and `make test-phone` to exercise the real Mac receiver with an isolated inbox, synthetic pairing code, Java sender, loopback TCP and a temporary pasteboard. Check camera scanning, local network access, sleep and wake, a changed address and Android job scheduling on physical devices before a public release.
