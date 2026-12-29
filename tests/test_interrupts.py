"""Missed interrupts: which enemy casts landed on the player, and the tip about them."""
from conftest import ME, ME_DST, MOB, combat_line, mob_line
from idiot_suite.modules import interrupts as I
from idiot_suite.modules import play as P

NOBODY = "0000000000000000,nil,0x80000000,0x80000000"
BOLT = '1,"Shadow Bolt",0x20'


def clock(i):
    return f"20:{i // 60:02d}:{i % 60:02d}.000"


def begin(t, spell=BOLT):
    return mob_line("SPELL_CAST_START", f"{NOBODY},{spell}", clock(t))


def hit(t, amount=300, most=1000, spell=BOLT, ev="SPELL_DAMAGE"):
    """A damage line with the game's advanced logging: 19 details of the one who was hit, then the damage."""
    details = f"{ME},0000000000000000,500,{most}," + ",".join(["0"] * 15)
    return mob_line(ev, f"{ME_DST},{spell},{details},{amount},{amount},-1,32,0,0,0,nil,nil,nil,ST", clock(t))


def done(t, spell=BOLT, to=ME_DST):
    return mob_line("SPELL_CAST_SUCCESS", f"{to},{spell}", clock(t))


def debuff(t, spell=BOLT):
    return mob_line("SPELL_AURA_APPLIED", f"{ME_DST},{spell},DEBUFF", clock(t))


def mine(spell, t=0, to=NOBODY):
    return combat_line("SPELL_CAST_SUCCESS", f'{to},9,"{spell}",0x40', clock(t))


MAGE = [mine("Arcane Blast"), mine("Fire Blast")]


def count(lines):
    chars = {}
    c = P.Counter(chars)
    for ln in lines:
        c.line(ln)
    return P.totals(chars[ME])


def bolts(n, gap=40, first=60, spell=BOLT, **kw):
    return [x for i in range(n) for x in (begin(first + i * gap, spell), hit(first + i * gap + 3, spell=spell, **kw))]


def tip(t, bodies=()):
    return next((x for x in P.tips(t, bodies) if x["id"] == "interrupt"), None)


def test_casts_that_land_are_counted():
    t = count(MAGE + bolts(2))
    assert t["enemy"] == {"Training Mob|Shadow Bolt": {"hits": 2, "dmg": 600, "share": 600, "sized": 2, "free": 2,
                                                       "debuff": 0}}
    # no cast bar, a cast that never landed, a bow shot, and a hit on somebody else
    shot = '2,"Shoot",0x1'
    other = hit(63).replace(ME_DST, 'Player-1-0000BBBB,"Pal",0x512,0x0')
    t = count(MAGE + [hit(50), begin(60), other, begin(70, shot), hit(72, spell=shot)])
    assert t["enemy"] == {}


def test_bolt_in_flight_and_damage_over_time():
    # the second cast starts before the first bolt lands
    t = count(MAGE + [begin(60), done(62), begin(62), hit(63), done(64), hit(65), hit(70, 50, ev="SPELL_PERIODIC_DAMAGE"),
                      hit(150, 50, ev="SPELL_PERIODIC_DAMAGE")])
    d = t["enemy"]["Training Mob|Shadow Bolt"]
    assert (d["hits"], d["dmg"]) == (2, 650)
    # a debuff without damage counts too, once
    fear = '5,"Fear",0x20'
    aura = mob_line("SPELL_AURA_APPLIED", f"{ME_DST},{fear},DEBUFF", clock(63))
    d = count(MAGE + [begin(60, fear), aura, aura])["enemy"]["Training Mob|Fear"]
    assert (d["hits"], d["dmg"], d["free"]) == (1, 0, 1)


def test_one_interrupt_per_cooldown():
    free = lambda lines: count(lines)["enemy"]["Training Mob|Shadow Bolt"]["free"]
    assert free(MAGE + bolts(6, gap=10)) == 2               # Counterspell: every 30 seconds
    assert free(MAGE + [mine("Counterspell", 50)] + bolts(1)) == 0  # just used
    assert free(MAGE + bolts(2, most=10000)) == 0            # 3% of your health isn't worth it
    rogue = [mine("Sinister Strike"), mine("Eviscerate")]
    assert free(rogue + bolts(6, gap=10)) == 6
    assert free([mine("Holy Light")] + bolts(6)) == 0        # no interrupt


