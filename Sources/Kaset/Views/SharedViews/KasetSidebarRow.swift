import SwiftUI

// MARK: - KasetSidebarRow

/// A stable Apple-Music-style sidebar row.
///
/// SwiftUI's source-list `NavigationLink` chrome changes when the sidebar list
/// becomes the active control: selected rows switch to the system accent fill
/// and symbols become selected-text colored. Kaset drives detail content from
/// explicit selection state, so use a plain button row with our own selected
/// background and brand-accent symbol instead of relying on `NavigationLink`'s
/// active/inactive source-list styling.
struct KasetSidebarRow: View {
    let title: String
    let systemImage: String
    var thumbnailURL: URL?
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: self.action) {
            HStack(spacing: 10) {
                if let thumbnailURL {
                    CachedAsyncImage(
                        url: thumbnailURL,
                        targetSize: CGSize(width: 52, height: 52),
                        animatesAppearance: false
                    ) { image in
                        image
                            .resizable()
                            .scaledToFill()
                    } placeholder: {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(.quaternary)
                            .overlay {
                                Image(systemName: self.systemImage)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                    }
                    .frame(width: 26, height: 26)
                    .clipShape(.rect(cornerRadius: 6, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(.primary.opacity(0.10), lineWidth: 0.5)
                    }
                } else {
                    Image(systemName: self.systemImage)
                        .font(.system(size: 13.5, weight: self.isSelected ? .semibold : .regular))
                        .foregroundStyle(self.isSelected ? PackageResourceLookup.brandAccent : .secondary)
                        .frame(width: 18, alignment: .center)
                }

                Text(self.title)
                    .font(.system(size: 13, weight: self.isSelected ? .semibold : .regular))
                    .lineLimit(1)
                    .foregroundStyle(self.isSelected ? PackageResourceLookup.brandAccent : .primary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, self.thumbnailURL != nil ? 4 : 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowInsets(EdgeInsets(top: 1, leading: 10, bottom: 1, trailing: 10))
        .listRowBackground(self.selectionBackground)
        .accessibilityAddTraits(self.isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private var selectionBackground: some View {
        if self.isSelected {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(PackageResourceLookup.brandAccent.opacity(0.13))
                .padding(.horizontal, 8)
                .padding(.vertical, 2)
        }
    }
}

#Preview {
    List {
        KasetSidebarRow(
            title: "Home",
            systemImage: "house",
            isSelected: true,
            action: {}
        )
        KasetSidebarRow(
            title: "Search",
            systemImage: "magnifyingglass",
            isSelected: false,
            action: {}
        )
    }
    .listStyle(.sidebar)
    .frame(width: 220)
}
