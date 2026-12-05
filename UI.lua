-- The window (spec/SPEC-pw-builds.md, SPEC-pw-professions.md), built from Blizzard's own templates so it looks like
-- the game's UI: Settings only (your spec, the activities that become build tabs, and each build's stat weights).
-- Professions moved under the game's profession window (ProfessionsTab.lua, 2026-12-04). Upgrades themselves are only on the Character window's Upgrades panel (2026-12-04: the window's own
-- Armor & Weapons list was removed; the user wants this window to be just settings). The AH scan button sits on the
-- Auction House window after CraftProfit Scan.
local _, NS = ...
local PW = NS.PW
local call = PW.call

local W, H = 820, 610
local LEFT = 14
local Widgets = PW.W
local tbl, G, tryCreate, text, setFit = Widgets.tbl, Widgets.G, Widgets.tryCreate, Widgets.text, Widgets.setFit
local money = Widgets.money
local GREEN, WARN, RED, GREY = Widgets.GREEN, Widgets.WARN, Widgets.RED, Widgets.GREY


-- Blizzard font objects; too-long text steps down to smaller ones instead of "..."
local function showTip(owner, lines, link)
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
  if link then
    pcall(GameTooltip.SetHyperlink, GameTooltip, link)
  else
    for i, l in ipairs(lines or {}) do
      if type(l) == "table" then GameTooltip:AddDoubleLine(l[1], l[2], 1, 1, 1, 1, 1, 1)
      elseif i == 1 then GameTooltip:SetText(l, 1, .82, 0)
      else GameTooltip:AddLine(l, .9, .9, .9, true) end
    end
  end
  GameTooltip:Show()
end
local function hideTip() GameTooltip:Hide() end
local function button(parent, w, label)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(w, 22); b:SetText(label)
  return b
end

---------------------------------------------------------------------------
-- the frame
---------------------------------------------------------------------------
local f = tryCreate("Frame", "PathwayFrame", UIParent, { "PortraitFrameTemplate", "ButtonFrameTemplate", "BasicFrameTemplateWithInset" })
f:SetSize(W, H)
f:SetPoint("CENTER")
f:SetFrameStrata("HIGH")
f:SetToplevel(true)
f:SetMovable(true); f:EnableMouse(true); f:SetClampedToScreen(true)
f:RegisterForDrag("LeftButton")
f:SetScript("OnDragStart", f.StartMoving)
f:SetScript("OnDragStop", f.StopMovingOrSizing)
f:Hide()
table.insert(UISpecialFrames, "PathwayFrame")
if tbl(f.Inset) then f.Inset:Hide() end
if ButtonFrameTemplate_HideButtonBar then pcall(ButtonFrameTemplate_HideButtonBar, f) end
local titleText = (tbl(f.TitleContainer) and tbl(f.TitleContainer.TitleText)) or tbl(f.TitleText)
if f.SetTitle and pcall(f.SetTitle, f, "Pathway") then
elseif titleText then titleText:SetText("Pathway")
else titleText = text(f, "GameFontNormal"); titleText:SetPoint("TOP", 0, -6); titleText:SetText("Pathway") end
if not tbl(f.CloseButton) then local c = CreateFrame("Button", nil, f, "UIPanelCloseButton"); c:SetPoint("TOPRIGHT", 0, 0) end
local portrait = (tbl(f.PortraitContainer) and f.PortraitContainer.portrait) or f.portrait
local function paintPortrait()
  if f.SetPortraitToUnit and pcall(f.SetPortraitToUnit, f, "player") then return end
  if portrait and SetPortraitTexture then pcall(SetPortraitTexture, portrait, "player") end
end
if not tbl(f.NineSlice) and not tbl(f.Bg) then
  local bg = f:CreateTexture(nil, "BACKGROUND"); bg:SetAllPoints(); bg:SetColorTexture(.08, .07, .06, .95)
end

