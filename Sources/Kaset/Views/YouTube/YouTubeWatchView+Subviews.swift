import SwiftUI

// MARK: - CommentThread

/// A comment with its action row (like/dislike, replies) and, when
/// expanded, its indented reply thread.
struct CommentThread: View {
    let comment: YouTubeComment
    let viewModel: YouTubeWatchViewModel
    let allowsActions: Bool

    @State private var showsReplies = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            CommentRow(
                comment: self.comment,
                isLiked: self.viewModel.likedComments.contains(self.comment.id),
                isDisliked: self.viewModel.dislikedComments.contains(self.comment.id),
                onLike: {
                    Task {
                        await self.viewModel.likeComment(self.comment)
                    }
                },
                onDislike: {
                    Task {
                        await self.viewModel.dislikeComment(self.comment)
                    }
                },
                allowsActions: self.allowsActions
            )

            if self.comment.repliesContinuation != nil {
                Button {
                    self.showsReplies.toggle()
                    if self.showsReplies {
                        Task {
                            await self.viewModel.loadReplies(for: self.comment)
                        }
                    }
                } label: {
                    Label(
                        self.showsReplies
                            ? String(localized: "Hide replies")
                            : String(localized: "View replies"),
                        systemImage: self.showsReplies ? "chevron.up" : "chevron.down"
                    )
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                }
                .buttonStyle(.plain)
                .padding(.leading, 38)
            }

            if self.showsReplies {
                if self.viewModel.loadingReplies.contains(self.comment.id) {
                    ProgressView()
                        .controlSize(.small)
                        .padding(.leading, 38)
                } else if let replies = self.viewModel.repliesByComment[self.comment.id] {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(replies) { reply in
                            CommentRow(
                                comment: reply,
                                isLiked: self.viewModel.likedComments.contains(reply.id),
                                isDisliked: self.viewModel.dislikedComments.contains(reply.id),
                                onLike: {
                                    Task {
                                        await self.viewModel.likeComment(reply)
                                    }
                                },
                                onDislike: {
                                    Task {
                                        await self.viewModel.dislikeComment(reply)
                                    }
                                },
                                allowsActions: self.allowsActions
                            )
                        }
                    }
                    .padding(.leading, 38)
                }
            }
        }
    }
}

// MARK: - CommentRow

/// One comment: avatar, author + time, text, and working like/dislike.
/// The author (avatar/name) navigates to their channel.
struct CommentRow: View {
    let comment: YouTubeComment
    let isLiked: Bool
    let isDisliked: Bool
    let onLike: () -> Void
    let onDislike: () -> Void
    let allowsActions: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            self.authorLink {
                self.avatar
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    self.authorLink {
                        Text(self.comment.author)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                    }

                    if let publishedText = self.comment.publishedText {
                        Text(publishedText)
                            .font(.system(size: 11))
                            .foregroundStyle(.tertiary)
                    }
                }

