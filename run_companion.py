"""Entry point for the .exe build (and a plain way to start it: python run_companion.py)."""
import sys

from idiot_suite.cli import main

if __name__ == "__main__":
    sys.exit(main())
