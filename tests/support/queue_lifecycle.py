"""Load the production queue lifecycle in a fixture's private Lua runtime."""
from pathlib import Path


def load_queue_lifecycle(lua):
    # package.preload still supplies each scenario's explicit native doubles.
    modules = Path(__file__).resolve().parents[2] / 'PZSurvivorToolkit/42/media/lua'
    paths = ';'.join((modules / role / '?.lua').as_posix() for role in ('shared', 'client'))
    return lua.execute("""
        package.path = ... .. ";" .. package.path
        return (require "PZSurvivorToolkit/ActionQueueLifecycle")
    """, paths)
