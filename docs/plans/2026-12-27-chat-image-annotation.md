# Plan: annotate images in Leo Chat (Mac + iOS)

Spec: `docs/specs/2026-12-27-chat-image-annotation.md` (source of truth). Layout: `docs/mockups/2026-12-27-chat-image-annotation/a.png`, `states.png`; the spec's text wins over both.
Platforms: both. Model, editing rules, renderer, export and message text go in LeoKit. Canvas, input and layout go in each app. The What's New card is Mac only.

## 1. Key decisions

| Topic | Decision | Why |
|---|---|---|
| iOS canvas | Plain touch canvas, not PencilKit | PencilKit has its own strokes, undo and renderer, and no arrow, box or text marks |
| Editing rules | One LeoKit value type, `ImageAnnotationEditing`, holds tool, color, selection, text entry and undo | Both apps get the same behavior, tested once |
| Coordinates | Marks are 0...1 on each axis of the **upright** image, top-left origin | Independent of view size, zoom and EXIF orientation |
| Same rendering on screen and in export | One `draw` function working in upright pixels; callers only set the transform. Fonts are created at pixel size, then scaled | Metrics never depend on zoom |
| Mark sizes | `unit = min(sqrt(w*h), 2 * shortSide)`; pen and box `.009`, arrow `.010`, text `.048`, text outline `.2` of the font size | Matches the mockups' proportions; the clamp stops very long screenshots getting huge marks |
| Long text | Return adds a line. Text wraps at a width fixed per image, and its origin shifts to stay inside | Text can't be cut off, and moving never reflows it |
| Zoom | The scroll view holds only the image. A fixed overlay above it draws marks and takes input, using the image's current rect | Marks stay sharp at any zoom, and there is one coordinate conversion |
| Zoom input, Mac | The overlay forwards `scrollWheel` and `magnify` to the `NSScrollView` | A mouse drag always draws; the trackpad always pans and zooms |
| Zoom input, iOS | The scroll view's pan (2-touch minimum) and pinch recognizers move to the overlay. A second finger cancels a finger stroke, but touches never cancel a Pencil stroke | Two fingers never leave a stray mark, and a resting palm doesn't kill a stroke |
| Text entry | Native `NSTextView` / `UITextView` over the canvas; the renderer draws the text once committed. Commit calls `unmarkText()` first | IME, dictation and the caret come from the system |
| Mac keys | Responder methods (`undo:`, `redo:`, `cancelOperation:`, `deleteBackward:`), no key monitors | An IME gets Escape first, and a focused terminal keeps its keys |
| Large images | Display decodes to at most 4096² px in area, with the longer side at most 16384 px. Export draws the uncached source into one full-size bitmap and writes straight to a file. Limit: 100 MP | Measured on this Mac: 100 MP peaks at about 770 MB (8 bytes per pixel) for JPEG and PNG. A 48 MP photo needs about 390 MB |
| Off the main thread | Export and decode use `Task.detached`, like `LeoChatThumbnailLoader` | LeoKit builds with `NonisolatedNonsendingByDefault`, so a plain `async` function would run on the main actor |
| Re-edit | The composer attachment carries `ImageAnnotationAttachment` (a cloned source file, the original name and the annotation), never a bitmap | A purged download can't break re-editing, and drafts stay small |
| Update | Replaces the attachment at the same index with a **new id**; appends if the old one has gone | An in-flight send that clears its files by id can't delete the newer version |
| Direct Send | Separate path: it never reads or writes the draft, reply target or composer `sending` state | The spec says the composer is untouched |
| Double sends | One `phase`: only `.editing` and `.failed` can start a send. All controls, Cancel and Escape are off while busy | The main actor or reducer makes the check atomic |
| Agent switch, Mac | The open editor is **parked** per agent and returns with that agent, like drafts | Nothing is lost, and no selection route has to be intercepted |
| Agent switch, iOS | Another thread's notification waits until the editor closes; with unsaved marks it raises the discard prompt | iOS drops thread state on a switch, so the prompt has to come first |

## 2. Shared interfaces

New files in `Packages/LeoKit/Sources/LeoKit/Annotation/`. All types are `public` and `Sendable`; values are also `Equatable`. Edits return new values.

