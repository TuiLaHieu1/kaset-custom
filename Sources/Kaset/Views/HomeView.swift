import SwiftUI

/// Home view displaying personalized content sections.
struct HomeView: View {
    @State var viewModel: HomeViewModel
    @Environment(PlayerService.self) private var playerService
    @Environment(FavoritesManager.self) private var favoritesManager
    @Environment(AuthService.self) private var authService
    @State private var navigationPath = NavigationPath()
    @State private var networkMonitor = NetworkMonitor.shared

    var body: some View {
        NavigationStack(path: self.$navigationPath) {
            Group {
                if !self.networkMonitor.isConnected {
                    ErrorView(
                        title: String(localized: "No Connection"),
                        message: String(localized: "Please check your internet connection and try again.")
                    ) {
                        Task { await self.viewModel.refresh() }
                    }
                } else {
                    switch self.viewModel.loadingState {
                    case .idle, .loading:
                        HomeLoadingView()
                    case .loaded, .loadingMore:
                        self.contentView
                    case let .error(error):
                        ErrorView(error: error) {
                            Task { await self.viewModel.refresh() }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .localizedNavigationTitle("Home")
            .navigationDestinations(client: self.viewModel.client)
            .playerBarMusicNavigation(path: self.$navigationPath)
        }
        .playerBarMusicNavigation(path: self.$navigationPath)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            PlayerBar()
                .playerBarMusicNavigation(path: self.$navigationPath)
        }
        .onAppear {
            if self.viewModel.loadingState == .idle {
                Task {
                    await self.viewModel.load()
                }
            }
        }
        .popsNavigationStackOnSidebarReselect(path: self.$navigationPath, for: .home)
    }

    // MARK: - Views

    private var contentView: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 32) {
                // Favorites section (hidden when empty)
                if self.authService.hasPersonalAccount, self.favoritesManager.isVisible {
                    FavoritesSection(
                        onNavigate: { destination in
                            if let playlist = destination as? Playlist {
                                self.navigationPath.append(playlist)
                            } else if let artist = destination as? Artist {
                                self.navigationPath.append(artist)
                            } else if let podcastShow = destination as? PodcastShow {
                                self.navigationPath.append(podcastShow)
                            }
                        },
                        contentInset: DetailContentLayout.horizontalInset
                    )
                    .staggeredAppearance(index: 0)
                }

                // API sections
                ForEach(Array(self.viewModel.sections.enumerated()), id: \.element.id) { index, section in
                    self.sectionView(section, isFirstSection: index == 0)
                        .task {
                            await self.prefetchImagesAsync(for: section)
                        }
                }

                if self.viewModel.hasMoreSections || self.viewModel.loadingState == .loadingMore {
                    self.loadMoreControl
                }
            }
            // The ScrollView fills the detail column edge-to-edge so shelves
            // scroll under the floating glass sidebar; each shelf restores a
            // resting inset via `contentInset`. Only the vertical inset stays
            // on the stack.
            .padding(.vertical, 20)
        }
        .accessibilityIdentifier(AccessibilityID.Home.scrollView)
        .pullToRefresh {
            await self.viewModel.refresh()
        }
    }

    private var loadMoreControl: some View {
        LoadMoreFooter(
            isLoading: self.viewModel.loadingState == .loadingMore,
            title: "Load More",
            loadingTitle: "Loading more...",
            autoLoad: true,
            autoLoadTrigger: self.viewModel.sections.count
        ) {
            await self.viewModel.loadMore()
        }
    }

    @ViewBuilder
    private func sectionView(_ section: HomeSection, isFirstSection: Bool) -> some View {
        if isFirstSection, self.isSongOnlyQuickPicksSection(section) {
            self.quickPicksBentoSection(section)
        } else {
            HomeItemShelfSection(
                accessibilityLabel: section.title,
                items: section.items,
                isChart: section.isChart,
                contentInset: DetailContentLayout.horizontalInset,
                action: { item, index in
                    self.playItem(item, in: section, at: index)
                },
                playlistPlayAction: { item in
                    self.playlistPlayAction(for: item)
                },
                header: {
                    Text(section.title)
                        .font(.title2)
                        .fontWeight(.semibold)
                },
                contextMenu: { item, index in
                    self.contextMenuItems(for: item, in: section, at: index)
                }
            )
        }
    }

    private func isSongOnlyQuickPicksSection(_ section: HomeSection) -> Bool {
        !section.isChart
            && section.items.count >= 4
            && section.items.prefix(6).allSatisfy {
                if case .song = $0 { return true }
                return false
            }
    }

