# Leo Chat: full Markdown in message bodies (Mac + iOS)

## Problem
Agents write Markdown in Leo Chat (`leo_chat_post` text is documented as
Markdown), but both apps parse it inline-only (`LeoChatText.attributed`,
`.inlineOnlyPreservingWhitespace`). Headings, lists, fenced code, block quotes,
tables and rules show as raw text. Agent reports are hard to read.

## Platform
Both. Parsing and policy live in LeoKit. Each app keeps only its own block views.
- Mac: SwiftUI chat rows (`LeoChatMessageRow`), fixed system fonts.
- iOS: UIKit cells (`ChatMessageCell` / `ChatBodyTextView`), Dynamic Type.

## What renders
- Blocks: headings (H1–H3 scaled down to suit a bubble, H4+ as bold), paragraphs,
  bulleted and numbered lists (nested, task-list checkboxes shown as ☐ / ☑),
  fenced and indented code, block quotes, tables, horizontal rules.
- Inline, as today: bold, italic, strikethrough, inline code, links, and bare URL autolinks.
- Images `![alt](url)` render as a link labelled with the alt text. Chat never
  loads remote images (privacy; attachments are the way to send images).
- Raw HTML shows as text.
- Link policy is unchanged: http/https/mailto only (`LeoMarkdownLinkPolicy` / `LeoChatText`).

## Design
- **One parser.** Use LeoKit `LeoMarkdownParser` → `LeoMarkdownDocument`. Fold the
  chat link policy and bare-URL autolinking into it (or a chat wrapper) so both
  apps get the same document.
- **Fast path.** A message with no block syntax keeps today's single-text
  rendering: same look, same cost.
- **iOS** reuses the attachment viewer's block views (`ChatMarkdownBlockViews`,
  `ChatMarkdownText`) sized for a bubble, including the render budget
  (`maxBlocks`, `maxTableCells`) that falls back to plain text.
- **Mac** renders each block as a SwiftUI view from the same document (Text for
  text blocks, a grid for tables, a monospaced box for code). The plan may
  instead propose hosting the IDE's `LeoMarkdownRenderer` in an NSTextView if
  that gives one continuous selection with less code. The planner decides and
  says why.
- **Code blocks:** monospaced on a subtle background, horizontal scroll for long
  lines (no wrapping), a Copy button on hover (Mac) and a long-press menu (iOS).
  No syntax highlighting.
- **Tables:** scroll horizontally inside the bubble if they're too wide.
- **Own vs agent bubbles:** the existing white-link / translucent-code treatment
  extends to the new blocks, so code, quotes and rules stay legible on the accent bubble.
- **Caching:** parse once per text (extend `LeoChatAttributedTextCache` on Mac;
  add an equivalent on iOS) so scrolling and pane updates don't re-parse.
- **Copy:** per-code-block Copy only. A whole-message copy menu is a follow-up (neither app has one today).

## Other surfaces
- Ask cards: the question text renders inline Markdown on both platforms.
- Inbox rows, notification bodies, previews: strip Markdown to plain text
  (`# Title` → `Title`, `**x**` → `x`, code fences dropped, list markers kept as
  "• "). Shared helper in LeoKit.

## Out of scope
Syntax highlighting, LaTeX, Mermaid, remote images, HTML, editing.
Daemon tool docs listing which syntax renders: a follow-up for the leo agent.

## Verification
- LeoKit tests: parser coverage (all block kinds, nested lists, link policy,
  autolinks, image → link, budget fallback) and the plain-text stripper.
- Snapshot sets (light and dark, own and agent bubbles) on Mac and iOS using a
  fixture message that has every block kind.
- Live: post that fixture from a scratch agent and screenshot it on Mac and the iOS simulator.
