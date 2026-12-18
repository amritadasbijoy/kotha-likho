# Kotha Likho (কথা লিখো)

**Bangla voice typing for Mac.** Hold a key, speak in Bangla, release, and the text appears wherever your cursor is: Facebook, Google Docs, Word, chat apps, anywhere you can type.

*বাংলায় কথা বলুন, লেখা নিজে বসে যাবে। বাংলা ব্যবহারবিধি নিচে আছে।*

> **Status:** v0.2, a personal project in daily use by its author. It has been built and tested on one Mac (Apple Silicon, macOS 27). Expect rough edges.
>
> **License:** source is visible, but **not open source**. You need the author's written permission to use, copy or distribute it. See [License](#license).

## What it does

- **Hold to talk.** Hold the right Option key, speak, release. No window to switch to.
- **Bangla first.** The default language is Bangla (Bangladesh). English and auto-detect are available in Settings.
- **Works in any app.** The text is pasted at the cursor, so no per-app integration is needed.
- **Three ways to write:**
  - **Manual:** exactly what you said, with punctuation (।  ,  ?) added. No word is changed.
  - **Auto:** misheard words, spelling and rambling sentences are cleaned up, in the same language.
  - **Client English:** speak in Bangla, get clear professional English. Hold the right Command key.
- **Fix button.** In Manual mode a small "✨ ঠিক করো" button appears after the text is typed. One click replaces it with a cleaned-up version.
- **Live transcription.** Audio is streamed while you speak, so the text is ready within about a second of releasing the key.
- **Your own words.** A vocabulary list in Settings for names, brands and words that are often misheard.
- **History.** The last 20 dictations can be copied again from the menu.
- **Your own API key.** No subscription and no account with this app. You use your own Google Gemini key (the free tier works), or any OpenAI-compatible provider.

## How it works

```
hold key -> microphone -> Gemini live transcription -> (optional) Gemini text model -> paste at cursor
```

| Step | Default model | Notes |
|---|---|---|
| Speech to text (live) | `gemini-transcribe-live-1` | WebSocket streaming; falls back to the batch model if it fails |
| Speech to text (batch) | `gemini-transcribe-1` | Used when live mode is off |
| Punctuation, clean-up, English | `gemini-3.5-flash-lite` | Falls back to other lite models on errors |

Typical timing on the author's connection: text is ready about 0.3 to 1.4 seconds after the key is released; the punctuation or translation step adds about 3 seconds.

## Requirements