```swift
enum ImageAnnotationColor: CaseIterable { case red, yellow, green, blue, black, white }
    // cgColor (sRGB, from kit.js COLORS), outlineColor: black for yellow and white, else white
enum ImageAnnotationTool: CaseIterable { case select, pen, arrow, box, text }

struct ImageMark: Identifiable {
    enum Shape { case pen([CGPoint]), arrow(from: CGPoint, to: CGPoint), box(CGRect), text(String, at: CGPoint) }
    let id: UUID; let color: ImageAnnotationColor; let shape: Shape
}

struct ImageAnnotation {                       // marks + undo and redo stacks
    let pixelSize: CGSize                      // upright
    var marks: [ImageMark] { get }
    var canUndo: Bool { get }; var canRedo: Bool { get }
    init(pixelSize: CGSize)
    func adding(_: ImageMark) -> Self
    func replacing(_: ImageMark) -> Self
    func moving(_ id: UUID, by: CGVector) -> Self     // clamped to the image
    func removing(_ id: UUID) -> Self
    func clearingAll() -> Self; func undoing() -> Self; func redoing() -> Self
}

struct ImageAnnotationEditing {
    struct TextEntry { let markID: UUID?; let origin: CGPoint; let text: String; let color: ImageAnnotationColor }
    var annotation: ImageAnnotation { get }; var tool: ImageAnnotationTool { get }   // starts at .pen
    var color: ImageAnnotationColor { get }                                          // starts at .red
    var selection: UUID? { get }; var textEntry: TextEntry? { get }
    var visibleMarks: [ImageMark] { get }      // marks minus the one in the text view; draw these
    var hasUnsavedMarks: Bool { get }          // marks or non-blank typed text differ from the opening state
    var canFinish: Bool { get }                // at least one mark, or non-blank text being typed
    init(annotation: ImageAnnotation)
    func picking(_: ImageAnnotationTool) -> Self; func picking(_: ImageAnnotationColor) -> Self
    func adding(_: ImageMark.Shape, id: UUID) -> Self
    func beginningText(at: CGPoint) -> Self; func editingText(of: UUID) -> Self
    func typing(_: String) -> Self; func committingText(newID: UUID) -> Self
    func selecting(at: CGPoint, tolerance: CGFloat) -> Self      // tolerance in image pixels
    func movingSelection(by: CGVector) -> Self; func deletingSelection() -> Self
    func undoing() -> Self; func redoing() -> Self; func clearingAll() -> Self
    func escaping(newID: UUID) -> Self?        // nil: nothing left to end, so cancel the editor
}

struct ImageAnnotationViewport {
    init(pixelSize: CGSize, imageRect: CGRect)                   // rect in overlay coordinates, y down
    func normalized(_ viewPoint: CGPoint) -> CGPoint; func view(_ normalized: CGPoint) -> CGPoint
    func pixels(_ viewLength: CGFloat) -> CGFloat
}

enum ImageAnnotationRenderer {
    static func draw(_: [ImageMark], pixelSize: CGSize, in: CGContext)    // context in upright pixels, y down
    static func draw(_: [ImageMark], viewport: ImageAnnotationViewport, in: CGContext)
    static func bounds(of: ImageMark, pixelSize: CGSize) -> CGRect        // normalized; used by selection
    static func fontSize(for pixelSize: CGSize) -> CGFloat
    static func textWrapWidth(for pixelSize: CGSize) -> CGFloat
}

struct ImageAnnotationSource {
    static let maximumPixels = 100_000_000
    let url: URL; let filename: String         // the original's name, never "-annotated"
    static func isAnnotatable(_ url: URL) -> Bool        // reads the header only
    static func pixelSize(_ url: URL) -> CGSize?         // upright
    static func displayImage(_ url: URL, maxSide: Int = 4096) async -> CGImage?
}
struct ImageAnnotationAttachment { let source: ImageAnnotationSource; let annotation: ImageAnnotation }
struct ImageAnnotationExport { let url: URL; let filename: String; let mime: String; let attachment: ImageAnnotationAttachment }

enum ImageAnnotationExporter {
    enum Failure: Error, LocalizedError { case unreadable, writeFailed }  // also throws LeoChatUpload.Failure.tooLarge
    static func export(_: ImageAnnotationAttachment, into folder: URL,
                       maximumBytes: Int = LeoChatUpload.maximumBytes) async throws -> ImageAnnotationExport
    static func filename(original: String, isPNG: Bool) -> String
}
enum ImageAnnotationMessage {
    static func text(_ typed: String, originals: [String?]) -> String    // nil entry: not annotated
    static func appending(caption: String, to text: String) -> String
}
```

