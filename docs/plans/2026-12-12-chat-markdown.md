# Leo Chat Markdown: implementation plan

Spec: `docs/specs/2026-12-12-chat-markdown.md`; the spec wins on any conflict. Branch `feat/chat-markdown`. Platform: **both**. LeoKit owns parsing, link policy, budget, caching and the plain-text stripper. Each app keeps only its own views.

## Decisions
- **Mac renderer: per-block SwiftUI**, not an NSTextView with `LeoMarkdownRenderer`. Reasons:
  - An NSTextView inside a LazyVStack row needs manual height measurement on every resize.
  - It brings the TextKit 26.2 hang risk.
  - `NSTextTable` cannot scroll sideways, and its code blocks wrap.
  - It bypasses `LeoMarkdownDocument`.
  - Cost: selection works within one block at a time.
- **Fast path:** a message that is paragraphs only, or over budget, keeps today's inline `LeoChatText` rendering of the raw source.
- **Soft breaks** become line breaks in chat, through a parser option. The attachment viewer is unchanged.
- **Budget:** `maxBlocks` / `maxTableCells` move into LeoKit as `LeoMarkdownDocument.budget` / `exceedsBudget`.
- **Width:** a bubble that contains code or a table takes the full bubble width. Text-only bubbles still hug their text.
- **Copy Message (orchestrator decision): dropped.** The spec wrongly assumed a message copy menu already exists. Neither app has one, and adding one is scope growth (to be proposed as a follow-up). Only the per-code-block Copy is built.

## Conventions
- Tests use Swift Testing. Every new file needs its own `import LeoKit`. Never write a SuiteTrait-only suite.
- **LeoKit:** `cd Packages/LeoKit && swift test --filter <Suite>`
- **Mac (run in background):**
  `cd macos && heavy env DEVELOPER_DIR=/Applications/Xcode-26.3.0.app/Contents/Developer xcodebuild test -project Ghostty.xcodeproj -scheme Ghostty -destination 'platform=macOS,arch=arm64' -derivedDataPath $SCRATCH/dd-mac -skipMacroValidation CODE_SIGNING_ALLOWED=NO -only-testing:GhosttyTests/<Suite>`
  Add `TEST_RUNNER_LEO_HOST_TESTS=1` for `.hostOnly` suites.
- **iOS:**
  1. Create one dedicated simulator: `UDID=$(xcrun simctl create leo-chat-md "iPhone 17 Pro" <runtime>)`. Check the runtime list first.
  2. Run: `cd ios && heavy env DEVELOPER_DIR=… xcodebuild test -project Leo.xcodeproj -scheme Leo -destination "id=$UDID" -derivedDataPath $SCRATCH/dd-ios CODE_SIGNING_ALLOWED=NO -only-testing:LeoTests/<Suite>`. Use `LeoUITests/<Suite>` for UI tests.
  3. After adding iOS files, run `xcodegen generate` and commit the project.
- **Commits:** one per step, with the platform call in the body.

## Steps
1. **LeoKit: fixture and parser options**
   - Add `Sources/LeoKit/Markdown/LeoChatMarkdownFixture.swift` with `LeoChatMarkdownFixture.allBlocks`. It contains:
     - H1–H4 headings
     - inline bold, italic, strikethrough, code and a link
     - a bare URL, a `javascript:` link, `![alt](https://…)`, inline and block HTML
     - nested bullets three deep, a numbered list starting at 3, and tasks
     - a fenced code block with a line over 200 characters, and an indented code block
     - a nested quote, a five-column aligned table, a rule, and soft newlines
   - Add `LeoMarkdownParser.Options` with `softBreaksAsLineBreaks` and `imagesAsLinks` (policy-checked), plus `LeoMarkdownDocument.parse(_:options:)`. The defaults keep today's behaviour.
   - Failing tests in `LeoMarkdownParserTests`:
     - soft break gives "\n" with the option and " " without it
     - image becomes a link only when the option is on, never for `javascript:`
     - the fixture yields every block case
     - raw HTML stays visible text
