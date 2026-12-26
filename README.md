# Zern

TrollStore iOS IPS crash-report viewer and live log stream tool.

## Supported

iOS 15.0+ (arm64) for TrollStore. Version 2.0.

## Features

- Browse system `.ips` crash reports from CrashReporter and DiagnosticReports.
- Auto-parse crash type: Panic, Jetsam, CPU-Kill, watchdog reset, application exception and more.
- Filters: file scope, time range, search keyword, pull down to reload.
- Detail view for a single report: time, process, crash type, raw text, copy and share.
- Live stream page: real-time system log (OSLog) reading, pause and resume, clear, item detail, filter panel.
- About page: author, version, minimum OS, GitHub entry, feedback panel.
- Built-in feedback panel: type, content, contact, attachments (photos and files), optional device information and latest IPS report, send to GitHub issue or email.
- 25 localizations, every language fully translated.

## Download

Go to [Releases](../../releases) to get Zern.ipa and install via TrollStore.

## Layout

```
main.m                  tab bar assembly and app delegate
ZernCommon.[hm]         shared helpers, Knowledge.plist lookup, formatting
ZernParser.[hm]         .ips parsing and crash type classification
ZernIconStore.[hm]      app icon cache for log rows
ZernLiveLogger.[hm]     OSLog live stream reader
ZernLiveVC.[hm]         live stream list page
ZernLogListVC.[hm]      IPS report list page
ZernDetailVC.[hm]       report detail page
ZernAboutVC.[hm]        about page
ZernFeedbackVC.[hm]     feedback form
ZernNotifier.[hm]       local notifications
BUILD-COMMAND.txt       single line build command
build.sh                build script
entitlements.plist      entitlements used by ldid
Info.plist              app bundle property list
```

The app bundle itself (binary, icons, `lproj` strings, `Knowledge.plist`) is produced during build and shipped inside the IPA.

## Strings

UI strings go through `NSLocalizedString` and live in `Payload/Zern.app/<lang>.lproj/Localizable.strings` inside the IPA.
Crash type explanations are data, not code: `Payload/Zern.app/Knowledge.plist` holds them per language,
`ZernKnow()` reads the current language and falls back to the `zh-Hans` block.
Adding a language means adding one `.lproj` folder plus one dictionary entry in `Knowledge.plist`.

## Build note

Run `./build.sh`, or use the single command in `BUILD-COMMAND.txt`.

`build.sh` sources `$HOME/.zern-toolchain/env.sh` (override with the `TOOLCHAIN` variable), which exports `CC`, `ZERN_SDK`, `ZERN_CHAIN` and `LD_LIBRARY_PATH`.

`ldid -Sentitlements.plist` is required: without the entitlements the app keeps the sandbox and cannot read the crash report directories.

## Author

Feng (GitHub: Feng117-dev)
