import Foundation

/// Builds the `rg` and `git grep` invocations for project search and the file list.
///
/// The pattern is always the argument right after `-e`, and each glob is welded to its flag
/// (`--glob=<g>`), so neither can be read as an option. Nothing here goes through a shell.
public enum LeoSearchCommand {
    /// rg's `--max-columns`, and the most bytes of a line the git grep fallback keeps.
    public static let maxColumns = 400

    /// `rg --json …` over `directory`.
    public static func ripgrep(_ query: LeoSearchQuery, directory: String) -> LeoCommand {
        var argv = ["rg", "--json", "--line-number", "--column", "--max-columns", String(maxColumns), "--max-filesize", "5M"]
        argv += matchFlags(query, regexFlag: nil)
        argv += query.includeGlobs.map { "--glob=\($0)" }
        argv += query.excludeGlobs.map { "--glob=!\($0)" }
        argv += ["-e", query.pattern, "--", "."]
        return command(argv, directory: directory)
    }

    /// `git grep -n --column -z …`, the fallback when `rg` is missing. Globs become explicit
    /// `:(glob)` / `:(exclude,glob)` pathspecs; `--literal-pathspecs` is deliberately absent.
    /// With `onlyMatching` it adds `-o`: one record per match, carrying the matched text (git's
    /// columns for the second and later matches of a line are not reliable). `literalPaths`
    /// replaces the globs with exactly those files, as `:(literal)` pathspecs relative to
    /// `directory`: a truncated search asks the `-o` run only about the files it kept.
    public static func gitGrep(
        _ query: LeoSearchQuery, directory: String, onlyMatching: Bool = false, literalPaths: [String]? = nil
    ) -> LeoCommand {
        var argv = LeoGitCommand.prefix + ["--no-optional-locks", "grep", "-n", "--column", "-z", "-I"]
        if onlyMatching { argv.append("-o") }
        argv += matchFlags(query, regexFlag: "-E")
        argv += ["-e", query.pattern, "--"]
        if let literalPaths {
            argv += literalPaths.map { ":(literal)\($0)" }
        } else {
            argv += query.includeGlobs.isEmpty ? ["."] : query.includeGlobs.map { ":(glob)\(anchored($0))" }
            argv += query.excludeGlobs.map { ":(exclude,glob)\(anchored($0))" }
        }
        return command(argv, directory: directory)
    }

    /// `rg --files` listing every file, hidden ones included, NUL separated.
    public static func files(directory: String) -> LeoCommand {
        command(
            ["rg", "--files", "--hidden", "--glob=!.git", "-0"], directory: directory,
            outputLimit: LeoCommandOutputLimit.fileList)
    }

    // MARK: Helpers

    /// `-F`/`-E` (git grep only; rg is regex by default), `-i`, `-w`, in that order.
    private static func matchFlags(_ query: LeoSearchQuery, regexFlag: String?) -> [String] {
        var flags: [String] = []
        if !query.isRegex { flags.append("-F") } else if let regexFlag { flags.append(regexFlag) }
        if !query.matchCase { flags.append("-i") }
        if query.wholeWord { flags.append("-w") }
        return flags
    }

    /// rg globs without a slash match at any depth; git's `:(glob)` anchors them to the root.
    private static func anchored(_ glob: String) -> String {
        if glob.hasPrefix("/") { return String(glob.dropFirst()) }
        return glob.contains("/") ? glob : "**/\(glob)"
    }

    private static func command(
        _ argv: [String], directory: String, outputLimit: Int = LeoCommandOutputLimit.search
    ) -> LeoCommand {
        LeoCommand(
            argv: argv, directory: directory, stdin: nil, timeout: LeoCommandTimeout.search, outputLimit: outputLimit)
    }
}
