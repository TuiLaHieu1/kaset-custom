import SwiftUI

// MARK: - YouTubeWatchView

/// Watch page for a YouTube video: the extracted video surface with native
/// controls, metadata, and the related list.
///
/// The surface is the singleton `YouTubeWatchWebView`, docked here while
/// this view owns it. Navigating away while playing hands the surface off
/// to the floating window (`YouTubeVideoWindowController`).
struct YouTubeWatchView: View {
    static let brandAccent = PackageResourceLookup.brandAccent

    let video: YouTubeVideo

    @Environment(AuthService.self) private var authService
    @Environment(AccountService.self) private var accountService
    @Environment(YouTubePlayerService.self) private var youtubePlayer
    @State private var viewModel: YouTubeWatchViewModel

    init(video: YouTubeVideo, client: any YouTubeClientProtocol) {
        self.video = video
        self._viewModel = State(
            initialValue: YouTubeWatchViewModel(video: video, client: client)
        )
    }

    private enum WatchInspectorTab: String, CaseIterable {
        case related
        case chapters
    }

    @State private var commentDraft = ""
    @State private var settings = SettingsManager.shared
    @State private var isVideoControlsRegionOnScreen = true
    @State private var watchInspectorTab: WatchInspectorTab = .related

    /// The ambient backdrop style to render: the user's chosen style, or `.off`
    /// when they've disabled the feature in Settings → YouTube.
    private var ambientStyle: AmbientBackdropStyle {
        self.settings.resolvedAmbientStyle
    }

    private var askAccountScope: YouTubeAskAccountScopeObservation {
        YouTubeAskAccountScopeObservation(
            authenticationGeneration: self.authService.accountIdentityGeneration,
            hasPersonalAccount: self.authService.hasPersonalAccount,
            accountScopeID: self.accountService.currentAccountScopeID,
            isPrimaryAccount: self.accountService.currentAccount?.isPrimary,
            verifiedIdentitySequence: self.accountService.verifiedIdentitySequence
        )
    }

    var body: some View {
        GeometryReader { viewport in
            let relatedWidth = Self.responsiveRelatedWidth(for: viewport.size.width)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    self.videoSurface
                        .onGeometryChange(for: Bool.self) { [bottomInset = self.bottomPlayerBarHeight] proxy in
                            YouTubeInlineControlsVisibility.isControlsRegionVisible(
                                videoSize: proxy.size,
                                visibleBounds: proxy.bounds(of: .scrollView),
                                bottomInset: bottomInset
                            )
                        } action: { isVisible in
                            self.isVideoControlsRegionOnScreen = isVisible
                        }

                    // Below the video: title/metadata + chapters/comments down the
                    // left, the related rail down the right with responsive width.
                    HStack(alignment: .top, spacing: 24) {
                        VStack(alignment: .leading, spacing: 16) {
                            self.metadataSection

                            if !self.viewModel.data.chapters.isEmpty {
                                Divider()

                                self.chaptersSection
                            }

                            Divider()

                            self.commentsSection
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        self.relatedColumn
                            .frame(width: relatedWidth)
                    }
                }
                .padding(.vertical, 20)
                .detailScrollContentInset()
            }
        }
        // Leaf-isolated ambient backdrop: reads `youtubePlayer.progress` only inside
        // its own leaf view so 4–10 Hz playback ticks never invalidate `YouTubeWatchView.body`.
        .background {
            YouTubeWatchAmbientBackdropLeaf(
                videoId: self.video.videoId,
                thumbnailURL: self.video.thumbnailURL,
                style: self.ambientStyle
            )
            .ignoresSafeArea()
        }
        // The in-page metadata shows the title; keep the bar clean.
        .navigationTitle(String(localized: ""))
        // Let the ambient reach under the nav bar, like the other accent pages.
        .toolbarBackgroundVisibility(.hidden, for: .automatic)
        .toolbar {
            if self.viewModel.ask.isAvailable {
                ToolbarItem(placement: .primaryAction) {
                    YouTubeAskToolbarButton(viewModel: self.viewModel.ask)
                }
            }
        }
        .overlay {
            YouTubeWatchAskOverlayLeaf(
                videoId: self.video.videoId,
                viewModel: self.viewModel.ask
            )
        }
        .youtubeAskAccessibilityAnnouncements(viewModel: self.viewModel.ask)
        .task {
            self.startOrAdoptPlayback()
        }
        .task(id: self.askAccountScope) {
            let accountScope = self.askAccountScope
            await self.viewModel.load(accountScope: accountScope)
            YouTubeWatchPlaybackLifecycle.synchronizeLoadedData(
                videoId: self.video.videoId,
                player: self.youtubePlayer,
                data: self.viewModel.data
            )
        }
        .onDisappear {
            self.viewModel.cancel()
            self.youtubePlayer.inlineSurfaceWillDisappear(videoId: self.video.videoId)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .youtubePlayerBarInset(isHidden: self.showsControlsOnVideo)
    }

