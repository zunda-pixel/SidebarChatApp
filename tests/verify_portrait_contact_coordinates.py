#!/usr/bin/env python3
"""Record portrait contact round trips and a calibrated sim-use back swipe on inner Duo.

The current sim-use AX reader may expose an empty tree on iOS 27.3. This journey
uses the verified default-size 669 x 951 pt layout and checks the original hidden
-tab criterion from rendered pixels. Semantic column/gap checks remain in
PortraitContactInspectorUITests. Start with default Dynamic Type and light appearance.
"""
import argparse
import json
from pathlib import Path
import signal
import subprocess
import time

from verify_contact_gap_video import bubble_bottom
from verify_contact_rotation_video import largest_avatar


def verify_contact_motion(video, *, check_reversal=False):
    """Track both avatars and the newest bubble for two round trips before the back swipe."""
    def leading_edge(frame, y, left, right):
        row = frame[(669 * y + left) * 3:(669 * y + right) * 3]
        # Require a run of teal pixels to exclude antialiased edges of blue bubbles.
        run = 0
        for index, (r, g, b) in enumerate(zip(row[::3], row[1::3], row[2::3])):
            if 15 < r < 70 and 72 < g < 130 and 85 < b < 140 and g - r > 35 and abs(b - g) < 25:
                run += 1
                if run == 4:
                    return left + index - 3
            else:
                run = 0
        return None

    # Keep the avatars and the last outgoing bubble from the same decoded frame.
    # The strip extends into the composer to catch a bubble sliding behind it.
    command = ['ffmpeg', '-v', 'error', '-i', str(video), '-vf',
               'scale=669:951,format=rgb24,split[head][foot];'
               '[head]crop=669:152:0:0[avatars];[foot]crop=669:64:0:828[bubble];'
               '[avatars][bubble]vstack',
               '-enc_time_base', 'filter', '-fps_mode', 'passthrough', '-f', 'rawvideo', 'pipe:1']
    positions = []
    with subprocess.Popen(command, stdout=subprocess.PIPE) as decoder:
        while frame := decoder.stdout.read(669 * (152 + 64) * 3):
            try:
                bottom = 828 + bubble_bottom(frame[669 * 152 * 3:], 669, 64)
            except ValueError:
                bottom = None  # Expected only after leaving the conversation.
            positions.append((leading_edge(frame, 48, 0, 320), leading_edge(frame, 132, 430, 669), bottom))
        assert decoder.wait() == 0, 'Decode contact recording'

    openings = []
    travel = set()
    is_open = False
    bottoms = []
    reversal = None
    for index, (title, contact, bottom) in enumerate(positions):
        assert bottom is not None, f'Newest bubble missing at frame {index}'
        bottoms.append(bottom)
        assert abs(bottom - bottoms[0]) <= 1, (
            f'Newest bubble moved at frame {index}: {bottoms[0]} -> {bottom} pt')
        # The avatar is inset 6 pt from the capsule. Back ends at x = 68.
        assert title is not None and title - 6 > 68, f'Title missing or overlapping Back at frame {index}: {title}'
        if reversal is not None:
            reversal.append(contact)
            continue
        if is_open:
            if contact is None and title >= positions[0][0] - 4:
                if len(openings) == 2:
                    reversal = []
                    if not check_reversal:
                        break
                is_open = False
                travel.clear()
        elif contact is not None:
            # The 84 pt contact avatar settles at x = 467. Require visible travel
            # from the trailing edge before it reaches the resting column.
            if contact > 490:
                travel.add(contact)
            elif contact <= 480:
                assert len(travel) >= 3 and max(travel) - min(travel) >= 40, (
                    f'Contact opening {len(openings) + 1} jumped into place at frame {index}: {sorted(travel)}')
                openings.append(sorted(travel))
                is_open = True
    assert reversal is not None, 'Record two complete contact openings and closings'
    if check_reversal:
        # The contact avatar enters, retreats offscreen and then settles in its column.
        first = next((i for i, x in enumerate(reversal) if x is not None), None)
        assert first is not None and None in reversal[first:], 'Reverse the third opening'
        assert reversal[-1] is not None and reversal[-1] <= 480, 'Finish with contact open'
    return {'openings': openings, 'bubbleBottomPoints': bottoms}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--device', required=True)
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--settle', type=float, default=1)
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)

    def run(*command):
        return subprocess.run(command, check=True, capture_output=True, text=True)

    def sim(*command):
        return run('sim-use', *command, '--device', args.device)

    def capture(name):
        path = args.output / f'{name}.png'
        sim('screenshot', '--output', str(path))
        geometry = json.loads(run('ffprobe', '-v', 'error', '-show_entries', 'stream=width,height',
                                 '-of', 'json', str(path)).stdout)['streams'][0]
        assert (geometry['width'], geometry['height']) == (2007, 2853), geometry
        return path

    def tap(x, y):
        sim('tap', '--point', f'{x},{y}')
        time.sleep(args.settle)

    def tab_tint(path):
        pixels = subprocess.check_output([
            'ffmpeg', '-v', 'error', '-i', str(path), '-vf',
            'scale=669:951,crop=190:65:240:870,format=rgb24',
            '-frames:v', '1', '-f', 'rawvideo', 'pipe:1'
        ])
        return sum(blue - red > 75 and blue - green > 30
                   for red, green, blue in zip(pixels[::3], pixels[1::3], pixels[2::3]))

    def contact_avatar(path):
        pixels = subprocess.check_output([
            'ffmpeg', '-v', 'error', '-i', str(path), '-vf', 'scale=224:318,format=rgb24',
            '-frames:v', '1', '-f', 'rawvideo', 'pipe:1'
        ])
        return largest_avatar(pixels, 224, 318)

    run('xcrun', 'simctl', 'launch', '--terminate-running-process', args.device, 'com.example.SidebarChatApp')
    sim('ios', 'fold', 'open')
    sim('ios', 'rotate', 'portrait')
    time.sleep(args.settle)
    capture('home')
    tap(380, 902)  # Chat tab in the expanded native tab bar.
    baseline = tab_tint(capture('conversation-list'))
    assert baseline >= 100, 'Show the selected Chat tab before the push'
    tap(140, 110)  # Alex Morgan, first row.
    capture('conversation-before-contact')
    video = args.output / 'portrait-contact-and-back.mp4'
    with (args.output / 'recording.log').open('w') as log:
        recording = subprocess.Popen(['sim-use', 'record-video', '--device', args.device,
            '--fps', '60', '--quality', '100', '--output', str(video)], stdout=log, stderr=subprocess.STDOUT)
        try:
            time.sleep(1)
            assert recording.poll() is None, 'Start the recording'
            for index, close_with_title in enumerate([False, True]):
                tap(334, 48)
                assert contact_avatar(capture(f'contact-open-{index}')) >= 180, 'Show the contact avatar'
                tap(175 if close_with_title else 394, 48)
                assert contact_avatar(capture(f'contact-closed-{index}')) < 180, 'Dismiss the contact avatar'
            swipe = subprocess.Popen(['sim-use', 'swipe', '--device', args.device,
                '--from', '2,400', '--to', '501,400', '--duration', '4'],
                stdout=subprocess.DEVNULL, stderr=subprocess.STDOUT)
            try:
                time.sleep(2)
                midway = tab_tint(capture('back-midway'))
                assert swipe.poll() is None, 'Capture before releasing the swipe'
                assert midway * 10 < baseline, 'Keep the tab bar hidden throughout the back swipe'
            finally:
                swipe.wait(timeout=45)
            assert swipe.returncode == 0
            time.sleep(args.settle)
            returned = tab_tint(capture('back-returned'))
            assert returned >= 100, 'Restore the selected Chat tab after returning to the list'
            (args.output / 'result.json').write_text(json.dumps({
                'baselineTabTintPixels': baseline, 'midSwipeTabTintPixels': midway,
                'returnedTabTintPixels': returned,
                'criterion': 'midway * 10 < baseline; returned >= 100',
                'screenPoints': [669, 951], 'video': str(video)
            }, indent=2) + '\n')
        finally:
            if recording.poll() is None:
                recording.send_signal(signal.SIGINT)
            recording.wait(timeout=45)
        assert recording.returncode == 0
    travel = verify_contact_motion(video)
    (args.output / 'contact-motion.json').write_text(json.dumps(travel) + '\n')
    print(f'Portrait contact / native back check passed: {args.output}')


if __name__ == '__main__':
    main()
