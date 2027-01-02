"""Makes addons/IdiotProfessions/RecipeData.lua:
    python tools/gen_recipe_data.py <WhatsTraining> > addons/IdiotProfessions/RecipeData.lua
"""
import re,sys,glob,collections
D=sys.argv[1]; needs=[]; out=[]; tiers=[]; seen=collections.Counter(); n=0
S={'trainer':'t','vendor':'v','quest':'q','drop':'d','crafted':'c'}
for f in sorted(glob.glob(D+'/Crafting/Recipes/Camelot/*.lua')):
    s=open(f,encoding='utf-8').read()
    line=int(re.search(r'ns\.Recipes\[(\d+)\]',s).group(1)); items=[]; tr=[]
    for m in re.finditer(r'^\s+\{ (.*) \},?\s*$',s,re.M):
        b=m.group(1); g=lambda k:(re.search(r'\b%s = ("[^"]*"|\d+|true|false)'%k,b) or [None,None])[1]
        sp=g('spell'); sk=g('skill'); te=g('teach'); src=re.search(r'source = \{([^}]*)\}',b)
        ks=re.findall(r'"(\w+)"',src.group(1)) if src else []
        for k in ks: seen[k]+=1
        seen['bound='+str(g('bound'))+' teach='+str(bool(te))]+=1
        if g('rank'):
            tr.append((g('rank').strip('"'),sk,g('level') or '0',sp,g('cost'),te)); continue
        n+=1
        # skill, the item that teaches it (negative: it can't be traded), how it is learned
        t=int(te) if te else 0
        if g('bound')=='true': t=-t
        items.append('[%s]="%s %d %s%s"'%(sp,sk or 0,t,''.join(S.get(k,'o') for k in ks),' '+g('cost') if g('cost') else ''))
        # what stands between you and it: a reputation (one of them is enough), a currency, a specialization, your faction
        rep=re.search(r'reputation = \{([^}]*)\}',b); q=[]
        if rep: q.append('r'+'/'.join('%s:%s'%x for x in re.findall(r'(?<![_\d])(\d+), (\d)\b',rep.group(1))))
        if g('merchantFavor'): q.append('m'+g('merchantFavor'))
        if g('spec'): q.append('s'+g('spec'))
        side=g('faction') or g('side')
        if side: q.append('f'+side.strip('"'))
        if g('vendorFaction'): q.append('v'+g('vendorFaction').strip('"'))
        if q: needs.append('[%s]="%s"'%(sp,' '.join(q)))
    if items: out.append('R[%d] = {%s}'%(line,','.join(items)))
    tr.sort(key=lambda r:int(r[1]))
    tiers.append('T[%d] = {\n%s}'%(line,''.join('    { name = "%s", skill = %s, level = %s, spell = %s%s%s, max = %d },\n'%(a,b,c,d,', cost = '+e if e else '',', item = '+t if t else '',mx) for (a,b,c,d,e,t),mx in zip(tr,(150,225,300)))))
print(n,seen,file=sys.stderr)
print(('''-- What each profession recipe needs to be learned, and what each next skill tier needs, for World of Warcraft: Forever.
-- Taken from the addon "What's Training?" 12.1.1 by Sveng, MIT license: see LICENSE-WhatsTraining.txt.
-- R[skill line][recipe spell] = "skill needed, item that teaches it (0: none, negative: can't be traded), sources, trainer's
-- price in copper if known", the sources being t(rainer), v(endor), q(uest), d(rop), c(rafted), o(ther).
local _, ns = ...
local R, T = {}, {}
ns.RecipeData, ns.Tiers = R, T
-- What else a recipe asks for, [recipe spell] = any of: r<faction>:<standing>, several split by / (the vendor wants one of them), m<amount>
-- (the vendor takes another currency), s<spell> (a specialization), f<faction> (only they can learn it), v<faction> (only they have a vendor)
ns.RecipeNeeds = {@@}
''').replace('@@',','.join(needs)))
print('\n'.join(tiers)); print(); print('\n'.join(out))
