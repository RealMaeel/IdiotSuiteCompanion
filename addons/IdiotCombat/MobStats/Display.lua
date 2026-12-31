-- Idiot Combat - Mob Stats: what you see
--   * HP and mana numbers on the target frame's bars, in place of any others there (Overlap.lua)
--   * a danger warning above the info line when this kind of mob killed you or costs you a lot of health
--   * "ENRAGED" above that while the target is enraged
--   * an info line above the target frame: level, elite/rare, creature type, mob ID
--   * resist icons in a column beside the target portrait (hover for the numbers)
--   * beside those, a column for the dangerous things the mob does: enrage, fear, stun, sleep, charm... (and FLEES)
-- If another addon replaces the standard target frame, everything shows in a small movable panel.
local ns = select(2, ...).MobStats
local D = {}
ns.Display = D

local COLORS = {
  immune = { 1, 0.2, 0.2 }, high = { 1, 0.45, 0.1 }, resists = { 1, 0.75, 0.1 },
  guess = { 0.6, 0.6, 0.6 },
}
local LABEL = { immune = "IMMUNE", high = "resists a lot", resists = "resists sometimes", low = "no notable resist" }

local holder, panel, info, iconFrames = nil, nil, nil, {}
local rage                           -- holds the "ENRAGED" texts
local hpText, mpText                 -- text overlays on the target bars
local panelHP, panelMP               -- the same in the fallback panel

---------------------------------------------------------------- secret-safe "cur / max" text
-- Readable numbers: one string with commas. Secret numbers (in combat): the game lets us show
-- them but not join them into one string, so cur, "/", max sit in three pieces around the middle.
local function MakeValueText(parent, font)
  local t = {}
  t.one = parent:CreateFontString(nil, "OVERLAY", font)
  t.one:SetPoint("CENTER")
  t.cur = parent:CreateFontString(nil, "OVERLAY", font)
  t.cur:SetPoint("RIGHT", parent, "CENTER", -4, 0)
  t.sep = parent:CreateFontString(nil, "OVERLAY", font)
  t.sep:SetPoint("CENTER")
  t.sep:SetText("/")
  t.max = parent:CreateFontString(nil, "OVERLAY", font)
  t.max:SetPoint("LEFT", parent, "CENTER", 4, 0)
  for _, fs in pairs(t) do fs:SetShadowOffset(1, -1) end
  return t
end

local function SetValueText(t, cur, max, fallbackMax)
  if not t then return end
  local c, m = ns.Commas(cur), ns.Commas(max)
  if c and m then
    t.one:SetText(c .. " / " .. m); t.one:Show()
    t.cur:Hide(); t.sep:Hide(); t.max:Hide()
    return
  end
  t.one:Hide()
  local okC = cur ~= nil and pcall(t.cur.SetText, t.cur, cur)
  local okM = max ~= nil and pcall(t.max.SetText, t.max, max)
  if not okM and fallbackMax then t.max:SetText("~" .. fallbackMax); okM = true end
  t.cur:SetShown(okC and true or false)
  t.max:SetShown(okM and true or false)
  t.sep:SetShown((okC and okM) and true or false)
end

local function HideValueText(t)
  if not t then return end
  for _, fs in pairs(t) do fs:Hide() end
end

-- a number text on top of one of the target frame's bars
local function OnBar(bar)
  local o = CreateFrame("Frame", nil, bar)
  o:SetAllPoints(); o:SetFrameLevel(bar:GetFrameLevel() + 5)
  ns.Overlap.mine[o] = true
  return MakeValueText(o, "TextStatusBarText")
end

---------------------------------------------------------------- finding the standard target frame
local function TargetFrameShown()
  if not TargetFrame then return false end
  local ok, shown = pcall(TargetFrame.IsVisible, TargetFrame)
  return ok and not ns.issecret(shown) and shown
end

local function TargetBars()
  local f = TargetFrame
  if not f then return nil end
  local hp = f.healthbar or _G.TargetFrameHealthBar
  local mp = f.manabar or _G.TargetFrameManaBar
  if not hp then
    local c = f.TargetFrameContent and f.TargetFrameContent.TargetFrameContentMain
    hp = c and c.HealthBarsContainer and c.HealthBarsContainer.HealthBar
    mp = mp or (c and c.ManaBar)
  end
  return hp, mp
