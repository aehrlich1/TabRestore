<p align="center">
  <img src="icon.png" width="112" height="112" alt="TabRestore app icon">
</p>

# TabRestore

Bring back a minimized window with **⌘ Tab**, using the built-in macOS app switcher.

Minimize the last window of an app with **⌘ M**. Hold **⌘**, tap **Tab** until the app is highlighted, then release **⌘**. TabRestore asks the app to bring a window back, even if it stayed active after you minimized it. If the app already has a visible window, TabRestore leaves it alone.

## Install

TabRestore targets **macOS 13 or later**. The prebuilt app is for Apple silicon. It uses an ad hoc signature and has no Apple notarization. If macOS blocks the download, leave its security settings in place and build from source.

### Build from source

You need Apple’s Command Line Tools for Xcode. If needed, install them with `xcode-select --install` and wait for installation to finish.

```sh
git clone https://github.com/aehrlich1/TabRestore.git
cd TabRestore
sh build.sh
open build/TabRestore.app
```

The script compiles for the local Mac, signs the app locally, verifies its signature and runs 13 checks for shortcut handling and window selection. It has no third-party dependencies. To keep the app, quit it, move `build/TabRestore.app` to Applications and open it there.

### Download the app

[GitHub releases](https://github.com/aehrlich1/TabRestore/releases) include the Apple silicon build. Unzip the app, move it to Applications and open it. If you have an older copy running, quit it first.

## Use the menu bar

Look for the window with a return arrow. Click **Enabled** to pause or resume. To uninstall, choose **Quit Tab Restore** and move the app to the Trash. It does not add a login item.

If a window stays minimized, check the two counters in the menu.

| Counter | What it tells you |
| --- | --- |
| Command-Tab releases | The shortcut was detected. If the count stays unchanged, try holding the keys together a little longer. |
| Reopen requests this session | TabRestore asked the selected app to reopen. The app decides which window comes back. |

## How it works

TabRestore checks the Command modifier roughly every 25 milliseconds. While Command is held, it checks Tab and Escape. After a completed shortcut, it waits about 0.22 seconds for the switcher to settle and checks the frontmost app. It also responds to app activations as a fallback.

It uses window metadata to look for an offscreen window when the app has no visible normal-sized windows. It sends a standard macOS reopen request. This can also happen when you switch apps another way. A window on another Space can look minimized, and some apps open a new window or ignore the request.

The app does not intercept shortcuts, store keystrokes, capture screen images or make network requests. It does not request Accessibility or Screen Recording access.

## License

[MIT](LICENSE)