## 3. Steps

### Verification commands
- **Kit:** `cd Packages/LeoKit && swift test --filter <Suite> && swiftlint lint --strict`
- **Features:** `cd ios/LeoFeatures && DEVELOPER_DIR=/Applications/Xcode-26.5.0.app/Contents/Developer swift test --filter <Suite>`
- **Mac:** `DEVELOPER_DIR=/Applications/Xcode-26.3.0.app/Contents/Developer DERIVED_DATA="$PWD/macos/build/DD" LOG=/tmp/leo-tests-annotate.log LEO_TEST_FILTER=<Suites> heavy .github/scripts/leo/run-unit-tests.sh`, then `(cd macos && swiftlint lint --strict)`
- **iOS app** (from `ios/`, `DEVELOPER_DIR` as in Features, `DD=<scratchpad>/dd-ios`):
  1. `xcodegen generate` after adding files (2.42.0 is installed, the version CI uses). Commit `Leo.xcodeproj`.
  2. `heavy xcodebuild build-for-testing -project Leo.xcodeproj -scheme Leo -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=26.5' -derivedDataPath "$DD" -skipPackagePluginValidation -skipMacroValidation -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO`
  3. The same project, scheme, destination and path with `xcodebuild test-without-building -only-testing:LeoTests/<Suite>`

Status on this worktree: Kit ran green (`LeoChatImageGalleryTests`, and lint), and so did Features (`ComposerTests`). The Mac and iOS app commands come from the CI script and workflow and were **not run**.

Mac prerequisite (both links are missing here and are gitignored):
`ln -s ~/.leo/agents/leoterm/.git/autopilot/shared/GhosttyKit.xcframework macos/GhosttyKit.xcframework` and `ln -s ~/.leo/agents/leoterm/.git/autopilot/shared/zig-out zig-out`. The shared build is newer than the last `src/` commit.

Run app builds in the background. New Mac files need no project edit (synchronized folders).

### Track K: LeoKit (first; commit before the app tracks start)

**K1. Marks, history, editing.** `ImageMark.swift`, `ImageAnnotation.swift`, `ImageAnnotationEditing.swift`, `ImageAnnotationViewport.swift`.
Failing tests, `ImageAnnotationTests` and `ImageAnnotationEditingTests`:
- each edit is one undo step; a new edit clears redo; Clear All can be undone; a move stays inside the image
- a color change affects new marks and the text being typed, not the selected mark
- blank new text adds nothing; re-editing text to blank removes the mark; undo or finishing commits typed text first
- Escape order: text entry, selection, then nil
- `hasUnsavedMarks` is false after reopening, and after undoing back to the opening state
- view → normalized → view round-trips for several rects

Verify: Kit `ImageAnnotation`.

**K2. Renderer and hit-testing.** `ImageAnnotationRenderer.swift` (CoreGraphics + CoreText); `selecting` uses its bounds.
Failing tests, `ImageAnnotationRendererTests`:
- a mark covers the same image position at several view sizes and zooms (sampled pixels, tolerance of one stroke width)
- stroke width as a share of the image matches for small and large images of the same shape
- the topmost stroke wins, and a box's interior is hit only when no stroke is
- long text stays inside the image; the outline differs from the fill for all six colors

Verify: Kit `ImageAnnotationRendererTests`.

**K3. Source and export.** `ImageAnnotationSource.swift`, `ImageAnnotationExporter.swift`.
- Not annotatable: animated GIF, PNG, WebP or HEICS (more than one frame), SVG, PDF, unreadable files, over the pixel limit.
- Files on disk are always `source` and `annotated.<ext>` inside `folder`, so a remote filename never becomes a path.
- Keep an RGB source's color space, else sRGB. JPEG fills transparency with white, quality 0.9. Write no source properties.
- PNG over `maximumBytes` is rewritten as JPEG. A JPEG over it throws `LeoChatUpload.Failure.tooLarge`.
- Files use `completeUntilFirstUserAuthentication` protection, as `LeoChatFileIntake` does.

