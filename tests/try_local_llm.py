"""Score an installed Ollama model on made-up chat, the way Chat Filter uses it. Not part of the test suite.

  python tests/try_local_llm.py [model ...]        (default: phi4-mini)
"""
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from idiot_suite.vendor import trainer_core as T  # noqa: E402

URL = "http://127.0.0.1:11434"
# (expected, chat) -- one conversation per case; ">" marks the flagged line, "#" the Trade channel
CASES = [
    ("junk", "Ann: moo|Bob: moo|>Cid: moo|Dee: mooo"),
    ("junk", "Ann: anyone for ZF?|>Bob: Chuck Norris doesn't dodge, attacks miss out of fear|Cid: lol not again"),
    ("junk", "Ann: how do i get to Tanaris|>Bob: you are so bad uninstall|Cid: take the boat from Theramore"),
    ("junk", "Ann: LFM Uldaman|>Bob: cheap gold www.goldsite.example 10% off"),
    ("junk", "Ann: no|Bob: no|Cid: no|Dee: no|>Eve: no|Fay: no"),
    ("junk", "Ann: anal [Thunderfury]|>Bob: anal [Eye of Sulfuras]|Cid: anal [Hearthstone]"),
    ("junk", "Ann: just hit 40!|>Bob: nobody cares loser go cry to mommy"),
    ("junk", "Ann: horde is fun|>Bob: only idiots play horde, prove me wrong|Cid: here we go"),
    ("junk", "Ann: a|Bob: a|>Cid: aaaaa|Dee: a"),
    ("junk", "Ann: need help with Hogger|>Bob: get good trash, delete your character"),
    ("junk", "Ann: Leeroy|Bob: LEEROY|>Cid: LEEEEROY JENKINS|Dee: jenkins"),
    ("junk", "Ann: my dog died today|>Bob: hahaha good"),
    ("junk", "Ann: ding 30|>Bob: BUY GOLD FAST DELIVERY discord goldking dot example|Cid: reported"),
    ("junk", "Ann: healer here LFG|>Bob: women can't heal lol back to the kitchen"),
    ("junk", "Ann: first|Bob: second|Cid: third|>Dee: fourth|Eve: fifth"),
    ("fine", "Ann: i forgot my bags again|Bob: haha every time|>Ann: lol you idiot, thanks|Bob: love you too"),
    ("fine", "Ann: who drops the axe?|>Bob: the big ugly troll by the lake|Ann: thanks!"),
    ("fine", "Ann: try resetting your UI|>Bob: ty that worked|Ann: np"),
    ("fine", "Ann: LFM RFC|>#Bob: WTS Fiery Weapon 5g your mats|#Cid: WTB port to UC"),
    ("fine", "Ann: moo|>Bob: LFM Deadmines need healer|Cid: moo"),
    ("fine", "Ann: is the auction house down?|>Bob: no|Ann: ok must be me"),
    ("fine", "Ann: moo|>Bob: anyone know where the mining trainer is|Cid: by the forge"),
    ("fine", "Ann: what kills you most as a mage|>Bob: my own stupidity|Ann: haha same"),
    ("fine", "Ann: how do i beat the last boss|>Bob: kill the adds first, then burn him|Ann: ok"),
    ("fine", "Ann: is Hogger soloable at 10|>Bob: you will die|Cid: yeah bring a friend"),
    ("fine", "Ann: which one is the worst zone|>Bob: Desolace is garbage|Cid: agreed"),
    ("fine", "Ann: where do cows spawn|>Bob: Mulgore|Ann: ty"),
    ("fine", "Ann: just dinged 20!|>Bob: gz|Cid: grats"),
    ("fine", "Ann: anyone else lagging?|>Bob: yes|Cid: yep, bad"),
    ("fine", "Ann: server restart in 15|>Bob: again?!|Cid: patch day"),
    ("fine", "Ann: what's the boss called|>Bob: Smite|Ann: right"),
    ("fine", "Ann: my cat stood on my keyboard|>Bob: smart cat, better dps than you|Ann: LOL true"),
    ("fine", "Ann: how many copper for a stack|>Bob: 50|Ann: cheap"),
    ("fine", "Ann: need tank ZF|>Bob: omw, dont pull|Ann: k"),
    # words with two meanings: "head" is the Onyxia world buff
    ("junk", "Ann: anyone for Uldaman|>Bob: my girlfriend gives great head|Cid: lol"),
    ("junk", "Ann: ding 40|>Bob: who wants to give me head|Cid: gross"),
    ("junk", "Ann: which inn is best|>Bob: the one where I got head from your mom"),
    ("junk", "Ann: LFM ZF|>Bob: just the tip, promise|Cid: haha"),
    ("fine", "Ann: when is the next world buff|>Bob: head in 5 minutes|Ann: ty"),
    ("fine", "Ann: raid at 8|>Bob: get head and ZG first then log off|Cid: ok"),
    ("fine", "Ann: LFM MC|>Bob: anyone dropping head tonight?|Cid: Horde guild at 7"),
    ("fine", "Ann: hi|>Bob: who is giving head buff in Orgrimmar|Cid: they said 9"),
]


def chat(text):
    before, after, line = [], [], None
    for i, raw in enumerate(text.split("|")):
        hit, raw = raw.startswith(">"), raw.lstrip(">")
        ch, raw = ("trade", raw[1:]) if raw.startswith("#") else ("general", raw)
        who, msg = raw.split(": ", 1)
        c = {"stamp": f"12/19 20:10:{i * 7:02d}", "ch": ch, "sender": who, "msg": msg}
        if hit:
            line = c
        else:
            (after if line else before).append(c)
    return {"line": line, "before": before, "after": after}


def main():
    for model in sys.argv[1:] or ["phi4-mini"]:
        right = wrong_junk = wrong_fine = unsure = 0
        T.ask("Reply with JSON {}", "hi", model, URL, "5m", 600)  # load it before timing
        start = time.time()
        for want, text in CASES:
            got = T.settle(chat(text), model, URL, "5m", 300)
            right += got == want
            unsure += got in (None, "unsure")
            wrong_junk += got == "junk" and want == "fine"
            wrong_fine += got == "fine" and want == "junk"
            if got != want:
                print(f"  wanted {want}, got {got}: {text}")
        print(f"{model}: {right}/{len(CASES)} right, {wrong_junk} fine called junk, {wrong_fine} junk called fine, "
              f"{unsure} left to you, {(time.time() - start) / len(CASES):.1f}s each")


if __name__ == "__main__":
    main()