                Text(self.comment.text)
                    .font(.system(size: 12))
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)

                HStack(spacing: 14) {
                    Button(action: self.onLike) {
                        HStack(spacing: 4) {
                            Image(systemName: self.isLiked ? "hand.thumbsup.fill" : "hand.thumbsup")
                                .font(.system(size: 11))
                            if let likeCountText = self.comment.likeCountText, !likeCountText.isEmpty {
                                Text(likeCountText)
                                    .font(.system(size: 11))
                                    .monospacedDigit()
                            }
                        }
                        .foregroundStyle(self.isLiked ? AnyShapeStyle(YouTubeWatchView.brandAccent) : AnyShapeStyle(.secondary))
                        .frame(minWidth: 24, minHeight: 24)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .disabled(!self.allowsActions || self.comment.likeAction == nil)
                    .accessibilityLabel(String(localized: "Like comment"))
                    .accessibilityValue(self.comment.likeCountText ?? "")
                    .accessibilityAddTraits(self.isLiked ? .isSelected : [])

                    Button(action: self.onDislike) {
                        Image(systemName: self.isDisliked ? "hand.thumbsdown.fill" : "hand.thumbsdown")
                            .font(.system(size: 11))
                            .foregroundStyle(self.isDisliked ? AnyShapeStyle(YouTubeWatchView.brandAccent) : AnyShapeStyle(.secondary))
                            .frame(minWidth: 24, minHeight: 24)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .disabled(!self.allowsActions || self.comment.dislikeAction == nil)
                    .accessibilityLabel(String(localized: "Dislike comment"))
                    .accessibilityAddTraits(self.isDisliked ? .isSelected : [])
                }
                .padding(.top, 2)
            }
        }
        .accessibilityElement(children: .contain)
    }

    /// Wraps content in a channel link when the author's channel is known.
    @ViewBuilder
    private func authorLink(@ViewBuilder content: () -> some View) -> some View {
        if let channelId = self.comment.authorChannelId {
            NavigationLink(value: YouTubeRoute.channel(channelId: channelId)) {
                content()
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } else {
            content()
        }
    }

    private var avatar: some View {
        CachedAsyncImage(
            url: self.comment.authorAvatarURL,
            targetSize: CGSize(width: 28, height: 28)
        ) { image in
            image
                .resizable()
                .scaledToFill()
        } placeholder: {
            Circle()
                .fill(.quaternary)
                .overlay {
                    Image(systemName: "person.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }
        }
        .frame(width: 28, height: 28)
        .clipShape(.circle)
    }
}

// MARK: - Leaf Observation Wrappers

/// Isolates `youtubePlayer.progress` & `storyboardSpec` observation for the ambient backdrop
/// so high-frequency playback ticks never re-evaluate `YouTubeWatchView.body`.
struct YouTubeWatchAmbientBackdropLeaf: View {
    let videoId: String
    let thumbnailURL: URL?
    let style: AmbientBackdropStyle

    @Environment(YouTubePlayerService.self) private var youtubePlayer

    private var liveFraction: Double? {
        guard self.style == .live,
              self.youtubePlayer.currentVideo?.videoId == self.videoId,
              self.youtubePlayer.duration > 0
        else { return nil }
        return min(max(self.youtubePlayer.progress / self.youtubePlayer.duration, 0), 1)
    }

    private var storyboardSpec: String? {
        guard self.youtubePlayer.currentVideo?.videoId == self.videoId else { return nil }
        return self.youtubePlayer.storyboardSpec
    }

    var body: some View {
        AmbientVideoBackdrop(
            videoId: self.videoId,
            thumbnailURL: self.thumbnailURL,
            style: self.style,
            liveFraction: self.liveFraction,
            isPlaybackActive: self.youtubePlayer.currentVideo?.videoId == self.videoId && self.youtubePlayer.isPlaying,
            storyboardSpec: self.storyboardSpec
        )
    }
}

/// Isolates `youtubePlayer.progress` observation for the Ask Gemini floating panel,
/// reading `progress` only when the Ask overlay is expanded.
struct YouTubeWatchAskOverlayLeaf: View {
    let videoId: String
    let viewModel: YouTubeAskViewModel

    @Environment(YouTubePlayerService.self) private var youtubePlayer

    private var playerOffsetMilliseconds: Int64 {
        guard self.viewModel.isExpanded,
              self.youtubePlayer.currentVideo?.videoId == self.videoId
        else { return 0 }
        return YouTubeAskPlayerOffset.milliseconds(for: self.youtubePlayer.progress)
    }

    var body: some View {
        YouTubeAskFloatingOverlay(
            viewModel: self.viewModel,
            playerOffsetMilliseconds: self.playerOffsetMilliseconds
        )
    }
}

/// Isolates `youtubePlayer.progress` observation for individual chapter cards.
struct ChapterCardProgressLeaf: View {
    let videoId: String
    let chapter: YouTubeChapter
    let nextChapterStartTime: TimeInterval?
    let isDisabled: Bool
    let onSeek: () -> Void

    @Environment(YouTubePlayerService.self) private var youtubePlayer

    private var isActive: Bool {
        guard self.youtubePlayer.currentVideo?.videoId == self.videoId else { return false }
        let currentTime = self.youtubePlayer.progress
        guard currentTime >= self.chapter.startTime else { return false }
        if let endTime = self.chapter.endTime {
            return currentTime < endTime
        }
        if let nextStart = self.nextChapterStartTime {
            return currentTime < nextStart
        }
        return true
    }

    var body: some View {
        let timeLabel = self.chapter.timeText ?? ChapterCard.formatTime(self.chapter.startTime)

        Button(action: self.onSeek) {
            ChapterCard(chapter: self.chapter, isActive: self.isActive)
        }
        .buttonStyle(.interactiveRow)
        .accessibilityLabel(
            String(localized: "Jump to chapter: \(self.chapter.title), \(timeLabel)")
        )
        .accessibilityAddTraits(self.isActive ? .isSelected : [])
        .disabled(self.isDisabled)
    }
}

// MARK: - ChapterCard

struct ChapterCard: View {
    let chapter: YouTubeChapter
    let isActive: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            self.thumbnail
                .frame(width: 160, height: 90)
                .clipShape(.rect(cornerRadius: 8))

            VStack(alignment: .leading, spacing: 3) {
                Text(self.chapter.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                Text(self.chapter.timeText ?? Self.formatTime(self.chapter.startTime))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(self.isActive ? YouTubeWatchView.brandAccent : .secondary)
            }
        }
        .padding(8)
        .frame(width: 176, alignment: .leading)
        .background(self.isActive ? YouTubeWatchView.brandAccent.opacity(0.14) : Color.secondary.opacity(0.08), in: .rect(cornerRadius: 12))
        .contentShape(.rect(cornerRadius: 10))
    }

    private var thumbnail: some View {
        CachedAsyncImage(
            url: self.chapter.thumbnailURL,
            targetSize: CGSize(width: 192, height: 108)
        ) { image in
            image
                .resizable()
                .scaledToFill()
        } placeholder: {
            Rectangle()
                .fill(.quaternary)
                .overlay {
                    Image(systemName: "text.append")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
        }
    }

    static func formatTime(_ seconds: TimeInterval) -> String {
        let totalSeconds = max(0, Int(seconds.rounded(.down)))
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60

        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%d:%02d", minutes, seconds)
    }
}

// MARK: - AccessibilityID Additions

extension AccessibilityID.YouTubeContent {
    static let watchSurface = "youtubeContent.watchSurface"
    static let chaptersSection = "youtubeContent.chaptersSection"
    static let commentsSection = "youtubeContent.commentsSection"
    static let commentField = "youtubeContent.commentField"
    static let commentPostButton = "youtubeContent.commentPostButton"
    static let subscribeButton = "youtubeContent.subscribeButton"
    static let watchMoveHere = "youtubeContent.watchMoveHere"
}
