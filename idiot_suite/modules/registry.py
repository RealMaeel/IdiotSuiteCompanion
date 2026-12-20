"""All modules the app knows, in display order."""
from .chatfilter import ChatFilter
from .gear import Gear
from .mobstats import MobStats


def all_modules():
    return [ChatFilter(), MobStats(), Gear()]
