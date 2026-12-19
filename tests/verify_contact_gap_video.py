#!/usr/bin/env python3
"""Measure newest-blue-bubble motion in an upright 951×669 Duo contact recording.

Choose a start before opening (after expansion settles), and an end after closing.
Keep Alex's newest short sent message visible, keyboard hidden, throughout. This
checks every original video frame, including synchronous-layout gaps in traces.
Composer stationarity is checked separately from the recorded native probes.
"""
import argparse
from fractions import Fraction
import json
from pathlib import Path
import subprocess


def bubble_bottom(frame, width, height):
    for y in range(height - 1, -1, -1):
        row = frame[y * width * 3:(y + 1) * width * 3]
        if sum(r < 80 and 70 < g < 190 and b > 190
               for r, g, b in zip(row[0::3], row[1::3], row[2::3])) >= 15:
            return y
    raise ValueError('Newest outgoing bubble absent; inspect this frame')


def verify(video, start, end, output, trace, composer_top=598.6666667):
    probes = json.loads(trace.read_text())
    if start is None or end is None:
        sync = json.loads((trace.parent / 'report.json').read_text()).get('videoSync')
        if not sync or sync.get('matchedEdges', 0) < 4 or sync.get('errorBound', 1) > 0.1:
            raise ValueError('Need aligned recording markers; inconclusive')
        opening = next(e['time'] for e in probes['events']
                       if e['name'] == 'scenario.step' and e.get('input', {}).get('action') == 'open contact')
        start = opening - 0.1 - sync['offset'] if start is None else start
        end = probes['finishTime'] - sync['offset'] if end is None else end
    info = json.loads(subprocess.check_output([
        'ffprobe', '-v', 'error', '-select_streams', 'v:0', '-show_frames',
        '-show_entries', 'stream=width,height,time_base:frame=best_effort_timestamp_time',
        '-of', 'json', str(video)], text=True))
    timestamps = [float(f['best_effort_timestamp_time']) for f in info['frames']]
    stream = info['streams'][0]
    time_base = Fraction(stream['time_base'])
    filters = []
    if stream['height'] > stream['width']:
        filters.append('transpose=clock')
    top, height = int(composer_top) - 70, 70
    filters += ['scale=951:669', f'crop=951:{height}:0:{top}']
    command = ['ffmpeg', '-v', 'error', '-noautorotate', '-i', str(video), '-vf', ','.join(filters),
               '-enc_time_base', f'{time_base.numerator}:{time_base.denominator}',
               '-fps_mode', 'passthrough', '-pix_fmt', 'rgb24', '-f', 'rawvideo', 'pipe:1']
    samples = []
    size, index = 951 * height * 3, 0
    with subprocess.Popen(command, stdout=subprocess.PIPE) as process:
        while frame := process.stdout.read(size):
            if len(frame) != size or index >= len(timestamps):
                raise ValueError('Incomplete or unaligned frame')
            timestamp = timestamps[index] - timestamps[0]
            if start <= timestamp <= end:
                bottom = top + bubble_bottom(frame, 951, height)
                samples.append({'frame': index, 'time': timestamp, 'bottom': bottom,
                                'gap': composer_top - bottom})
            index += 1
        if process.wait() or index != len(timestamps):
            raise ValueError('Decoded frames do not match timestamps; inconclusive')
    if not samples or samples[-1]['time'] - samples[0]['time'] < 1:
        raise ValueError('Need at least one second covering opening and closing')
    composer_positions = [o['frame']['y'] for f in probes['frames']
                          for o in f['observations']
                          if o['id'] == 'composer' and o['status'] == 'observed'
                          and not o.get('isHidden', False)]
    if not composer_positions:
        raise ValueError('No recorded composer positions; inconclusive')
    composer_drift = max(abs(y - composer_top) for y in composer_positions)
    initial = samples[0]['bottom']
    drift = max(abs(s['bottom'] - initial) for s in samples)
    result = {'video': str(video), 'sampling': 'every original frame in the requested window',
              'composer_top': composer_top, 'composer_drift_pt': composer_drift, 'frames': len(samples), 'maximum_drift_pt': drift,
              'minimum_gap_pt': min(s['gap'] for s in samples),
              'maximum_gap_pt': max(s['gap'] for s in samples), 'samples': samples}
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps(result, indent=2) + '\n')
    print(f'{len(samples)} original frames; newest bubble drift {drift} pt; report {output}')
    if composer_drift > 1:
        raise ValueError(f'Composer moved {composer_drift} pt; inspect the recording')
    if drift > 1:
        raise ValueError(f'Newest message moved {drift} pt relative to the stationary composer')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('video', type=Path)
    parser.add_argument('--start', type=float)
    parser.add_argument('--end', type=float)
    parser.add_argument('--composer-top', type=float, default=598.6666667)
    parser.add_argument('--output', required=True, type=Path)
    parser.add_argument('--trace', required=True, type=Path)
    args = parser.parse_args()
    verify(args.video, args.start, args.end, args.output, args.trace, args.composer_top)
