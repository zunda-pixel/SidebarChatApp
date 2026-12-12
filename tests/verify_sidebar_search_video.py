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


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("video")
    verify(parser.parse_args().video)