Failing tests, `ImageAnnotationExporterTests` (small generated images):
- all 8 EXIF orientations: upright dimensions, and the mark at the expected corner
- GPS and orientation are absent from the output; the original's bytes are unchanged
- PNG→PNG, JPEG and HEIC→JPEG, PNG→JPEG with a tiny `maximumBytes`, too-large error
- filename cases: several dots, no extension, path separators
- `isAnnotatable` for each excluded kind

Verify: Kit `ImageAnnotationExporterTests`.

**K4. Message text.** `ImageAnnotationMessage.swift`.
Failing tests, `ImageAnnotationMessageTests`: one image, several, mixed with a plain file (stays empty), typed text wins; a caption is appended on a new line, into empty text, or not at all when blank.
Verify: Kit `ImageAnnotationMessageTests`, then full `swift test` once to close the track.

### Track M: Mac (only `macos/`)

**M1. Draft and sends.** `LeoChatComposerDraft.swift`, `LeoChatPaneModel.swift`, new `Chat/Annotate/LeoChatPaneModel+Annotation.swift`.
- `LeoChatOutgoingFile` gains `var annotated: ImageAnnotationAttachment? = nil`; `LeoChatOutgoing.messageText` applies the default text. `finishing` still compares the typed text.
- Pull upload + send + timeline merge out of `send` into one private `deliver`, used by both paths.
- `addAnnotated(_:caption:to:)`, `replaceAnnotated(_ id:with:in:)`, `sendAnnotated(_:caption:to:refusal:) async throws`. The last one throws the refusal or error instead of setting `notice`.
- Delete the export folder after a successful send, as voice notes do.

Failing tests, `LeoChatAnnotationSendTests`:
- Add keeps existing text and files; Update keeps the position and changes the id; Update after the file has gone appends
- Send leaves draft, reply target and `sending` alone, and works while a composer send is in flight
- a failed, refused or disconnected send throws, with the draft untouched
- default text is sent only when every file is annotated

Verify: Mac `LeoChatAnnotationSendTests,LeoChatPaneModelTests`.

**M2. Editor model and presentation.** New `Annotate/LeoImageAnnotatorModel.swift`; `LeoChatViewerModel.swift`, `Sidebar/LeoWindowSession.swift`, `Control/LeoViewMenuActions.swift`.
- Model: `@Published editing`, `caption`, `phase` (`editing`, `exporting`, `sending`, `failed(String)`), `origin` (`thread` or `composer(fileID)`); injected export and send closures.
- Viewer model: `@Published editors: [LeoAgentID: Editor]`, each with its presentation (pane or full window) and whether Cancel returns to the viewer. From the viewer it keeps the current presentation; from a thumbnail or the composer it follows `opensImagesFullWindow`.
- `close()` and `agentChanged` drop the shown file but keep editors. An editor shows only for the agent on screen.
- While an editor shows: `enterFullWindow`, `exitFullWindow` and `step` do nothing, and `galleryPosition` is nil, which also disables the menu's Previous/Next Image. A full-window editor makes Find Agent beep and disables Message Agent, because both focus something it covers.

Failing tests, `LeoImageAnnotatorModelTests` and `LeoChatViewerEditorTests`:
- two Sends in a row deliver once; a failure keeps marks and caption, and a retry works
- a composer origin offers neither Send nor caption
- switching agent or to Terminal and back restores marks, and another agent never shows them; a send that finishes while parked removes the editor
- Cancel returns to the viewer or the thread, wherever it was opened from

Verify: Mac `LeoImageAnnotatorModelTests,LeoChatViewerEditorTests,LeoChatViewerModelTests,LeoViewMenuTests,LeoMenuCommandsTests`.

**M3. Canvas.** New `Annotate/LeoImageAnnotationCanvas.swift` (scroll view, overlay, representable), `LeoImageAnnotationTextEntry.swift`.
- Reuse `LeoCenteringClipView` and `LeoImageZoom.fitMagnification`; refit on resize unless the user has zoomed.
- The stroke or move in progress stays in the view and commits on mouse up. Double-click re-edits text. The selected mark gets a dashed outline and a Delete button, plus Edit for text.

