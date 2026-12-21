"""Read-only checks of enrolled production source proofs and their consumers.

Examples:
  python tools/check_source_compatibility.py --list
  python tools/check_source_compatibility.py --input PZSurvivorToolkit:media/lua/client/PZSurvivorToolkit/ActionQueueOperations.lua
  python tools/check_source_compatibility.py --game "$PZ_GAME" --game-version 42.23 --mod-source SaucedCarts="$CART_MOD" --json

A pass checks enrolled source identities, not gameplay or arbitrary live callback
replacement. Only the explicitly declared callback first-statement lines are
checked structurally; the focused behavior checks still validate live bindings.
Approved values are read from production Lua and are never rewritten.
"""
import argparse
import json
from pathlib import Path
import re
import sys

try:
    from .mod_integrations import REVIEWED_INPUTS, source_path
    from .queue_checks.game_version import DEFAULT_GAME_VERSION
except ImportError:
    from mod_integrations import REVIEWED_INPUTS, source_path
    from queue_checks.game_version import DEFAULT_GAME_VERSION


def reader_lines(text):
    """Java BufferedReader.readLine delimiters; no extra record after final EOL."""
    if not text:
        return []
    lines = re.split(r'\r\n|\r|\n', text)
    if text.endswith(('\r', '\n')):
        lines.pop()
    return lines


def source_checksum(text, adler=True, limit=2000000):
    """SourceProof.checksum: UTF-16 code units and a synthetic LF per record."""
    value, total, units = (1 if adler else 5381), 0, 0
    for line in reader_lines(text):
        data = (line + '\n').encode('utf-16-le')
        for offset in range(0, len(data), 2):
            units += 1
            if units > limit:
                return None
            unit = data[offset] + data[offset + 1] * 256
            if adler:
                value = (value + unit) % 65521
                total = (total + value) % 65521
            else:
                value = (value * 33 + unit) % 4294967296
    return total * 65536 + value if adler else value


_LONG_OPEN = re.compile(r'\[(=*)\[')


def without_comments(text, *, mask_strings=False):
    """Mask Lua comments (optionally strings), preserving offsets and lines."""
    result, index = list(text), 0
    while index < len(text):
        if text[index] in "'\"":
            begin = index
            quote = text[index]
            index += 1
            while index < len(text):
                if text[index] == '\\':
                    index += 2
                elif text[index] == quote:
                    index += 1
                    break
                else:
                    index += 1
            if mask_strings:
                result[begin:index] = ['\n' if char == '\n' else ' ' for char in text[begin:index]]
            continue
        comment = text.startswith('--', index)
        opening = _LONG_OPEN.match(text, index + 2 if comment else index)
        if opening:
            begin = index + (2 if comment else 0)
            closing = ']' + opening[1] + ']'
            finish = text.find(closing, begin + len(opening[0]))
            finish = len(text) if finish < 0 else finish + len(closing)
        elif comment:
            finish = text.find('\n', index)
            finish = len(text) if finish < 0 else finish
        else:
            index += 1
            continue
        if comment or mask_strings:
            result[index:finish] = ['\n' if char == '\n' else ' ' for char in text[index:finish]]
        index = finish
    return ''.join(result)


def production_matches(code, pattern):
    masked = without_comments(code, mask_strings=True)
    return [match for match in re.finditer(pattern, code) if not masked[match.start()].isspace()]


def approved(code, pattern):
    matches = production_matches(code, pattern)
    if len(matches) != 1:
        raise ValueError('Production approval is missing or ambiguous; review the catalog and consumer')
    return int(matches[0][1])