end

---------------------------------------------------------------- icons
local function Icon(i)
  local b = iconFrames[i]
  if b then return b end
  b = CreateFrame("Frame", nil, holder)
  b.edge = b:CreateTexture(nil, "BACKGROUND")
  b.edge:SetAllPoints()
  b.tex = b:CreateTexture(nil, "ARTWORK")
  b.tex:SetPoint("TOPLEFT", 2, -2)
  b.tex:SetPoint("BOTTOMRIGHT", -2, 2)
  b.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  b.txt = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  b.txt:SetPoint("TOP", b, "BOTTOM", 0, -1)
  b.txt:SetShadowOffset(1, -1)
  b:EnableMouse(true)
  b:SetScript("OnEnter", function(self) D.ShowTooltip(self) end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  iconFrames[i] = b
  return b
end

---------------------------------------------------------------- danger warning
local dangerLine
local KILLED, HARD = { 1, 0.2, 0.2 }, { 1, 0.67, 0.13 }
local function Times(n) return n == 1 and "once" or n == 2 and "twice" or (n .. " times") end

-- the reasons, at the top of the tooltip
local function AddDangerLines(d)
  local c = d.k > 0 and KILLED or HARD
  GameTooltip:AddLine(format("%s (%s)", d.k > 0 and ("Killed you " .. Times(d.k)) or "Hits hard",
    d.n == 1 and "one fight" or format(d.n < 20 and "%d fights" or "last %d fights", d.n)), c[1], c[2], c[3])
  GameTooltip:AddLine(d.n == 1 and format("Damage taken: %d%% of your health", d.worst)
    or format("Damage taken per fight: %d%% of your health on average, %d%% at worst", d.avg, d.worst), 0.85, 0.85, 0.85)
  if d.by ~= "" then GameTooltip:AddLine("Most damage from: " .. d.by, 0.85, 0.85, 0.85) end
  GameTooltip:AddLine(" ")
end

function D.ShowTooltip(owner)
  local id = D.currentId
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
  GameTooltip:AddLine((D.currentName or "This mob") .. (id and ("  |cff999999ID " .. id .. "|r") or ""))
  local danger = ns.db.settings.dangerWarning and ns.Learn.Danger(id)
  if danger then AddDangerLines(danger) end
  local any = false
  for _, s in ipairs(ns.SCHOOLS) do
    local state, t = ns.Learn.Verdict(id, s.key)
    if t.n > 0 then
      any = true
      local col = COLORS[state] or { 0.8, 0.8, 0.8 }
      local detail
      if s.key == "physical" then
        detail = format("%d attacks: %d dodged, %d parried, %d blocked, %d missed%s", t.n, t.d, t.a, t.b, t.m,
          t.i > 0 and format(", %d immune", t.i) or "")
      else
        detail = format("%d of %d resisted%s%s", t.r, t.n, t.p > 0 and format(", %d partly", t.p) or "",
          t.i > 0 and format(", %d immune", t.i) or "")
      end
      GameTooltip:AddDoubleLine(s.label .. ": " .. (LABEL[state] or "not enough data yet"), detail,
        col[1], col[2], col[3], 0.85, 0.85, 0.85)
    end
  end
  if not any then GameTooltip:AddLine("No fights recorded against this mob yet.", 0.7, 0.7, 0.7, true) end
  local list = ns.Abilities and ns.Abilities.List(id) or {}
  local m = id and ns.db.mobs[id]
  if #list > 0 or (m and (m.flee or 0) + (m.rage or 0) + (m.help or 0) > 0) then
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Abilities seen")
    for i, e in ipairs(list) do
      if i > 12 then GameTooltip:AddLine(format("...and %d more", #list - 12), 0.6, 0.6, 0.6); break end
      local c = e.kind and e.kind.color or { 0.85, 0.85, 0.85 }
      local what = {}
      what[#what + 1] = format("used %d", e.n)
      if e.d > 0 then what[#what + 1] = format("on you %d", e.d) end
      if e.b > 0 then what[#what + 1] = "buffs itself" end
      GameTooltip:AddDoubleLine((e.name or ("Spell " .. tostring(e.id))) .. (e.kind and ("  |cffffffff(" .. e.kind.name .. ")|r") or ""),
        table.concat(what, ", "), c[1], c[2], c[3], 0.85, 0.85, 0.85)
    end
    if m and (m.rage or 0) > 0 then
      GameTooltip:AddLine(format("Says it's enraged (seen %d time%s)", m.rage, m.rage == 1 and "" or "s"), 1, 0.2, 0.2)
    end
    if m and (m.help or 0) > 0 then
      GameTooltip:AddLine(format("Calls for help (seen %d time%s)", m.help, m.help == 1 and "" or "s"), 0.9, 0.9, 0.3)
    end
    if m and (m.flee or 0) > 0 then
      GameTooltip:AddLine(format("Runs away at low health (seen %d time%s)", m.flee, m.flee == 1 and "" or "s"), 1, 0.85, 0.2)
    end
  end
  if owner.guess then
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Faded icons are guesses from the mob's name and type, until real data exists.", 0.6, 0.6, 0.6, true)
  end
  GameTooltip:AddLine("Resists also rise when a mob is higher level than you.", 0.5, 0.5, 0.5, true)
  GameTooltip:Show()
end

-- for kinds learned from an emote, which have no spell to take an icon from
local KIND_ICON = {
  flee = "Interface\\Icons\\Ability_Rogue_Sprint",
  enrage = "Interface\\Icons\\Spell_Shadow_UnholyFrenzy",
  help = "Interface\\Icons\\Ability_Warrior_BattleShout",
}
local ORDER = { immune = 1, high = 2, resists = 3 }

local function UpdateIcons(id, name, ctype)
  local s = ns.db.settings
  local items = {}
  if s.icons and id then
    local hasData = false
    for _, sc in ipairs(ns.SCHOOLS) do
      local state = ns.Learn.Verdict(id, sc.key)
      if state then hasData = true end
      if ORDER[state] then items[#items + 1] = { school = sc, state = state } end
    end
    if s.showGuesses then
      for key in pairs(ns.Learn.Guesses(name, ctype)) do
        local known = ns.Learn.Verdict(id, key)
        if not known then items[#items + 1] = { school = ns.SCHOOL_BY_KEY[key], state = "guess" } end
      end
    end
    table.sort(items, function(a, b) return (ORDER[a.state] or 9) < (ORDER[b.state] or 9) end)
  end
  D.resistCount = #items
  -- abilities start in a column of their own, after the resists
  local firstAbility = math.ceil(#items / 4) * 4
  if s.abilities and id and ns.Abilities then
    local n = 0
    for _, k in ipairs(ns.Abilities.Kinds(id)) do
      n = n + 1
      if n > 8 then break end
      items[firstAbility + n] = { ability = k }
    end
  end
  local size = s.iconSize or 22
  local last = 0
  for i in pairs(items) do if i > last then last = i end end
  for i = 1, last do
    local it = items[i]
    if not it then
      if iconFrames[i] then iconFrames[i]:Hide() end
    elseif it.ability then
      local b = Icon(i)
      local col, row = math.floor((i - 1) / 4), (i - 1) % 4
      b:SetSize(size, size)
      b:ClearAllPoints()
      b:SetPoint("TOPLEFT", holder, "TOPLEFT", col * (size + 22), -row * (size + 12))
      local k, tex = it.ability.kind, nil
      if it.ability.spell and C_Spell and C_Spell.GetSpellTexture then
        local ok, t = pcall(C_Spell.GetSpellTexture, it.ability.spell.id)
        if ok then tex = t end
      end
      b.tex:SetTexture(tex or KIND_ICON[k.key] or "Interface\\Icons\\INV_Misc_QuestionMark")
      b.edge:SetColorTexture(k.color[1], k.color[2], k.color[3], 1)
      b.guess = false
      b:SetAlpha(1)
      b.txt:SetText(k.label)
      b:Show()
    end
  end
  for i, it in ipairs(items) do
    if i > firstAbility then break end
    local b = Icon(i)
    local col, row = math.floor((i - 1) / 4), (i - 1) % 4
    b:SetSize(size, size)
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", holder, "TOPLEFT", col * (size + 22), -row * (size + 12))
    b.tex:SetTexture(it.school.icon)
    local c = COLORS[it.state]
    b.edge:SetColorTexture(c[1], c[2], c[3], 1)
    b.guess = it.state == "guess"
    b:SetAlpha(b.guess and 0.5 or 1)
    local _, t = ns.Learn.Verdict(id, it.school.key)
    if it.state == "immune" then b.txt:SetText("|cffff3333IMM|r")
    elseif it.state == "guess" then b.txt:SetText("?")
    elseif t and t.n > 0 then
      local bad = it.school.key == "physical" and (t.d + t.a + t.b + t.m + t.i + t.r) or (t.r + t.i + 0.5 * t.p)
      b.txt:SetText(format("%d%%", math.floor(bad / t.n * 100 + 0.5)))
    else b.txt:SetText("") end
    b:Show()
  end
  -- pairs, not #: there are gaps between the resists and the abilities, and # can stop at one, which left the last
  -- mob's icons up beside this one's
  for i, b in pairs(iconFrames) do if i > last then b:Hide() end end
end

-- "no resists (24 hits)": the mob has been learned and doesn't resist anything, which shows as no icons
function D.NoResistText(id)
  if not id then return nil end
  local total, verdicts = 0, 0
  for _, sc in ipairs(ns.SCHOOLS) do
    local state, t = ns.Learn.Verdict(id, sc.key)
    if state then
      verdicts = verdicts + 1
      if state ~= "low" then return nil end
      total = total + t.n
    end
  end
  if verdicts == 0 then return nil end
  return format("|cff66cc66no resists|r |cff888888(%d hits)|r", total)
end

---------------------------------------------------------------- the danger warning
local function UpdateDanger(id)
  local d = ns.db.settings.dangerWarning and not ns.Read(UnitIsDeadOrGhost, "target") and ns.Learn.Danger(id)
  if d then
    local c = d.k > 0 and KILLED or HARD
    dangerLine.text:SetText(d.k > 0 and (d.k > 1 and format("KILLED YOU (%dx)", d.k) or "KILLED YOU") or "HITS HARD")
    dangerLine.text:SetTextColor(c[1], c[2], c[3], 1)
    local w = dangerLine.text.GetStringWidth and dangerLine.text:GetStringWidth()
    dangerLine:SetWidth(type(w) == "number" and w > 0 and w + 4 or 160) -- no wider: it catches the mouse
  end
  dangerLine:SetShown(d and true or false)
  -- ENRAGED goes above the warning, or takes its place when there is none
  rage:ClearAllPoints()
  rage:SetPoint("BOTTOMLEFT", d and dangerLine or info, "TOPLEFT", 0, 1)
end

---------------------------------------------------------------- ENRAGED, right now
-- In combat the game hides a mob's buffs from addons, but it will colour a text by a buff's type for us without
-- telling us the answer. So there's one "ENRAGED" per buff, all in the same place, see-through unless that buff
-- is an enrage. The mob's own "becomes enraged!" emote shows it too, for buffs the game doesn't mark as enrages.
local ENRAGE_TYPE = 9   -- the game's dispel type for enrages
local EMOTE_SECONDS = 8
local rageCurve
local rageTexts, rageUntil = {}, 0

local function RageCurve()
  if rageCurve == nil then
    rageCurve = false
    if C_CurveUtil and C_CurveUtil.CreateColorCurve and CreateColor and Enum and Enum.LuaCurveType then
      pcall(function()
        local c = C_CurveUtil.CreateColorCurve()
        c:SetType(Enum.LuaCurveType.Step)
        c:AddPoint(0, CreateColor(1, 0.15, 0.15, 0))
        c:AddPoint(ENRAGE_TYPE, CreateColor(1, 0.15, 0.15, 1))
        c:AddPoint(ENRAGE_TYPE + 1, CreateColor(1, 0.15, 0.15, 0))
        rageCurve = c
      end)
    end
  end
  return rageCurve
end

local function RageText(i)
  local t = rageTexts[i]
  if not t then
    t = rage:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    t:SetPoint("BOTTOMLEFT")
    t:SetText("ENRAGED")
    rageTexts[i] = t
  end
  return t
end

function D.UpdateEnraged()
  if not rage then return end
  local s = ns.db.settings
  local on = s.enabled and s.enragedNow and ns.Read(UnitExists, "target") and not ns.Read(UnitIsPlayer, "target")
  if not on then rage:Hide(); return end
  local n = 0
  if GetTime and GetTime() < rageUntil then
    n = 1
    local t = RageText(1); t:SetTextColor(1, 0.15, 0.15, 1); t:Show()
  end
  local curve = RageCurve()
  if curve and C_UnitAuras and C_UnitAuras.GetUnitAuraInstanceIDs and C_UnitAuras.GetAuraDispelTypeColor then
    local ok, ids = pcall(C_UnitAuras.GetUnitAuraInstanceIDs, "target", "HELPFUL")
    if ok and type(ids) == "table" and not ns.issecret(ids) then
      for _, auraId in ipairs(ids) do
        local t = RageText(n + 1)
        local shown = pcall(function()
          local c = C_UnitAuras.GetAuraDispelTypeColor("target", auraId, curve)
          t:SetTextColor(c.r, c.g, c.b, c.a)
        end)
        if shown then n = n + 1; t:Show() end
      end
    end
  end
  for i = n + 1, #rageTexts do rageTexts[i]:Hide() end
  rage:Show()
end

-- the target just said so in an emote
function D.JustEnraged()
  rageUntil = (GetTime and GetTime() or 0) + EMOTE_SECONDS
  D.UpdateEnraged()
end

---------------------------------------------------------------- the update
local lastAnchor
local function Anchor()
  local onFrame = TargetFrameShown() and true or false
  if lastAnchor == onFrame then return onFrame end -- only re-anchor when it changes
  lastAnchor = onFrame
  holder:ClearAllPoints()
  info:ClearAllPoints()
  if onFrame then
    panel:Hide()
    holder:SetParent(TargetFrame)
    holder:SetPoint("TOPLEFT", TargetFrame, "TOPRIGHT", -2, -8) -- beside the portrait (right side)
    info:SetParent(TargetFrame)
    info:SetPoint("BOTTOMLEFT", TargetFrame, "TOPLEFT", 20, 2)
  else
    holder:SetParent(panel)
    holder:SetPoint("TOPLEFT", panel, "TOPRIGHT", 4, 0)
    info:SetParent(panel)
    info:SetPoint("BOTTOMLEFT", panel, "TOPLEFT", 0, 2)
  end
  holder:SetFrameStrata("HIGH")
  return onFrame
end

-- valuesOnly: just the HP/mana numbers changed (fires many times a second in combat)
function D.Update(valuesOnly)
  if not holder then return end
  local s = ns.db.settings
  local exists = ns.Read(UnitExists, "target")
  if not s.enabled or not exists then
    holder:Hide(); info:Hide(); panel:Hide()
    HideValueText(hpText); HideValueText(mpText)
    ns.Overlap.Release("hp"); ns.Overlap.Release("mp")
    if rage then rage:Hide() end
    return
  end
  local onFrame = Anchor()
  local isPlayer = ns.Read(UnitIsPlayer, "target")
  local id = (not isPlayer) and ns.TargetNpcId() or nil
  local name = ns.Read(UnitName, "target")
  local ctype = ns.Read(UnitCreatureType, "target")
  local level = ns.Read(UnitLevel, "target")
  local class = ns.Read(UnitClassification, "target")
  D.currentId, D.currentName = id, name
  if id and name then ns.Learn.MobRecord(id, name); ns.Abilities.nameToId[name] = id end

  -- HP / mana
  local hp, hpMax = nil, nil
  local okH, h = pcall(UnitHealth, "target"); if okH then hp = h end
  local okM, hm = pcall(UnitHealthMax, "target"); if okM then hpMax = hm end
  local cachedMax
  if id and level then
    local m = ns.db.mobs[id]
    local readMax = ns.Plain(hpMax)
    if m and readMax and readMax > 0 then m.hp = m.hp or {}; m.hp[level] = readMax end -- remember for later
    cachedMax = m and m.hp and m.hp[level] and ns.Commas(m.hp[level])
  end
  local mana, manaMax, isMana
  local pt = ns.Read(UnitPowerType, "target")
  isMana = pt == 0
  if isMana then
    local okP, p = pcall(UnitPower, "target", 0); if okP then mana = p end
    local okX, x = pcall(UnitPowerMax, "target", 0); if okX then manaMax = x end
    local readX = ns.Plain(manaMax)
    if readX == 0 then isMana = false end
  end

  local hpBar, mpBar = TargetBars()
  local fresh = not valuesOnly
  if fresh then ns.Overlap.Release("hp"); ns.Overlap.Release("mp") end
  if s.barText and onFrame and hpBar then
    if not hpText then hpText = OnBar(hpBar) end
    -- the frame writes "Dead" in the middle of the bar: leave it room
    if ns.Overlap.Claim("hp", hpBar, fresh) and not ns.Read(UnitIsDeadOrGhost, "target") then
      SetValueText(hpText, hp, hpMax, cachedMax)
    else HideValueText(hpText) end
    if mpBar and isMana then
      if not mpText then mpText = OnBar(mpBar) end
      if ns.Overlap.Claim("mp", mpBar, fresh) then SetValueText(mpText, mana, manaMax) else HideValueText(mpText) end
    else
      ns.Overlap.Release("mp") -- rage or energy: we show nothing there, so the game's numbers stay
      HideValueText(mpText)
    end
  else
    ns.Overlap.Release("hp"); ns.Overlap.Release("mp")
    HideValueText(hpText); HideValueText(mpText)
  end

  if not onFrame then
    panel:Show()
    panel.name:SetText(name or "")
    SetValueText(panelHP, hp, hpMax, cachedMax)
    if isMana then SetValueText(panelMP, mana, manaMax) else HideValueText(panelMP) end
  end

  -- info line
  if valuesOnly then
    -- info line and icons don't change with HP
  elseif s.infoLine and (level or ctype or id) then
    local parts = {}
    if level then parts[#parts + 1] = level == -1 and "Lv ??" or ("Lv " .. level) end
    if class == "elite" then parts[#parts + 1] = "|cffffcc00Elite|r"
    elseif class == "rare" then parts[#parts + 1] = "|cffc0c0ffRare|r"
    elseif class == "rareelite" then parts[#parts + 1] = "|cffc0c0ffRare Elite|r"
    elseif class == "worldboss" then parts[#parts + 1] = "|cffff6060Boss|r" end
    if ctype and not isPlayer then parts[#parts + 1] = ctype end
    if id then parts[#parts + 1] = "|cff888888ID " .. id .. "|r" end
    local nores = s.icons and D.NoResistText(id)
    if nores then parts[#parts + 1] = nores end
    info.text:SetText(table.concat(parts, "  "))
    local w = info.text.GetStringWidth and info.text:GetStringWidth()
    info:SetWidth(math.max(220, (type(w) == "number" and w or 0) + 4))
    info:Show()
  else
    info:Hide()
  end

  holder:Show()
  if not valuesOnly then UpdateIcons(id, name, ctype); UpdateDanger(id); D.UpdateEnraged()
  elseif dangerLine:IsShown() and ns.Read(UnitIsDeadOrGhost, "target") then UpdateDanger(id) end -- it just died
end

---------------------------------------------------------------- setup
function D.Init()
  holder = CreateFrame("Frame", "IdiotCheckMobStatsIcons", UIParent)
  holder:SetSize(60, 120)

  info = CreateFrame("Frame", "IdiotCheckMobStatsInfo", UIParent)
  info:SetSize(220, 14)
  info.text = info:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  info.text:SetPoint("LEFT")
  info.text:SetShadowOffset(1, -1)
  info:EnableMouse(true) -- hover the info line for the resist and ability details too
  info:SetScript("OnEnter", function(self) if D.currentId then D.ShowTooltip(self) end end)
  info:SetScript("OnLeave", function() GameTooltip:Hide() end)

  dangerLine = CreateFrame("Frame", "IdiotCheckMobStatsDanger", holder)
  dangerLine:SetSize(220, 18)
  dangerLine:SetPoint("BOTTOMLEFT", info, "TOPLEFT", 0, 1)
  dangerLine.text = dangerLine:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  dangerLine.text:SetPoint("BOTTOMLEFT")
  dangerLine.text:SetShadowOffset(1, -1)
  dangerLine:EnableMouse(true)
  dangerLine:SetScript("OnEnter", function(self) if D.currentId then D.ShowTooltip(self) end end)
  dangerLine:SetScript("OnLeave", function() GameTooltip:Hide() end)
  dangerLine:Hide()

  rage = CreateFrame("Frame", "IdiotCheckMobStatsEnraged", holder)
  rage:SetSize(100, 18)
  rage:SetPoint("BOTTOMLEFT", info, "TOPLEFT", 0, 1)
  rage:Hide()

  -- fallback panel, used only when the standard target frame isn't showing
  panel = CreateFrame("Frame", "IdiotCheckMobStatsPanel", UIParent, "BackdropTemplate")
  panel:SetSize(170, 52)
  if panel.SetBackdrop then
    panel:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
    panel:SetBackdropColor(0, 0, 0, 0.6)
    panel:SetBackdropBorderColor(0.3, 0.3, 0.3, 1)
  end
  local pos = ns.db.settings.panelPos
  if pos then panel:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4]) else panel:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 260, -40) end
  panel:SetMovable(true); panel:EnableMouse(true); panel:RegisterForDrag("LeftButton"); panel:SetClampedToScreen(true)
  panel:SetScript("OnDragStart", function(self) if IsShiftKeyDown() then self:StartMoving() end end)
  panel:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local p, _, r, x, y = self:GetPoint()
    ns.db.settings.panelPos = { p, r, x, y }
  end)
  panel.name = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  panel.name:SetPoint("TOPLEFT", 6, -4)
  local hpRow = CreateFrame("Frame", nil, panel); hpRow:SetSize(160, 14); hpRow:SetPoint("TOPLEFT", 5, -20)
  local mpRow = CreateFrame("Frame", nil, panel); mpRow:SetSize(160, 14); mpRow:SetPoint("TOPLEFT", 5, -34)
  panelHP = MakeValueText(hpRow, "GameFontHighlightSmall")
  panelMP = MakeValueText(mpRow, "GameFontHighlightSmall")
  for _, fs in pairs(panelMP) do fs:SetTextColor(0.5, 0.7, 1) end
  panel:Hide()

  for _, e in ipairs({ "PLAYER_TARGET_CHANGED", "UNIT_HEALTH", "UNIT_MAXHEALTH", "UNIT_POWER_UPDATE", "UNIT_MAXPOWER",
    "UNIT_DISPLAYPOWER", "UNIT_LEVEL", "UNIT_CLASSIFICATION_CHANGED", "PLAYER_REGEN_ENABLED" }) do
    local valuesOnly = e == "UNIT_HEALTH" or e == "UNIT_POWER_UPDATE"
    ns.On(e, function(unit)
      if e == "PLAYER_TARGET_CHANGED" then rageUntil = 0 end
      if e == "PLAYER_TARGET_CHANGED" or e == "PLAYER_REGEN_ENABLED" then D.Update()
      elseif unit == "target" then D.Update(valuesOnly) end
    end)
  end
  ns.On("UNIT_AURA", function(unit) if unit == "target" then D.UpdateEnraged() end end)
  -- refresh icons now and then while fighting (live learning changes the numbers)
  local acc = 0
  holder:SetScript("OnUpdate", function(_, dt)
    acc = acc + dt
    if acc >= 1 then
      acc = 0
      D.Update() -- also catches another addon adding its numbers after we looked
    end
  end)
  D.Update()
end
