# Internet Speed for macOS

A lightweight menu bar app that displays live download and upload traffic on your Mac. Click the readout for a rolling one-minute graph or to quit.

## Download

[Download InternetSpeed for macOS](downloads/InternetSpeed-macOS.zip). Unzip it and open `InternetSpeed.app`. The app has an ad-hoc signature and is not notarized. If macOS blocks the first launch, Control-click the app, choose **Open**, and confirm.

## Requirements

- macOS 13 or later
- Apple Command Line Tools or Xcode with the Swift compiler, `lipo`, and `codesign`

## Build and run

From the repository directory:

```sh
./scripts/build.sh
open build/InternetSpeed.app
```

The script builds a universal app for Apple silicon and Intel and signs it locally with an ad-hoc signature. The app appears in the menu bar. For a distributed release, use your own Apple Developer ID signing and notarization workflow.

## What the numbers mean

Rates are decimal bits per second (Kbps, Mbps, Gbps) based on traffic counters on active Ethernet/Wi-Fi and point-to-point interfaces. They show current traffic, not the maximum speed of your internet connection. The graph samples once per second.

## Project layout

- `Sources/InternetSpeed.swift` — menu bar UI and traffic monitor
- `Resources/Info.plist` — app bundle metadata
- `scripts/build.sh` — universal app build
