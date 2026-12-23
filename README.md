# HandbookAI

A native Mac app that answers questions about PDF handbooks and shows you the page each answer came from.

Add a handbook, ask something like "What's the dress code?", and click a page number in the answer. The PDF opens beside the chat at that page, usually with the passage highlighted.

## Features

- **Answers from your handbooks.** Claude is told to use only the documents you've ticked. You can ask follow-up questions, and stop or retry an answer.
- **Clickable page citations.** Each one opens the PDF at the cited page and highlights the closest matching passage.
- **Citation checking.** Quotes of five or more words are looked up in the handbook text, and a citation that points to the wrong page or book is corrected.
- **Several handbooks at once.** Citations are grouped by document.
- **Ask from anywhere.** ⌥Space opens a small question panel over any app. You can change the shortcut.
- **Voice.** Ask by microphone, or hold the shortcut and talk. Spoken questions get shorter answers, read aloud. Tested with a live microphone.
- **Saved chats.** Search, reopen or delete them.
- **Menu bar icon.** The app stays available when its window is closed, and can open at login.
- **Settings** for the Claude model, voice and shortcut.
- **Plain error messages** when you're offline, signed out or at your plan limit, or when a PDF is locked, damaged or a scan.

## How it works

1. **Import.** PDFKit extracts the text of each page and saves it on your Mac.
2. **Ask.** The app runs [Claude Code](https://claude.com/claude-code) in the background with your question. It uses your own Claude sign-in, so there's no API key.
3. **Look up.** Claude Code gets two read-only tools, Read and Grep, for the text of the handbooks you've ticked. It gets no shell commands, file edits or web access.
4. **Cite.** Claude marks each statement with a page, such as `[p. 14]`. The app checks quotes against the text, then turns the markers into links.

The app is written in Swift with no third-party packages.

| Part | Apple framework |
|---|---|
| Interface | SwiftUI, AppKit |
| PDF text, viewer and highlights | PDFKit |
| Voice input | Speech, AVFoundation, Core Audio |
| Reading aloud | AVFoundation |
| System-wide shortcut | Carbon |
| Open at login | ServiceManagement |

| Folder | What's in it |
|---|---|
| `Sources/HandbookCore` | Documents, citations, saved chats and the Claude Code connection |
| `Sources/HandbookAI` | The Mac app |
| `Sources/handbook-check` | Command-line checks |
| `tools` | The script that draws the app icon |

## Build it

You need:

- macOS 14 or later
- Apple's Command Line Tools (`xcode-select --install`); the full Xcode isn't needed
- Claude Code 2.1.248 or later, signed in with a Claude plan

```bash
git clone https://github.com/Just-Him1/HandbookAI.git
cd HandbookAI
./build.sh
open HandbookAI.app
```

Then add a PDF. No handbooks are included.

To run the checks:

```bash
./test.sh
```

The last check looks for a signed-in copy of Claude Code, so it fails without one. To ask Claude a real question from the command line, which uses your plan:

```bash
./test.sh handbook.pdf "What's the dress code?"
```

## Privacy

PDFs, extracted text and chats are stored on your Mac in `~/Library/Application Support/HandbookAI`. Claude Code also keeps its own record of each conversation; deleting a chat in the app removes that too. Your questions, and the handbook text Claude reads to answer them, are sent to Anthropic through Claude Code.

## Limits

- Paraphrased statements can't be checked automatically, so open the cited page when the answer matters.
- Scanned PDFs without selectable text aren't supported.

## Built with Claude Code

This is a personal project. I wrote the spec, made the product decisions and tried out the app. Claude Code wrote the code, working from that spec.

HandbookAI isn't affiliated with or endorsed by Anthropic.

## License

[MIT](LICENSE)