    private func quickPicksBentoSection(_ section: HomeSection) -> some View {
        let songs = Array(section.items.prefix(8).enumerated())
        let columns = [
            GridItem(.flexible(), spacing: 10),
            GridItem(.flexible(), spacing: 10),
        ]

        return VStack(alignment: .leading, spacing: 12) {
            Text(section.title)
                .font(.title2)
                .fontWeight(.semibold)
                .padding(.horizontal, DetailContentLayout.horizontalInset)

            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(songs, id: \.element.id) { index, item in
                    if case let .song(song) = item {
                        QuickPickBentoRow(
                            song: song,
                            allowsLike: self.authService.hasPersonalAccount
                        ) {
                            self.playItem(item, in: section, at: index)
                        }
                        .contextMenu {
                            self.contextMenuItems(for: item, in: section, at: index)
                        }
                    }
                }
            }
            .padding(.horizontal, DetailContentLayout.horizontalInset)
        }
    }

    // MARK: - Context Menu

    private func playlistPlayAction(for item: HomeSectionItem) -> (() -> Void)? {
        guard case let .playlist(playlist) = item,
              SongActionsHelper.canQuickPlayPlaylist(playlist)
        else {
            return nil
        }

        return {
            SongActionsHelper.playPlaylist(
                playlist,
                client: self.viewModel.client,
                playerService: self.playerService
            )
        }
    }

    private func contextMenuItems(for item: HomeSectionItem, in section: HomeSection, at index: Int) -> some View {
        HomeSectionItemContextMenu(
            item: item,
            client: self.viewModel.client,
            play: { self.playItem(item, in: section, at: index) },
            navigate: { self.navigationPath.append($0) }
        )
    }

    // MARK: - Image Prefetching

    private static let squareThumbnailSize = CGSize(width: 160, height: 160)
    private static let videoThumbnailSize = CGSize(width: 284, height: 160)

    private func prefetchImagesAsync(for section: HomeSection) async {
        // Early exit if task is cancelled
        guard !Task.isCancelled else { return }

        let items = Array(section.items.prefix(6))
        let squareURLs = items.filter { !$0.isVideoSong }.compactMap { $0.thumbnailURL?.highQualityThumbnailURL }
        let videoURLs = items.filter(\.isVideoSong).compactMap { item -> URL? in
            if case let .song(song) = item {
                return song.wideHighQualityThumbnailURL ?? song.thumbnailURL?.highQualityThumbnailURL
            }
            return item.thumbnailURL?.highQualityThumbnailURL
        }
        await withTaskGroup(of: Void.self) { group in
            if !squareURLs.isEmpty {
                group.addTask {
                    await ImageCache.shared.prefetch(urls: squareURLs, targetSize: Self.squareThumbnailSize, maxConcurrent: 2)
                }
            }
            if !videoURLs.isEmpty {
                group.addTask {
                    await ImageCache.shared.prefetch(urls: videoURLs, targetSize: Self.videoThumbnailSize, maxConcurrent: 2)
                }
            }
        }
    }

    // MARK: - Actions

    private func playItem(_ item: HomeSectionItem, in _: HomeSection, at _: Int) {
        switch item {
        case let .song(song):
            // Play the song and fetch similar songs (radio queue) in the background
            Task {
                await self.playerService.playWithRadio(song: song)
            }
        case let .playlist(playlist):
            // Navigate to playlist detail
            self.navigationPath.append(playlist)
        case let .album(album):
            // For now, we'll create a playlist-like navigation for albums
            // In a full implementation, we'd have an AlbumDetailView
            let playlist = Playlist(
                id: album.id,
                title: album.title,
                description: nil,
                thumbnailURL: album.thumbnailURL,
                trackCount: album.trackCount,
                author: Artist.inline(name: album.artistsDisplay, namespace: "album-artist")
            )
            self.navigationPath.append(playlist)
        case let .artist(artist):
            // Navigate to artist detail
            self.navigationPath.append(artist)
        }
    }
}

// MARK: - QuickPickBentoRow

private struct QuickPickBentoRow: View {
    let song: Song
    let allowsLike: Bool
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(PlayerService.self) private var playerService
    @State private var isHovering = false

    private var isCurrent: Bool {
        self.playerService.currentTrack?.videoId == self.song.videoId
    }

    var body: some View {
        Button(action: self.action) {
            HStack(spacing: 10) {
                SongThumbnailView(song: self.song, size: 44, cornerRadius: 7)
                    .overlay {
                        if self.isHovering {
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(.black.opacity(0.45))
                                .overlay {
                                    Image(systemName: "play.fill")
                                        .font(.system(size: 13))
                                        .foregroundStyle(.white)
                                }
                        }
                    }

                VStack(alignment: .leading, spacing: 2) {
                    Text(self.song.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(self.isCurrent ? PackageResourceLookup.brandAccent : .primary)
                        .lineLimit(1)

                    Text(self.song.artistsDisplay)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                LikeButton(
                    song: self.song,
                    isRowHovered: self.isHovering,
                    allowsActions: self.allowsLike,
                    isNestedInButton: true
                )
            }
            .padding(8)
            .background(self.rowBackground, in: .rect(cornerRadius: 10, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(
                        self.isCurrent
                            ? PackageResourceLookup.brandAccent.opacity(0.32)
                            : .primary.opacity(0.06),
                        lineWidth: 0.75
                    )
            }
            .contentShape(.rect(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            guard ScrollActivityMonitor.shared.allowsHover(hovering) else { return }
            self.isHovering = hovering
        }
    }

    private var rowBackground: Color {
        if self.isCurrent {
            return PackageResourceLookup.brandAccent.opacity(0.11)
        }
        if self.isHovering {
            return self.colorScheme == .dark ? .white.opacity(0.08) : .black.opacity(0.05)
        }
        return self.colorScheme == .dark ? .white.opacity(0.04) : .black.opacity(0.025)
    }
}

#Preview {
    let authService = AuthService()
    let client = YTMusicClient(authService: authService, webKitManager: .shared)
    HomeView(viewModel: HomeViewModel(client: client))
        .environment(PlayerService())
        .environment(authService)
        .environment(FavoritesManager.shared)
}