def check_input(spec, project, mod_sources=None, *, version=DEFAULT_GAME_VERSION, game=None):
    row = dict(feature=spec.feature, mod=spec.mod, input=spec.path,
               consumers=[spec.consumer], tests=list(spec.tests), callbacks=[])
    try:
        consumer = without_comments((project / spec.consumer).read_text(encoding='utf-8'))
    except FileNotFoundError:
        return dict(row, status='missing', reason='Production consumer is missing')
    except (OSError, UnicodeError) as error:
        return dict(row, status='unreadable', reason=str(error))
    try:
        row['expected'] = approved(consumer, spec.approval)
        if spec.guard and len(production_matches(consumer, spec.guard)) != spec.guard_count:
            raise ValueError('Production checksum call changed; review its algorithm and reader contract')
        for callback in spec.callbacks:
            row['callbacks'].append(dict(name=callback.name, expected=approved(consumer, callback.approval)))
    except ValueError as error:
        return dict(row, status='invalid-approval', reason=str(error))
    try:
        if spec.mod == 'game':
            path = Path(game) / spec.path if game is not None else None
        else:
            root = (mod_sources or {}).get(spec.mod)
            if root is None and spec.mod == 'PZSurvivorToolkit':
                root = project / 'PZSurvivorToolkit'
            path = source_path(Path(root), spec.path, optional=True, version=version) if root is not None else None
        if path is None or not path.is_file():
            return dict(row, status='missing', reason='Reviewed input is unavailable; supply its game or mod root')
        # read_bytes avoids Python universal-newline/Unicode-separator surprises.
        text = path.read_bytes().decode('utf-8')
        row['actual'] = source_checksum(text)
        code = without_comments(text.replace('\r\n', '\n').replace('\r', '\n'), mask_strings=True)
        for callback, result in zip(spec.callbacks, row['callbacks']):
            matches = list(re.finditer(callback.first_statement, code))
            result['actual'] = code.count('\n', 0, matches[0].start(1)) + 1 if len(matches) == 1 else None
            result['status'] = 'matched' if result['actual'] == result['expected'] else 'changed'
        changed = row['actual'] != row['expected'] or any(item['status'] != 'matched' for item in row['callbacks'])
        return dict(row, status='changed' if changed else 'matched')
    except FileNotFoundError:
        return dict(row, status='missing', reason='Reviewed input root is missing')
    except (OSError, UnicodeError, ValueError) as error:
        return dict(row, status='unreadable', reason=str(error))


def test_commands(rows):
    tests = sorted({test for row in rows for test in row['tests']})
    lua = [test for test in tests if test.endswith('.lua')]
    python = [test for test in tests if not test.endswith('.lua')]
    commands = []
    if lua:
        inputs = '--game "$PZ_GAME"'
        if 'test_action_queue_wring.lua' in lua:
            inputs += ' --cleanui-inventory-pane "$CLEANUI_PANE"'
        commands.append('uv run --locked python tools/run_tests.py ' + inputs + ' ' +
                        ' '.join('--test ' + test.removesuffix('.lua') for test in lua))
    if python:
        commands.append('uv run --locked python -m unittest ' + ' '.join(python))
    return commands


def affected_inputs(specs, changed):
    """Follow reviewed source -> consumer chains after any selected file changes."""
    affected, paths, original = set(), set(changed), set(changed)
    while True:
        previous = len(affected)
        for spec in specs:
            source = 'PZSurvivorToolkit/42/' + spec.path if spec.mod == 'PZSurvivorToolkit' else spec.path
            if source in paths or spec.consumer in original or original.intersection(spec.delegates):
                affected.add(spec)
                paths.add(spec.consumer)
        if len(affected) == previous:
            return affected


def parse_mod(value):
    identifier, separator, path = value.partition('=')
    if not separator or not identifier or not path:
        raise argparse.ArgumentTypeError('Expected MOD_ID=/path/to/mod-root')
    if identifier == 'game':
        raise argparse.ArgumentTypeError('Use --game for game sources')
    return identifier, Path(path)