def test_overlapping_casts_and_debuffs():
    two = [begin(60), begin(61).replace("0000ABCD", "0000EEEE"), hit(63).replace("0000ABCD", "0000EEEE"), hit(64)]
    bolt = lambda lines: count(MAGE + lines)["enemy"]["Training Mob|Shadow Bolt"]
    assert (bolt(two)["hits"], bolt(two)["free"]) == (2, 1)
    # Counterspell went to another mob during the cast
    assert bolt([begin(60), mine("Counterspell", 61), hit(63)])["free"] == 0
    # the hit and its debuff are one cast, in either order, also with the next cast under way
    for pair in ([hit(63), debuff(63)], [debuff(63), hit(63)]):
        d = bolt([begin(60), done(62), begin(62)] + pair)
        assert (d["hits"], d["free"], d["debuff"], d["dmg"]) == (1, 1, 1, 300)
    d = bolt([begin(60), debuff(63), hit(63, 10)])
    assert (d["hits"], d["free"]) == (1, 0)
    # a cast aimed at somebody else, or resisted, doesn't stand in for the next hit
    miss = mob_line("SPELL_MISSED", f"{ME_DST},{BOLT},RESIST,nil", clock(63))
    pal = done(62, to='Player-1-0000BBBB,"Pal",0x512,0x0')
    assert count(MAGE + [begin(60), pal, hit(64)])["enemy"] == {}
    assert count(MAGE + [begin(60), done(62), miss, hit(64)])["enemy"] == {}


def test_midnight():
    late = [begin(0).replace("20:00:00", "23:59:59"), hit(0).replace("12/19/2026 20:00:00", "12/20/2026 00:00:01")]
    assert count(MAGE + late)["enemy"]["Training Mob|Shadow Bolt"]["hits"] == 1


def test_stopped_casts():
    stop = combat_line("SPELL_INTERRUPT", f'{MOB},2139,"Counterspell",0x40,1,"Shadow Bolt",32', clock(61))
    pal = stop.replace(f'{ME},"Me",0x511', 'Player-1-0000BBBB,"Pal",0x512')
    t = count(MAGE + [begin(60), stop, stop, pal])
    assert t["stopped"] == {"Training Mob|Shadow Bolt": 3} and t["my_stops"] == {"Shadow Bolt": 2} and t["enemy"] == {}


def test_tip():
    assert tip(count(MAGE + bolts(4))) is None
    found = tip(count(MAGE + bolts(5)))
    assert found["seen"].splitlines()[1] == "  Shadow Bolt from Training Mob: hit you 5 times for 1,500 damage, about 30% of your health each"
    assert "up to 5" in found["seen"] and "/stopcasting" in found["macro"]
    assert "can be stopped" in found["seen"]
    # stopped by somebody: marked; stopped often enough by you: no tip
    stop = combat_line("SPELL_INTERRUPT", f'{MOB},2139,"Counterspell",0x40,1,"Shadow Bolt",32', clock(10))
    marked = tip(count(MAGE + [stop] + bolts(5)))["seen"]
    assert "(seen stopped)" in marked and "can be stopped" not in marked
    assert tip(count(MAGE + [stop] * 3 + bolts(5))) is None
    # a macro you already have isn't offered again, and melee players don't need it
    assert tip(count(MAGE + bolts(5)), ["/stopcasting\n/cast Counterspell"])["macro"] == ""
    assert tip(count([mine("Sinister Strike"), mine("Eviscerate")] + bolts(5)))["macro"] == ""
    assert tip(count([mine("Holy Light")] + bolts(9))) is None


def test_what_you_use_beats_your_class():
    assert I.my_interrupt({"Charge": 1, "Rend": 2, "Shield Bash": 1}) == ("Shield Bash", "")
    assert I.my_interrupt({"Charge": 1, "Rend": 2})[0] == "Pummel"
    assert I.my_interrupt({"Fireball": 9}) == (None, "")


def test_shared_counts_are_checked():
    good = {"name": "A-B", "days": {"2026-12-19": {"enemy": {"M|S": dict.fromkeys(("hits", "dmg", "share", "sized", "free", "debuff"), 1)}, "stopped": {"S": 1}}}}
    assert P.Play._sound(good)
    good["days"]["2026-12-19"]["enemy"]["M|S"].pop("dmg")
    assert not P.Play._sound(good)


def test_what_to_let_through():
    chip = bolts(3, first=400, amount=20, spell='7,"Firebolt",0x4')
    chip = [x.replace("0000ABCD", "0000EEEE").replace("Training Mob", "Imp") for x in chip]
    assert "let Firebolt from Imp through, it only does about 20 damage" in tip(count(MAGE + bolts(5) + chip))["try"]
    slow = [debuff(403 + i * 40, '7,"Firebolt",0x4').replace("0000ABCD", "0000EEEE").replace("Training Mob", "Imp")
            for i in range(3)]
    both = [x for i in range(3) for x in (chip[2 * i], chip[2 * i + 1], slow[i])]
    assert "through" not in tip(count(MAGE + bolts(5) + both))["try"]


def test_your_own_hits_are_not_failed_casts():
    dot = combat_line("SPELL_PERIODIC_DAMAGE", f'{MOB},3,"Fireball",0x4,5,0,4,0,0,0,nil,nil,nil,nil')
    shot = combat_line("RANGE_DAMAGE", f'{MOB},4,"Shoot",0x4,5,0,4,0,0,0,nil,nil,nil,nil')
    miss = combat_line("SPELL_MISSED", f'{MOB},3,"Fireball",0x4,RESIST,nil')
    assert count(MAGE + [dot, shot, miss])["failed"] == {}
