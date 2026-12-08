import Foundation

/// Project search, streamed: `rg --json` file by file, or the two `git grep` runs when rg is
/// missing in a repository. Every run streams, so a broad query stops at the caps (and stops
/// the process) instead of failing at an output limit.
extension LeoGitWorkspace {
    /// Most bytes of `:(literal)` pathspecs one `git grep -o` run may carry. A remote command is
    /// one shell word on the far side, and Linux caps a single argument at 128 KiB.
    static let literalPathspecBudget = 64 << 10

    /// The search's results as they come: `.file` for each file, then one `.finished`. Errors
    /// are `LeoGitError`: `.command(.toolMissing("rg"))` outside a repository without rg, and
    /// `.failed(status: 2, stderr:)` when rg refuses the pattern. Ending the stream early (its
    /// consumer is cancelled or lets go) stops the running command.
    ///
    /// `useRipgrep: false` skips rg without asking the host: a caller that already knows the host
    /// lacks it goes straight to git grep (or to `.toolMissing("rg")` outside a repository).
    public nonisolated func searchStream(
        _ query: LeoSearchQuery, useRipgrep: Bool = true,
        now: @escaping @Sendable () -> ContinuousClock.Instant = { ContinuousClock.now }
    ) -> AsyncThrowingStream<LeoSearchUpdate, any Error> {
        .producing { continuation in
            let start = now()
            do throws(LeoGitError) {
                let outcome = try await self.streamSearch(query, useRipgrep: useRipgrep) { continuation.yield(.file($0)) }
                let summary = LeoSearchSummary(
                    engine: outcome.engine, searchedFiles: outcome.searchedFiles, elapsed: now() - start,
                    isTruncated: outcome.isTruncated, cap: outcome.cap)
                continuation.yield(.finished(summary))
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
        }
    }

    /// Project search in the workspace folder, collected: the stream drained.
    public func search(_ query: LeoSearchQuery) async throws(LeoGitError) -> LeoSearchResults {
        var files: [LeoSearchFileResult] = []
        do {
            for try await update in searchStream(query) {
                switch update {
                case .file(let file): files.append(file)
                case .finished(let summary): return LeoSearchResults(files: files, isTruncated: summary.isTruncated)
                }
            }
        } catch let error as LeoGitError {
            throw error
        } catch {
            throw .command(.cancelled)
        }
        throw .command(.cancelled)
    }

    // MARK: Engines

    private struct SearchOutcome {
        let engine: LeoSearchEngine
        let searchedFiles: Int?
        let isTruncated: Bool
        var cap: LeoSearchCapKind?
    }

    private func streamSearch(
        _ query: LeoSearchQuery, useRipgrep: Bool, publish: @Sendable (LeoSearchFileResult) -> Void
    ) async throws(LeoGitError) -> SearchOutcome {
        do throws(LeoGitError) {
            guard useRipgrep else { throw LeoGitError.command(.toolMissing("rg")) }
            return try await ripgrep(query, publish: publish)
        } catch {
            guard error == .command(.toolMissing("rg")) else { throw error }
            guard case .repository = try await repository() else { throw error }
            return try await gitGrep(query, publish: publish)
        }
    }

    private func ripgrep(
        _ query: LeoSearchQuery, publish: @Sendable (LeoSearchFileResult) -> Void
    ) async throws(LeoGitError) -> SearchOutcome {
        var parser = LeoRipgrepJSONParser()
        var cap = LeoSearchCap()
        var sawOutput = false
        func admit(_ files: [LeoSearchFileResult]) {
            for file in files { if let kept = cap.admit(file) { publish(kept) } }
        }
        let exit = try await drain(LeoSearchCommand.ripgrep(query, directory: directory)) { (chunk: Data) throws(LeoGitError) -> Bool in
            sawOutput = true
            admit(try parsing { try parser.consume(chunk) })
            return !cap.isTruncated
        }
        guard let exit else { return SearchOutcome(engine: .ripgrep, searchedFiles: nil, isTruncated: true, cap: cap.stoppedAt) }
        // 0 = matches, 1 = none, 2 = an error somewhere (maybe with partial results).
        if exit.status == 2, !sawOutput { throw .failed(status: 2, stderr: exit.stderr) }
        guard exit.status <= 2 else { throw .failed(status: exit.status, stderr: exit.stderr) }
        admit(try parsing { try parser.finish() })
        return SearchOutcome(engine: .ripgrep, searchedFiles: parser.summary?.searchedFiles, isTruncated: cap.isTruncated,
                             cap: cap.stoppedAt)
    }

    /// Two runs: the lines with their first column, then every match's text (`-o`). The lines run
    /// stops once it is past a cap; the `-o` run is then limited to the files that are kept.
    private func gitGrep(
        _ query: LeoSearchQuery, publish: @Sendable (LeoSearchFileResult) -> Void
    ) async throws(LeoGitError) -> SearchOutcome {
        var parser = LeoGitGrepParser()
        let lines = try await drain(LeoSearchCommand.gitGrep(query, directory: directory)) { (chunk: Data) throws(LeoGitError) -> Bool in
            try parsing { try parser.consumeLines(chunk) }
            return parser.lineCount <= LeoSearchQuery.maxMatches && parser.fileCount <= LeoSearchQuery.maxFiles
        }
        if let lines, lines.status != 0, lines.status != 1 { throw .failed(status: lines.status, stderr: lines.stderr) }
        let stoppedAtCap = lines == nil
        if stoppedAtCap { parser.discardPartialLine() }

        if let matchRun = matchRun(query, parser: parser, stoppedAtCap: stoppedAtCap, linesStatus: lines?.status) {
            let matches = try await drain(matchRun) { (chunk: Data) throws(LeoGitError) -> Bool in
                try parsing { try parser.consumeMatches(chunk) }
                return !parser.hasEveryFirstMatch
            }
            if let matches, matches.status != 0, matches.status != 1 {
                throw .failed(status: matches.status, stderr: matches.stderr)
            }
        }
        var cap = LeoSearchCap()
        for file in try parsing({ try parser.finish() }) {
            if let kept = cap.admit(file) { publish(kept) }
        }
        // The lines run stops past either cap; the file cap is the one it names when files lead.
        let linesCap: LeoSearchCapKind? = stoppedAtCap ? (parser.fileCount > LeoSearchQuery.maxFiles ? .files : .rows) : nil
        return SearchOutcome(engine: .gitGrep, searchedFiles: nil, isTruncated: stoppedAtCap || cap.isTruncated,
                             cap: cap.stoppedAt ?? linesCap)
    }

    /// The `-o` run, or nil when there is nothing to ask it: no lines, or no file it can name.
    private func matchRun(
        _ query: LeoSearchQuery, parser: LeoGitGrepParser, stoppedAtCap: Bool, linesStatus: Int32?
    ) -> LeoCommand? {
        guard stoppedAtCap else {
            return linesStatus == 0 ? LeoSearchCommand.gitGrep(query, directory: directory, onlyMatching: true) : nil
        }
        var cap = LeoSearchCap()
        let kept = parser.pendingResults().compactMap { cap.admit($0) }
        // A lossy name can't be named exactly, and past the budget the files keep no range: both
        // are still listed, as the parser lists any line whose `-o` record is missing.
        var budget = Self.literalPathspecBudget
        let paths = kept.filter { !$0.pathIsLossy }.map(\.path).prefix { path in
            budget -= path.utf8.count
            return budget >= 0
        }
        guard !paths.isEmpty else { return nil }
        return LeoSearchCommand.gitGrep(query, directory: directory, onlyMatching: true, literalPaths: Array(paths))
    }

    // MARK: Streaming

    /// Feeds `command`'s stdout to `consume` until it returns false or the command exits.
    /// Returns the exit, or nil when the run stopped early: `consume` asked to stop, or the
    /// output passed the stream ceiling (`.outputTooLarge`), which ends a search as truncated
    /// rather than failed. Returning lets go of the stream, which stops the command.
    func drain(
        _ command: LeoCommand, _ consume: (Data) throws(LeoGitError) -> Bool
    ) async throws(LeoGitError) -> (status: Int32, stderr: String)? {
        do {
            for try await event in runner.outputStream(command) {
                switch event {
                case .stdout(let chunk):
                    if try !consume(chunk) { return nil }
                case .exit(let status, let stderr):
                    return (status, stderr)
                }
            }
        } catch let error as LeoGitError {
            throw error
        } catch LeoCommandError.outputTooLarge {
            return nil
        } catch let error as LeoCommandError {
            throw .command(error)
        } catch {
            throw .command(.launchFailed("\(error)"))
        }
        // The stream ended without an exit: the consuming task was cancelled.
        throw .command(.cancelled)
    }
}