def parse_version(value):
    if not re.fullmatch(r'42\.\d+(?:\.\d+)?', value):
        raise argparse.ArgumentTypeError('Expected the current Build 42 version, e.g. 42.23')
    return tuple(map(int, value.split('.')))


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--project', type=Path, default=Path(__file__).resolve().parents[1])
    parser.add_argument('--game', type=Path, help='Directory containing media/lua')
    parser.add_argument('--game-version', type=parse_version, default=DEFAULT_GAME_VERSION,
                        help='Build 42 layer selection (default: %s)' % '.'.join(map(str, DEFAULT_GAME_VERSION)))
    parser.add_argument('--mod-source', action='append', type=parse_mod, default=[], help='MOD_ID=mod-root; repeat for external inputs')
    parser.add_argument('--feature', action='append', choices=sorted({spec.feature for spec in REVIEWED_INPUTS}), default=[])
    parser.add_argument('--input', action='append', default=[], help='Select MOD_ID:media/path from --list; repeat as needed')
    parser.add_argument('--changed', action='append', default=[], help='Select consumers affected by a project-relative source/consumer path')
    parser.add_argument('--list', action='store_true', help='List enrolled inputs, consumers and focused checks without reading source files')
    parser.add_argument('--json', action='store_true', help='Print machine-readable results')
    parser.add_argument('--report', type=Path, help='Write a JSON report')
    args = parser.parse_args(argv)
    known = {spec.mod + ':' + spec.path for spec in REVIEWED_INPUTS}
    if set(args.input) - known:
        parser.error('Unknown reviewed input: ' + ', '.join(sorted(set(args.input) - known)))
    affected = affected_inputs(REVIEWED_INPUTS, args.changed) if args.changed else None
    specs = [spec for spec in REVIEWED_INPUTS
             if (not args.feature or spec.feature in args.feature)
             and (not args.input or spec.mod + ':' + spec.path in args.input)
             and (affected is None or spec in affected)]
    if not specs:
        parser.error('No enrolled dependencies match; --list shows the scope of this catalog')
    sources = {}
    for identifier, path in args.mod_source:
        if identifier in sources:
            parser.error('Duplicate --mod-source: ' + identifier)
        if identifier not in {spec.mod for spec in REVIEWED_INPUTS}:
            parser.error('Unknown reviewed mod: ' + identifier)
        sources[identifier] = path
    rows = ([dict(spec._asdict(), key=spec.mod + ':' + spec.path, callbacks=[item._asdict() for item in spec.callbacks]) for spec in specs]
            if args.list else [check_input(spec, args.project, sources, version=args.game_version, game=args.game) for spec in specs])
    passed = args.list or all(row['status'] == 'matched' for row in rows)
    report = dict(status='catalog' if args.list else 'passed' if passed else 'failed', inputs=rows,
                  commands=test_commands([dict(tests=list(spec.tests)) for spec in specs]),
                  scope='Enrolled source proofs only; callback lines are structural checks, not live metadata or gameplay qualification.')
    if args.report:
        args.report.write_text(json.dumps(report, indent=2) + '\n', encoding='utf-8')
    if args.json:
        print(json.dumps(report, indent=2))
    else:
        for row in rows:
            print((row.get('status', 'catalog') + ': ' + row['mod'] + ':' + row.get('input', row.get('path', '')) +
                   ' -> ' + row['feature'] + ' -> ' + ', '.join(row.get('consumers', [row.get('consumer', '')]))))
            if not args.list and row['status'] != 'matched':
                print('  ' + row.get('reason', 'checksum expected=' + str(row.get('expected')) + ' actual=' + str(row.get('actual'))))
            for callback in row['callbacks']:
                if callback.get('status') == 'changed':
                    print('  callback ' + callback['name'] + ': expected=' + str(callback['expected']) + ' actual=' + str(callback['actual']))
        for command in report['commands']:
            print('Check: ' + command)
        print(report['scope'])
    return 0 if passed else 1


if __name__ == '__main__':
    sys.exit(main())
