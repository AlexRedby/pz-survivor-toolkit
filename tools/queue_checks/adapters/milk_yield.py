"""Verify physical native milking receipts on the SP or Host authority."""
import json
import math
import struct


_CASES = ('milk-yield', 'milk-full', 'milk-no-room', 'milk-stop', 'milk-stress')


def _require(condition, message):
    if not condition:
        raise ValueError(message)


def _float32(value):
    _require(type(value) in (int, float) and math.isfinite(value), 'Invalid numeric milk observation')
    return struct.unpack('f', struct.pack('f', value))[0]


def _state(row, ids, capacity):
    _require(type(row['bucket']) is int and row['bucket'] == ids['vessel']['id']
             and type(row['animal']) is int and row['animal'] == ids['animal']['id'],
             'Milk observation changed the selected vessel or cow')
    amount = _float32(row['amount'])
    milk = _float32(row['milk'])
    _require(_float32(row['capacity']) == capacity and 0 <= amount <= capacity and milk >= 0
             and _float32(row['primary']) == amount
             and (row['fluid'] == ids['vessel']['fluid'] if amount else row['fluid'] is False),
             'Milk volume, capacity or purity differs')
    full = abs(_float32(capacity - amount)) < _float32(.0001)
    _require(row['full'] is full, 'Vessel fullness differs from observed volume')
    root, world = row['root'], row['world']
    _require(type(root) is bool and type(world) is bool and not (root and world),
             'Invalid milking vessel location')
    _float32(row['stress'])
    location = 0 if root else 2 if world else 1  # root, detached, floor
    return milk, amount, location, full


def _snapshot(row, ids, capacity):
    animal = ids['animal']
    _require(row['case'] == ids['case'] and row['animalType'] == animal['type']
             and type(row['animal']) is int and row['animal'] == animal['id']
             and type(row['online']) is int and row['online'] == animal['online'],
             'Authority milk snapshot changed case or cow identity')
    return _state(row['vessel'], ids, capacity)


def match_snapshot(value, expected, ids):
    """Match physical properties after replication, excluding passive stress drift."""
    capacity = _float32(expected['vessel']['capacity'])
    _require(_snapshot(value, ids, capacity) == _snapshot(expected, ids, capacity),
             'Client vessel or cow differs from authority')


def check_fill(ids, offered, filled, baseline):
    """Only the fixture can consume the last bit of space before selection."""
    capacity = _float32(baseline['vessel']['capacity'])
    before = (_float32(.25), _float32(capacity - .05), 0, False)
    after = (_float32(.25), capacity, 0, True)
    _require(ids['case'] == filled['case'] == 'milk-no-room'
             and _snapshot(ids['baseline'], ids, capacity) == before
             and _snapshot(offered, ids, capacity) == before and offered['changes'] == ids['baseline']['changes'] == []
             and _state(filled['before'], ids, capacity) == before
             and _state(filled['after'], ids, capacity) == after
             and _snapshot(baseline, ids, capacity) == after,
             'Vessel did not fill between the real menu offer and selection')


def check(ids, baseline, final, changes):
    """Return liters credited to the selected vessel, or raise ValueError."""
    try:
        return _check(ids, baseline, final, changes)
    except (KeyError, TypeError, OverflowError) as error:
        raise ValueError('Malformed physical milk evidence') from error


def _check(ids, baseline, final, changes):
    case = ids['case']
    _require(case in _CASES, 'Unknown milk case')
    vessel, animal = ids['vessel'], ids['animal']
    kind = 'Base.WaterBottle' if case in ('milk-full', 'milk-no-room') else 'Base.Bucket'
    _require(vessel['type'] == kind and vessel['fluid'] == 'CowMilk'
             and animal['type'] == 'cow' and animal['breed'] == 'holstein'
             and all(type(value) is int for value in (vessel['id'], animal['id'], animal['online'])),
             'Unexpected cow, breed fluid or selected vessel')
    capacity = _float32(baseline['vessel']['capacity'])
    _require(capacity > 0, 'Nonpositive milking vessel capacity')
    previous = _snapshot(baseline, ids, capacity)
    settled = _snapshot(final, ids, capacity)
    initial_milk = _float32(2.05 if case == 'milk-stop' else .25)
    if case == 'milk-no-room':
        _require(previous == settled == (initial_milk, capacity, 0, True)
                 and changes == final['changes'] == baseline['changes'] == [],
                 'No-room control changed the cow or vessel after the fixture fill')
        return 0.0
    initial_amount = _float32({'milk-full': capacity - .05, 'milk-stress': .2}.get(case, 0))
    _require(previous == (initial_milk, initial_amount, 0, False) and baseline['changes'] == [],
             'Authority milk baseline differs from prepared seed')
    strained = case == 'milk-stress'
    _require(not strained or baseline['vessel']['stress'] > 40,
             'Cow was below the native spill stress threshold at baseline')
    _require(type(changes) is list and changes and type(final['changes']) is list
             and json.dumps(changes, sort_keys=True) == json.dumps(final['changes'], sort_keys=True),
             'Missing, altered or duplicated raw milk change ledger')
    if case in ('milk-yield', 'milk-full'):
        _require(len(changes) == (2 if case == 'milk-yield' else 1),
                 'Unexpected number of observed native milk portions')

    portion = _float32(.1)
    for sequence, change in enumerate(changes, 1):
        _require(change['case'] == case and type(change['sequence']) is int
                 and change['sequence'] == sequence and type(change['at']) is int
                 and (sequence == 1 or changes[sequence-2]['at'] <= change['at']),
                 'Foreign or out-of-sequence raw milk observation')
        before = _state(change['before'], ids, capacity)
        after = _state(change['after'], ids, capacity)
        _require(before == previous and before != after, 'Discontinuous or repeated milk observation')
        milk, amount, location, full = before
        after_milk, after_amount, after_location, _ = after
        if strained:
            _require(after_milk == milk and after_location >= location and after_amount in (amount, 0)
                     and (after_location == 0 or after_amount == 0),
                     'Stress did not spill the selected bucket before moving it to the floor')
        else:
            # Java clamps the addition to the available capacity and debits the
            # cow by the actual float32 gain of the selected fluid container.
            expected_amount = _float32(amount + min(portion, _float32(capacity - amount)))
            expected_milk = _float32(milk - _float32(expected_amount - amount))
            _require(location == after_location == 0 and not full and milk >= portion
                     and after_amount > amount and (after_amount, after_milk) == (expected_amount, expected_milk),
                     'Native milk portion differs from the observed vessel credit and cow debit')
        previous = after

    _require(previous == settled, 'Authority settled milk state differs from the last raw observation')
    milk, amount, location, full = settled
    if strained:
        _require(location == 2 and amount == 0, 'Spilled bucket did not settle on the floor')
        return 0.0
    if case == 'milk-yield':
        _require(milk < portion and not full, 'Milk yield did not exhaust the available portions')
    elif case == 'milk-full':
        _require(amount == capacity and full and milk >= portion, 'Milk was not limited by the full bottle')
    else:
        _require(milk >= portion and not full, 'Milking stop left no further portion available')
    return amount - initial_amount
