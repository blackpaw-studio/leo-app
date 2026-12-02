import Foundation
import LeoKit

/// The daemon's sidebar sections in the feed. A hello (and a gap, which means
/// events were missed) fetches the layout when the daemon advertises
/// `sidebar_layout`; a `sidebar_layout_changed` event carries the whole layout.
/// Both go through `LeoSectionLayout.adopting`, so only a higher rev is passed
/// on. A daemon with no layout (404/503) is reported as nil: unsupported, and
/// the sidebar keeps its local Pinned.
extension LeoSidebarFeed {
    func receiveSectionLayoutHello() {
        guard daemonFeatures.contains(.sidebarLayout) else {
            // A daemon that lost the feature (downgrade, reconnect to an older
            // one): fall back to the local Pinned.
            retractSectionLayout()
            return
        }
        fetchSectionLayout()
    }

    func receiveSectionLayoutGap() {
        fetchSectionLayout()
    }

    func receiveSectionLayoutEvent(_ incoming: LeoSectionLayout) {
        guard daemonFeatures.contains(.sidebarLayout) else { return }
        adoptSectionLayout(incoming)
    }

    /// Connection or host change: the next hello fetches it again.
    func resetSectionLayout() {
        sectionLayoutFetch?.cancel()
        sectionLayoutFetch = nil
        sectionLayout = nil
    }

    private func retractSectionLayout() {
        sectionLayoutFetch?.cancel()
        sectionLayoutFetch = nil
        sectionLayout = nil
        guard hasDeliveredSectionLayout else { return }
        deliverSectionLayout(nil, host: connectionHost)
    }

    private func fetchSectionLayout() {
        guard daemonFeatures.contains(.sidebarLayout), let client = daemon as? any LeoSectionLayoutClient else { return }
        let host = connectionHost
        let generation = connectionGeneration
        sectionLayoutFetch?.cancel()
        sectionLayoutFetch = Task { [weak self] in
            let fetched: LeoSectionLayout??
            do {
                fetched = .some(try await client.fetchLayout())
            } catch {
                Self.logger.error("fetchLayout failed: \(error.localizedDescription, privacy: .public)")
                fetched = nil
            }
            guard !Task.isCancelled, let fetched else { return }
            await self?.finishSectionLayoutFetch(fetched, host: host, generation: generation)
        }
    }

    private func finishSectionLayoutFetch(_ fetched: LeoSectionLayout?, host: LeoHostID, generation: Int) {
        guard running, host == connectionHost, generation == connectionGeneration else { return }
        guard let fetched else {
            // Unsupported: report it, so the model keeps its local Pinned.
            sectionLayout = nil
            deliverSectionLayout(nil, host: host)
            return
        }
        adoptSectionLayout(fetched)
    }

    private func adoptSectionLayout(_ incoming: LeoSectionLayout) {
        let adopted = sectionLayout.map { $0.adopting(incoming) } ?? incoming
        guard adopted != sectionLayout else { return }
        sectionLayout = adopted
        deliverSectionLayout(adopted, host: connectionHost)
    }

    private func deliverSectionLayout(_ layout: LeoSectionLayout?, host: LeoHostID) {
        hasDeliveredSectionLayout = layout != nil
        let deliver = onSectionLayout
        Task { await deliver(host, layout) }
    }
}