2. **LeoKit: chat content**
   - Add `Chat/LeoChatMarkdown.swift` with `LeoChatMarkdownContent { inline(AttributedString), blocks(LeoMarkdownDocument) }` and `content(_:)`. It:
     1. parses with both options
     2. falls back to `.inline` when the document is paragraphs only or over budget
     3. autolinks bare URLs in non-code, non-link runs, using the same detector and allowlist as `LeoChatText`
     4. rewrites the task markers `[ ]` / `[x]` to ☐ / ☑
   - `LeoChatText.allowedSchemes` delegates to `LeoMarkdownLinkPolicy`, and inline images become alt-labelled links.
   - The budget moves to LeoKit.
   - Failing tests in `LeoChatMarkdownTests`:
     - plain text gives `.inline`, equal to today's output
     - the fixture gives `.blocks`
     - a bare URL is linked in a list and not in code
     - task markers are rewritten
     - over budget gives `.inline`
     - `file:` and `javascript:` are never links
3. **LeoKit: generic cache**
   - Make it `LeoChatTextCache<Value>` and keep a typealias for the old name.
   - Test: it caches a non-AttributedString value, and `build` runs once per text.
4. **LeoKit: plain-text stripper**
   - Add `LeoMarkdownPlainText.plain(_:)`. Rules:
     - headings and inline styles become their text
     - code blocks are dropped
     - list items become `• `
     - quotes become their text, and rules are dropped
     - table cells are joined with ` · `
   - Tests in `LeoMarkdownPlainTextTests` cover each rule.
5. **Mac: block renderer** (`macos/Sources/Features/Leo/Chat/LeoChatMarkdownBlocks.swift`)
   - Pure `LeoChatMarkdownStyle.attributed(runs, role:, isMine:)`:
     - headings: H1 16 bold, H2 15 bold, H3 13 semibold, H4 and below body bold
     - code runs are monospaced
     - own bubble: white underlined links, block and code fill `white.opacity(0.22)`
     - quotes get a 3 pt bar
   - `LeoChatMarkdownBody` view:
     - `.inline` uses today's Text
     - `.blocks` is a `VStack(spacing: 8)`
     - text blocks: Text with `.textSelection` and `.fixedSize(horizontal: false, vertical: true)`
     - lists: recursive, with markers • ◦ ▪
     - code: `ScrollView(.horizontal)` around unwrapped monospaced text
     - table: `ScrollView(.horizontal) { Grid }` with hairlines
     - rule: a Divider
   - The caches become `LeoChatTextCache<LeoChatMarkdownContent>`.
   - Wire it in at `LeoChatMessageRow.swift:54` and `:155`. The attachment transcript at `LeoChatAttachmentView.swift:181` stays inline.
   - Failing tests in `LeoChatMarkdownStyleTests`:
     - own-bubble links are white and underlined, and code has a background
     - agent-bubble links keep the default tint
     - H4 is bold at body size
6. **Mac: code Copy**
   - A hover Copy button sits top-trailing on each code block. It calls `@Environment(\.leoChatCopy)`, which defaults to `NSPasteboard`.
   - Test: the exact code text reaches an injected recorder.
7. **Mac: other surfaces**
   - The question text at `LeoChatQuestionsCard.swift:120` renders inline Markdown.
   - `LeoMarkdownPlainText.plain` goes into `LeoChatPresentation.firstLine`, `LeoInboxPresentation.headline`, `LeoChatNotificationActions.swift:76,94,104`, and the `LeoAttentionController.swift:150` text builder if it uses chat text.
   - Tests: the existing presentation tests strip Markdown.
8. **Mac: snapshots** (`macos/Tests/Leo/LeoChatMarkdownSnapshots.swift`)
   - Follow the `LeoChatSenderSnapshots` / `LeoBriefSnapshots` pattern, gated on `LEO_CHAT_MARKDOWN_SNAPSHOTS`, light and dark.
   - Render the fixture as an agent bubble and as your own bubble, a plain message, and a question card.
   - Audit every PNG:
     - no clipping
     - code and table scroll rather than wrap
     - contrast on the accent bubble
     - `javascript:` shows as plain text
     - task glyphs show