    /// Computes a proportional width for the right-hand Related rail (`~35%` of
    /// available content width, clamped between `256pt` and `360pt`) so the
    /// primary left column retains `~65%` at the `980pt` minimum window width.
    private static func responsiveRelatedWidth(for viewportWidth: CGFloat) -> CGFloat {
        let usableWidth = max(560, viewportWidth - 72)
        return min(360, max(256, (usableWidth * 0.35).rounded()))
    }

    // MARK: - Video Surface

    /// Whether this view currently presents the live playback surface.
    private var presentsLiveSurface: Bool {
        self.youtubePlayer.currentVideo?.videoId == self.video.videoId
            && self.youtubePlayer.surfaceLocation == .inline
    }

    /// Whether the active playback is in the loading / buffering stage before ready media arrives.
    private var isPlaybackLoading: Bool {
        guard self.youtubePlayer.currentVideo?.videoId == self.video.videoId else {
            return false
        }
        return self.youtubePlayer.isPlaybackLoading
    }

    /// Whether the player controls sit on the docked video instead of the
    /// bottom bar (Settings → YouTube → Show Controls on Video). Only while the
    /// strip they occupy is on screen: scrolled down to the comments, or with a
    /// tall video's bottom edge below the fold, the bottom bar takes them back
    /// so exactly one bar is reachable at a time. Ask Gemini disables and
    /// covers the page, so the bottom bar (outside both) takes over while it's
    /// open.
    private var showsControlsOnVideo: Bool {
        self.settings.showYouTubeControlsOnVideo
            && self.presentsLiveSurface
            && self.isVideoControlsRegionOnScreen
            && !self.viewModel.ask.isExpanded
    }

    /// Height of the bottom bar inset while it is shown.
    private var bottomPlayerBarHeight: CGFloat {
        self.showsControlsOnVideo ? 0 : YouTubeInlineControlsVisibility.controlsRegionHeight
    }

    /// Whether this view's video is currently playing in the floating window.
    private var playsInFloatingWindow: Bool {
        self.youtubePlayer.currentVideo?.videoId == self.video.videoId
            && self.youtubePlayer.surfaceLocation == .floating
    }

