"""Verify physical native milking receipts on the SP or Host authority."""
import json
import math
import struct
from typing import NamedTuple


_CASES = ('milk-yield', 'milk-full', 'milk-no-room', 'milk-stop', 'milk-stress')
_ALL_CASES = ('milk-all-switch', 'milk-all-full', 'milk-all-masked', 'milk-all-missing', 'milk-all-stop', 'milk-all-stress')
_ROOT, _DETACHED, _FLOOR = range(3)


class _VesselState(NamedTuple):
    amount: float
    location: int
    full: bool


def _require(condition, message):
    if not condition:
        raise ValueError(message)


def _float32(value):
    _require(type(value) in (int, float) and math.isfinite(value), 'Invalid numeric milk observation')
    return struct.unpack('f', struct.pack('f', value))[0]


def _full(amount, capacity):
    return abs(_float32(capacity - amount)) < _float32(.0001)


def _vessel_state(row, vessel, capacity):
    _require(type(row['bucket']) is int and row['bucket'] == vessel['id'],
             'Milk observation changed the vessel')
    amount = _float32(row['amount'])
    _require(_float32(row['capacity']) == capacity and 0 <= amount <= capacity
             and _float32(row['primary']) == amount
             and (row['fluid'] == vessel['fluid'] if amount else row['fluid'] is False),
             'Milk volume, capacity or purity differs')
    full = _full(amount, capacity)
    _require(row['full'] is full, 'Vessel fullness differs from observed volume')
    root, world = row['root'], row['world']
    _require(type(root) is bool and type(world) is bool and not (root and world),
             'Invalid milking vessel location')
    return _VesselState(amount, _ROOT if root else _FLOOR if world else _DETACHED, full)


def _state(row, ids, capacity):
    _require(type(row['animal']) is int and row['animal'] == ids['animal']['id'],
             'Milk observation changed the cow')
    milk = _float32(row['milk'])
    _require(milk >= 0, 'Negative cow milk quantity')
    _float32(row['stress'])
    vessels = (_vessel_state(row, ids['vessel'], capacity),)
    if ids['case'] in _ALL_CASES:
        vessels += (_vessel_state(row['reserve'], ids['reserve'], capacity),)
    return milk, vessels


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


def _check_identities(ids):
    case = ids['case']
    _require(case in _CASES or case in _ALL_CASES, 'Unknown milk case')
    animal = ids['animal']
    _require(animal['type'] == 'cow' and animal['breed'] == 'holstein'
             and all(type(value) is int for value in (animal['id'], animal['online'])),
             'Unexpected cow or breed')
    first = ids['vessel']
    vessels = (first,)
    if case in _ALL_CASES:
        reserve = ids['reserve']
        _require(reserve['id'] != first['id'], 'Milk All requires two distinct vessels')
        vessels += (reserve,)
    kind = 'Base.WaterBottle' if case in _ALL_CASES or case in ('milk-full', 'milk-no-room') else 'Base.Bucket'
    kinds = (kind, 'Base.EmptyJar' if case == 'milk-all-masked' else kind)
    _require(all(type(vessel['id']) is int and vessel['type'] == kinds[i] and vessel['fluid'] == 'CowMilk'
                 for i, vessel in enumerate(vessels)), 'Unexpected milk vessel or fluid')


def _seed(case, capacity, *, before_selection=False):
    milk = _float32({'milk-stop': 2.05, 'milk-all-stop': 2.05, 'milk-all-switch': .30,
                     'milk-all-full': .35}.get(case, .25))
    if case in _ALL_CASES:
        location = _DETACHED if case == 'milk-all-missing' and not before_selection else _ROOT
        reserve_amount = _float32(capacity - .075) if case == 'milk-all-full' else 0
        return milk, (_VesselState(_float32(capacity - .05), location, False),
                      _VesselState(reserve_amount, _ROOT, False))
    if case == 'milk-no-room' and not before_selection:
        return milk, (_VesselState(capacity, _ROOT, True),)
    amount = {'milk-full': capacity - .05, 'milk-no-room': capacity - .05, 'milk-stress': .2}.get(case, 0)
    return milk, (_VesselState(_float32(amount), _ROOT, False),)


def _check_preselection(ids, offered, edit, baseline, case, message):
    _check_identities(ids)
    _require(ids['case'] == edit['case'] == case, message)
    capacity = _float32(baseline['vessel']['capacity'])
    before = _seed(case, capacity, before_selection=True)
    after = _seed(case, capacity)
    _require(_snapshot(ids['baseline'], ids, capacity) == before
             and _snapshot(offered, ids, capacity) == before
             and offered['changes'] == ids['baseline']['changes'] == baseline['changes'] == []
             and _state(edit['before'], ids, capacity) == before
             and _state(edit['after'], ids, capacity) == after
             and _snapshot(baseline, ids, capacity) == after, message)


