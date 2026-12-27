"""All modules the app knows, in display order."""
from .chatfilter import ChatFilter
from .gear import Gear
from .mobstats import MobStats
from .play import Play


def all_modules():
    # Play before Mob Stats: Mob Stats deletes big combat logs once it has read them
    return [ChatFilter(), Play(), MobStats(), Gear()]