    @ViewBuilder
    private var videoSurface: some View {
        if self.presentsLiveSurface {
            // Clean video surface — playback is controlled from the Liquid
            // Glass player bar, at the bottom of the window or on the video.
            YouTubeWatchSurfaceView(isFullScreen: false)
                .accessibilityIdentifier(AccessibilityID.YouTubeContent.watchSurface)
                .aspectRatio(16 / 9, contentMode: .fit)
                .overlay {
                    if self.isPlaybackLoading {
                        YouTubeWatchLoadingOverlay(thumbnailURL: self.video.thumbnailURL)
                            .transition(.opacity)
                    }
                }
                .animation(.easeInOut(duration: 0.3), value: self.isPlaybackLoading)
                .youtubeInlineVideoControls(isEnabled: self.showsControlsOnVideo)
                .clipShape(.rect(cornerRadius: 12))
        } else if self.playsInFloatingWindow {
            // Native PiP-style placeholder while the video plays in the
            // pop-out window.
            Rectangle()
                .fill(.black)
                .aspectRatio(16 / 9, contentMode: .fit)
                .overlay {
                    VStack(spacing: 12) {
                        Image(systemName: "pip.exit")
                            .font(.system(size: 40))
                            .foregroundStyle(.white.opacity(0.7))
                        Text("This video is playing in the pop-out player.", comment: "Watch view placeholder while popped out")
                            .font(.callout)
                            .foregroundStyle(.white.opacity(0.7))
                        Button {
                            self.youtubePlayer.dockInline()
                            HapticService.toggle()
                        } label: {
                            Text("Move Video Here", comment: "Button that docks the popped-out video back inline")
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .buttonStyle(.bordered)
                        .tint(.white)
                        .accessibilityIdentifier(AccessibilityID.YouTubeContent.watchMoveHere)
                    }
                }
                .clipShape(.rect(cornerRadius: 12))
                .accessibilityIdentifier(AccessibilityID.YouTubeContent.watchSurface)
        } else {
            Button {
                self.startOrAdoptPlayback()
            } label: {
                if self.isPlaybackLoading {
                    YouTubeWatchLoadingOverlay(thumbnailURL: self.video.thumbnailURL)
                        .aspectRatio(16 / 9, contentMode: .fit)
                        .clipShape(.rect(cornerRadius: 12))
                } else {
                    CachedAsyncImage(
                        url: self.video.thumbnailURL,
                        targetSize: CGSize(width: 1280, height: 720)
                    ) { image in
                        image
                            .resizable()
                            .scaledToFill()
                    } placeholder: {
                        Rectangle().fill(.black)
                    }
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .overlay {
                        Image(systemName: "play.circle.fill")
                            .font(.system(size: 56))
                            .foregroundStyle(.white.opacity(0.9))
                            .shadow(radius: 8)
                    }
                    .clipShape(.rect(cornerRadius: 12))
                    .contentShape(Rectangle())
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(String(localized: "Play video"))
            .accessibilityIdentifier(AccessibilityID.YouTubeContent.watchSurface)
        }
    }

    /// Starts playback of this view's video, or adopts the surface if this
    /// video is already playing (e.g. docking back from the floating window).
    private func startOrAdoptPlayback(startAt: Double? = nil) {
        YouTubeWatchPlaybackLifecycle.presentSurface(
            video: self.video,
            player: self.youtubePlayer,
            usesCookieFreeDataStore: self.authService.shouldUseCookieFreePlaybackDataStore,
            startAt: startAt,
            data: self.viewModel.data
        )
    }

    // MARK: - Metadata

    private var metadataSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(self.viewModel.data.videoTitle ?? self.video.title)
                .font(.title2.bold())
                .lineLimit(3)

            let meta = [
                self.viewModel.data.viewCountText ?? self.video.viewCountText,
                self.viewModel.data.publishedText ?? self.video.publishedText,
            ].compactMap(\.self)
            if !meta.isEmpty {
                Text(meta.joined(separator: " · "))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            if let channel = self.viewModel.data.channel {
                HStack(spacing: 12) {
                    NavigationLink(value: YouTubeRoute.channel(channelId: channel.channelId)) {
                        HStack(spacing: 10) {
                            CachedAsyncImage(
                                url: channel.thumbnailURL,
                                targetSize: CGSize(width: 36, height: 36)
                            ) { image in
                                image
                                    .resizable()
                                    .scaledToFill()
                            } placeholder: {
                                Circle().fill(.quaternary)
                            }
                            .frame(width: 36, height: 36)
                            .clipShape(.circle)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(channel.name)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(.primary)
                                if let subscriberCountText = channel.subscriberCountText {
                                    Text(subscriberCountText)
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if self.hasPersonalAccount {
                        self.subscribeButton
                    }

                    Spacer(minLength: 0)

                    self.watchActionPills
                }
            }
        }
    }

    private var watchActionPills: some View {
        HStack(spacing: 8) {
            if self.hasPersonalAccount {
                HStack(spacing: 2) {
                    Button {
                        Task { await self.youtubePlayer.toggleLike() }
                    } label: {
                        Image(systemName: self.youtubePlayer.currentRating == .like ? "hand.thumbsup.fill" : "hand.thumbsup")
                            .font(.system(size: 13))
                            .foregroundStyle(self.youtubePlayer.currentRating == .like ? Self.brandAccent : .primary)
                            .frame(width: 30, height: 30)
                    }
                    .buttonStyle(.plain)
                    .help(String(localized: "Like"))

                    Divider().frame(height: 14)

                    Button {
                        Task { await self.youtubePlayer.toggleDislike() }
                    } label: {
                        Image(systemName: self.youtubePlayer.currentRating == .dislike ? "hand.thumbsdown.fill" : "hand.thumbsdown")
                            .font(.system(size: 13))
                            .foregroundStyle(self.youtubePlayer.currentRating == .dislike ? Self.brandAccent : .primary)
                            .frame(width: 30, height: 30)
                    }
                    .buttonStyle(.plain)
                    .help(String(localized: "Dislike"))
                }
                .padding(.horizontal, 4)
                .background(.quaternary.opacity(0.45), in: Capsule())

                Button {
                    Task { await self.youtubePlayer.toggleWatchLater() }
                } label: {
                    Image(systemName: self.youtubePlayer.isInWatchLater ? "clock.fill" : "clock")
                        .font(.system(size: 13))
                        .foregroundStyle(self.youtubePlayer.isInWatchLater ? Self.brandAccent : .primary)
                        .frame(width: 30, height: 30)
                        .background(.quaternary.opacity(0.45), in: Circle())
                }
                .buttonStyle(.plain)
                .help(String(localized: "Add to Watch Later"))
            }

            if self.youtubePlayer.currentVideo?.videoId == self.video.videoId {
                Button {
                    guard !self.youtubePlayer.isWindowFullscreen else { return }
                    HapticService.toggle()
                    self.youtubePlayer.exitFullScreenVideo()
                    if self.youtubePlayer.surfaceLocation == .floating {
                        self.youtubePlayer.requestPopIn()
                    } else {
                        self.youtubePlayer.popOutToWindow()
                    }
                } label: {
                    Image(systemName: self.youtubePlayer.surfaceLocation == .floating ? "pip.exit" : "pip.enter")
                        .font(.system(size: 13))
                        .foregroundStyle(self.youtubePlayer.surfaceLocation == .floating ? Self.brandAccent : .primary)
                        .frame(width: 30, height: 30)
                        .background(.quaternary.opacity(0.45), in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(self.youtubePlayer.isWindowFullscreen)
                .help(String(localized: "Picture in Picture (⌘P)"))
            }
        }
    }

    private var subscribeButton: some View {
        Button {
            Task {
                await self.viewModel.toggleSubscribed()
            }
        } label: {
            Text(
                self.viewModel.isSubscribed
                    ? String(localized: "Subscribed")
                    : String(localized: "Subscribe")
            )
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(self.viewModel.isSubscribed ? AnyShapeStyle(.primary) : AnyShapeStyle(.white))
            .padding(.horizontal, 16)
            // Same height as the avatar / name + subscriber-count block.
            .frame(height: 36)
            .compatGlass(
                interactive: true,
                tint: self.viewModel.isSubscribed ? nil : Self.brandAccent,
                in: Capsule()
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(AccessibilityID.YouTubeContent.subscribeButton)
    }

    // MARK: - Chapters

    private var chaptersSection: some View {
        let chapters = self.viewModel.data.chapters

        return VStack(alignment: .leading, spacing: 10) {
            Text("Chapters", comment: "Video chapters section header")
                .font(.title3.bold())

            CarouselShelf(
                accessibilityLabel: String(localized: "Video chapters"),
                pageFraction: 0.82,
                showsControls: true,
                controlVerticalAlignment: .center,
                contentInset: 0
            ) {
                LazyHStack(alignment: .top, spacing: 10) {
                    ForEach(Array(chapters.enumerated()), id: \.element.id) { index, chapter in
                        let nextStartTime = (index + 1 < chapters.count) ? chapters[index + 1].startTime : nil
                        ChapterCardProgressLeaf(
                            videoId: self.video.videoId,
                            chapter: chapter,
                            nextChapterStartTime: nextStartTime,
                            isDisabled: !self.canSeekToChapter(chapter),
                            onSeek: { self.seekToChapter(chapter) }
                        )
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .accessibilityIdentifier(AccessibilityID.YouTubeContent.chaptersSection)
    }

    private func seekToChapter(_ chapter: YouTubeChapter) {
        guard self.canSeekToChapter(chapter) else { return }
        if self.youtubePlayer.currentVideo?.videoId != self.video.videoId {
            self.startOrAdoptPlayback(startAt: chapter.startTime)
            return
        }
        self.youtubePlayer.seek(to: chapter.startTime)
    }

    private func canSeekToChapter(_ chapter: YouTubeChapter) -> Bool {
        if let chapterVideoId = chapter.videoId, chapterVideoId != self.video.videoId {
            return false
        }
        guard self.youtubePlayer.currentVideo?.videoId == self.video.videoId else {
            return true
        }
        return self.youtubePlayer.duration > 0
            && !self.youtubePlayer.isPlaybackLoading
            && !self.youtubePlayer.isShowingAd
    }

    // MARK: - Related Column

    private var relatedColumn: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !self.viewModel.data.chapters.isEmpty {
                Picker("", selection: self.$watchInspectorTab) {
                    Text("Related", comment: "Related videos section header")
                        .tag(WatchInspectorTab.related)
                    Text("Chapters", comment: "Video chapters section header")
                        .tag(WatchInspectorTab.chapters)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            } else {
                Text("Related", comment: "Related videos section header")
                    .font(.title3.bold())
            }

            if self.watchInspectorTab == .chapters, !self.viewModel.data.chapters.isEmpty {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(self.viewModel.data.chapters.enumerated()), id: \.element.id) { index, chapter in
                        let nextStartTime = (index + 1 < self.viewModel.data.chapters.count)
                            ? self.viewModel.data.chapters[index + 1].startTime
                            : nil
                        ChapterCardProgressLeaf(
                            videoId: self.video.videoId,
                            chapter: chapter,
                            nextChapterStartTime: nextStartTime,
                            isDisabled: !self.canSeekToChapter(chapter),
                            onSeek: { self.seekToChapter(chapter) }
                        )
                    }
                }
            } else {
                self.relatedVideosList
            }
        }
    }

    @ViewBuilder
    private var relatedVideosList: some View {

            switch self.viewModel.loadingState {
            case .idle, .loading:
                ForEach(0 ..< 5, id: \.self) { _ in
                    HStack(spacing: 12) {
                        SkeletonView.rectangle(cornerRadius: 8)
                            .frame(width: 140, height: 79)
                        VStack(alignment: .leading, spacing: 6) {
                            SkeletonView.rectangle(cornerRadius: 4)
                                .frame(width: 160, height: 12)
                            SkeletonView.rectangle(cornerRadius: 4)
                                .frame(width: 100, height: 10)
                        }
                        Spacer(minLength: 0)
                    }
                }
                .accessibilityHidden(true)
            case let .error(error):
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text(error.message)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    Button(String(localized: "Retry")) {
                        let accountScope = self.askAccountScope
                        Task {
                            await self.viewModel.load(accountScope: accountScope)
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                .padding(12)
                .background(.quaternary.opacity(0.35), in: .rect(cornerRadius: 12, style: .continuous))
            case .loaded, .loadingMore:
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(self.viewModel.data.related) { related in
                        NavigationLink(value: YouTubeRoute.watch(related)) {
                            RelatedVideoRow(video: related)
                        }
                        .buttonStyle(.interactiveRow)
                    }
                    if let continuation = self.viewModel.data.relatedContinuation {
                        if self.viewModel.didFailLoadingRelated {
                            Button(String(localized: "Retry")) {
                                Task { await self.viewModel.loadMoreRelated() }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .frame(maxWidth: .infinity)
                        } else {
                            ProgressView()
                                .controlSize(.small)
                                .frame(maxWidth: .infinity)
                                .task(id: continuation) {
                                    await self.viewModel.loadMoreRelated()
                                }
                        }
                    }
                }
            }
        }

    // MARK: - Comments

    private var commentsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Comments", comment: "Comments section header")
                .font(.title3.bold())

            self.commentComposer

            if self.viewModel.comments.isEmpty, !self.viewModel.isLoadingComments {
                Text("No comments yet.", comment: "Empty comments section")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                LazyVStack(alignment: .leading, spacing: 16) {
                    ForEach(self.viewModel.comments) { comment in
                        CommentThread(comment: comment, viewModel: self.viewModel, allowsActions: self.hasPersonalAccount)
                    }
                }
            }

            if self.viewModel.isLoadingComments {
                ProgressView()
                    .controlSize(.small)
                    .frame(maxWidth: .infinity)
            } else if self.viewModel.canLoadMoreComments {
                Button {
                    Task {
                        await self.viewModel.loadMoreComments()
                    }
                } label: {
                    Text("Show more comments", comment: "Load more comments button")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background(Self.brandAccent, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .accessibilityIdentifier(AccessibilityID.YouTubeContent.commentsSection)
    }

    private var commentComposer: some View {
        HStack(spacing: 10) {
            TextField(
                self.hasPersonalAccount && self.viewModel.canComment
                    ? String(localized: "Add a comment…")
                    : String(localized: "Sign in to comment"),
                text: self.$commentDraft
            )
            .textFieldStyle(.plain)
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background(.quaternary.opacity(0.5), in: Capsule())
            .disabled(!self.hasPersonalAccount || !self.viewModel.canComment)
            .onSubmit {
                self.submitComment()
            }
            .accessibilityIdentifier(AccessibilityID.YouTubeContent.commentField)

            Button {
                self.submitComment()
            } label: {
                Group {
                    if self.viewModel.isPostingComment {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "paperplane.fill")
                            .font(.system(size: 12, weight: .semibold))
                    }
                }
                .frame(width: 30, height: 30)
                .foregroundStyle(self.hasCommentDraft ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
                .compatGlass(
                    interactive: true,
                    tint: self.hasCommentDraft && self.viewModel.canComment ? Self.brandAccent : nil,
                    in: Circle()
                )
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(
                !self.hasPersonalAccount
                    || !self.viewModel.canComment
                    || self.viewModel.isPostingComment
                    || self.commentDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            )
            .accessibilityLabel(String(localized: "Post comment"))
            .accessibilityIdentifier(AccessibilityID.YouTubeContent.commentPostButton)
        }
    }

    private var hasPersonalAccount: Bool {
        self.authService.hasPersonalAccount
    }

    /// Whether the composer holds postable text (drives the send accent).
    private var hasCommentDraft: Bool {
        !self.commentDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func submitComment() {
        let draft = self.commentDraft
        Task {
            if await self.viewModel.postComment(text: draft) {
                self.commentDraft = ""
            }
        }
    }
}
