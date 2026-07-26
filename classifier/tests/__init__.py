"""Test package.

Puts `classifier/src`, `classifier/` and `classifier/tests` on sys.path so the
suite works identically whether it is discovered as a package
(`python3 -m unittest discover` from classifier/) or a module is run directly
(`python3 tests/test_model.py`). Without the tests dir on the path, `import _ctx`
resolves only in the second case.
"""
import os
import sys

_HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(_HERE, ".."))
SRC = os.path.join(ROOT, "src")
for _p in (_HERE, SRC, ROOT):
    if _p not in sys.path:
        sys.path.insert(0, _p)
