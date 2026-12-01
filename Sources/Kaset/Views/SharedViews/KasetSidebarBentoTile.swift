import SwiftUI

// MARK: - KasetSidebarBentoTile

/// Compact bento-style navigation tile used in the top tier of the Music and YouTube sidebars.
struct KasetSidebarBentoTile: View {
    enum Layout {
        case vertical
        case horizontal
    }

    let title: String
    let systemImage: String
    let isSelected: Bool
    var layout: Layout = .vertical
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovering = false

    var body: some View {
        Button(action: self.action) {
            Group {
                switch self.layout {
                case .vertical:
                    VStack(alignment: .leading, spacing: 6) {
                        Image(systemName: self.systemImage)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(self.isSelected ? PackageResourceLookup.brandAccent : .secondary)

                        Text(self.title)
                            .font(.system(size: 12, weight: self.isSelected ? .semibold : .medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 9)
                case .horizontal:
                    HStack(spacing: 8) {
                        Image(systemName: self.systemImage)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(self.isSelected ? PackageResourceLookup.brandAccent : .secondary)

                        Text(self.title)
                            .font(.system(size: 12.5, weight: self.isSelected ? .semibold : .medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)

                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(self.tileBackground, in: .rect(cornerRadius: 11, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(self.tileBorder, lineWidth: 0.75)
            }
            .contentShape(.rect(cornerRadius: 11, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            guard ScrollActivityMonitor.shared.allowsHover(hovering) else { return }
            self.isHovering = hovering
        }
        .accessibilityAddTraits(self.isSelected ? .isSelected : [])
    }

    private var tileBackground: Color {
        if self.isSelected {
            return PackageResourceLookup.brandAccent.opacity(self.colorScheme == .dark ? 0.16 : 0.11)
        }
        if self.isHovering {
            return self.colorScheme == .dark ? .white.opacity(0.08) : .black.opacity(0.055)
        }
        return self.colorScheme == .dark ? .white.opacity(0.045) : .black.opacity(0.03)
    }

    private var tileBorder: Color {
        if self.isSelected {
            return PackageResourceLookup.brandAccent.opacity(0.38)
        }
        return self.colorScheme == .dark ? .white.opacity(0.075) : .black.opacity(0.065)
    }
}