local who = text(f, "GameFontHighlightSmall"); who:SetPoint("TOPLEFT", 68, -32); who:SetPoint("RIGHT", f, "RIGHT", -140, 0)
local status = text(f, "GameFontNormalSmall"); status:SetPoint("TOPLEFT", 68, -48); status:SetPoint("RIGHT", f, "RIGHT", -140, 0)
local scanBtn = button(f, 120, "Scan AH")
scanBtn:SetPoint("TOPRIGHT", -12, -30)
scanBtn:SetScript("OnClick", function() PW:StartScan() end)
scanBtn:SetScript("OnEnter", function(self)
  showTip(self, { "Scan the Auction House", PW:AtAH() and "Reads every listing (about half a minute)." or
    "Stand at an Auction House to scan it.", "Auctionator's scans are used too when they're newer." })
end)
scanBtn:SetScript("OnLeave", hideTip)

local pickPane = CreateFrame("Frame", nil, f); pickPane:SetAllPoints()

---------------------------------------------------------------------------
-- Settings: three framed groups under the Character window's header banner (2026-12-04: simpler than the first
-- picker, but in the classic Blizzard look with borders and sections): Your spec (radio buttons, the suggested one
-- picked for you, why in its tooltip), What do you play? (checkboxes; each becomes a tab on the Upgrades panel) and
-- Stat priorities (one line per ticked activity, sources in the tooltips, Adjust stat weights). Save and Cancel
-- close the window, back to the Upgrades panel.
---------------------------------------------------------------------------
local SW, SH = 620, 556
local steps = CreateFrame("Frame", nil, pickPane); steps:SetAllPoints()
local COL_W = 148
local function box(parent, label, top, height, bottom)
  local b = Widgets.section(parent, label)
  b:SetPoint("TOPLEFT", LEFT, top); b:SetPoint("RIGHT", parent, "RIGHT", -LEFT, 0)
  if bottom then b:SetPoint("BOTTOM", parent, "BOTTOM", 0, bottom) else b:SetHeight(height) end
  return b
end
local specBox = box(steps, "Your spec", -62, 72)
local specBtns = {}
for i = 1, 4 do
  local b = Widgets.radio(specBox, "")
  b:SetPoint("TOPLEFT", 14 + (i - 1) * COL_W, -40)
  b:SetScript("OnClick", function(self) PW.pick.spec = self.key; PW:Refresh() end)
  b:SetScript("OnEnter", function(self) if self.tip then showTip(self, self.tip) end end)
  b:SetScript("OnLeave", hideTip)
  specBtns[i] = b
end
local actBox = box(steps, "What do you play?", -140, 72)
local ACT_TIP = { quest = "Ignores hit: mobs around your level rarely resist.", dungeon = "Counts some hit, for dungeon bosses.",
  aoe = "Stamina raised for big pulls.", raid = "Full value on hit. For when you reach 60." }
local actBtns = {}
for i, act in ipairs(PW.ACTIVITIES) do
  local b = Widgets.check(actBox, act.short, Widgets.ACT_ICON[act.key])
  b:SetPoint("TOPLEFT", 14 + (i - 1) * COL_W, -40)
  b.key, b.act = act.key, act
  b:SetScript("OnClick", function(self) PW.pick.acts[self.key] = self:GetChecked() and true or nil; PW:Refresh() end)
  b:SetScript("OnEnter", function(self)
    showTip(self, { self.act.name, ACT_TIP[self.key], "Each one you tick becomes a tab on the Upgrades panel." })
  end)
  b:SetScript("OnLeave", hideTip)
  actBtns[i] = b
