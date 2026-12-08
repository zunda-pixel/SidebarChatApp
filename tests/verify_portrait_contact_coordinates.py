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

from verify_contact_rotation_video import largest_avatar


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
    print(f'Portrait contact / native back check passed: {args.output}')


if __name__ == '__main__':
    main()
