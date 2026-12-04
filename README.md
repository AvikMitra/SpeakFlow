# SpeakFlow

An iOS app that reads documents aloud, with the current word highlighted as it is spoken.

PDF, EPUB, DOCX and plain-text files are imported into a library. Text is extracted on the device, and playback uses the built-in iOS voices, including the enhanced and premium voices where they are installed.

## Features

- Import of PDF, EPUB, DOCX and TXT files into a library of documents
- Word-by-word highlighting during playback
- Speed control from 0.5× to 3×
- Background playback, with controls on the lock screen and on AirPods
- Bookmarks with notes, and the reading position saved for each document
- Sleep timer
- Home-screen widget in 2 sizes, showing the current document, the progress and the minutes left

An experimental engine for the Kokoro-82M neural voice is included in `SpeakFlow/Services/KokoroEngine.swift`. It runs the model through ONNX Runtime, converting text to phonemes and then to audio on the device.

## Building

Xcode is required. The iOS deployment target is set in the Xcode project.

1. Open `SpeakFlow.xcodeproj` in Xcode.
2. Select your own team under Signing & Capabilities for the `SpeakFlow` and `SpeakFlowWidget` targets.
3. Connect an iPhone and run the `SpeakFlow` scheme.

A free Apple account is enough to install the app on your own device. [SETUP_GUIDE.md](SETUP_GUIDE.md) covers each step in detail.

## Structure

```
SpeakFlow/
  Models/        document library and reading documents
  Services/      document parsing, audio playback, speech, sleep timer, themes
  Views/         library, reader, settings and sheets
  Utilities/     colours and data shared with the widget
SpeakFlowWidget/ home-screen widget
```