def check_fill(ids, offered, filled, baseline):
    """Only the fixture can consume the last bit of space before selection."""
    _check_preselection(ids, offered, filled, baseline, 'milk-no-room',
                        'Vessel did not fill between the real menu offer and selection')


def check_withdrawal(ids, offered, withdrawn, baseline):
    """Require the fixture to detach the first vessel after the menu offer."""
    _check_preselection(ids, offered, withdrawn, baseline, 'milk-all-missing',
                        'First vessel was not withdrawn intact between the real menu offer and selection')


def check(ids, baseline, final, changes):
    """Return liters credited to the observed vessels, or raise ValueError."""
    try:
        return _check(ids, baseline, final, changes)
    except (KeyError, TypeError, OverflowError) as error:
        raise ValueError('Malformed physical milk evidence') from error


def _check_portion(before, after, capacity, portion):
    milk, vessels = before
    index = next((index for index, vessel in enumerate(vessels)
                  if vessel.location == _ROOT and not vessel.full), None)
    _require(index is not None and milk >= portion,
             'Native milk portion had no eligible vessel or cow supply')
    amount = vessels[index].amount
    # Java clamps the addition and debits the cow by the actual float32 gain.
    expected_amount = _float32(amount + min(portion, _float32(capacity - amount)))
    expected_milk = _float32(milk - _float32(expected_amount - amount))
    credit = _VesselState(expected_amount, _ROOT, _full(expected_amount, capacity))
    expected_vessels = vessels[:index] + (credit,) + vessels[index + 1:]
    _require(expected_amount > amount and after == (expected_milk, expected_vessels),
             'Native milk portion differs from the ordered vessel credit and cow debit')


def _check(ids, baseline, final, changes):
    _check_identities(ids)
    case = ids['case']
    capacity = _float32(baseline['vessel']['capacity'])
    _require(capacity > 0, 'Nonpositive milking vessel capacity')
    previous = _snapshot(baseline, ids, capacity)
    settled = _snapshot(final, ids, capacity)
    initial = _seed(case, capacity)
    _require(previous == initial and baseline['changes'] == [], 'Authority milk baseline differs from prepared seed')
    strained = case in ('milk-stress', 'milk-all-stress')
    _require(not strained or _float32(baseline['vessel']['stress']) > 40,
             'Cow was below the native spill stress threshold at baseline')
    if case in ('milk-no-room', 'milk-all-stress'):
        _require(settled == initial and changes == final['changes'] == [],
                 'No-yield control changed the cow or a vessel after the authority baseline')
        return 0.0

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
        if strained:
            milk, (vessel,) = before
            after_milk, (after_vessel,) = after
            _require(after_milk == milk and after_vessel.location >= vessel.location
                     and after_vessel.amount in (vessel.amount, 0)
                     and (after_vessel.location == _ROOT or after_vessel.amount == 0),
                     'Stress did not spill the selected bucket before moving it to the floor')
        else:
            _check_portion(before, after, capacity, portion)
        previous = after

    _require(previous == settled, 'Authority settled milk state differs from the last raw observation')
    milk, vessels = settled
    first = vessels[0]
    if strained:
        _require(first.location == _FLOOR and first.amount == 0, 'Spilled bucket did not settle on the floor')
        return 0.0

    if case in _ALL_CASES:
        reserve = vessels[1]
        if case == 'milk-all-masked':
            _require(first.full and milk >= portion and reserve == initial[1][1],
                     'Native selection did not stop with the other type still available')
            return first.amount - initial[1][0].amount
        _require(reserve.amount > initial[1][1].amount, 'Milk All did not credit the second vessel')
        if case in ('milk-all-switch', 'milk-all-missing'):
            _require(milk < portion and not reserve.full, 'Milk All did not exhaust the available portions')
        elif case == 'milk-all-full':
            _require(first.amount == reserve.amount == capacity and first.full and reserve.full and milk >= portion,
                     'Milk All was not limited by the two full bottles')
        else:
            _require(milk >= portion and not reserve.full, 'Milk All stop left no further portion available')
    elif case == 'milk-yield':
        _require(milk < portion and not first.full, 'Milk yield did not exhaust the available portions')
    elif case == 'milk-full':
        _require(first.amount == capacity and first.full and milk >= portion, 'Milk was not limited by the full bottle')
    else:
        _require(milk >= portion and not first.full, 'Milking stop left no further portion available')
    return sum(vessel.amount - start.amount for vessel, start in zip(vessels, initial[1], strict=True))
