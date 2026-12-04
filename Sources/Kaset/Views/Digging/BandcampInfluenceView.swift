import SwiftUI

struct BandcampInfluenceView: View {
    private let account = BandcampAccount.shared
    @State private var showsSignIn = false

    var body: some View {
        Group {
            if let fan = self.account.fan {
                BandcampInfluenceContent(fan: fan, model: .shared)
            } else if self.account.state == .unknown {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let reason = self.account.unreachableReason {
                BandcampUnreachableView(reason: reason)
            } else {
                ContentUnavailableView {
                    Label(String(localized: "Influence"), systemImage: BandcampSection.influence.icon)
                } description: {
                    Text(String(localized: "Sign in to Bandcamp to follow new releases from your artists and labels and find influences close to your taste."))
                } actions: {
                    Button(String(localized: "Sign in to Bandcamp")) {
                        self.showsSignIn = true
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
        .navigationTitle(String(localized: "Influence"))
        .sheet(isPresented: self.$showsSignIn) {
            BandcampSignInSheet()
        }
    }
}

private struct BandcampInfluenceContent: View {
    let fan: BandcampFan
    let model: BandcampInfluenceModel

    @AppStorage("bandcamp.influence.format") private var format: BandcampInfluenceFormatFilter = .all
    @AppStorage("bandcamp.influence.period") private var period: BandcampInfluencePeriod = .quarter
    @AppStorage("bandcamp.influence.source") private var source: BandcampInfluenceSourceFilter = .all
    @AppStorage("bandcamp.influence.unheardOnly") private var unheardOnly = false
    @State private var tagSlug: String?
    @State private var queueBuilder = BandcampReleaseQueueBuilder()
    @State private var expandedGroups: Set<BandcampInfluenceGroup> = []
    @State private var heardUndo: HeardUndo?
    @State private var dismissUndo: DismissUndo?
    @State private var followUndo: FollowUndo?

    private struct HeardUndo: Equatable {
        let id = UUID()
        let refs: [BandcampReleaseRef]
    }

    private struct DismissUndo: Equatable {
        let id = UUID()
        let candidate: BandcampInfluenceCandidate
    }

    private struct FollowUndo: Equatable {
        let id = UUID()
        let candidate: BandcampInfluenceCandidate
    }

    private static let groupPreviewCount = 12
    private static let undoDuration: Duration = .seconds(6)
    private static let candidateColumns = [GridItem(.adaptive(minimum: 280, maximum: 360), spacing: 18, alignment: .top)]

    private var filter: BandcampInfluenceFilter {
        BandcampInfluenceFilter(
            format: self.format,
            period: self.period,
            source: self.source,
            unheardOnly: self.unheardOnly,
            tagSlug: self.tagSlug
        )
    }

    var body: some View {
        let now = Date()
        let calendar = Calendar.current
        let filter = self.filter
        let inPeriod = self.model.releases.filter {
            BandcampInfluenceRanking.matches($0, filter: filter, isHeard: self.model.isHeard, now: now, calendar: calendar, ignoringHeard: true)
        }
        let unheardCount = inPeriod.count(where: { !self.model.isHeard($0) })
        let visible = BandcampInfluenceRanking.sorted(
            filter.unheardOnly ? inPeriod.filter { !self.model.isHeard($0) } : inPeriod,
            now: now
        )
        var tagFilter = filter
        tagFilter.tagSlug = nil
        tagFilter.unheardOnly = false
        let tagPool = self.model.releases.filter {
            BandcampInfluenceRanking.matches($0, filter: tagFilter, isHeard: self.model.isHeard, now: now, calendar: calendar)
        }

        return ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    self.header(proxy: proxy, inPeriod: inPeriod.count, unheard: unheardCount)
                    BandcampInfluenceFilterBar(
                        format: self.$format,
                        period: self.$period,
                        source: self.$source,
                        unheardOnly: self.$unheardOnly,
                        tagSlug: self.$tagSlug,
                        tags: BandcampInfluenceRanking.tagChips(tagPool, active: self.tagSlug, fallback: self.model.releases)
                    )
                    self.timeline(visible: visible, now: now, calendar: calendar)
                        .id("timeline")
                    self.influences
                        .id("influences")
                }
                .padding(BandcampLayout.pagePadding)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .task(id: self.fan.id) {
            await self.model.load(fan: self.fan)
        }
        .task(id: self.heardUndo?.id) {
            guard self.heardUndo != nil else { return }
            do {
                try await Task.sleep(for: Self.undoDuration)
            } catch {
                return
            }
            self.heardUndo = nil
        }
        .task(id: self.dismissUndo?.id) {
            guard self.dismissUndo != nil else { return }
            do {
                try await Task.sleep(for: Self.undoDuration)
            } catch {
                return
            }
            self.dismissUndo = nil
        }
        .task(id: self.followUndo?.id) {
            guard self.followUndo != nil else { return }
            do {
                try await Task.sleep(for: Self.undoDuration)
            } catch {
                return
            }
            self.followUndo = nil
        }
    }

    private func header(proxy: ScrollViewProxy, inPeriod: Int, unheard: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(String(localized: "Releases from the \(self.model.followed.count) artists and labels you follow, and the influences closest to your taste."))
                .foregroundStyle(.secondary)
            HStack(spacing: 10) {
                Text(String(localized: "\(self.model.followed.count) followed · \(inPeriod) in this period · \(unheard) unheard"))
                    .font(.callout.weight(.medium))
                    .monospacedDigit()
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .compatGlass(in: .capsule)
                if let updated = self.model.lastUpdated {
                    Text(String(localized: "Updated \(Self.relative(updated))"))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Button(String(localized: "Follow feed")) {
                    withAnimation(AppAnimation.quick) {
                        proxy.scrollTo("timeline", anchor: .top)
                    }
                }
                .buttonStyle(.bordered)
                Button(String(localized: "Influences")) {
                    withAnimation(AppAnimation.quick) {
                        proxy.scrollTo("influences", anchor: .top)
                    }
                }
                .buttonStyle(.bordered)
                Button(String(localized: "Refresh")) {
                    Task {
                        await self.model.refresh(fan: self.fan)
                    }
                }
                .buttonStyle(.bordered)
                .disabled(self.model.isLoading)
            }
            self.status
            if self.model.followedLimitReached {
                Text(String(localized: "Only the first \(BandcampInfluenceModel.followedLimit) pages you follow are checked."))
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
    }

    @ViewBuilder
    private var status: some View {
        if self.model.throttled {
            Label(String(localized: "Bandcamp is slowing us down. Retrying…"), systemImage: "tortoise")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        switch self.model.phase {
        case let .loading(done, total) where total > 0:
            HStack(spacing: 10) {
                ProgressView(value: Double(done), total: Double(max(total, 1)))
                    .frame(width: 120)
                Text(String(localized: "Checking \(done) of \(total) followed pages…"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        case let .failed(message):
            Label(message, systemImage: "exclamationmark.triangle")
                .font(.callout)
                .foregroundStyle(.secondary)
        case .idle, .loading, .loaded:
            EmptyView()
        }
    }

    private func timeline(visible: [BandcampInfluenceRelease], now: Date, calendar: Calendar) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(String(localized: "New from who you follow"))
                .font(.title2.weight(.bold))
            if !visible.isEmpty {
                HStack(spacing: 10) {
                    BandcampPlayAllBar(releases: visible.map { $0.item(now: now) }, builder: self.queueBuilder)
                    Button {
                        let changed = self.model.markAllHeard(visible)
                        if !changed.isEmpty {
                            self.heardUndo = HeardUndo(refs: changed)
                        }
                    } label: {
                        Label(String(localized: "Mark all as heard"), systemImage: "checkmark.circle")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                }
            }
            if let undo = self.heardUndo {
                HStack(spacing: 10) {
                    Text(String(localized: "\(undo.refs.count) marked as heard"))
                        .font(.callout)
                    Button(String(localized: "Undo")) {
                        self.model.undoHeard(undo.refs)
                        self.heardUndo = nil
                    }
                    .buttonStyle(.link)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .compatGlass(in: .capsule)
                .transition(.opacity)
            }
            if visible.isEmpty {
                self.emptyTimeline
            } else {
                self.groups(visible: visible, now: now, calendar: calendar)
            }
        }
        .animation(AppAnimation.quick, value: self.heardUndo)
    }

    @ViewBuilder
    private var emptyTimeline: some View {
        if case .failed = self.model.phase, self.model.releases.isEmpty {
            EmptyView()
        } else if self.model.releases.isEmpty, self.model.isLoading || self.model.phase == .idle {
            BandcampGridSkeleton(count: 8)
        } else if self.model.followed.isEmpty, !self.model.isLoading {
            Text(String(localized: "You don't follow any artist or label yet."))
                .foregroundStyle(.secondary)
        } else if self.model.releases.isEmpty, !self.model.isLoading {
            Text(String(localized: "No recent release from the pages you follow."))
                .foregroundStyle(.secondary)
        } else if !self.model.releases.isEmpty {
            Text(String(localized: "Nothing new in this period."))
                .foregroundStyle(.secondary)
        }
    }

    private func groups(visible: [BandcampInfluenceRelease], now: Date, calendar: Calendar) -> some View {
        LazyVStack(alignment: .leading, spacing: 18, pinnedViews: [.sectionHeaders]) {
            ForEach(BandcampInfluenceRanking.group(visible, now: now, calendar: calendar)) { entry in
                let expanded = self.expandedGroups.contains(entry.group)
                let shown = expanded ? entry.releases : Array(entry.releases.prefix(Self.groupPreviewCount))
                Section {
                    LazyVGrid(columns: BandcampLayout.gridColumns, alignment: .leading, spacing: BandcampLayout.gridSpacing) {
                        ForEach(shown) { release in
                            let item = release.item(now: now)
                            NavigationLink(value: item.route) {
                                BandcampInfluenceReleaseCard(
                                    release: release,
                                    item: item,
                                    isHeard: self.model.isHeard(release),
                                    isMarkedHeard: self.model.isMarkedHeard(release),
                                    isOwned: self.model.isOwned(release),
                                    dimsHeard: !self.unheardOnly
                                ) { heard in
                                    self.model.setHeard(heard, release: release)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    let remaining = entry.releases.count - shown.count
                    if remaining > 0 {
                        Button(String(localized: "Show \(remaining) more")) {
                            withAnimation(AppAnimation.quick) {
                                _ = self.expandedGroups.insert(entry.group)
                            }
                        }
                        .buttonStyle(.bordered)
                    }
                } header: {
                    HStack(spacing: 8) {
                        Text(entry.group.title)
                        Text(entry.releases.count, format: .number)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    .font(.title3.weight(.semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .compatGlass(in: .capsule)
                    .padding(.vertical, 4)
                }
            }
        }
    }

    private var influences: some View {
        let shown = self.model.visibleCandidates.filter { self.source.accepts(isLabel: $0.isLabel) }
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Text(String(localized: "Influences to follow"))
                    .font(.title2.weight(.bold))
                if self.model.candidatesLoading, !shown.isEmpty {
                    ProgressView()
                        .controlSize(.small)
                }
            }
            Text(String(localized: "Ranked by how strongly your records, labels and follows point to them."))
                .foregroundStyle(.secondary)
            if let undo = self.dismissUndo {
                HStack(spacing: 10) {
                    Text(String(localized: "\(undo.candidate.name) hidden"))
                        .font(.callout)
                    Button(String(localized: "Undo")) {
                        self.model.undoDismiss(undo.candidate)
                        self.dismissUndo = nil
                    }
                    .buttonStyle(.link)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .compatGlass(in: .capsule)
                .transition(.opacity)
            }
            if let undo = self.followUndo {
                HStack(spacing: 10) {
                    Text(String(localized: "Now following \(undo.candidate.name)"))
                        .font(.callout)
                    Button(String(localized: "Undo")) {
                        Task {
                            if await self.model.undoFollow(undo.candidate) {
                                self.followUndo = nil
                            }
                        }
                    }
                    .buttonStyle(.link)
                    .disabled(!self.model.canUndoFollow(undo.candidate))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .compatGlass(in: .capsule)
                .transition(.opacity)
            }
            if shown.isEmpty, self.model.candidatesLoading || (self.model.isLoading && self.model.candidates.isEmpty) {
                LazyVGrid(columns: Self.candidateColumns, alignment: .leading, spacing: 18) {
                    ForEach(0 ..< 6, id: \.self) { _ in
                        BandcampInfluenceCandidateSkeleton()
                    }
                }
            } else if shown.isEmpty {
                Text(String(localized: "No influence to suggest yet. Buy, wishlist or follow a few records first."))
                    .foregroundStyle(.secondary)
            } else {
                LazyVGrid(columns: Self.candidateColumns, alignment: .leading, spacing: 18) {
                    ForEach(shown) { candidate in
                        BandcampInfluenceCandidateCard(
                            candidate: candidate,
                            model: self.model,
                            onFollowed: {
                                withAnimation(AppAnimation.quick) {
                                    self.followUndo = FollowUndo(candidate: candidate)
                                }
                            },
                            onDismiss: {
                                withAnimation(AppAnimation.quick) {
                                    self.model.dismiss(candidate)
                                    self.dismissUndo = DismissUndo(candidate: candidate)
                                }
                            }
                        )
                    }
                }
            }
        }
        .animation(AppAnimation.quick, value: self.dismissUndo)
        .animation(AppAnimation.quick, value: self.followUndo)
    }

    private static func relative(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return formatter.localizedString(for: date, relativeTo: Date())
    }
}

private struct BandcampInfluenceCandidateSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                SkeletonView.circle
                    .frame(width: 64, height: 64)
                VStack(alignment: .leading, spacing: 6) {
                    SkeletonView.rectangle(cornerRadius: 3)
                        .frame(width: 140, height: 14)
                    SkeletonView.rectangle(cornerRadius: 3)
                        .frame(width: 90, height: 11)
                }
            }
            ForEach(0 ..< 2, id: \.self) { _ in
                SkeletonView.rectangle(cornerRadius: 3)
                    .frame(height: 11)
                    .padding(.trailing, 40)
            }
            HStack(spacing: 8) {
                SkeletonView.capsule
                    .frame(width: 90, height: 26)
                SkeletonView.capsule
                    .frame(width: 80, height: 26)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .compatGlass(in: .rect(cornerRadius: 16))
        .accessibilityHidden(true)
    }
}
