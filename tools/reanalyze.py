#!/usr/bin/env python3
"""Recheck sealed native observations without changing the original run."""
import argparse
import sys
from textwrap import fill

from check_action_queue import main as native_cli
from queue_checks import adapters


class ReanalysisParser(argparse.ArgumentParser):
    def format_help(self):
        suites = [suite for suite in sorted(adapters.MODULES)
                  if callable(getattr(adapters.get(suite), 'verifier_sources', None))]
        self.epilog = fill('Suites with a separated verifier: ' + ', '.join(suites) + '. '
                           'Eligibility can depend on the case. Each input must retain its '
                           'recorded runtime inputs and post-cleanup execution seal.',
                           width=76, break_on_hyphens=False)
        return super().format_help()


def main(argv=None):
    argv = sys.argv[1:] if argv is None else argv
    parser = ReanalysisParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('run', help='Original sealed run directory')
    parser.add_argument('output', help='Fresh analysis directory outside the original and control runs')
    parser.add_argument('--control', help='Original sealed native control directory, if required')
    parser.parse_args(argv)
    return native_cli(['reanalyze', *argv])


if __name__ == '__main__':
    raise SystemExit(main())
