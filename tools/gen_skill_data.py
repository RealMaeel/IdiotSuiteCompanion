"""Makes addons/IdiotProfessions/SkillData.lua:
    python tools/gen_skill_data.py <LibProfessionDB-1.0, MIT version> <WhatsTraining> > addons/IdiotProfessions/SkillData.lua
"""
import re,sys,glob
L,D=sys.argv[1:3]


def colors(orange, yellow, green, gray):
    """The library (build 1.60.1.69977) has the game's own two numbers, where a recipe turns yellow and where gray, in the
    wrong places for a quarter of the recipes: as green and gray, with a yellow made up halfway from the skill (often 1)
    to there. The green in between is always halfway from yellow to gray."""
    made_up = yellow == (orange + green) // 2
    halfway = abs(green - (yellow + gray) / 2) <= 1 or abs(green - (orange + gray) / 2) <= 1
    if made_up and (orange == 1 or not halfway):
        return green, (green + gray) // 2, gray
    return yellow, green, gray


S={}
for f in sorted(glob.glob(L+'/Data/*.lua')):
    s=open(f,encoding='utf-8').read()
    m=re.search(r'lib:LoadCore\((\d+), \{',s)
    if not m: continue
    line=int(m.group(1))
    for r in re.split(r'\n\t\t(?=\[\d+\] = \{)',s[m.end():])[1:]:
        sp=int(re.match(r'\[(\d+)\]',r).group(1))
        d=re.search(r'\["difficulty"\] = \{([^}]*)\}',r); g=re.search(r'\["reagents"\] = \{([^}]*)\}',r); c=re.search(r'\["craftedItemId"\] = (\d+)',r)
        S.setdefault(line,{})[sp]=([int(x) for x in re.findall(r'\d+',d.group(1))] if d else None, re.findall(r'\[(\d+)\] = (\d+)',g.group(1)) if g else [], c.group(1) if c else '0')
out=[];miss=bad=n=0
for f in sorted(glob.glob(D+'/Crafting/Recipes/Camelot/*.lua')):
    s=open(f,encoding='utf-8').read(); line=int(re.search(r'ns\.Recipes\[(\d+)\]',s).group(1)); it=[]
    for m in re.finditer(r'^\s+\{ (spell.*) \},?\s*$',s,re.M):
        b=m.group(1)
        if 'rank =' in b: continue
        sp=int(re.search(r'spell = (\d+)',b).group(1)); r=S.get(line,{}).get(sp)
        if not r or not r[1]: miss+=1; continue
        d=r[0]
        if not d or len(d)!=4 or not d[1]<=d[2]<=d[3] or d[3]<=0: bad+=1; continue
        c=re.search(r'\bcount = (\d+)',b); n+=1
        it.append('[%d]="%s %s %d %d %d %s"'%(sp,r[2],c.group(1) if c else 1,*colors(*d),','.join('%s:%s'%x for x in r[1])))
    if it: out.append('S[%d] = {%s}'%(line,','.join(it)))
print(n,'missing',miss,'bad',bad,file=sys.stderr)
print('''-- What each recipe makes, what it takes and where it stops giving skill, for World of Warcraft: Forever (build 1.60.1).
-- Taken from LibProfessionDB-1.0 by Pimptasty, MIT license: see LICENSE-LibProfessionDB.txt. Amounts made are from
-- "What's Training?" (LICENSE-WhatsTraining.txt).
-- Where a recipe turns yellow and green is corrected for a quarter of them: see tools/gen_skill_data.py.
-- S[skill line][recipe spell] = "item made (0: none), how many, turns yellow, green, gray at, material:count,..."
local _, ns = ...
local S = {}
ns.SkillData = S
''');print('\n'.join(out))
