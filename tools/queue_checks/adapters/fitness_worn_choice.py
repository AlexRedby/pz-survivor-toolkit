"""Exact-ID paid same-slot Wear interleaving after Fitness scheduled restoration."""
def verify(prep, command, receipt, selection):
    spec = prep.get('wornChoice', {})
    client = command.get('wornChoice', {})
    authority = receipt.get('wornChoice', {})
    problem = []
    if (not isinstance(spec, dict) or set(spec) != {'id', 'kind', 'slot'}
            or type(spec.get('id')) is not int or spec['id'] in prep.get('items', {}).values()
            or spec.get('kind') != 'Base.Bag_Schoolbag' or not isinstance(spec.get('slot'), str)):
        return ['Fitness competing bag preparation differs']
    for role, value in [('client', client), ('authority', authority)]:
        if any(value.get(key) != expected for key, expected in dict(id=spec['id'], kind=spec['kind'], slot=spec['slot'],
                slotItem=spec['id'], root=True, favorite=True).items()):
            problem.append('Fitness competing chosen slot/root identity differs: ' + role)
    if (command.get('competingWornChoice') is not True
            or any(client.get(key) != expected for key, expected in dict(autoWearPending=True, autoWearStarted=False,
                menuDispatched=True, started=True, completed=True, effectState='completed').items())
            or not isinstance(client.get('duration'), (int, float)) or client['duration'] <= 1
            or type(client.get('transaction')) is not int
            or client['transaction'] < (1 if selection['kind'] == 'mp' else 0)):
        problem.append('Fitness competing bag lacks its actual scheduled menu Wear/effect receipt')
    if selection['kind'] == 'mp' and (authority.get('serverCallbacks') != 1 or authority.get('serverSucceeded') is not True
            or authority.get('serverSlot') != spec['id'] or authority.get('serverOriginalCallbacks') != 0
            or not isinstance(authority.get('serverDuration'), (int, float)) or authority['serverDuration'] <= 1):
        problem.append('Fitness competing bag authoritative native Wear or skipped automatic restoration differs')
    return problem
