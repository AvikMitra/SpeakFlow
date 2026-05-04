# SpeakFlow — Complete Setup Guide
## Get your Speechify-clone on your iPhone without paying for an Apple Developer account

---

## What You're Getting

| Feature | Status |
|---|---|
| PDF reading with text extraction | ✅ Full |
| EPUB parsing (novels, ebooks) | ✅ Full |
| DOCX (Word documents) | ✅ Full |
| Plain text files | ✅ Full |
| Word-by-word text highlighting | ✅ Full |
| Neural / Enhanced iOS voices | ✅ Full |
| Speed control (0.5× to 3×) | ✅ Full |
| Background playback (screen off) | ✅ Full |
| Lock screen / AirPod controls | ✅ Full |
| Bookmarks with notes | ✅ Full |
| Multi-document library | ✅ Full |
| Reading position memory | ✅ Full |
| Audio-only mode | ✅ Full |
| Skip forward/back by words | ✅ Full |

---

## What You Need

- A **Mac** (any Mac running macOS 13 Ventura or later)
- **Xcode 15** or later — free from the Mac App Store
- Your **iPhone** (iOS 16+) plugged in via USB

You do **NOT** need a paid Apple Developer account ($99/year) for personal use. Xcode lets you sideload to your own device for free.

---

## Step 1 — Install Xcode

