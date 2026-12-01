# ADR-0044: Bound image work during scrolling

## Status

Accepted

## Context

Home and Explore realize video cards while scrolling. Each new card can request a
thumbnail, and a view disappearing cancels its SwiftUI task. The shared image
cache coalesces requests by URL and target size, but the underlying work used to
continue even after all requesting views had disappeared. The same URL can also
be requested at multiple display sizes, so cancellation must respect other
consumers rather than cancelling every shared download immediately.

The reported scroll stutter remains a user-observed problem. These changes reduce
avoidable work; they do not establish a frame-rate target without a runtime trace.

## Decision

- Count active waiters for each decoded image request and raw-data download.
  Cancel underlying work only after the last waiter leaves.
- Avoid taking a decode permit for a disk-cache miss. Charge memory-cache cost
  using decoded pixel dimensions, including requests without a target size.
- Prefetch Home artwork at the display size of its square or wide card, rather
  than decoding a second size when the card appears.
- Keep ambient artwork decodes small, pause periodic ambience when playback or
  the app is inactive, and avoid full queue table reloads when entries have not
  changed.

## Consequences

Shared visible requests continue when another card scrolls out. Work with no
remaining consumers can stop before network or decode completes. Detached image
decoding already in progress may still finish; its result is discarded if the
request has been cancelled. The exact effect on scroll hitches requires a
controlled cold/warm-cache trace in the running app.
