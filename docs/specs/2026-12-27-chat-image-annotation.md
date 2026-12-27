# Annotate images in Leo Chat

Platforms: Mac and iOS. Drawing model, renderer and file naming live in LeoKit;
each app supplies the canvas view, input handling and layout. No daemon change.

## Goal

Open an image from a Leo Chat thread, mark it up, and send the marked-up copy
to that thread's agent with or without a message.

## Layout

Direction A, "bars above and below", approved 2026-12-27. Mockups:
`docs/mockups/2026-12-27-chat-image-annotation/a.png` and `states.png`. Where a
mockup and this text differ, this text wins.

## Entry points

- **Viewer:** an Annotate button, on the image being shown.
- **Thumbnail:** Annotate in the image's context menu (Mac: added to the existing
  menu; iOS: a new long-press menu with Annotate only).
- **Composer:** clicking or tapping an annotated attachment reopens it with its
  marks still editable. On iOS an annotated attachment gets its own chip: tapping it
  edits, and only its × removes it. Other pending attachments behave as today.

Any still image in the thread qualifies, whether the agent or the user sent it.
Annotate is hidden for animated images, for SVG, for images over 100 megapixels, and
for images the daemon has pruned.

## Editor

Tools: **pen, arrow, box, text**. Six fixed colors: red (default), yellow, green,
blue, black, white. Picking a color affects new marks and the text being typed, not a
selected mark. One stroke width per tool, scaled to the image so marks look the same on a small and a large image.

- Pen, arrow and box: drag to draw. Text: click or tap to place, type, commit by
  clicking elsewhere. Text gets a contrasting outline so it reads on any background.
- A Select tool picks an existing mark to move or delete. Text can be re-edited.
  No resizing in this version.
- Undo, redo and Clear All (Clear All is undoable).
- The image fits the editor and can be zoomed and panned. iOS: one finger or Pencil
  draws, two fingers zoom and pan. Mac: trackpad pinch and scroll.
- Mac keys: ⌘Z, ⇧⌘Z, Delete for the selected mark, Escape. Escape first ends text
  entry, then clears the selection, then cancels the editor.
- Cancel with unsaved marks asks before discarding. On the Mac, switching agents keeps
  the open editor with its agent instead of asking; closing the window or quitting
  drops it, as it does composer drafts.

Mac: the editor replaces the viewer content in the same place (pane or full window);
the viewer's own Escape and arrow-key monitors are off while it is open. There is no
switching between pane and full window while editing. iOS:
full-screen, with paging and drag-to-dismiss off.

## Finishing

Two buttons, both disabled until there is at least one mark:

- **Add to Message:** closes the editor and viewer, adds the marked-up image to the
  thread's composer, and focuses the text field. Marks stay editable until the
  message is sent. A caption typed in the editor is appended to the composer's text
  on a new line. When the editor was opened from a composer attachment, this button
  reads **Update** and replaces that attachment in place.
- **Send:** sends the marked-up image now, with an optional caption typed in the
  editor. It does not touch the composer's existing text or attachments. On success
  the editor and viewer close; on failure it stays open with the marks, caption and error.
  When the editor was opened from a composer attachment, Send and the caption are
  not offered.

## What the agent gets

- A new file. The original is never modified.
- Full-resolution image with marks flattened in, orientation applied, location and
  other metadata dropped. PNG sources export as PNG, everything else as JPEG. A PNG
  over the 50 MB upload limit falls back to JPEG.
- Filename `<original name>-annotated.<ext>`, so the agent can match it to the
  original. The name reaches the agent in the attachment path.
- If the message has no text, it is sent as `Marked up <original filename>`, or
  `Marked up N images` for several. The daemon would otherwise deliver only
  `(attachments)`. This applies only when every attachment is annotated.

## Data flow

`LeoKit`: `ImageAnnotation` (marks in image-normalized coordinates, immutable edits,
undo history) → `ImageAnnotationRenderer` (CoreGraphics, used for both the on-screen
overlay and the export) → export data plus filename.

The apps put the export in the existing composer attachment types, along with the
source image and the annotation for re-editing, and use the existing upload and send
calls. Rendering the export runs off the main thread.

## Limits accepted in this version

- iOS drops composer drafts, attachments included, when switching threads. That
  is today's behavior and applies to annotated images too. Leaving the editor itself
  with marks goes through the discard prompt.
- An annotated image does not answer an open question card. It is an ordinary
  message, and an agent blocked on the question sees it afterwards.
- Not included: crop, highlighter, blur, custom colors, PDFs, a link from the
  message back to the original (needs a daemon change).

## Discovery

A What's New card on the Mac. No setting.

## Testing

- LeoKit: edits and undo/redo; hit-testing; marks land at the same image position
  for any view size, zoom and EXIF orientation; export keeps pixel dimensions;
  export format, size fallback, filename and default message text.
- Mac and iOS: Add to Message keeps existing draft content; re-edit replaces rather
  than duplicates; Send leaves the draft alone; failed Send keeps the marks.
- Live check on both platforms: annotate an agent's screenshot, send it both ways,
  and confirm the agent can open the file and describe the marks. Mac: Escape and
  arrow keys while drawing and typing. iPad: Pencil.
