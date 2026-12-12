import Foundation

/// One message that exercises every block and inline case chat renders.
/// Used by parser tests, snapshots, and the live check, so all three agree.
public enum LeoChatMarkdownFixture {
    public static let longCodeLine = String(repeating: "let value = compute(input) + ", count: 8) + "0"

    public static let allBlocks: String = """
    # Heading one
    ## Heading two
    ### Heading three
    #### Heading four

    Plain with **bold**, *italic*, ~~struck~~, `inline code` and a [link](https://example.com/docs).
    A bare URL: https://example.com/bare and a [bad link](javascript:alert(1)).
    Second soft line in the same paragraph.

    ![diagram alt](https://example.com/diagram.png)

    <b>inline html</b>

    <div>block html</div>

    - top
      - middle
        - bottom
    - second top

    3. third
    4. fourth

    - [ ] open task
    - [x] done task

    ```swift
    \(longCodeLine)
    let short = 1
    ```

        indented code line

    > quote level one
    > > quote level two

    | Name | Left | Center | Right | Last |
    |:-----|:-----|:------:|------:|------|
    | a | b | c | d | e |
    | f | g | h | i | j |
    | A long sentence in one cell that has to wrap onto several lines instead of running off the edge of the bubble | k | l | m | n |

    ---

    Closing paragraph.
    """
}
