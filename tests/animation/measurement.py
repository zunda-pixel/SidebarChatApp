"""Evaluate unchanged callback checks using the published event-only probe."""
import copy
import json


def selection_latency_ms(cadence):
    """Elapsed time to the next display callback, using only the cadence trace clock."""
    step = next((e['time'] for e in cadence['events'] if e['name'] == 'scenario.step'), None)
    if step is None:
        return None
    return next(((f['time'] - step) * 1000 for f in cadence['frames']
                 if f.get('label') is None and f['time'] > step), None)


def callback_suite(suite):
    return dict(id=suite['id'], checks=copy.deepcopy([c for c in suite['checks'] if c['type'] == 'callbackGaps']))


def validate_pair(geometry, cadence, suite, measured_suite):
    if (geometry['runKind'] != 'functional' or cadence['runKind'] != 'performance'
            or cadence['scenario']['parameters']['measurementMode'] != 'cadence'
            or cadence['sampling']['geometrySource'] != 'none' or not cadence['frames']
            or any(f.get('label') is not None or f['observations'] for f in cadence['frames'])
            or geometry['scenario']['id'] != cadence['scenario']['id']
            or [s['action'] for s in geometry['scenario'].get('steps', [])] != [s['action'] for s in cadence['scenario'].get('steps', [])]
            or callback_suite(suite) != measured_suite):
        raise ValueError('Cadence must replay the same scenario and unchanged callback checks without geometry work')
    for key in ['defect', 'timeScale']:
        if geometry['scenario']['parameters'][key] != cadence['scenario']['parameters'][key]:
            raise ValueError('Cadence scenario changed: ' + key)
    for key in ['appBundleID', 'appVersion', 'appBuild', 'buildConfiguration', 'osVersion', 'deviceModel', 'isSimulator',
                'windowSize', 'displayScale', 'appearance', 'contentSizeCategory']:
        if geometry['environment'][key] != cadence['environment'][key]:
            raise ValueError('Cadence environment changed: ' + key)
    if geometry['environment']['slowAnimations']['state'] != cadence['environment']['slowAnimations']['state']:
        raise ValueError('Cadence Slow Animations changed')


def merge_results(original, measured, callbacks):
    replacements = {r['id']: r for r in measured['results']}
    if set(replacements) != {c['id'] for c in callbacks['checks']} or len(replacements) != len(measured['results']):
        raise ValueError('Callback report does not match the unchanged suite')
    combined = copy.deepcopy(original)
    combined['results'] = [replacements.get(r['id'], r) for r in combined['results']]
    statuses = [r['status'] for r in combined['results'] if r['required']]
    code = 1 if 'fail' in statuses else 2 if any(s != 'pass' for s in statuses) else 0
    return combined, code


def combine_report(out, original, cadence_out, error=None):
    suite = json.loads((out / 'suite.json').read_text())
    callbacks = callback_suite(suite)
    try:
        if error:
            raise ValueError(error)
        geometry = json.loads((out / 'trace.json').read_text())
        cadence = json.loads((cadence_out / 'trace.json').read_text())
        measured_suite = json.loads((cadence_out / 'suite.json').read_text())
        validate_pair(geometry, cadence, suite, measured_suite)
        measured = json.loads((cadence_out / 'report.json').read_text())
        combined, code = merge_results(original, measured, callbacks)
    except (ValueError, KeyError, OSError) as failure:
        failed = dict(results=[dict(id=c['id'], type='callbackGaps', required=c['required'], status='inconclusive',
                                    summary='Cadence measurement unavailable: ' + str(failure), findings=[]) for c in callbacks['checks']])
        combined, code = merge_results(original, failed, callbacks)
    (out / 'report.json').rename(out / 'geometry-report.json')
    (out / 'report.txt').rename(out / 'geometry-report.txt')
    combined.setdefault('evidence', []).append(dict(kind='trace', path=str(cadence_out / 'trace.json')))
    (out / 'report.json').write_text(json.dumps(combined, indent=2))
    (out / 'report.txt').write_text('\n'.join(f'{r["status"]}: {r["id"]}: {r["summary"]}' for r in combined['results']) + '\n')
    return combined, code
