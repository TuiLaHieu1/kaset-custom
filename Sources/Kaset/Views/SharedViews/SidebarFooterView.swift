import SwiftUI

/// Shared bottom area for both sidebars: account profile control.
///
/// Used by `Sidebar` (YouTube Music) and `YouTubeSidebar` so the
/// account control renders identically in both experiences.
struct SidebarFooterView: View {
    var body: some View {
        VStack(spacing: 0) {
            Divider()
                .opacity(0.25)

            SidebarProfileView()
        }
    }
}

#Preview {
    SidebarFooterView()
        .frame(width: 220)
}
