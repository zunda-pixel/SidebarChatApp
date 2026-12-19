#!/usr/bin/env python3
"""From a fresh Home launch, record the contact through Duo inner-display rotations."""
import argparse
from pathlib import Path
import signal
import subprocess
import time

from verify import Journey, require
from verify_contact_rotation_video import verify, largest_avatar


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--device', required=True)
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--orientations', nargs='+', default=[
        'portrait', 'landscape-left', 'portrait', 'landscape-right', 'portrait', 'landscape-left'
    ])
    parser.add_argument('--coordinates', action='store_true', help='Use calibrated inner-portrait coordinates when sim-use AX is unavailable')
    args = parser.parse_args()
    journey = Journey(args.device, args.output, 1)
    def contact(entries):
        for label in ('Call', 'FaceTime', 'Mail'):
            journey.element(entries, label, 'Button')
        journey.element(entries, 'Alex Morgan', 'Heading')
        require(any(e.get('uniqueId') == 'Contact details' for e in entries), 'Keep contact details visible')
        if journey.screen['width'] < journey.screen['height']:
            close = journey.element(entries, 'Close', 'Button')
            composer = journey.element(entries, 'Message', 'TextArea')
            require(close['x'] > journey.screen['width'] / 2 - 30 and close['y'] < 80,
                    'Show the portrait contact in a full-height trailing inspector')
            require(composer['x'] + composer['width'] <= close['x'] + 20,
                    'Tile the portrait conversation beside the contact')

    if args.coordinates:
        subprocess.run(['xcrun', 'simctl', 'launch', '--terminate-running-process', args.device,
                        'com.example.SidebarChatApp'], check=True)
        journey.run('ios', 'fold', 'open')
        journey.run('ios', 'rotate', 'portrait')
        time.sleep(1)
        for point in ('380,902', '140,110', '334,48'):
            journey.run('tap', '--point', point)
            time.sleep(1)
    else:
        journey.run('ios', 'rotate', 'landscape-left')

        def chat_control(entries):
            for label in ('Chat', 'Toggle sidebar'):
                items = [e for e in entries if e.get('label') == label]
                if items:
                    return label, items[0]['frame']
            raise RuntimeError('Launch SidebarChatApp on Home')

        label, frame = journey.wait('home', chat_control)
        require(min(journey.screen['width'], journey.screen['height']) >= 600, 'Open the Duo inner display before this check')
        journey.tap(frame)
        if label != 'Chat':
            journey.tap(journey.wait('sidebar-chat', lambda es: journey.element(es, 'Chat', 'StaticText')))
        journey.tap(journey.wait('conversation', lambda es: journey.element(es, 'Alex Morgan', 'StaticText')))
        journey.tap(journey.wait('title', lambda es: journey.element(es, 'Alex Morgan', 'Button')))
        journey.wait('contact-before', contact)
    time.sleep(1)
    video = args.output / 'contact-rotation.mp4'
    with (args.output / 'recording.log').open('w') as log:
        recording = subprocess.Popen(journey.command(
            'record-video', '--fps', '60', '--quality', '100', '--scale', '0.5', '--output', str(video)
        ), stdout=log, stderr=subprocess.STDOUT)
        try:
            time.sleep(1)
            require(recording.poll() is None, 'The recording must start')
            for index, orientation in enumerate(args.orientations):
                journey.run('ios', 'rotate', orientation)
                time.sleep(1)
                name = f'contact-{index}-{orientation}'
                if not args.coordinates:
                    journey.wait(name, contact)
                journey.run('screenshot', '--output', str(args.output / f'{name}.png'))
            time.sleep(1)
        finally:
            if recording.poll() is None:
                recording.send_signal(signal.SIGINT)
            recording.wait(timeout=45)
    require(recording.returncode == 0, 'The recording must finish successfully')
    verify(video, args.output)
    if args.coordinates:
        journey.run('ios', 'rotate', 'portrait')
        time.sleep(1)
        journey.run('tap', '--point', '394,48')
        time.sleep(1)
        closed = args.output / 'contact-closed.png'
        journey.run('screenshot', '--output', str(closed))
        pixels = subprocess.check_output(['ffmpeg', '-v', 'error', '-i', str(closed),
            '-vf', 'scale=224:318,format=rgb24', '-frames:v', '1', '-f', 'rawvideo', 'pipe:1'])
        require(largest_avatar(pixels, 224, 318) < 180, 'Close must dismiss the contact avatar')
    else:
        journey.tap(journey.wait('contact-close', lambda es: journey.element(es, 'Close', 'Button')))

        def closed(entries):
            require(not any(e.get('uniqueId') == 'Contact details' for e in entries), 'Close must dismiss the contact')
            journey.element(entries, 'Message', 'TextArea')
        journey.wait('contact-closed', closed)



if __name__ == '__main__':
    main()
