#!/usr/bin/env python3
"""Detect a missing contact avatar inside a recorded Duo rotation round trip.

Record with the contact already open and leave it open until recording stops. The contact's
large teal avatar must remain visible in every recorded frame, including native rotation.
The smaller conversation/row avatars must not count as the contact. No fixed screen position
or orientation is assumed. Inspect reported frames before treating a failure as an app defect.
"""
import argparse
from fractions import Fraction
import json
from pathlib import Path
import subprocess


def largest_avatar(frame, width, height):
    mask = bytearray(
        r < 205 and 65 < g < 235 and 80 < b < 240
        and g - r > 12 and b - r > 12 and -30 < b - g < 40
        for r, g, b in zip(frame[0::3], frame[1::3], frame[2::3])
    )
    largest = 0
    start = mask.find(b'\x01')
    while start != -1:
        mask[start] = 0
        pending = [start]
        area = 0
        while pending:
            i = pending.pop()
            area += 1
            x = i % width
            neighbors = []
            if x: neighbors.append(i - 1)
            if x + 1 < width: neighbors.append(i + 1)
            if i >= width: neighbors.append(i - width)
            if i + width < len(mask): neighbors.append(i + width)
            for n in neighbors:
                if mask[n]:
                    mask[n] = 0
                    pending.append(n)
        largest = max(largest, area)
        start = mask.find(b'\x01', start + 1)
    return largest


def verify(video, output, minimum_area=180):
    info = json.loads(subprocess.check_output([
        'ffprobe', '-v', 'error', '-select_streams', 'v:0',
        '-show_frames', '-show_entries', 'stream=width,height,time_base:frame=best_effort_timestamp_time', '-of', 'json', str(video)
    ], text=True))
    timestamps = [float(f['best_effort_timestamp_time']) for f in info['frames']]
    info = info['streams'][0]
    time_base = Fraction(info['time_base'])
    scale = 318 / max(info['width'], info['height'])
    width, height = (round(info[k] * scale) for k in ('width', 'height'))
    command = ['ffmpeg', '-v', 'error', '-noautorotate', '-i', str(video), '-vf',
               f'scale={width}:{height}',
               '-enc_time_base', f'{time_base.numerator}:{time_base.denominator}',
               '-fps_mode', 'passthrough', '-pix_fmt', 'rgb24', '-f', 'rawvideo', 'pipe:1']
    areas = []
    size = width * height * 3
    with subprocess.Popen(command, stdout=subprocess.PIPE) as process:
        while frame := process.stdout.read(size):
            if len(frame) != size:
                raise ValueError('Incomplete recording frame')
            areas.append(largest_avatar(frame, width, height))
        if process.wait():
            raise ValueError('Could not decode recording')
    if len(areas) != len(timestamps):
        raise ValueError('Decoded frames do not match the recording timestamps; result is inconclusive')
    present = [i for i, area in enumerate(areas) if area >= minimum_area]
    if not present:
        raise ValueError('No large contact avatar detected')
    first, last = present[0], present[-1]
    gaps = []
    start = None
    for i in range(first, last + 2):
        missing = i <= last and areas[i] < minimum_area
        if missing and start is None:
            start = i
        elif not missing and start is not None:
            gaps.append({'first_frame': start, 'last_frame': i - 1,
                         'start_seconds': round(timestamps[start] - timestamps[0], 3),
                         'duration_seconds': round(timestamps[i] - timestamps[start], 3)})
            start = None
    result = {'video': str(video), 'sampling': 'every decoded frame at its original timestamp',
              'minimum_area': minimum_area,
              'frame_size': [width, height], 'frames': len(areas),
              'checked_first_frame': first, 'checked_last_frame': last,
              'missing_contact_intervals': gaps, 'frame_timestamps': timestamps, 'largest_avatar_areas': areas}
    output.mkdir(parents=True, exist_ok=True)
    (output / 'contact-continuity.json').write_text(json.dumps(result, indent=2) + '\n')
    if timestamps[last] - timestamps[first] < 1:
        raise ValueError('Record at least one second with the contact open')
    if first != 0 or last != len(areas) - 1:
        raise ValueError('The contact must be visible at the recording start and end; inspect the boundary frames')
    if gaps:
        raise ValueError('Contact disappeared: ' + ', '.join(
            f"{g['start_seconds']:.3f}s for {g['duration_seconds']:.3f}s" for g in gaps))
    print(f'Contact visible in all {len(areas)} original frames. Report: {output}')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('video', type=Path)
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    try:
        verify(args.video, args.output)
    except ValueError as error:
        parser.exit(1, str(error) + '\n')