- macOS 13 or later (developed on macOS 27, Apple Silicon)
- Xcode or the Xcode Command Line Tools (for `swift build`)
- A Google Gemini API key from [Google AI Studio](https://aistudio.google.com/apikey)

## Build and install

```bash
git clone https://github.com/amritadasbijoy/kotha-likho.git
cd kotha-likho
./build.sh install
```

This builds the app, copies it to `/Applications/Kotha Likho.app` and starts it. If an Apple Development certificate is in your keychain the app is signed with it, so macOS keeps the permissions between rebuilds; otherwise it is ad-hoc signed.

## First-time setup

1. Click the flag icon in the menu bar and choose **Settings…**
2. Paste your Gemini API key and click **সেভ** (Save).
3. Allow **Microphone** and **Accessibility** when asked. Accessibility is what lets the app paste text into other apps. On recent macOS versions you add the app with **+** and then enable it from the **ⓘ** button.
4. Click **মাইক দিয়ে পরীক্ষা** (Test with microphone) and say something in Bangla.

## Using it

| To do this | Do this |
|---|---|
| Dictate in Bangla | Hold **right Option**, speak, release |
| Speak Bangla, get English | Hold **right Command**, speak, release |
| Long dictation without holding | Press **⌃⌥ Space** to start and again to stop (**⌃⌥ E** for English) |
| Switch Manual / Auto | Menu bar icon |
| Clean up what was just typed | Click **✨ ঠিক করো**, or menu bar icon → "শেষ লেখাটা ঠিক করো" |
| Get an earlier dictation back | Menu bar icon → হিস্ট্রি |
| Change hotkeys, models, vocabulary | Menu bar icon → Settings… |

The menu bar icon turns red while the microphone is on.

## Privacy

- **Your audio is sent to the speech provider you configure** (Google by default). On Google's free tier, Google may use submitted content to improve its products; the paid tier does not. Check Google's current terms.
- **The API key is stored only on your Mac**, in `~/Library/Application Support/Kotha/config.json`, readable only by your user. It is never part of this repository.
- **History and recordings stay on your Mac.** The last 20 dictations (text) and, if enabled, the last 20 recordings are kept in `~/Library/Application Support/Kotha/`. Recordings can be turned off or deleted in Settings.
- The app sends nothing anywhere else and has no analytics.
- The app never sends a message for you. It only types text; you press Send.

## Known limitations

- Password fields do not accept the pasted text (macOS blocks it).
- The Fix button removes the previous text with ⌘Z and pastes the new one. Apps that handle undo differently may behave differently; this has not been tested widely.
- The vocabulary list clearly helps the batch model. Its effect on the live model has not been confirmed.
- English words spoken inside Bangla are usually written in Bangla script (এপিআই, ফেসবুক).
- No iPhone version yet.
- Model names and API shapes are those available in December 2026 and may change.

## Project layout

| File | Purpose |
|---|---|
| `Sources/Kotha/main.swift` | Entry point and command-line test flags |
| `Sources/Kotha/App.swift` | Menu bar, hotkeys, hold-key handling, the dictation flow, Fix |
| `Sources/Kotha/API.swift` | Gemini and OpenAI-compatible calls; the prompts |
| `Sources/Kotha/Live.swift` | Live (WebSocket) transcription |
| `Sources/Kotha/Input.swift` | Microphone capture, global hotkeys, pasting |
| `Sources/Kotha/HUD.swift` | The small status bar at the bottom of the screen |
| `Sources/Kotha/Settings.swift` | Settings window (SwiftUI) |
| `Sources/Kotha/Store.swift` | History, recordings, start at login |
| `Sources/Kotha/Config.swift` | Settings storage and defaults, log |
| `scripts/make-icon.swift` | Generates the app icon |
| `build.sh` | Builds, signs and installs the app |

Command-line checks (they use the saved settings and never print the key):

```bash
K="/Applications/Kotha Likho.app/Contents/MacOS/Kotha"
"$K" --transcribe audio.wav     # batch model
"$K" --live audio.wav           # live model, streams the file in real time
"$K" --fix "text"               # clean-up prompt
"$K" --english "text"           # client English prompt
```

The log is at `~/Library/Logs/Kotha.log`.

---

## বাংলায় সংক্ষেপে

**Kotha Likho** হলো Mac-এর জন্য বাংলা ভয়েস টাইপিং অ্যাপ। একটা কি চেপে ধরে বাংলায় বলুন, ছাড়লে লেখা কার্সরের জায়গায় বসে যাবে।

**সেটআপ**

1. উপরের "Build and install" অংশের তিনটা কমান্ড চালান।
2. মেনু বারের পতাকা আইকন → **Settings…** → Gemini API কি পেস্ট করে **সেভ**।
3. মাইক্রোফোন আর Accessibility অনুমতি দিন।

**ব্যবহার**

| কাজ | কীভাবে |
|---|---|
| বাংলায় লেখা | ডান **Option** চেপে ধরে বলুন, ছাড়ুন |
| বাংলায় বলে ইংরেজিতে লেখা | ডান **Command** চেপে ধরে বলুন, ছাড়ুন |
| লম্বা কথা | **⌃⌥ Space** একবার চেপে শুরু, আবার চেপে শেষ |
| ম্যানুয়াল / অটো মোড | মেনু বারের আইকন |
| বসানো লেখা গুছিয়ে নেওয়া | **✨ ঠিক করো** বাটন |
| আগের লেখা ফিরে পাওয়া | মেনু বারের আইকন → হিস্ট্রি |

**গোপনীয়তা:** আপনার কথা Google-এর কাছে যায় (আপনার নিজের API কি দিয়ে)। কি, হিস্ট্রি আর রেকর্ডিং শুধু আপনার Mac-এ থাকে। অ্যাপ নিজে কোনো বার্তা পাঠায় না, শুধু লেখা বসায়।

---

## License

Copyright © 2026 Amrita Chandra Das. **All rights reserved.**

The source is published so it can be read and evaluated. It is **not** open source. You may not use, copy, modify or distribute this software, in whole or in part, without the author's prior written permission. See [LICENSE](LICENSE).

**Exception — third-party word list:** `iOS/Keyboard/bn_words.txt` (the Bangla word list used for typing suggestions) comes from [FrequencyWords](https://github.com/hermitdave/FrequencyWords) by Hermit Dave and stays under its own licence, [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/). See `iOS/Keyboard/WORDLIST-LICENSE.txt`.

To ask for permission, contact the author through [amrita.bd](https://amrita.bd) or [LinkedIn](https://www.linkedin.com/in/amritabijoy).

## Author

**Amrita Chandra Das** · [amrita.bd](https://amrita.bd) · [VideoCutStudio](https://videocutstudio.com) · [LinkedIn](https://www.linkedin.com/in/amritabijoy)
