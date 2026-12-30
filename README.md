# MyLaunchpad

English | [简体中文](README.zh-CN.md)

A native macOS app launcher that brings back the classic full-screen icon grid, built with Swift.

> The app interface is currently in Simplified Chinese only.

https://github.com/user-attachments/assets/cf2dc942-dcbd-4117-8476-db094994ac82

![Full-screen icon grid](screenshots/home.jpg)

![Open folder](screenshots/folder.jpg)

![App search](screenshots/search.jpg)

## Features

- Full-screen icon grid over a blurred wallpaper
- Swipe, scroll or use the arrow keys to change pages
- Search in English, Chinese or Pinyin
- Drag to reorder icons, move them across pages and create folders
- Adjustable rows and columns
- Hide apps from the grid without deleting them
- Open from the Dock, a screen corner or a keyboard shortcut (default: Control + Option + L)
- Optional launch at login
- Layout is saved automatically on your Mac
- No account and no data collection

## Compatibility

| System | Status |
|---|---|
| macOS 15.8.3, Apple silicon | Tested |
| macOS 27 | Tested |
| macOS 26 | Not tested yet |
| Intel Mac | Build supported, not tested yet |

Requires macOS 15.0 or later.

## Build from source

Developed with Xcode 26.3. Install Xcode, download this project, open Terminal in the project folder and run:

    bash build.sh

The app is created at `build/MyLaunchpad.app`.

## Known limitations

- No notification badges
- No pinch gesture
- Apps cannot be uninstalled from the grid
- Layout export has not been fully tested

## License

[MIT](LICENSE)

This is an independent project. It is not affiliated with or endorsed by Apple Inc.
