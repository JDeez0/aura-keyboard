"""Shared path setup + locations. Import this first in every test module."""
import os
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
SRC = os.path.join(ROOT, "src")
DATA = os.path.join(ROOT, "data")
MODELS = os.path.join(ROOT, "models")
TOOLS = os.path.join(ROOT, "tools")
FIXTURES = os.path.join(os.path.dirname(os.path.abspath(__file__)), "fixtures")
MODEL_PATH = os.path.join(MODELS, "nb_v0.json")
PARITY_PATH = os.path.join(FIXTURES, "parity_cases.json")

for _p in (SRC, ROOT):
    if _p not in sys.path:
        sys.path.insert(0, _p)
