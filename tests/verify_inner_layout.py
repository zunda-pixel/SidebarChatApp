#!/usr/bin/env python3
"""From a fresh Home launch, check portrait pushes, landscape split and contact retention using sim-use."""
import argparse
from pathlib import Path
import time

from verify import Journey, require


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--device', required=True)
    parser.add_argument('--output', type=Path, default=Path('/tmp/sidebar-inner-layout'))
    args = parser.parse_args()
    journey = Journey(args.device, args.output, 1)

    def capture(name, check):
        value = journey.wait(name, check)
        journey.run('screenshot', '--output', str(args.output / f'{name}.png'))
        return value

    def split(entries, contact=False):
        title = journey.element(entries, 'Alex Morgan', 'Button')
        composer = journey.element(entries, 'Message', 'TextArea')
        if contact:
            journey.element(entries, 'Call', 'Button')
            require(any(e.get('uniqueId') == 'Contact details' for e in entries),
                    'Keep the contact inspector visible')
        else:
            row = journey.element(entries, 'Jamie Chen', 'StaticText')
            require(row['x'] + row['width'] <= composer['x'], 'Keep list and conversation in separate columns')
            require(title['x'] >= composer['x'] - 30, 'Keep the title in the detail column')
            require(not any(e.get('label') == 'Back' for e in entries), 'Do not push the inner conversation')
        return title

    # A closed/open cycle also recovers a simulator whose hinge and active display disagree.
    journey.run('ios', 'fold', 'closed')
    journey.run('ios', 'fold', 'open')
    journey.run('ios', 'rotate', 'portrait')
    time.sleep(1)
    def chat_control(entries):
        for label in ('Chat', 'Toggle sidebar'):
            matching = [e for e in entries if e.get('label') == label]
            if matching:
                return label, matching[0]['frame']
        raise RuntimeError('Expected Chat or a sidebar control on Home')
    label, frame = journey.wait('home', chat_control)
    journey.tap(frame)
    if label == 'Toggle sidebar':
        journey.tap(journey.wait('sidebar', lambda es: journey.element(es, 'Chat', 'StaticText')))
    journey.tap(journey.wait('chat-list', lambda es: journey.element(es, 'Alex Morgan', 'StaticText')))
    def compact(entries):
        title = journey.element(entries, 'Alex Morgan', 'Button')
        composer = journey.element(entries, 'Message', 'TextArea')
        require(composer['x'] < 40, 'Show the portrait conversation full-width')
        require(composer['width'] > journey.screen['width'] * 0.85, 'Use the full portrait pane')
        journey.element(entries, 'Back')
        require(not any(e.get('label') == 'Chat' and e.get('role') == 'RadioButton' for e in entries), 'Hide tabs in the pushed conversation')
        return title

    title = capture('inner-portrait', compact)
    journey.tap(title)
    def contact(entries):
        journey.element(entries, 'Call', 'Button')
        require(any(e.get('uniqueId') == 'Contact details' for e in entries), 'Retain the open contact')
        if min(journey.screen['width'], journey.screen['height']) >= 600 and journey.screen['width'] < journey.screen['height']:
            close = journey.element(entries, 'Close', 'Button')
            composer = journey.element(entries, 'Message', 'TextArea')
            require(close['x'] > journey.screen['width'] / 2 - 30 and close['y'] < 80,
                    'Show the portrait contact in a full-height trailing inspector')
            require(composer['x'] + composer['width'] <= close['x'] + 20,
                    'Tile the portrait conversation beside the contact')
    capture('contact-portrait', contact)
    for index, orientation in enumerate(('landscape-left', 'portrait', 'landscape-right', 'portrait')):
        journey.run('ios', 'rotate', orientation)
        time.sleep(1)
        capture(f'contact-rotated-{index}-{orientation}', contact)
    journey.tap(journey.wait('close-contact', lambda es: journey.element(es, 'Close', 'Button')))
    capture('contact-closed', compact)
    for orientation in ('landscape-left', 'portrait'):
        journey.run('ios', 'rotate', orientation)
        journey.run('ios', 'fold', 'half')
        time.sleep(1)
        capture(f'half-{orientation}', split if orientation.startswith('landscape') else compact)
        journey.run('ios', 'fold', 'open')
    journey.run('ios', 'fold', 'closed')
    journey.run('ios', 'rotate', 'portrait')
    def cover_conversation(entries):
        journey.element(entries, 'Alex Morgan', 'Button')
        journey.element(entries, 'Message', 'TextArea')
        return journey.element(entries, 'Back')

    capture('cover-conversation', cover_conversation)
    journey.tap(journey.wait('cover-title', lambda es: journey.element(es, 'Alex Morgan', 'Button')))
    def cover_contact(entries):
        contact(entries)
        journey.element(entries, 'Close', 'Button')
    capture('cover-contact-sheet', cover_contact)
    journey.run('ios', 'fold', 'open')
    journey.run('ios', 'rotate', 'portrait')
    capture('inner-contact-from-cover', contact)
    journey.run('ios', 'fold', 'closed')
    journey.run('ios', 'rotate', 'portrait')
    capture('cover-contact-from-inner', cover_contact)
    journey.tap(journey.wait('cover-contact-close', lambda es: journey.element(es, 'Close', 'Button')))
    back = capture('cover-conversation-after-contact', cover_conversation)
    journey.tap(back)
    capture('cover-list', lambda es: (
        journey.element(es, 'Alex Morgan', 'StaticText'), journey.element(es, 'Chat', 'RadioButton')
    ))
    journey.run('ios', 'fold', 'open')
    journey.run('ios', 'rotate', 'portrait')
    def restored(entries):
        journey.element(entries, 'Chat', 'RadioButton')
        row = journey.element(entries, 'Jamie Chen', 'StaticText')
        require(row['width'] > journey.screen['width'] * 0.9, 'Restore the full-width inner portrait list')
    capture('inner-restored-list', restored)
    print(f'Portrait pushes, landscape split, contact rotation, half-open and cover checks passed. Evidence: {args.output}')


if __name__ == '__main__':
    main()
