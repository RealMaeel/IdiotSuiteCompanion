"""All modules the app knows, in display order."""
from .chatfilter import ChatFilter
from .gear import Gear
from .guide import Guide
from .mobstats import MobStats
from .othercomputers import OtherComputers
from .play import Play
from .shared import Shared


def all_modules():
    # Play before Mob Stats: Mob Stats deletes big combat logs once it has read them
    # Sharing first: the others then work with what the player's other computers sent
    return [Shared(), OtherComputers(), ChatFilter(), Play(), MobStats(), Gear(), Guide()]