Failing tests, `LeoImageAnnotationCanvasTests` (synthesized events in an offscreen window):
- a drag adds one mark at the right image position, both fitted and zoomed
- `undo:`, `redo:`, Delete and the Escape order go through the responder chain; arrow keys do nothing outside text
- Escape with marked text leaves the entry open; clicking elsewhere commits marked text

Verify: Mac `LeoImageAnnotationCanvasTests`.

**M4. Layout and entry points.** New `Annotate/LeoImageAnnotatorView.swift` (bars; `ViewThatFits` picks one or two rows), `LeoAnnotateButton.swift`; edit `LeoChatPane.swift`, `LeoChatFullWindow.swift`, `LeoChatAttachmentView.swift`, `LeoChatComposer.swift`.
- The editor replaces the viewer view, so its key monitor is removed with it. In the pane it also replaces the header, start bar and composer.
- File drops and terminal-strip polling treat an open editor like an open file.
- Annotate goes in both viewer headers and the image context menu. Eligibility is read off the main thread, once per URL.
- Annotated chip: thumbnail, name, "Click to edit", ×. It can't be opened while that agent's composer is sending.
- Cancel with unsaved marks shows a Discard / Keep Editing alert. Return in the caption sends. Add to Message and Update call `requestChatFocus()`.

Tests: extend `LeoChatPaneFileViewerScrollTests` (the thread keeps its scroll position behind the editor). The bars are layout, so check them with captures at 320 pt and full window, light and dark, against the mockups.
Verify: Mac `LeoChatPaneFileViewerScrollTests,LeoChatFileViewerTests,LeoChatFocusRoutingTests`, plus the captures.

**M5. What's New.** `WhatsNew/LeoWhatsNewRegistry.swift`: card `annotate-chat-images`, `introducedIn` 0.41.13 (latest tag is 0.41.12; check at release), no action.
Failing test: `LeoWhatsNewAnnotateTests`, modeled on `LeoWhatsNewDispatchHoverTests`.
Verify: Mac `LeoWhatsNewAnnotateTests,LeoWhatsNewDispatchHoverTests`.

### Track I: iOS (only `ios/`; can run alongside Track M)

**I1. Reducers.** New `Features/ImageAnnotator.swift`, `Dependencies/ImageAnnotationClient.swift` (wraps the exporter; test value); edit `Dependencies/ChatClient.swift`, `Features/Composer.swift`, `Features/ChatThread.swift`.
- `ChatFile` gains `annotated: ImageAnnotationAttachment? = nil`; `Composer.Outgoing.messageText` applies the default text.
- `ImageAnnotator.State`: `editing`, `caption`, `phase`, `origin`, and the discard prompt. Delegate actions: `add`, `update`, `send`, `closed`.
- `ChatThread`: `@Presents annotator`; `annotateTapped(LeoChatAttachment)` (needs a loaded, annotatable file); `annotatedChipTapped(ChatFile.ID)`; `annotationSendResponse`. `composerFocusRequests` goes up on Add and Update. `annotatorExit` says whether the image viewer closes too.
- The send effect belongs to `ChatThread` and runs in `backgroundTask`, like the composer's.

Failing tests, `ImageAnnotatorTests` and `ChatThreadAnnotationTests` (`TestStore`): the M1 and M2 send, draft and default-text cases, plus the discard prompt appearing only with unsaved marks.
Verify: Features `'ImageAnnotatorTests|ChatThreadAnnotationTests|ComposerTests|ChatThreadTests'`.

**I2. Notification while editing.** `AppFeature.swift`, `AppFeature+Routing.swift`.
- `readyPendingChat()` returns nil while an annotator is open and the pending thread is a different one. Setting `pendingChat` then asks the annotator to leave: it closes at once without unsaved marks, else it prompts.
- Discard closes, and the pending thread opens. Keep Editing clears `pendingChat`. During a send the request waits: success continues to the thread, failure prompts.

Failing tests: `AppFeatureAnnotationTests`, one per branch, plus a notification for the same thread leaving the editor alone.
Verify: Features `'AppFeatureAnnotationTests|AppFeatureChatTests|AppFeaturePushTests'`.