9. **iOS: block-view appearance**
   - `ChatMarkdownText` and `ChatMarkdownBlockViews` take an `Appearance` with:
     - `palette`: `.standard` or `.onAccent` (white text, white at 0.22 fills, white underlined links)
     - `scale`: `.document` or `.bubble` (H1 title3 bold, H2 headline, H3 subheadline semibold, H4 and below body bold)
     - `budget`, from LeoKit
   - The attachment viewer keeps `.standard` and `.document`, so it is unchanged.
   - Tests:
     - `.onAccent` gives white foreground and white link attributes
     - the bubble H1 is smaller than the document H1
     - the viewer's output is unchanged
10. **iOS: message body** (`ios/Leo/Chat/ChatMessageBodyView.swift`)
    - It wraps `ChatBodyTextView` for `.inline`, or a block stack for `.blocks`. A static `LeoChatTextCache` holds 500 entries / 4M.
    - **Reuse key:** text, `isMine`, kind and content size category. An unchanged key does no rebuild. A size-category trait change forces a rebuild.
    - **Sizing:** code and table scroll views are ≤ the bubble max width (required) and their natural width (priority 749). The compositional layout's estimated self-sizing is kept.
    - Wire it in at `ChatMessageCell.swift:48` and `:154`.
    - Code blocks get a `UIContextMenuInteraction` "Copy Code".
    - Tests:
      - plain text gives one `ChatBodyTextView` matching today's output
      - the fixture's scroll views are ≤ the max width
      - a second `show` with the same key keeps the same subview identities
      - over budget gives a single text view
      - Copy Code puts the exact code on an injected pasteboard
    - Run `xcodegen generate`.
11. **iOS: other surfaces**
    - The ask prompt at `ChatQuestionsCard.swift:283` renders inline Markdown.
    - `ChatPresentation.preview` and `ChatInboxCardView.bodyText` (`:198`) go through the plain-text stripper.
    - Tests:
      - the preview strips Markdown
      - the prompt renders `**x**` bold
12. **iOS: snapshots**
    - Extend `ios/Leo/App/ChatMarkdownFixture.swift` to seed agent, own and plain messages.
    - Add `ios/LeoUITests/LeoChatMarkdownBubbleTests.swift`, gated on `TEST_RUNNER_LEO_SCREENSHOTS`. It launches with `-navFixture -chatMarkdownFixture -noAnimationsForUITests`.
    - Run light and dark with `simctl ui appearance`, plus accessibility XL text size.
    - Audit every PNG.
13. **Gate**
    - `swiftlint --strict` at the root, in LeoKit and in ios.
    - If the load average is ≤ 30: the full LeoKit tests, the Mac `LeoChat*` / `LeoInbox*` / `LeoMarkdownRendererTests` suites, and the full iOS `LeoTests`, all under `heavy`.
14. **Live check**
    - Use an isolated daemon (memory `isolated-leo-daemon-recipe`) with a stub-claude scratch agent.
    - Post the fixture through the chat-post route (see `scripts/marketing/seed-chat-thread.sh`), and send it once from the composer.
    - **Mac:** debug app with its own bundle id, Peekaboo `--capture-engine cg`. Check:
      - hover Copy
      - horizontal scroll
      - selection
      - keys only after focus is confirmed
    - **iOS:** the simulator against the isolated daemon. If pairing is impossible, use the fixture launch and say so.
    - Inspect every image.
15. **Cleanup**
    1. Quit the debug app by its pid.
    2. Run `tmux -S <path> kill-server` (never a bare kill-server).
    3. Shut down and delete the simulator by its UDID.
    4. Delete the scratch DerivedData.

## Risks
- Foundation may drop block HTML or treat `[ ]` specially. Step 1's tests settle it.
- A horizontal `ScrollView` inside a `LazyVStack` can report zero height. Use `.fixedSize` and verify in the step 8 snapshots.
- Long reports cost about one view per block. The budget limits this, and step 14 watches scroll smoothness.
