"""Finite progress evidence from an owning process's native world-loading log.

The caller supplies only the current server's or client's log, never a merged
host/client stream or a previous run. Native milestones describe loading work;
they do not establish player or fixture readiness. Times come from the caller's
monotonic clock, since client native ``st:0`` values are not elapsed time.
"""
import re


_LINE = re.compile(
    r'^(?P<date>\[\d{2}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}\.\d{3}\] )?'
    r'LOG\s*:\s*(?P<channel>General|Network)\s+f:\d+'
    r'(?: st:[\d,]+)?> (?P<message>.*)$')

# These are ordered transitions emitted by B42.22.2, rather than arbitrary
# activity such as mod messages, warnings, byte counts or repeated chunk loads.
# A later transition may be observed first when only a log tail is available.
_COMMON = (
    ('worldgen', 'General', 'Loading worldgen params'),
    ('map-scanning', 'General', 'IsoMetaGrid.Create: begin scanning directories'),
    ('map-loading', 'General', 'IsoMetaGrid.Create: begin loading'),
    ('tiles-loading', 'General', 'LoadTileDefinitions start'),
    ('tiles-loaded', 'General', 'LoadTileDefinitions end'),
    ('dictionary-loaded', 'General', 'WorldDictionary.init() end'),
    ('map-loaded', 'General', re.compile(r'IsoMetaGrid\.Create: finished loading in \d+(?:\.\d+)? seconds')),
    ('pathfinding-loaded', 'General', 'Pathfind init() end'),
    ('world-streaming', 'General', 'WorldStreamer.isBusy() loop start'),
    ('world-streamed', 'General', 'WorldStreamer.isBusy() loop end'),
)
_START = (
    ('runtime-started', 'General', re.compile(r'version=\d+\.\d+\.\d+ .+')),
    ('networking', 'General', 'Loading networking libraries...'),
)
_MILESTONES = {
    'server': _START + (
        ('server-systems', 'Network', 'Initialising Server Systems...'),
        ('assets-loading', 'General', 'LOADING ASSETS: START'),
        ('assets-loaded', 'General', 'LOADING ASSETS: FINISH'),
        ('world-loading', 'Network', 'Loading world...'),
    ) + _COMMON + (
        ('server-started', 'Network', '*** SERVER STARTED ****'),
    ),
    'client': _START + (
        ('mods-loading', 'General', 'Loading Mods'),
        ('scripts-loading', 'General', 'Loading Scripts'),
        ('lua-loading', 'General', 'Loading Lua'),
        ('models-loading', 'General', 'Loading models and animations'),
        ('game-booting', 'General', 'Game booting'),
        ('main-screen-exited', 'General', 'STATE: exit zombie.gameStates.MainScreenState'),
        ('loading-queue-exited', 'General', 'STATE: exit zombie.gameStates.LoadingQueueState'),
    ) + _COMMON + (
        ('game-time-loaded', 'General', 'triggerEvent OnGameTimeLoaded'),
        ('assets-ready', 'General', 'bWaitForAssetLoadingToFinish2 end'),
        ('physics-ready', 'General', 'Bullet.initPhysicsMeshes() end'),
        ('game-loading-exited', 'General', 'STATE: exit zombie.gameStates.GameLoadingState'),
    ),
}


class WorldLoadingProgress:
    """Observe complete log lines without renewing progress for repeats/noise.

    ``observe`` consumes accumulated log snapshots through their last complete
    newline, retaining only an offset and a bounded overlap check. A replaced
    or truncated log is rescanned, but earlier milestones cannot reset the idle
    clock. A later stage can advance even if earlier stages are absent.
    ``phase is None`` and ``last_progress_at is None`` mean that no known
    milestone has been observed yet.
    """

    def __init__(self, kind, started_at):
        if kind not in _MILESTONES:
            raise ValueError('world loading kind must be server or client')
        self.kind = kind
        self.started_at = started_at
        self.last_progress_at = None
        self.phase = None
        self._position = -1
        self._observations = []
        self._offset = 0
        self._overlap = ''

    def observe(self, text, now):
        advanced = False
        if (len(text) < self._offset or
                text[max(0, self._offset - len(self._overlap)):self._offset] != self._overlap):
            self._offset = 0
        end = text.rfind('\n', self._offset) + 1
        if end <= self._offset:
            return False  # An in-progress write is not yet a log record.
        lines = text[self._offset:end].splitlines()
        self._offset = end
        self._overlap = text[max(0, end - 128):end]
        for line in lines:
            match = _LINE.fullmatch(line)
            if not match:
                continue
            message = match['message']
            # DebugLog.txt adds a final period to native messages; console.txt
            # does not. Strip precisely that suffix, only on dated records.
            if match['date'] and message.endswith('.'):
                message = message[:-1]
            for position in range(self._position + 1, len(_MILESTONES[self.kind])):
                phase, channel, marker = _MILESTONES[self.kind][position]
                if channel != match['channel']:
                    continue
                matches = marker == message if isinstance(marker, str) else marker.fullmatch(message)
                if matches:
                    self._position = position
                    self.phase = phase
                    self.last_progress_at = now
                    self._observations.append(dict(phase=phase, observed_at=now,
                                                   elapsed_seconds=round(max(0, now - self.started_at), 3)))
                    advanced = True
                    break
        return advanced

    def evidence(self, now):
        last = self.started_at if self.last_progress_at is None else self.last_progress_at
        return dict(kind=self.kind, phase=self.phase, milestone_seen=self.phase is not None,
                    started_at=self.started_at, last_progress_at=self.last_progress_at,
                    elapsed_seconds=now - self.started_at, idle_seconds=now - last,
                    milestones=[dict(row) for row in self._observations])
