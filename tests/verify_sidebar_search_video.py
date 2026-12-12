"""Check trash expanding into search as the sidebar opens on a dark landscape Duo."""
import argparse

from verify import require
from verify_selection_video import HEIGHT, WIDTH, frames


def verify(video):
    # At the default text size this line crosses the glass above the last row's text.
    # Exclude the tiled sidebar and the vertical toolbar at either edge.
    y = round(611 * HEIGHT / 669)
    start = y * WIDTH + round(300 * WIDTH / 951)
    end = y * WIDTH + round(830 * WIDTH / 951)
    widths = []
    for frame in frames(video, fps=60):
        red = frame[start * 3:end * 3:3]
        width = sum(value >= 18 for value in red) * 951 / WIDTH
        widths.append(round(width))
    require(len(widths) >= 30 and widths[0] <= 60 and widths[-1] >= 400,
            "Record from the settled trash button until the search field settles")
    for i, width in enumerate(widths):
        require(width >= 30, f"Bottom glass disappeared at frame {i} ({width} pt visible)")
    require(len({w for w in widths if 75 < w < 375}) >= 4, "Trash must expand through intermediate widths")
    print(f"Bottom glass stayed visible and expanded across {len(widths)} frames.")


def verify_done(video):
    # Sample above the placeholder, clear of the avatar and vertical toolbar.
    y = round(611 * HEIGHT / 669)
    scale = 951 / WIDTH
    centers = []
    for i, frame in enumerate(frames(video, fps=60)):
        row = frame[y * WIDTH * 3:(y + 1) * WIDTH * 3:3]
        edges = [x for x in range(round(188 / scale), round(690 / scale)) if row[x] > 16]
        if not edges or (edges[-1] - edges[0]) * scale < 430:
            require(not centers, f"Search narrowed or disappeared at frame {i}")
            continue
        centers.append((i, (edges[0] + edges[-1]) * scale / 2))
    require(len(centers) >= 12 and centers[0][0] > 0,
            "Record Done from trash through the settled full-width search field")
    final = centers[-1][1]
    for i, center in centers:
        require(abs(center - final) <= 2,
                f"Search center at frame {i} was {center:.1f} pt, settled at {final:.1f} pt")
    print(f"Search stayed within 2 pt of its final center across {len(centers)} frames.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("video")
    parser.add_argument("--done", action="store_true", help="Check Done with the sidebar hidden")
    args = parser.parse_args()
    if args.done:
        verify_done(args.video)
    else:
        verify(args.video)