**I3. Canvas.** New `ios/Leo/Chat/Annotate/ImageAnnotationCanvasView.swift`, `ImageDrawGestureRecognizer.swift`, `ImageAnnotationTextEntryView.swift`.
- Drawing starts at touch-down and uses coalesced touches. Text entry scrolls the image so the text stays above the keyboard.

Failing tests, `ImageAnnotationCanvasTests` (in `LeoTests`): view-to-image mapping when fitted and zoomed; a second finger cancels a finger stroke but not a Pencil stroke; committing keeps marked text.
Verify: iOS app `ImageAnnotationCanvasTests`.

**I4. Editor screen and entry points.** New `Annotate/ImageAnnotatorViewController.swift`, `Annotate/AnnotatedChipView.swift`; edit `ChatThreadViewController.swift`, `ChatImageViewerController.swift`, `ChatMessageCell.swift`, `ComposerView.swift`.
- The thread controller presents the editor full screen from the image viewer if one is up, else from itself, and dismisses it when the state clears. Paging and drag-to-dismiss sit underneath, so they are off. Leaving the navigation stack also dismisses it.
- Viewer: an Annotate button, shown once the current page's image is loaded and annotatable. Thumbnail: `UIContextMenuInteraction` with Annotate only.
- The annotated chip has two targets: the body edits, × removes. The chip row grows to fit; other chips are unchanged.
- A direct send scrolls the thread to the bottom as a composer send does (`pin.userSent()`).

Failing tests, `ImageAnnotatorViewControllerTests`; extend `ChatImageViewerTests`:
- buttons enable with the first mark; a composer origin shows Update and no Send or caption; a failure shows the error and Try Again
- the Annotate button follows the current page and hides for an animated image
- tapping a chip's body never removes it

Verify: iOS app `ImageAnnotatorViewControllerTests` and `ChatImageViewerTests`. Capture iPhone and iPad simulators with `-chatImagesFixture`, including both keyboard states.

### Integration gate
Fresh-context review of the whole diff. Then, once: full Kit and Features suites, the full Mac suite (`heavy bash macos/scripts/leo-runtests.sh annotate`), and the iOS app tests with CI's skips. Shut down any simulator used, and delete the iOS DerivedData.

## 4. Live checks

Use a scratch agent only (`autopilot-scratch` or an isolated daemon), never a real one.

- **Both:** the agent posts a screenshot. Annotate it with all four mark types. Send it directly with and without a caption, then through Add to Message. Ask the agent to open the file and describe the marks. Reopen from the composer, change a mark, Update, send; confirm there is one attachment.
- **Both:** a rotated phone photo and a very tall screenshot: marks land where they were drawn. Stop the daemon mid-send: marks, caption and error stay, and Try Again works.
- **Mac:** Escape, arrows, Delete, ⌘Z and ⇧⌘Z while drawing, typing a mark and typing the caption; Escape while composing with a Japanese IME; the same in the pane beside a live terminal and in full window; pinch and scroll mid-edit; switch agents and back.
- **iPhone:** two-finger zoom with no stray marks; long-press menu; a notification for another thread with unsaved marks.
- **iPad:** Pencil with a resting palm. This needs Evan's device and a TestFlight build; the simulator can't do it.

## 5. Risks and open questions

**Risks**
- Export needs about 8 bytes per pixel, measured on a Mac only. Check a 48 MP photo on a real iPhone before release.
- A send that times out after the daemon accepted it will be sent twice by Try Again. The composer has the same limit today.
- Text can shift slightly on commit, because the system text view lays it out while typing.
- Exports are 8-bit, so HDR and 16-bit images lose that extra range.
- Re-annotating an annotated image gives `x-annotated-annotated.png`, which follows the spec's rule as written.

**Settled by the orchestrator (2026-12-27)**
1. Images over 100 MP: Annotate is hidden.
2. A successful Send closes the image viewer as well as the editor, like Add to Message, so the sent message is visible in the thread. Cancel returns to where the editor was opened.
3. Closing the Mac window or quitting with unsaved marks: no prompt, marks are lost, as composer drafts are on quit.
4. Mac agent switch: the editor is parked with its agent; no prompt.
