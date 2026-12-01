import SwiftUI

// MARK: - YouTubeSidebar

/// Sidebar navigation for the YouTube (video) experience.
///
/// Mirrors the music `Sidebar` structure so toggling sources feels native:
/// main items on top, a Discover section, and a Collection section, with the
/// shared footer (source toggle + profile) at the bottom.
struct YouTubeSidebar: View {
    @Binding var selection: YouTubeNavigationItem?
    var onReselect: ((YouTubeNavigationItem) -> Void)?
    @Environment(AuthService.self) private var authService

    var body: some View {
        List {
            // 2x2 Bento primary navigation + Search
            Section {
                self.bentoNavigationGrid
                    .listRowInsets(EdgeInsets(top: 2, leading: 2, bottom: 4, trailing: 2))
                    .listRowBackground(Color.clear)
            }

            if self.hasPersonalAccount {
                // Collection section
                Section(String(localized: "Collection")) {
                    self.row(for: .likedVideos)
                    self.row(for: .watchLater)
                    self.row(for: .playlists)
                    self.row(for: .history)
                }
            }
        }
        .listStyle(.sidebar)
        .compatTranslucentSidebar()
        .accessibilityIdentifier(AccessibilityID.YouTubeSidebar.container)
        .safeAreaInset(edge: .top, spacing: 0) {
            SourceToggleView()
                .padding(.horizontal, 12)
                .padding(.top, 4)
                .padding(.bottom, 6)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            SidebarFooterView()
        }
        .navigationSplitViewColumnWidth(min: 220, ideal: 244, max: 300)
    }

    private var bentoNavigationGrid: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                self.bentoTile(for: .home)
                if self.hasPersonalAccount {
                    self.bentoTile(for: .subscriptions)
                } else {
                    self.bentoTile(for: .explore)
                }
            }

            HStack(spacing: 6) {
                self.bentoTile(for: .shorts)
                if self.hasPersonalAccount {
                    self.bentoTile(for: .explore)
                } else {
                    self.bentoTile(for: .search)
                }
            }

            if self.hasPersonalAccount {
                self.bentoTile(for: .search, layout: .horizontal)
            }
        }
    }

    private func bentoTile(
        for item: YouTubeNavigationItem,
        layout: KasetSidebarBentoTile.Layout = .vertical
    ) -> some View {
        KasetSidebarBentoTile(
            title: item.displayName,
            systemImage: item.icon,
            isSelected: self.selection == item,
            layout: layout
        ) {
            self.select(item)
        }
        .accessibilityIdentifier(AccessibilityID.YouTubeSidebar.item(for: item))
    }

    private var hasPersonalAccount: Bool {
        self.authService.hasPersonalAccount
    }

    private func row(for item: YouTubeNavigationItem) -> some View {
        KasetSidebarRow(
            title: item.displayName,
            systemImage: item.icon,
            isSelected: self.selection == item
        ) {
            self.select(item)
        }
        .accessibilityIdentifier(AccessibilityID.YouTubeSidebar.item(for: item))
    }

    private func select(_ item: YouTubeNavigationItem) {
        if self.selection == item {
            self.onReselect?(item)
            HapticService.navigation()
            return
        }
        self.selection = item
        HapticService.navigation()
    }
}

// MARK: - AccessibilityID.YouTubeSidebar

extension AccessibilityID {
    enum YouTubeSidebar {
        static let container = "youtubeSidebar"

        static func item(for item: YouTubeNavigationItem) -> String {
            "youtubeSidebar.\(item.rawValue)"
        }
    }
}

#Preview {
    YouTubeSidebar(selection: .constant(.home))
        .frame(width: 220)
        .environment(AuthService())
}