end
-- where upgrades are looked for (2026-12-04): the Auction House, and with QuestieDB vendors, quest rewards and drops
local srcBox = box(steps, "Where to look", -218, 72)
local SOURCES = {
  { key = "ah", label = "Auction House", icon = "INV_Misc_Coin_01", tip = "Gear listed on the Auction House, from your last scan." },
  { key = "vendor", label = "Vendors", icon = "INV_Misc_Bag_10", tip = "Gear sold by vendors friendly to you.", needs = true },
  { key = "quest", label = "Quests", icon = "INV_Misc_Book_08", tip = "Quest rewards from quests you can still do.", needs = true },
  { key = "drop", label = "Drops", icon = "INV_Misc_Bone_HumanSkull_01",
    tip = "Gear dropped by bosses and named mobs (not random world drops; drop chances aren't known).", needs = true },
}
local srcBtns = {}
for i, so in ipairs(SOURCES) do
  local b = Widgets.check(srcBox, so.label, Widgets.ICON_PATH .. so.icon)
  b:SetPoint("TOPLEFT", 14 + (i - 1) * COL_W, -40)
  b.so = so
  b:SetScript("OnClick", function(self) PW.pick.sources[self.so.key] = self:GetChecked() and true or nil; PW:Refresh() end)
  b:SetScript("OnEnter", function(self)
    local tip = { self.so.label, self.so.tip }
    if self.so.needs and not PW.World.Available() then tip[#tip + 1] = WARN .. "Needs QuestieDB, which comes with Questie. Install Questie to use this.|r" end
    showTip(self, tip)
  end)
  b:SetScript("OnLeave", hideTip)
  srcBtns[i] = b
end
local srcNote = text(srcBox, "GameFontDisableSmall"); srcNote:SetPoint("TOPRIGHT", srcBox, "TOPRIGHT", -12, -10)
srcNote:SetText("Vendors, quests and drops need QuestieDB (install Questie)")
local prioBox = box(steps, "Stat priorities", -296, nil, 46)
local prioLines = {}
for i = 1, 4 do
  local l = CreateFrame("Frame", nil, prioBox)
  l:SetHeight(20)
  l:SetPoint("TOPLEFT", 16, -42 - (i - 1) * 26); l:SetPoint("RIGHT", prioBox, "RIGHT", -16, 0)
  l.name = text(l, "GameFontNormal"); l.name:SetPoint("LEFT", 0, 0); l.name:SetWidth(84)
  l.prio = text(l, "GameFontHighlight"); l.prio:SetPoint("LEFT", l.name, "RIGHT", 6, 0); l.prio:SetPoint("RIGHT", l, "RIGHT", 0, 0)
  l:EnableMouse(true)
  l:SetScript("OnEnter", function(self) if self.tip then showTip(self, self.tip) end end)
  l:SetScript("OnLeave", hideTip)
  prioLines[i] = l
end
local prioEmpty = text(prioBox, "GameFontDisable", "CENTER"); prioEmpty:SetPoint("CENTER", 0, -10)
prioEmpty:SetText("Tick what you play above to see its stat priorities.")
local function tickedActs()
  local out = {}
  for _, a in ipairs(PW.ACTIVITIES) do if PW.pick and PW.pick.acts[a.key] then out[#out + 1] = a end end
  return out
end
local weightsBtn = Widgets.button(prioBox, 160, 22, "Adjust stat weights...")
weightsBtn:SetPoint("BOTTOMRIGHT", -10, 10)
weightsBtn:SetScript("OnClick", function() local t = tickedActs(); PW.editWeights = t[1] and t[1].key; PW:Refresh() end)

local pickOk = Widgets.button(steps, 120, 22, "Save")
pickOk:SetPoint("BOTTOMRIGHT", -LEFT, 14)
local pickCancel = Widgets.button(steps, 96, 22, "Cancel")
pickCancel:SetPoint("RIGHT", pickOk, "LEFT", -6, 0)
local pickNote = text(steps, "GameFontNormalSmall"); pickNote:SetPoint("BOTTOMLEFT", LEFT + 4, 20); pickNote:SetPoint("RIGHT", pickCancel, "LEFT", -10, 0)
-- Cancel and Save close the window: you go back to where you came from (the Upgrades panel)
pickCancel:SetScript("OnClick", function() PW.pick, PW.editWeights = nil, nil; f:Hide() end)

---------------------------------------------------------------------------
-- Advanced: stat weights for one build. Points per 1 of each stat (per 1% for hit and crit); higher = more important.
-- Saved per character; Reset puts the suggested weights back. Takes the place of the three groups while open, with
-- a button per ticked activity.
---------------------------------------------------------------------------
local wPane = CreateFrame("Frame", nil, pickPane); wPane:SetAllPoints()
wPane:Hide()
local wBox = box(wPane, "Stat weights", -62, nil, 46)
local wTabs = {}
for i = 1, 4 do
  local b = Widgets.button(wBox, 120, 22, "")
  b:SetPoint("TOPLEFT", 14 + (i - 1) * 126, -40)
  b:SetScript("OnClick", function(self) PW.editWeights = self.key; PW:Refresh() end)
  wTabs[i] = b
end
local wHelp = text(wBox, "GameFontHighlightSmall"); wHelp:SetPoint("TOPLEFT", 16, -70); wHelp:SetPoint("RIGHT", wBox, "RIGHT", -16, 0)
wHelp:SetWordWrap(true)
wHelp:SetText("Points an item scores for each 1 of a stat (each 1% for hit and crit). Higher means it matters more. "
  .. "Example: Spell Damage 1 and Intellect 0.8 means 10 Intellect is worth 8 Spell Damage.")
local wRows = {}
for i = 1, 16 do
  local r = CreateFrame("Frame", nil, wBox)
  r:SetSize(280, 26)
  local col, row = (i - 1) % 2, math.floor((i - 1) / 2)
  r:SetPoint("TOPLEFT", 16 + col * 292, -104 - row * 28)
  r.name = text(r, "GameFontNormal"); r.name:SetPoint("LEFT", 0, 0); r.name:SetWidth(112)
  r.minus = button(r, 24, "-"); r.minus:SetPoint("LEFT", 114, 0)
  r.value = text(r, "GameFontHighlight", "CENTER"); r.value:SetPoint("LEFT", r.minus, "RIGHT", 2, 0); r.value:SetWidth(40)
  r.plus = button(r, 24, "+"); r.plus:SetPoint("LEFT", r.value, "RIGHT", 2, 0)
  r.sugg = text(r, "GameFontDisableSmall"); r.sugg:SetPoint("LEFT", r.plus, "RIGHT", 6, 0)
  local function bump(dir)
    local b = r.build
    if not b then return end
    local v = (b.w[r.stat] or 0) + dir * r.step
    v = math.max(0, math.floor(v / r.step + 0.5) * r.step)
    PW:SetWeight(b.key, r.stat, (math.abs(v - (b.suggested[r.stat] or 0)) < 1e-6) and nil or v)
    PW:Refresh()
  end
  r.minus:SetScript("OnClick", function() bump(-1) end)
  r.plus:SetScript("OnClick", function() bump(1) end)
  wRows[i] = r
end
local wDone = Widgets.button(wPane, 120, 22, "Done"); wDone:SetPoint("BOTTOMRIGHT", -LEFT, 14)
local wReset = Widgets.button(wPane, 150, 22, "Reset to suggested"); wReset:SetPoint("RIGHT", wDone, "LEFT", -6, 0)
local wNote = text(wPane, "GameFontDisableSmall"); wNote:SetPoint("BOTTOMLEFT", LEFT + 4, 20); wNote:SetPoint("RIGHT", wReset, "LEFT", -10, 0)
wDone:SetScript("OnClick", function() PW.editWeights = nil; PW:Recompute(); PW:Refresh() end)
wReset:SetScript("OnClick", function() if wPane.build then PW:ResetWeights(wPane.build.key) end; PW:Refresh() end)

local function paintWeights(class)
  local act = PW.editWeights
  local b = act and PW.pick and PW.BuildFor(class, PW.pick.spec, act)
  if not b then PW.editWeights = nil; wPane:Hide() return false end
  wPane.build = b
  Widgets.setSectionTitle(wBox, "Stat weights" .. (b.custom and ("   " .. WARN .. "(your own)|r") or ""))
  local ticked = tickedActs()
  for i, t in ipairs(wTabs) do
    local a = ticked[i]
    if a then t.key = a.key; t:SetText(a.short); t:SetEnabled(a.key ~= act); t:Show() else t:Hide() end
  end
  for i, r in ipairs(wRows) do
    local k = b.statKeys[i]
    if k then
      local sv = b.suggested[k] or 0
      r.build, r.stat = b, k
      r.step = sv >= 3 and 1 or 0.1
      setFit(r.name, PW.WEIGHT_NAMES[k] or k)
      local v = b.w[k] or 0
      local fmt = Widgets.shortNum
      r.value:SetText((math.abs(v - sv) > 1e-6 and WARN or "") .. fmt(v) .. (math.abs(v - sv) > 1e-6 and "|r" or ""))
      r.sugg:SetText("suggested " .. fmt(sv))
      r:Show()
    else
      r:Hide()
    end
  end
  wNote:SetText("Saved for this character. Changes apply when you press Done.")
  wPane:Show()
  return true
end

local function paintPicker()
  local className, class = call(UnitClass, "player")
  local level = call(UnitLevel, "player") or 1
  local specs = PW.BUILDS[class or ""] or {}
  local suggest, why = PW:SuggestBuild(class)
  local cd = PW:CharData()
  if not PW.pick then
    local acts = {}
    if cd.activities then for k, v in pairs(cd.activities) do acts[k] = v end
    elseif level >= 60 then acts.raid, acts.dungeon = true, true
    else acts.quest = true end
    local w = PW.World.Sources()
    PW.pick = { spec = cd.spec or (suggest and suggest.key), acts = acts,
      sources = { ah = w.ah or nil, vendor = w.vendor or nil, quest = w.quest or nil, drop = w.drop or nil } }
  end
  -- while editing weights, the editor takes the place of the three groups
  if paintWeights(class) then steps:Hide() return end
  steps:Show()
  for i, b in ipairs(specBtns) do
    local sp = specs[i]
    if sp then
      b.key = sp.key
      b.icon:SetTexture(Widgets.specIcon(class, sp.key))
      b.label:SetText(sp.name)
      b:SetChecked(sp.key == PW.pick.spec)
      b.tip = { sp.name .. " " .. (className or "") }
      if sp.role then b.tip[#b.tip + 1] = sp.role end
      if sp == suggest then b.tip[#b.tip + 1] = "Suggested for you: " .. tostring(why) .. "." end
      b:Show()
    else b:Hide() end
  end
  for _, b in ipairs(actBtns) do b:SetChecked(PW.pick.acts[b.key] and true or false) end
  -- vendors, quests and drops need QuestieDB: greyed out without it
  local has = PW.World.Available()
  for _, b in ipairs(srcBtns) do
    local can = not b.so.needs or has
    b:SetChecked(can and PW.pick.sources[b.so.key] and true or false)
    b:SetEnabled(can)
    if b.label and b.label.SetTextColor then
      if can then b.label:SetTextColor(1, 0.82, 0) else b.label:SetTextColor(0.5, 0.5, 0.5) end
    end
    if b.icon and b.icon.SetDesaturated then b.icon:SetDesaturated(not can) end
  end
  srcNote:SetShown(not has)
  local anySource = false
  for _, b in ipairs(srcBtns) do if b:GetChecked() then anySource = true end end
  local ticked = tickedActs()
  for i, l in ipairs(prioLines) do
    local act = ticked[i]
    local b = act and PW.BuildFor(class, PW.pick.spec, act.key)
    if b then
      l.name:SetText(act.short)
      setFit(l.prio, b.priority .. ((act.key == "raid" and level < 60) and ("  " .. GREY .. "(for level 60)|r") or ""))
      local tip = { act.name, b.priority, "Source: " .. b.source }
      if b.unverified then tip[#tip + 1] = WARN .. "Not verified for Forever yet.|r" end
      if b.custom then tip[#tip + 1] = "Using your own stat weights." end
      l.tip = tip
      l:Show()
    else l:Hide() end
  end
  local n = #ticked
  prioEmpty:SetShown(n == 0)
  weightsBtn:SetShown(n > 0 and PW.pick.spec ~= nil)
  pickOk:SetEnabled(n > 0 and PW.pick.spec ~= nil and anySource)
  pickCancel:SetShown(cd.spec ~= nil)
  setFit(pickNote, #specs == 0 and "No builds for this class yet." or (n == 0 and (WARN .. "Tick at least one activity.|r"))
    or (not anySource and (WARN .. "Tick at least one place to look.|r")) or "")
end
pickOk:SetScript("OnClick", function()
  local acts = {}
  for k, v in pairs(PW.pick.acts) do if v then acts[k] = true end end
  if not next(acts) then PW:Print("Tick at least one activity.") return end
  local spec = PW.pick.spec
  PW.World.SetSources(PW.pick.sources)
  PW.pick = nil
  PW:SetBuild(spec, acts)
  PW:Recompute()
  f:Hide()
end)

---------------------------------------------------------------------------
-- refresh
---------------------------------------------------------------------------
function PW:IsShown() return f:IsShown() end

function PW:Refresh()
  if not f:IsShown() then return end
  local res = PW.result
  local scanAt, source = PW:PriceAge()
  local name = call(UnitName, "player") or "?"
  local level = call(UnitLevel, "player") or 0
  local className = call(UnitClass, "player") or ""
  local fresh = Widgets.priceFreshness()
  setFit(who, ("%s, level %d %s   %s   %s"):format(name, level, className, money(call(GetMoney) or 0),
    scanAt and (fresh .. " (" .. source .. " scan)") or "Prices: not scanned yet"))
  scanBtn:SetEnabled(PW:AtAH() and not PW:ScanState())
  local state = PW:ScanState()
  status:SetText(state or (res and res.working and "Working out upgrades..." or
    (res and res.pending > 0 and ("Still loading %d items from the game..."):format(res.pending) or "")))

  f:SetSize(SW, SH)
  pickPane:Show()
  paintPicker()
end
PW:OnChange(function() PW:Refresh() end)

function PW:Toggle(open)
  if f:IsShown() and not open then f:Hide() return end
  if not f:IsShown() then PW.pick, PW.editWeights = nil, nil end   -- settings start from what's saved
  paintPortrait()
  f:Show()
  call(PlaySound, SOUNDKIT and SOUNDKIT.IG_CHARACTER_INFO_OPEN)
  PW:Refresh()
  PW:Recompute()
end

---------------------------------------------------------------------------
-- the Scan button on the Auction House: after the money display, past any other addon buttons there
---------------------------------------------------------------------------
local ahBtn
local function startsRightOf(child, anchor)
  if not (child.IsShown and child:IsShown() and child.GetNumPoints) then return false end
  for p = 1, (child:GetNumPoints() or 0) do
    local _, rel, relPoint = child:GetPoint(p)
    if rel == anchor and relPoint == "RIGHT" then return true end
  end
  return false
end
local function placeAHButton()
  local house = AuctionHouseFrame
  if not (ahBtn and house) then return end
  local anchor = _G.CraftProfitScanButton or house.MoneyFrameBorder
  ahBtn:ClearAllPoints()
  if not anchor then ahBtn:SetPoint("BOTTOMLEFT", house, "BOTTOMLEFT", 340, 4) return end
  local ok, children = pcall(function() return { house:GetChildren() } end)
  if ok then
    for _ = 1, 4 do
      local nextAnchor
      for _, child in ipairs(children) do
        if child ~= ahBtn and child ~= anchor and startsRightOf(child, anchor) then nextAnchor = child break end
      end
      if not nextAnchor then break end
      anchor = nextAnchor
    end
  end
  ahBtn:SetPoint("LEFT", anchor, "RIGHT", 8, 0)
end

function PW:AddAHButton()
  if not AuctionHouseFrame then return end
  if not ahBtn then
    ahBtn = CreateFrame("Button", "PathwayScanButton", AuctionHouseFrame, "UIPanelButtonTemplate")
    ahBtn:SetSize(140, 22)
    ahBtn:SetText("Pathway Scan")
    ahBtn:SetScript("OnClick", function() PW:StartScan() end)
    -- the scan's progress as a bar filling the button (user 2026-12-05), its step and percent as the label
    ahBtn.bar = ahBtn:CreateTexture(nil, "ARTWORK", nil, 7)
    ahBtn.bar:SetPoint("TOPLEFT", 4, -4); ahBtn.bar:SetPoint("BOTTOMLEFT", 4, 4)
    ahBtn.bar:SetColorTexture(1, .82, 0, .35); ahBtn.bar:Hide()
    ahBtn:SetScript("OnEnter", function(self)
      local scan = PW:Scan()
      local p, phase, left = PW:ScanProgress()
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:AddLine("Pathway")
      if p then
        GameTooltip:AddLine(PW:ScanState() or "Scanning", 1, 1, 1)
        GameTooltip:AddLine("Stay at the Auction House until it says Scan done.", 1, .82, 0, true)
        if phase == "details" then
          GameTooltip:AddLine("Leaving now saves the scan as it is: every price is in, but " .. (left or 0)
            .. " gear listings won't know their exact version (random suffixes like \"of the Owl\"), so a few gear upgrades may be missed.", .9, .9, .9, true)
        else
          GameTooltip:AddLine("Leaving now stops the scan: nothing from it is saved and your previous prices stay. "
            .. "The game allows a full scan about every 15 minutes, so you'd wait to try again.", .9, .9, .9, true)
        end
      else
        GameTooltip:AddLine(scan and ("Last scan: " .. PW.ago(scan.at)) or "No scan yet", 1, 1, 1)
        if scan and (scan.missed or 0) > 0 then
          GameTooltip:AddLine(scan.missed .. " gear listings had no details then: their prices are in, their exact versions aren't.", .6, .6, .6, true)
        end
        local atr = PW:AuctionatorInfo()
        if atr then GameTooltip:AddLine("Auctionator's scans are used too when they're newer (last: " .. PW.ago(atr) .. ").", .6, .6, .6, true) end
        GameTooltip:AddLine("Scans the whole Auction House for gear upgrades and profession prices: about half a minute reading, "
          .. "then up to two minutes loading gear details. Stay at the Auction House until it says Scan done. /pw shows them.", .6, .6, .6, true)
        GameTooltip:AddLine("Leaving early: while reading, the scan stops and your previous prices stay; while loading details, "
          .. "it's saved with every price but some gear without its exact version.", .6, .6, .6, true)
      end
      GameTooltip:Show()
    end)
    ahBtn:SetScript("OnLeave", hideTip)
    PW:OnChange(function()
      if not ahBtn then return end
      local p, phase = PW:ScanProgress()
      if p then
        ahBtn.bar:SetWidth(math.max(1, ((ahBtn:GetWidth() or 140) - 8) * p))
        ahBtn.bar:Show()
        ahBtn:SetText(phase == "wait" and "Waiting..." or ("%s %d%%"):format(phase == "read" and "Reading" or "Details", math.floor(p * 100)))
      else
        ahBtn.bar:Hide()
        ahBtn:SetText("Pathway Scan")
      end
      -- an open tooltip follows along
      if GameTooltip.IsOwned and GameTooltip:IsOwned(ahBtn) then ahBtn:GetScript("OnEnter")(ahBtn) end
    end)
  end
  placeAHButton()
  if C_Timer then C_Timer.After(0.2, placeAHButton) end
end
