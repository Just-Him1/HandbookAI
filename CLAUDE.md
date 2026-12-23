# HandbookAI

A native macOS app (Swift, Swift Package Manager, no Xcode project). It answers questions about PDF handbooks by running Claude Code in the background.

## Install it

When someone asks you to install this app, follow these steps in order. Stop and explain if one fails.

1. **Check macOS.** It must be 14 or later.
   ```bash
   sw_vers -productVersion
   ```
2. **Check Apple's Command Line Tools.**
   ```bash
   xcode-select -p && swift --version
   ```
   If they're missing, run `xcode-select --install`. It opens a window that the user has to click through, so wait until they say it's finished. The full Xcode isn't needed.
3. **Get the code**, unless you're already in a copy of this repo.
   ```bash
   git clone https://github.com/Just-Him1/HandbookAI.git
   cd HandbookAI
   ```
4. **Check for an existing copy.** If `/Applications/HandbookAI.app` exists, ask the user before replacing it, and have them quit HandbookAI from its menu bar icon. Their library and chats are stored elsewhere and aren't affected.
5. **Build and install.** This takes about a minute the first time.
   ```bash
   ./build.sh /Applications/HandbookAI.app
   ```
   If `/Applications` isn't writable, use `~/Applications/HandbookAI.app` instead. Don't use `sudo`.
6. **Check the result.**
   ```bash
   codesign --verify /Applications/HandbookAI.app && echo OK
   ```
7. **Check Claude Code.** The app needs version 2.1.248 or later, signed in with a paid Claude plan.
   ```bash
   claude --version
   claude auth status
   ```
   The app looks in `~/.local/bin`, `/opt/homebrew/bin`, `/usr/local/bin` and the Claude desktop app's own copy. So if `claude` isn't found, check for the desktop app's copy before calling it missing, and use its full path for the commands above:
   ```bash
   ls -d ~/Library/Application\ Support/Claude/claude-code/*/*/claude.app/Contents/MacOS/claude
   ```
   If there's no copy at all, point the user to https://code.claude.com/docs/en/setup. If it's signed out, ask them to run `auth login` with that same copy themselves.
8. **Open it.**
   ```bash
   open /Applications/HandbookAI.app
   ```

Then tell the user to add a PDF handbook and ask a question. ⌥Space opens the question panel from any app; if another app already uses that shortcut, they can change it in Settings (⌘,). macOS asks for microphone and speech recognition access the first time they use voice, and they should answer those prompts themselves.

An app built this way opens normally, without the warning that the downloaded version shows.

## Work on it

- `./build.sh` builds `HandbookAI.app` in this folder. `./test.sh` runs the offline checks; the last one needs Claude Code signed in.
- `./test.sh file.pdf "question"` asks the real Claude, which uses the user's plan.
- `./release.sh` builds for Apple Silicon and Intel and writes `dist/HandbookAI.zip`. The version number is in `build.sh`.
- `Sources/HandbookCore` has no UI. `Sources/HandbookAI` is the app. `Sources/handbook-check` holds the checks.
- Keep Claude Code locked down: only Read and Grep, only the handbook text folders, and no API key.
- Don't add third-party packages without asking.
- Never commit PDFs, handbook text, chats or personal paths.
