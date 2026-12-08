#!/usr/bin/env python3
"""From a fresh Home launch, check inner split and contact retention using sim-use."""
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
    title = capture('inner-portrait', split)
    journey.wait('inner-bottom-tabs', lambda es: journey.element(es, 'Chat', 'RadioButton'))
    journey.tap(title)
    capture('contact-portrait', lambda es: split(es, True))
    for index, orientation in enumerate(('landscape-left', 'portrait', 'landscape-right', 'portrait')):
        journey.run('ios', 'rotate', orientation)
        time.sleep(1)
        capture(f'contact-rotated-{index}-{orientation}', lambda es: split(es, True))
    journey.tap(journey.wait('close-contact', lambda es: journey.element(es, 'Alex Morgan', 'Button')))
    capture('contact-closed', split)
    for orientation in ('landscape-left', 'portrait'):
        journey.run('ios', 'rotate', orientation)
        journey.run('ios', 'fold', 'half')
        time.sleep(1)
        capture(f'half-{orientation}', split)
        journey.run('ios', 'fold', 'open')
    journey.run('ios', 'fold', 'closed')
    journey.run('ios', 'rotate', 'portrait')
    def compact(entries):
        journey.element(entries, 'Alex Morgan', 'Button')
        journey.element(entries, 'Message', 'TextArea')
        return journey.element(entries, 'Back')

    back = capture('cover-conversation', compact)
    journey.tap(back)
    capture('cover-list', lambda es: (
        journey.element(es, 'Alex Morgan', 'StaticText'), journey.element(es, 'Chat', 'RadioButton')
    ))
    journey.run('ios', 'fold', 'open')
    journey.run('ios', 'rotate', 'portrait')
    def restored(entries):
        journey.element(entries, 'Chat', 'RadioButton')
        row = journey.element(entries, 'Jamie Chen', 'StaticText')
        require(row['width'] < journey.screen['width'] * 0.6, 'Restore the inner portrait split list')
    capture('inner-restored-list', restored)
    print(f'Inner split, contact rotation, half-open and cover checks passed. Evidence: {args.output}')


if __name__ == '__main__':
    main()