1. Open the **App Store** on your Mac
2. Search **"Xcode"**
3. Download and install it (it's ~8 GB, give it time)
4. Open Xcode once to accept the license agreement and install components

---

## Step 2 — Create the Xcode Project

1. Open **Xcode**
2. Click **"Create a new Xcode project"**
3. Choose **iOS → App** → click Next
4. Fill in:
   - **Product Name:** `SpeakFlow`
   - **Team:** Your personal team (sign in with any Apple ID — no paid account needed)
   - **Organization Identifier:** `com.yourname` (make up anything, e.g. `com.john`)
   - **Bundle Identifier:** will auto-fill as `com.yourname.SpeakFlow`
   - **Interface:** SwiftUI
   - **Language:** Swift
5. Click **Next**, choose a save location, click **Create**

---

## Step 3 — Add the Source Files

Xcode created a default project with `ContentView.swift` and `SpeakFlowApp.swift`. You need to **replace and add files**:

### 3a. Add the ZIPFoundation package (for EPUB/DOCX)

1. In Xcode, go to **File → Add Package Dependencies…**
2. In the search bar, paste:
   ```
   https://github.com/weichsel/ZIPFoundation.git
   ```
3. Click **Add Package**
4. Make sure **ZIPFoundation** is added to your **SpeakFlow** target
5. Click **Add Package** again to confirm

### 3b. Replace files with the provided source

For each `.swift` file provided in this project, either:

**Option A (drag and drop):**
1. Open Finder, locate the SpeakFlow folder from this project
2. Select all `.swift` files
3. Drag them into the **Xcode project navigator** (left sidebar)
4. When prompted: check **"Copy items if needed"** and add to the **SpeakFlow target**

**Option B (copy-paste):**
1. Click on `ContentView.swift` in Xcode
2. Select all (⌘A) and delete
3. Paste the contents of `Views/ContentView.swift` from this project
4. Repeat for each file, creating new files in Xcode as needed:
   - Right-click the project folder → **New File → Swift File**

### 3c. File structure in Xcode

Create these **Groups** (folders) in Xcode by right-clicking → New Group:

```
SpeakFlow/
├── SpeakFlowApp.swift
├── Info.plist  ← replace the existing one
├── Models/
│   ├── ReadingDocument.swift
│   └── DocumentLibrary.swift
├── Views/
│   ├── ContentView.swift
│   ├── LibraryView.swift
│   ├── ReaderView.swift
│   └── SheetsView.swift
│   └── SettingsView.swift
├── Services/
│   ├── AudioPlayerService.swift
│   └── DocumentParserService.swift
└── Utilities/
    └── ColorExtensions.swift
```

### 3d. Replace Info.plist

1. In Xcode, click `Info.plist` in the navigator
2. Right-click → **Open As → Source Code**
3. Select all and paste the contents of the provided `Info.plist`

---

## Step 4 — Configure Signing

1. Click the **SpeakFlow** project (top of navigator, blue icon)
2. Click the **SpeakFlow target** → **Signing & Capabilities** tab
3. Under **Team**, select your Apple ID (add it if needed via Xcode → Settings → Accounts)
4. The Bundle Identifier should be unique — if you get an error, change it to something like `com.yourname.speakflow2024`

### Enable Background Audio capability:
1. Still in Signing & Capabilities
2. Click **"+ Capability"** button
3. Add **"Background Modes"**
4. Check **"Audio, AirPlay, and Picture in Picture"**

---

## Step 5 — Trust Your Mac on iPhone

1. **Plug your iPhone into your Mac** via USB
2. On your iPhone, tap **Trust** when asked "Trust This Computer?"
3. In Xcode, click the device selector (top of screen, looks like `iPhone 15`) and pick your phone

---

## Step 6 — Build & Install

1. Press **⌘R** or click the **▶ Play button** in Xcode
2. Xcode will build the app and install it on your phone (takes 1-2 minutes first time)
3. You may get: **"Unable to launch — developer not trusted"**

### Fix the trust issue (one time only):
1. On iPhone: **Settings → General → VPN & Device Management**
2. Under "Developer App", tap your Apple ID email
3. Tap **"Trust [your email]"**
4. Go back to Xcode and press ▶ again

The app will now open on your phone! 🎉

---

## Step 7 — Get Better Neural Voices

iOS ships with basic voices. To get high-quality neural voices (like Speechify uses):

1. On iPhone: **Settings → Accessibility → Spoken Content → Voices**
2. Tap **English**
3. Download voices marked **"Enhanced"** or **"Premium"** (Zoe Premium, Aaron Enhanced, etc.)
4. These will automatically appear in SpeakFlow's voice picker

---

## Step 8 — Add Documents to the App

### Option A — From the app:
1. Tap **Library → +** button
2. Browse Files and pick a PDF, EPUB, DOCX, or TXT

### Option B — From Files app / AirDrop:
1. In Files app, long-press a PDF/EPUB/DOCX
2. Tap **Share → SpeakFlow**
3. The document opens directly in the reader

### Option C — Via iTunes File Sharing:
1. Connect iPhone to Mac
2. Open **Finder → your iPhone → Files → SpeakFlow**
3. Drag PDFs/EPUBs directly into the SpeakFlow folder

---

## Free Sideloading Limitations

With a **free Apple ID** (no paid developer account):
- ✅ Works perfectly for personal use
- ✅ All features work including background audio
- ⚠️ App **expires after 7 days** — just rebuild in Xcode to renew (30 seconds)
- ⚠️ Can sideload up to 3 apps at once for free

**To avoid the 7-day limit:** Get AltStore (altstore.io) which automates re-signing in the background, or pay the $99/year Apple Developer fee once to get a 1-year signing period.

---

## Troubleshooting

| Problem | Fix |
|---|---|
| "Signing certificate expired" | Reconnect iPhone, press ▶ in Xcode |
| App crashes on import | Make sure the file isn't DRM-protected |
| EPUB shows garbled text | Some EPUBs use custom encodings — try a different EPUB |
| No sound through Bluetooth | Go to Settings → permit SpeakFlow microphone if prompted |
| Voice sounds robotic | Download Enhanced voices in Settings → Accessibility |
| Background audio stops | Check Settings → SpeakFlow → Background App Refresh is ON |

---

## Keeping It Updated

Any time you want to tweak the app (different accent color, larger text, etc.):
1. Edit the Swift files in Xcode
2. Press ▶ to rebuild and reinstall

The app is entirely yours — no subscriptions, no data sent anywhere, no ads.
