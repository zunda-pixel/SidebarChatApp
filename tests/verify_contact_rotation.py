#!/usr/bin/env python3
"""From a fresh Home launch, record the contact through Duo inner-display rotations."""
import argparse
from pathlib import Path
import signal
import subprocess
import time

from verify import Journey, require
from verify_contact_rotation_video import verify


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--device', required=True)
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--orientations', nargs='+', default=[
        'portrait', 'landscape-left', 'portrait', 'landscape-right', 'portrait', 'landscape-left'
    ])
    args = parser.parse_args()
    journey = Journey(args.device, args.output, 1)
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

    def contact(entries):
        for label in ('Call', 'FaceTime', 'Mail'):
            journey.element(entries, label, 'Button')
        journey.element(entries, 'Alex Morgan', 'Heading')
        require(any(e.get('uniqueId') == 'Contact details' for e in entries), 'Keep contact details visible')

    journey.wait('contact-before', contact)
    time.sleep(1)
    video = args.output / 'contact-rotation.mp4'
    with (args.output / 'recording.log').open('w') as log:
        recording = subprocess.Popen(journey.command(
            'record-video', '--fps', '60', '--scale', '0.5', '--output', str(video)
        ), stdout=log, stderr=subprocess.STDOUT)
        try:
            time.sleep(1)
            require(recording.poll() is None, 'The recording must start')
            for index, orientation in enumerate(args.orientations):
                journey.run('ios', 'rotate', orientation)
                time.sleep(1)
                name = f'contact-{index}-{orientation}'
                journey.wait(name, contact)
                journey.run('screenshot', '--output', str(args.output / f'{name}.png'))
            time.sleep(1)
        finally:
            if recording.poll() is None:
                recording.send_signal(signal.SIGINT)
            recording.wait(timeout=45)
    require(recording.returncode == 0, 'The recording must finish successfully')
    verify(video, args.output)
    journey.tap(journey.wait('contact-close', lambda es: journey.element(es, 'Close', 'Button')))

    def closed(entries):
        require(not any(e.get('uniqueId') == 'Contact details' for e in entries), 'Close must dismiss the contact')
        journey.element(entries, 'Message', 'TextArea')
    journey.wait('contact-closed', closed)


if __name__ == '__main__':
    main()
