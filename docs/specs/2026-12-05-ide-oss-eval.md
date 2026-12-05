# Leo (macOS AppKit) — OSS building blocks for an IDE-ish editor + diff/review surface
Research date 2026-12-05. Star/issue/date figures from `gh api` on that date.

> **Decision, 2026-12-05 (Evan):** this research informed the IDE specs (`2026-12-05-ide-overview.md`). Where it differs, the decision wins: no STTextView and no license purchase, no WKWebView/CodeMirror editor or diff pane, no libgit2, no LSP in v1. Leo builds its own editor on NSTextView with TextKit 2, with SwiftTreeSitter + Neon for highlighting, and shells out to `git`/`rg` locally or over ssh.


## A. Native AppKit editor engines
| Candidate | License | Maintenance | macOS min | Text system | Features | Notes / risk |
|---|---|---|---|---|---|---|
| **STTextView** (krzyzanowskim) | **GPL-3.0 OR paid commercial** (LICENSE.md; Gumroad). Closed app needs the commercial license | 1.6k★, 3 open issues, v2.4.1 2026-09-08, releases ~monthly | 14 | **TextKit 2**, NSView reimplementation of NSTextView (drop-in-ish API) | line numbers/gutter, multi-cursor, find/replace, wrapping toggle, invisibles, completion hooks, annotations plugin (inline errors), dictation/spelling, undo; highlighting via plugins (TreeSitter MIT, Neon MIT, TextFormation BSD-3, Annotations Unlicense). No folding, no minimap (none found in README or issues) | Built for author's own product Swift Studio. Closest to Leo's current NSTextView code. Must buy license |
| **CodeEditTextView** (CodeEdit) | MIT | 186★, 14 issues, last release 0.12.1 2025-07-30, last commit 2025-07 | 13 | **Custom layout engine, no TextKit** (own TextLayoutManager/TextLineStorage) | fast initial layout, large docs, selection/cursors, a11y APIs filled in (2025-07), emphasis | README itself says: only for "specific cases"; no RTL/feature parity with NSTextView; points to STTextView. Rewrites IME/marked-text/services by hand |
| **CodeEditSourceEditor** | MIT | 729★, 54 issues, last release 0.15.2 2025-09-16, last commit 2025-12-31 (release cadence stalled ~14 mo) | 13 | on CodeEditTextView | tree-sitter highlighting (CodeEditLanguages xcframework), minimap, find/replace, bracket matching, inline messages, autocomplete + jump-to-def (2025), TextViewCoordinators API | README: **"not ready for production use."** Folding open since forever (#43). Used by CodeEdit app (MIT, 23k★, active 2026-10). SwiftUI-first, AppKit API improved 2025-09. CodeEditLanguages repo has no LICENSE file in root (verify before shipping); grammars are bundled prebuilt |
| **Runestone** (simonbs) | MIT | 3.3k★, 14 issues, v0.5.2 2026-03-25 | n/a | TextKit 1-ish custom (UIScrollView) | tree-sitter, gutter, find/replace, invisibles | **iOS only** (UIKit). macOS request closed (#399) without support. Not usable on AppKit |
| **CodeEditorView** (mchakravarty) | Apache-2.0 | 927★, 54 issues, v0.16.1 2026-11-30 | 14ish (SwiftUI) | TextKit 2 | highlighting (own tokenizer, not tree-sitter), minimap, bracket matching, inline messages, LSP-style hover/completion hooks | SwiftUI wrapper; less control, own grammar system, weaker language coverage |
| **ChimeHQ stack** (Matt Massicotte; repos now under tree-sitter/, slsrepo/, johnrbent/ orgs after transfer) | BSD-3-Clause | SwiftTreeSitter 0.10.0 2026-03-18; Neon last tag 0.6.0 2024-01 (main branch "not quite ready for release", use `branch: main`); TextFormation/TextStory/Rearrange active Dec 2025-26; TextViewPlus stale since 2024-03 | 10.13–10.15 | agnostic (TextKit 1 or 2 or custom) | **Not an editor**: lower-level pieces (incremental tree-sitter client, range-state invalidation, indent/pair rules, LSP). Chime app is closed source | Ideal for adding highlighting + typing rules to *any* text view |
| Highlightr / regex | MIT | — | — | — | JS highlight.js via JSCore, slow, no incremental | Leo already has a regex highlighter; ceiling is low |

Other: nothing new and credible found in 2026 (web search). Neon Vision Editor is an app, not a library.

## B. WKWebView engines
| | Monaco | CodeMirror 6 |
|---|---|---|
| License | MIT | MIT (all `@codemirror/*`) |
| Maintenance | 47k★, ~900 open issues, 0.58.0 2026-11-23, daily dev builds | `view` 6.44.2 2026-11-26, `merge` 6.13.0 2026-11-25. **Repos moved GitHub→code.haverbeke.berlin** (GitHub copies archived 2026-04); install from npm |
| Size | Heavy (Replit measured 51 MB of bundle incl. workers for Monaco-family); needs web workers | Modular, ~hundreds of KB for a tuned build |
| Diff | `createDiffEditor`: side-by-side + inline, moved-code detection, async diff compute | `@codemirror/merge`: `MergeView` (side-by-side, aligned) + `unifiedMergeView` (inline, accept/reject chunks). Less polished than Monaco but very hackable |
| Features | folding, minimap, multi-cursor, find/replace, built-in LSP-like language services for TS/JSON/CSS/HTML only; rest via TextMate/Monarch tokenizers; huge ecosystem | folding, multi-cursor, search, lint gutters, @codemirror/lsp-client; Lezer incremental parsing; minimap via extension |
| Native feel / IME / a11y | Own input layer (hidden textarea); Mac services, spellcheck, Dictation, Writing Tools, native context menu, VoiceOver all differ from AppKit; VoiceOver reports broken on macOS Sonoma+ for Monaco in Safari (anecdotal, applevis forum); macOS 27 beta WKWebView text-entry loop bug in Catalyst (Apple forum 840223) shows OS-dependence | contenteditable-based (real selection, better IME and a11y than Monaco's textarea approach; still not NSTextView) |
| Integration | Bundle assets, JS bridge for file I/O (our SFTP backend via WKScriptMessageHandler), memory per web process, startup 100s of ms; theming to match AppKit by CSS vars | same, lighter |
Production users of Monaco: VS Code, Azure portal, GitHub.dev. CM6: Replit, Sourcegraph, Chrome DevTools, Obsidian.

## C. Diff
- **libgit2**: license **GPLv2 with linking exception** (OK for closed-source linking; keep notice). v1.9.7 2026-08-13; **v2.0.0-rc.1 2026-10-14** (API break coming). Needs a local repo path: **useless over SFTP** (no remote git protocol on the file backend).
- Swift bindings: SwiftGitX (MIT, 161★, last push 2025-12-01), mbernson/SwiftGit2 fork (MIT, push 2026-10), original SwiftGit2 (MIT, 704★, last push 2025-11, 50 issues), swift-libgit2 (swift-developer-tools / Formkunft; license NOASSERTION, tiny). All thin; none gives a diff *view*.
- **Shelling `git`** (local `Process`, remote via existing ssh/mux): `git diff --no-color -U<n> [--word-diff=porcelain]`, `git status --porcelain=v2 -z`, `git show :path`, `git blame --porcelain`. Works identically for local and remote, always matches the user's git config/attributes/LFS/submodules, zero licensing. Parse unified diff into hunks in Swift (small parser).
- Intra-line/word diff: Swift stdlib `CollectionDifference` (Myers) on characters/tokens, or `git diff --word-diff`. No credible native Swift side-by-side diff *view* component exists (CodeEditSourceEditor lists "text diff" in its README blurb but I did not verify an API for it).
- Native diff view = build it: two synchronized text views (shared scroller, aligned via spacer lines/gap drawing) or one custom view per hunk; gutter markers from hunk model.

## D. LSP
- **ChimeHQ LanguageServerProtocol** 0.14.2 (2026-09-21, BSD-3, macOS 10.15+, 85★, 7 issues) + **LanguageClient** 0.8.2 (2025-06-04, BSD-3, 133★) + JSONRPC + ProcessEnv. Only credible Swift LSP client; used by Chime. Local-process DataChannel; for remote hosts supply a custom DataChannel over ssh stdio (the README says custom channels are supported; must preserve Content-Length framing). Message ordering is on you (use a queue).
- Others: nothing maintained of note found. CodeEditorView has hover/completion hooks designed for LSP but isn't a client.

## Recommendation
- **Engine**: keep NSTextView for now and add a Neon/SwiftTreeSitter highlighting layer; if/when the NSTextView ceiling hurts (large files, multi-cursor, gutter), evaluate STTextView and **buy the commercial license** (cheapest path to a TextKit 2 AppKit editor with gutter, multi-cursor, plugins, active maintenance). Avoid CodeEditSourceEditor as a base (self-declared non-production, release cadence stalled, custom text engine you would own the bugs of).
- **Highlighting**: SwiftTreeSitter (BSD-3) + Neon `TreeSitterClient` (pin to a commit) + grammars as MIT SPM packages; replaces LeoSyntaxHighlighter regex per-language with fallback to regex for unsupported languages. Same code works in NSTextView or STTextView plugin.
- **Diff**: shell out to `git` (local `Process`, remote via the existing ssh path), parse unified diff to a hunk model in LeoKit; native two-pane/inline view built on Leo's own text views with Myers intra-line diff. Skip libgit2.
- **Review surface (optional hybrid)**: if a polished side-by-side/inline diff with accept/reject is needed quickly, host CodeMirror 6 + `@codemirror/merge` (MIT) in a WKWebView just for the diff/review pane, not the main editor.
- **LSP**: ChimeHQ LanguageServerProtocol + LanguageClient, custom ssh DataChannel for remote; diagnostics → gutter/inline messages.
- Mac/iOS: all of this stays Mac-only (iOS can use Runestone separately); put hunk parser + git command builder in LeoKit (platform-neutral).

## Top risks
1. **Licensing/ownership**: STTextView is GPLv3 unless a commercial license is purchased; libgit2 is GPLv2+linking-exception; CodeEditLanguages lacks an obvious root LICENSE file. Decide the license purchase before building on STTextView.
2. **Dependency volatility/integration**: Neon has no tagged release since 2024-01 (must pin `main`), ChimeHQ repos recently changed orgs, CESE hasn't released since 2025-09, CodeEditTextView is a bespoke engine; swapping NSTextView for STTextView/CodeEdit means re-doing IME, Services, accessibility, undo and anything Leo currently relies on from TextKit APIs. Prototype on a 5 MB file + Japanese IME + VoiceOver before committing.

## Sources
- https://github.com/krzyzanowskim/STTextView (README, LICENSE.md, CHANGELOG, Package.swift)
- https://github.com/CodeEditApp/CodeEditSourceEditor ; https://github.com/CodeEditApp/CodeEditTextView ; https://github.com/CodeEditApp/CodeEditLanguages ; https://github.com/CodeEditApp/CodeEdit
- https://github.com/simonbs/Runestone (+ issue #399 macOS support)
- https://github.com/mchakravarty/CodeEditorView
- https://github.com/tree-sitter/swift-tree-sitter ; https://github.com/slsrepo/Neon (ChimeHQ/Neon redirect) ; https://github.com/ChimeHQ/LanguageServerProtocol ; https://github.com/ChimeHQ/LanguageClient
- https://github.com/microsoft/monaco-editor ; https://registry.npmjs.org/monaco-editor
- https://code.haverbeke.berlin/codemirror/merge ; https://npmjs.com/package/@codemirror/merge ; https://codemirror.net/
- https://blog.repl.it/codemirror (Replit CM6 vs Monaco)
- https://applevis.com/forum/app-development-programming/warningquestion-developers-microsofts-monaco-editor-no-longer (Monaco VoiceOver)
- https://developer.apple.com/forums/thread/840223 (macOS 27 WKWebView input loop, Catalyst)
- https://github.com/libgit2/libgit2 (COPYING: GPLv2 + linking exception) ; https://github.com/ibrahimcetin/SwiftGitX ; https://github.com/SwiftGit2/SwiftGit2 ; https://swiftpackageindex.com/swift-developer-tools/swift-libgit2
Not verified: Monaco IME-in-WKWebView specifics, CESE "text diff" API, production-user lists for STTextView beyond Swift Studio.
