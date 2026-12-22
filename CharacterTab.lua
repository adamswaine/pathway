-- Upgrades on the game's own Character window (spec/SPEC-pw-character.md): an "Upgrades" button after the sidebar
-- buttons. On it, the game's stats stay and Pathway's panel sits under the window, in Blizzard's panel frame.
-- The panel opens on the Best page: each slot's top pick, the best buy today marked (2026-12-11: replaced the strip of
-- slot buttons). The best gain also shows on each slot itself (green: affordable now, yellow: not); clicking a row or a
-- slot shows that slot's options. Picking an option TRIES IT ON: the slot and the model show
-- it and the stats pane shows (+N)/(-N) beside each stat it changes. Nothing is really equipped. Clicking a slot picks
-- it instead of picking the item up; right-click takes a try-on off. Builds are chosen in /pw settings.
local _, NS = ...
local PW = NS.PW
local call = PW.call
local Widgets = PW.W
local tbl, G, tryCreate, text, setFit = Widgets.tbl, Widgets.G, Widgets.tryCreate, Widgets.text, Widgets.setFit
local money, qualityHex = Widgets.money, Widgets.qualityHex
local GREEN, WARN, RED, GREY = Widgets.GREEN, Widgets.WARN, Widgets.RED, Widgets.GREY
local SLOT_GROUP, SLOT_LABEL, rowFor = Widgets.SLOT_GROUP, Widgets.SLOT_LABEL, Widgets.rowFor

local SLOTS = { { 1, "CharacterHeadSlot" }, { 2, "CharacterNeckSlot" }, { 3, "CharacterShoulderSlot" },
  { 15, "CharacterBackSlot" }, { 5, "CharacterChestSlot" }, { 9, "CharacterWristSlot" }, { 10, "CharacterHandsSlot" },
  { 6, "CharacterWaistSlot" }, { 7, "CharacterLegsSlot" }, { 8, "CharacterFeetSlot" }, { 11, "CharacterFinger0Slot" },
  { 12, "CharacterFinger1Slot" }, { 13, "CharacterTrinket0Slot" }, { 14, "CharacterTrinket1Slot" },
  { 16, "CharacterMainHandSlot" }, { 17, "CharacterSecondaryHandSlot" }, { 18, "CharacterRangedSlot" } }
-- Blizzard's sidebar panes hidden while ours shows; their stats pane stays, with what a try-on changes beside each
-- stat (2026-12-04)


local built, active, tab, pane, covers = false, false, nil, nil, {}
local resetBtn = nil
local stripBtns = {}   -- View 2's slot buttons (the strip, as before 0.39.57)
local stripButton
local bestRows = {}   -- the Best page's rows (one per slot with an upgrade)
local bestRow
PW.charSel = nil
-- the panel's view (Debug menu, user 2026-12-11): 1 the Best page, 2 the strip of slot buttons
function PW.PanelLayout() return (PathwayDB and PathwayDB.panelLayout == 2) and 2 or 1 end
-- View 1's "see more" mark after a slot's name, and where its star goes: picked in the Debug menu to compare them in
-- game (user 2026-12-11). Each: its menu words, its picture (nil: "»" in the text) and size
PW.SEE_MORE = {
  { text = "Round arrow (spellbook page)", tex = "Interface\\Buttons\\UI-SpellbookIcon-NextPage-Up", size = 18 },
  { text = "Magnifying glass", tex = "Interface\\Common\\UI-Searchbox-Icon", size = 12 },
  { text = "Plus", tex = "Interface\\Buttons\\UI-PlusButton-Up", size = 12 },
  { text = "Chevrons  »", tex = nil },
  { text = "Small triangle (now)", tex = "Interface\\ChatFrame\\ChatFrameExpandArrow", size = 10 },
}
PW.STAR_SPOTS = { { key = "left", text = "Left of the item" }, { key = "icon", text = "On the item's icon" }, { key = "none", text = "None" } }
function PW.SeeMore() return PW.SEE_MORE[PathwayDB and PathwayDB.dbgSeeMore or 1] or PW.SEE_MORE[1] end
function PW.SeeMoreSide() return (PathwayDB and PathwayDB.dbgSeeSide) or "right" end   -- (left or right of the name)
function PW.StarSpot() return (PathwayDB and PathwayDB.dbgStar) or "left" end
PW.preview = {}   -- slot -> { d, price, key }: items tried on (not really equipped)
-- slot -> { d, where } or { empty = true }: the best gear you own for the build on screen, where it isn't what you
-- wear (in your bags or bank). The model, the slots and the stats show it (user 2026-12-05); a try-on goes over it.
PW.ownedShow = {}
local function shownOn(slot) return PW.preview[slot] or PW.ownedShow[slot] end
local function allShown()
  local m = {}
  for slot, o in pairs(PW.ownedShow) do m[slot] = o end
  for slot, p in pairs(PW.preview) do m[slot] = p end
  return m
end

-- the sidebar buttons' selected look: Blizzard's tabs use a Hider (dark overlay when not selected) and a Highlight
-- (the yellow border when selected)
-- (Blizzard's PaperDollFrame_UpdateSidebarTabs: the selected tab hides its Hider and Highlight and shows the top part
-- of TabBg, which is the yellow border; the others show both and the lower part)
local TABBG_SELECTED = { 0.015625, 0.796875, 0.61328125, 0.78125 }
local TABBG_UNSELECTED = { 0.015625, 0.796875, 0.7890625, 0.95703125 }
-- Forever's sidebar buttons are different (their report, 2026-12-04): an Icon (BACKGROUND), a frame (BORDER) and the
-- same frame art again in the OVERLAY layer, shown only on the selected button: that is the yellow border. Retail's
-- Hider/Highlight/TabBg don't exist there; they're still handled for clients that have them.
local selCache = setmetatable({}, { __mode = "k" })
local function selOverlay(t)
  if t == tab then return tab.selTex end
  if selCache[t] ~= nil then return selCache[t] or nil end
  local found
  local ok, regions = pcall(function() return { t:GetRegions() } end)
  for _, r in ipairs(ok and regions or {}) do
    if r ~= t.Icon and r.GetDrawLayer and r:GetDrawLayer() == "OVERLAY" and r.GetTexture and r:GetTexture() then found = r end
  end
  selCache[t] = found or false
  return found
end
-- Forever's buttons flip on and off with each click (clicking the selected one again took its border off, and after
-- our pane the first click on a game button only flipped it back; 2026-12-04), so their on/off state is set on the
-- button itself where it has one, and the overlay is set to match.
local function setTabLook(t, selected)
  if not t then return end
  if t ~= tab and t.SetChecked and t.IsObjectType and t:IsObjectType("CheckButton") then t:SetChecked(selected) end
  local ov = selOverlay(t)
  if ov then ov:SetShown(selected) end
  if tbl(t.Hider) then t.Hider:SetShown(not selected) end
  if tbl(t.Highlight) then t.Highlight:SetShown(not selected) end
  if tbl(t.TabBg) then t.TabBg:SetTexCoord(unpack(selected and TABBG_SELECTED or TABBG_UNSELECTED)) end
end
-- Pathway's own icon, a road through the hills at sunset (user 2026-12-05: the official logo; art/pathway-logo)
local UPGRADES_ICON = "Interface\\AddOns\\Pathway\\Media\\Pathway"
-- the Pathway tab on the window's right edge: the same tab, icon and look as Pathway's on the Professions window
-- (user 2026-12-05: one app, so one way in that looks the same in both windows)
-- (its icon is the anvil, as the old sidebar button's: user 2026-12-05)
local sideTab
-- The window's own tabs down its right edge (Forever: CharacterFrameModeTab1.., Character first). While Upgrades is
-- open only our tab is lit, and a click on any of theirs closes Upgrades, as one tab replaces another (user 2026-12-18:
-- the Character tab stayed lit beside ours, and clicking it did nothing, so the only way out was our tab again).
local modeTabs, modeHooked, modeUnlit = {}, {}, {}
local function findModeTabs()
  local out = {}
  for i = 1, 12 do
    local t = G("CharacterFrameModeTab" .. i)
    if t and t ~= sideTab then out[#out + 1] = t end
  end
  return out
end
-- A tab's "lit" look: unticking it (SetChecked) isn't always enough (user 2026-12-18: the Character tab stayed yellow
-- with Upgrades open). Its pieces are compared with an unlit tab's of the same kind, in order: a piece shown on the lit
-- one and hidden on the unlit one is its selection mark, hidden while Upgrades is open and shown again after.
local function regionsOf(t)
  local out = {}
  if t.GetRegions then for _, r in ipairs({ t:GetRegions() }) do out[#out + 1] = r end end
  return out
end
local modeHidden = {}   -- region -> true: selection marks we hid
local function describeTab(t)
  local out = { tostring(t.GetName and t:GetName()) .. " checked=" .. tostring(t.GetChecked and t:GetChecked())
    .. " type=" .. tostring(t.GetObjectType and t:GetObjectType()) }
  for i, r in ipairs(regionsOf(t)) do
    local key
    for k, v in pairs(t) do if v == r then key = k end end
    local layer = r.GetDrawLayer and r:GetDrawLayer()
    local tex = r.GetTexture and r:GetTexture()
    local atlas = r.GetAtlas and r:GetAtlas()
    out[#out + 1] = ("%d %s %s %s tex=%s atlas=%s shown=%s"):format(i, tostring(key), tostring(r.GetObjectType and r:GetObjectType()),
      tostring(layer), tostring(tex), tostring(atlas), tostring(r.IsShown and r:IsShown()))
  end
  return out
end
local function unlitRef(lit)
  for _, t in ipairs(modeTabs) do
    if t ~= lit and t.IsShown and t:IsShown() and not (t.GetChecked and t:GetChecked()) then return t end
  end
end
local function hideMarks(t)
  local ref = unlitRef(t)
  if not ref then return end
  local a, b = regionsOf(t), regionsOf(ref)
  if #a ~= #b then return end
  for i, r in ipairs(a) do
    local o = b[i]
    if r ~= t.Icon and r.IsShown and r:IsShown() and o.IsShown and not o:IsShown() then
      r:Hide(); modeHidden[r] = t
    end
  end
end
local function syncSide()
  if not sideTab then return end
  local pd = G("PaperDollFrame")
  local on = active and (not pd or pd:IsVisible()) and true or false
  if sideTab.SetChecked then sideTab:SetChecked(on) end
  if sideTab.sel then sideTab.sel:SetShown(on) end
  if #modeTabs == 0 then modeTabs = findModeTabs() end
  if on and #modeTabs > 0 and PathwayDB and not PW._modeReported then
    -- what the window's tabs are made of, once a session, in case the lit look still shows (read on the PC)
    PW._modeReported = true
    local rep = { at = time() }
    for i, t in ipairs(modeTabs) do if i <= 2 then rep["tab" .. i] = describeTab(t) end end
    PathwayDB.modeTabReport = rep
  end
  for _, t in ipairs(modeTabs) do
    if on then
      if t.GetChecked and t:GetChecked() then modeUnlit[t] = true end
      if modeUnlit[t] then
        hideMarks(t)
        if t.GetChecked and t:GetChecked() then pcall(t.SetChecked, t, false) end
        for r, owner in pairs(modeHidden) do if owner == t and r:IsShown() then r:Hide() end end   -- (the game re-showing one)
      end
    elseif modeUnlit[t] then
      modeUnlit[t] = nil
      local back = pd and pd:IsVisible() and t == modeTabs[1]
      for r, owner in pairs(modeHidden) do
        if owner == t then modeHidden[r] = nil; if back then r:Show() end end
      end
      -- lit again only if its page is the one showing (the Character tab, on the Character page)
      if back then pcall(t.SetChecked, t, true) end
    end
  end
end
-- (set below, once the panel exists: closes Upgrades)
local closeFromModeTab
local function hookModeTabs()
  if #modeTabs == 0 then modeTabs = findModeTabs() end
  for _, t in ipairs(modeTabs) do
    if not modeHooked[t] and t.HookScript then
      modeHooked[t] = true
      local function hit(self, button)
        if button and button ~= "LeftButton" then return end
        if self.IsMouseOver and not self:IsMouseOver() then return end   -- (released off the tab: no click)
        if active and closeFromModeTab then closeFromModeTab(self) end
      end
      pcall(t.HookScript, t, "OnMouseUp", hit)
      pcall(t.HookScript, t, "OnClick", hit)
    end
  end
end
PW._modeTabs = function() return modeTabs end   -- (for tests)


---------------------------------------------------------------------------
-- the panel
---------------------------------------------------------------------------
local buildBtns, optRows = {}, {}
local paintBuildButton   -- defined with the build tabs' layout
local title, now, note, msg, settingsBtn
local empty   -- the panel's empty states (set up / no prices / working)

-- the game's green and red stat changes, as its own comparison shows them, for an item in your bags or bank (the
-- game only compares with what's worn; user 2026-12-11: they were missing there). From the game's item stats: what
-- the new item gives minus what the owned one does, in the game's own words for each stat
local function statLabel(k)
  local g = rawget(_G, k)
  if type(g) == "string" and g ~= "" then return g end
  local s = tostring(k):gsub("^ITEM_MOD_", ""):gsub("_SHORT$", ""):gsub("_", " "):lower()
  return (s:gsub("^%l", string.upper))
end
local function addStatChanges(t, newLink, oldLink)
  local gs = (C_Item and C_Item.GetItemStats) or rawget(_G, "GetItemStats")
  if not (gs and newLink and oldLink) then return end
  local ok1, a = pcall(gs, newLink)
  local ok2, b = pcall(gs, oldLink)
  if not (ok1 and ok2 and type(a) == "table" and type(b) == "table") then return end
  local keys, seen = {}, {}
  for k in pairs(a) do if not seen[k] then seen[k] = true; keys[#keys + 1] = k end end
  for k in pairs(b) do if not seen[k] then seen[k] = true; keys[#keys + 1] = k end end
  local lines = {}
  for _, k in ipairs(keys) do
    local d = (tonumber(a[k]) or 0) - (tonumber(b[k]) or 0)
    if d ~= 0 then
      local n = (d == math.floor(d)) and tostring(math.abs(d)) or ("%.1f"):format(math.abs(d))
      lines[#lines + 1] = { label = statLabel(k), text = (d > 0 and "+" or "-") .. n .. " " .. statLabel(k), up = d > 0 }
    end
  end
  if #lines == 0 then return end
  table.sort(lines, function(x, y) return x.label < y.label end)
  t:AddLine(" ")
  t:AddLine(rawget(_G, "ITEM_DELTA_DESCRIPTION") or "If you replace this item, the following stat changes will occur:", 1, 1, 1, true)
  for _, l in ipairs(lines) do
    if l.up then t:AddLine(l.text, 0.1, 1, 0.1) else t:AddLine(l.text, 1, 0.1, 0.1) end
  end
end

-- your best owned item, beside an upgrade's tooltip where the game would show the worn one: when the game would
-- compare (Shift held, or "always compare items" on), and beside the panel always (user 2026-12-11)
local CMP_HIDE = { "ShoppingTooltip2", "ShoppingTooltip3" }
local GAME_CMP = { "ShoppingTooltip1", "ShoppingTooltip2" }
local function ownedCompare(self)
  local t = G("ShoppingTooltip1")
  if not t then return end
  local cv = GetCVarBool and call(GetCVarBool, "alwaysCompareItems")
  local want = self.pwCmpForce or cv or (IsModifiedClick and call(IsModifiedClick, "COMPAREITEMS")) or (IsShiftKeyDown and call(IsShiftKeyDown))
  for _, n in ipairs(CMP_HIDE) do
    local o = G(n)
    if o and o.IsShown and o:IsShown() then o:Hide() end
  end
  if not want then
    if t:IsShown() then t:Hide() end
    return
  end
  local link, where = self.cmpLink, self.cmpWhere
  if t.IsShown and t:IsShown() and t.pwLink == link and t.IsOwned and t:IsOwned(GameTooltip) then return end
  t:SetOwner(GameTooltip, "ANCHOR_NONE")
  t:ClearAllPoints()
  t:SetPoint("TOPLEFT", GameTooltip, "TOPRIGHT", 0, -10)
  pcall(t.SetHyperlink, t, link)
  -- the same words as Pathway's tooltip rows (user 2026-12-17)
  t:AddLine("Your best item for this build (" .. ((where == "bank" and "in your bank") or (where == "bags" and "in your bags")
    or "equipped") .. ")", .7, .7, .7, true)
  addStatChanges(t, self.link, link)
  t.pwLink = link
  t:Show()
  PW.W.solidTip(t)
  -- off the screen's right edge: on the tooltip's left instead
  local r, sr = t.GetRight and t:GetRight(), UIParent and UIParent.GetRight and UIParent:GetRight()
  if r and sr and r * (t:GetEffectiveScale() or 1) > sr * (UIParent:GetEffectiveScale() or 1) then
    t:ClearAllPoints(); t:SetPoint("TOPRIGHT", GameTooltip, "TOPLEFT", 0, -10)
  end
end


-- the block behind our tooltip lines, found by their text (user 2026-12-07: by count it started a line late; then,
-- PathwayDB.tipLines showed the right lines found, yet ItemTree moves its "Ctrl + right click" hint to the bottom a
-- moment after, so every line under it moves up one: checked again each frame while hovered). The top is the line with
-- "Pathway" on the left and our build on the right, the bottom the first line after it with "% over " or "empty slot" (or the try-on hint under that).
local TICK = "|TInterface\\RaidFrame\\ReadyCheck-Ready:12:12|t"   -- (the ready-check tick, after On AH list / Waypoint Added)
-- the upgrade row's button, one place for its words (the button is sized to the longest)
local ROW_BTN = { ah = "Add to AH list", ahOn = "On AH list " .. TICK, vendor = "Add Vendor Waypoint", quest = "Add Quest Waypoint",
  dungeon = "Add Dungeon Waypoint", mob = "Add Mob Waypoint", mapOn = "Waypoint Added " .. TICK }
local function placeBlock(self)
  local lines = self.tierLines
  if not (lines and GameTooltip:IsOwned(self)) then return end
  local n = GameTooltip.NumLines and GameTooltip:NumLines() or 0
  local title = type(lines[1]) == "table" and lines[1][2] or nil
  local top, bottom
  for i = 1, n do
    local l, r = G("GameTooltipTextLeft" .. i), G("GameTooltipTextRight" .. i)
    local lt = l and l.GetText and l:GetText() or ""
    local rt = r and r.GetText and r:GetText() or ""
    if not top and lt:find("Pathway", 1, true) and (title == nil or rt == title) then top = i
    elseif top and i > top and (lt:find("% over ", 1, true) or lt:find("empty slot", 1, true)) then bottom = i break end
  end
  -- (and the "Click to try it on" line under it, when there is one)
  if bottom and self.extra then
    local nx = G("GameTooltipTextLeft" .. (bottom + 1))
    if nx and nx.GetText and nx:GetText() == self.extra then bottom = bottom + 1 end
  end
  local first = top or self.tipFirst
  local last = bottom or (top and (top + #lines - 1 + (self.extra and 1 or 0))) or self.tipLast
  if first ~= self.tipPlacedFirst or last ~= self.tipPlacedLast or not self.tipPlaced then
    PW.W.tooltipBlock(GameTooltip, first, last)
    self.tipPlacedFirst, self.tipPlacedLast, self.tipPlaced = first, last, true
  end
end
-- the game's own comparison, with its green and red stat changes (user 2026-12-11: ours had none), shown without Shift
-- while hovering in the collapsed panel: "always compare items" on for the hover, put back after (and at login, in
-- case the game closed mid-hover)
local function forceCompare(on)
  if on then
    if not (GetCVarBool and call(GetCVarBool, "alwaysCompareItems")) and SetCVar then
      pcall(SetCVar, "alwaysCompareItems", "1"); PathwayDB.cmpForced = true
    end
  elseif PathwayDB and PathwayDB.cmpForced then
    if SetCVar then pcall(SetCVar, "alwaysCompareItems", "0") end
    PathwayDB.cmpForced = nil
  end
end
PW:On("PLAYER_LOGIN", function() forceCompare(false) end)
local function solidCompare()
  for _, n in ipairs(GAME_CMP) do
    local t = G(n)
    if t and t.IsShown and t:IsShown() then PW.W.solidTip(t) end
  end
end
local placeExpanded   -- (below, with the tooltip placing)
local function blockTick(self)
  placeBlock(self)
  if not GameTooltip:IsOwned(self) then return end
  PW.W.solidTip(GameTooltip)
  if self.pwGameCmp then solidCompare() end
  if self.cmpLink then ownedCompare(self) end
  if self.pwExpanded then placeExpanded(self) end
end

-- where item tooltips go: to the right of the collapsed panel, or (expanded) of the table, for anything in either
-- (user 2026-12-11: beside the expanded view too, so it doesn't cover it)
local function tipHost(self)
  local tf = PW.UpgradeTable and PW.UpgradeTable.Showing() and PW.UpgradeTable.Frame() or nil
  local f = self
  for _ = 1, 12 do
    if not f then return nil end
    if f == pane or (tf and f == tf) then return tf or pane end
    f = f.GetParent and f:GetParent()
  end
  return nil
end
-- the tooltip to the right of the panel (or the table), its foot level with the top of what's hovered; elsewhere on
-- its right
-- expanded: the tooltip and its comparisons in a row from the item's cell, to its right if they fit on the screen, else
-- to its left, never over the cell (user 2026-12-11: the game slid the tooltip left over the item to fit its comparison)
local function num(v) return type(v) == "number" and v or nil end
placeExpanded = function(self)
  local cell = self.pwSection or (self.GetParent and self:GetParent()) or self
  local tips = { GameTooltip }
  for _, n in ipairs(GAME_CMP) do
    local t = G(n)
    if t and t.IsShown and t:IsShown() then tips[#tips + 1] = t end
  end
  local es = num(cell.GetEffectiveScale and cell:GetEffectiveScale()) or 1
  local ts = num(GameTooltip.GetEffectiveScale and GameTooltip:GetEffectiveScale()) or 1
  local right = num(cell.GetRight and cell:GetRight())
  local screen = num(UIParent and UIParent.GetWidth and UIParent:GetWidth())
  local need = 0
  for _, t in ipairs(tips) do need = need + (num(t.GetWidth and t:GetWidth()) or 0) end
  local us = num(UIParent and UIParent.GetEffectiveScale and UIParent:GetEffectiveScale()) or 1
  local toRight = not (right and screen) or right * es + need * ts <= screen * us
  local prev = cell
  for i, t in ipairs(tips) do
    t:ClearAllPoints()
    if toRight then t:SetPoint("TOPLEFT", prev, "TOPRIGHT", 0, 0) else t:SetPoint("TOPRIGHT", prev, "TOPLEFT", 0, 0) end
    prev = t
  end
end
local function besidePanel(self, host)
  -- expanded: from the right edge of the item's own section (its cell), not a fixed place beside the view (user
  -- 2026-12-11: the fixed place didn't work well there)
  local tf = PW.UpgradeTable and PW.UpgradeTable.Frame()
  self.pwExpanded = host ~= nil and host == tf
  if self.pwExpanded then
    GameTooltip:SetOwner(self, "ANCHOR_NONE")
    placeExpanded(self)
    return
  end
  if host then
    GameTooltip:SetOwner(self, "ANCHOR_NONE")
    GameTooltip:ClearAllPoints()
    local top, ptop = self.GetTop and self:GetTop(), host.GetTop and host:GetTop()
    local es, ps, ts = self:GetEffectiveScale() or 1, host:GetEffectiveScale() or 1, GameTooltip:GetEffectiveScale() or 1
    if top and ptop then
      GameTooltip:SetPoint("BOTTOMLEFT", host, "TOPRIGHT", 4, (top * es - ptop * ps) / ts)
      return
    end
  end
  PW.TipOwner(self)
end
-- an item's tooltip: the item, Pathway's block (tierLines) and its click hint (extra), what it's compared with
-- (cmpLink: your best from the bags or bank; wornLink: what you wear, compared only in the collapsed panel). The item
-- buttons use it, and the rows that show the same tooltip (copyTip)
local function itemEnter(self)
  -- in the collapsed panel: beside the panel, level with what's hovered, and always compared with what you wear
  -- (user 2026-12-11: the Saved list's wide rows put it off to the side, clear of the panel; wanted for every hover).
  -- What you wear: the game's own comparison (its stat changes); your best from the bags or bank: ours (cmpLink)
  -- (the expanded view too, user 2026-12-11: only the new item showed there; on 2026-12-09 no comparison was wanted
  -- while the tooltip covered the view, now it's beside it)
  local host = tipHost(self)
  local side = host ~= nil
  local cmp = self.cmpLink
  self.pwGameCmp = side and not cmp and self.wornLink ~= nil and self.link ~= nil
  self.pwCmpForce = side
  if self.pwGameCmp then forceCompare(true) end
  besidePanel(self, host)
  -- compared with your best owned item for this build (bags/bank): the game's own comparison would show what's
  -- worn (user 2026-12-05: a fishing rod), so it's turned off and that item shown beside it instead
  -- noCompare (the all-slots table, user 2026-12-09: no comparison there): the game's comparison is off, though
  -- your best from the bags or bank (cmpLink) still shows beside it
  if cmp or (self.noCompare and not self.pwGameCmp) then
    self.cmpSet, self.cmp = true, GameTooltip.supportsItemComparison
    GameTooltip.supportsItemComparison = false
  end
  if self.link then pcall(GameTooltip.SetHyperlink, GameTooltip, self.link) elseif self.label then GameTooltip:SetText(self.label) end
  local first, last
  if self.tierLines then
    GameTooltip:AddLine(" ")   -- (room above our block)
    first = (GameTooltip.NumLines and GameTooltip:NumLines() or 0) + 1
    for i, l in ipairs(self.tierLines) do
      if type(l) == "table" then GameTooltip:AddDoubleLine(l[1], l[2], 1, 1, 1, 1, 1, 1)
      else GameTooltip:AddLine(l, 1, 1, 1) end
    end
    -- "Click to try it on" inside the block, as its last line (user 2026-12-07)
    if self.extra then GameTooltip:AddLine(self.extra, .4, 1, .4, true) end
    last = GameTooltip.NumLines and GameTooltip:NumLines() or nil
    GameTooltip:AddLine(" ")   -- (room below it)
  elseif self.extra then GameTooltip:AddLine(self.extra, .4, 1, .4, true) end
  GameTooltip:Show()
  PW.W.solidTip(GameTooltip)   -- (user 2026-12-11: solid, the text behind made it hard to read)
  if first and last then
    self.tipFirst, self.tipLast = first, last
    placeBlock(self)
  end
  -- (Shift pressed or let go while hovering: checked each frame, only while hovered)
  if cmp then ownedCompare(self) end
  if self.pwGameCmp and GameTooltip_ShowCompareItem then
    pcall(GameTooltip_ShowCompareItem, GameTooltip)
    solidCompare()
  end
  if self.pwExpanded then placeExpanded(self) end
  self:SetScript("OnUpdate", blockTick)   -- (keeps the block placed, the comparison and the solid backing up)
end
local function itemLeave(self)
  self:SetScript("OnUpdate", nil)
  -- (the setting goes back whenever we turned it on, even if a re-entered hover stopped comparing: review 2026-12-11)
  forceCompare(false)
  if self.pwGameCmp then
    self.pwGameCmp = nil
    for _, n in ipairs(GAME_CMP) do
      local t = G(n)
      if t and t.IsShown and t:IsShown() then t:Hide() end
    end
  end
  self.tipFirst, self.tipLast, self.tipPlaced = nil, nil, nil
  if self.cmpSet then
    GameTooltip.supportsItemComparison = self.cmp
    self.cmpSet, self.cmp = nil, nil
    local t = G("ShoppingTooltip1")
    if t and t.IsOwned and t:IsOwned(GameTooltip) then t:Hide() end
  end
  GameTooltip:Hide()
end
local TIP_KEYS = { "link", "label", "tierLines", "extra", "cmpLink", "cmpWhere", "wornLink", "noCompare" }
local function copyTip(to, from) for _, k in ipairs(TIP_KEYS) do to[k] = from[k] end end

local function itemButton(parent, size)
  local b, tmpl = tryCreate("Button", nil, parent, { "ItemButtonTemplate" })
  if not tmpl or not b.icon then b.icon = b:CreateTexture(nil, "ARTWORK"); b.icon:SetAllPoints() end
  b:SetSize(size, size)
  if b.SetScale and tmpl then b:SetScale(size / 37); b:SetSize(37, 37) end
  b:SetScript("OnEnter", itemEnter)
  b:SetScript("OnLeave", itemLeave)
  b:SetScript("OnClick", function(self, button)
    if self.link and IsModifiedClick and IsModifiedClick("CHATLINK") and ChatEdit_InsertLink then
      local _, full = call(C_Item and C_Item.GetItemInfo or GetItemInfo, self.link)
      ChatEdit_InsertLink(full or self.link)
    elseif self.onPick then
      self.onPick(self, button)
    end
  end)
  return b
end

-- one upgrade's row parts, for the panel and the all-slots table (UpgradeTable.lua): its price text, the level it's
-- for, whether you can have it now (and afford it), its tier, and its tooltip lines (where from, what it needs, how big)
function PW.UpgradeInfo(u, res, set, row)
  local src = u.src
  local over = u.now and u.price > res.money
  local cost = (not src and u.price) or (src and src.kind == "vendor" and src.price) or nil
  local p = cost and ((over and RED or "") .. money(cost) .. (over and "|r" or "")) or ""
  -- (a quest well above you: the level it's for, QUEST_ABOVE below its own)
  local needLvl = math.max(u.d.req or 0, (src and src.kind == "quest") and math.max(src.req or 0, (src.level or 0) - (PW.QUEST_ABOVE or 3)) or 0)
  local W8 = "|cffe6e6e6"
  local extra = {}
  if src then
    local where = src.dungeon or src.zone or "?"
    local mark = src.classic and (" " .. PW.CLASSIC_ICON) or ""
    if src.kind == "vendor" then extra[#extra + 1] = { W8 .. "Sold by " .. (src.name or "a vendor") .. "|r", W8 .. where .. mark .. "|r" }
    elseif src.kind == "drop" then
      extra[#extra + 1] = { W8 .. "Drops from " .. (src.name or "?") .. (src.chance and (" (" .. src.chance .. "%)") or "") .. "|r", W8 .. where .. mark .. "|r" }
    else
      extra[#extra + 1] = { W8 .. "Quest: " .. (src.name or "?") .. "|r", W8 .. where .. mark .. "|r" }
      if (src.req or 0) > res.level then extra[#extra + 1] = RED .. "The quest needs level " .. src.req .. ".|r" end
      if src.before and #src.before > 0 then
        local more = (src.steps or #src.before) - #src.before
        extra[#extra + 1] = WARN .. "Do first: " .. table.concat(src.before, ", ") .. (more > 0 and (", and " .. more .. " more") or "") .. "|r"
      end
    end
  end
  if u.random then
    -- a random-bonus drop (2026-12-09): what it was scored on, from the Auction House scan
    local r = u.random
    local ex = {}
    for k = 1, math.min(3, #r.names) do ex[#ex + 1] = (r.names[k]:match(" (of .+)$") or r.names[k]) end
    extra[#extra + 1] = WARN .. "Random bonus: " .. r.suit .. " of the " .. r.seen .. " seen on the Auction House suit you|r"
    extra[#extra + 1] = WARN .. "(" .. table.concat(ex, ", ") .. (#r.names > 3 and ", ..." or "") .. "); scored as their average.|r"
  end
  if src and src.kind == "quest" and (src.level or 0) > res.level + (PW.QUEST_ABOVE or 3) and (src.req or 0) <= res.level then
    extra[#extra + 1] = RED .. "A level " .. src.level .. " quest: hard at your level, for later.|r"
  end
  if not u.now and (u.d.req or 0) > res.level then extra[#extra + 1] = RED .. "You can wear it at level " .. u.d.req .. ".|r" end
  if over then extra[#extra + 1] = RED .. "More than your budget (" .. money(res.money) .. ").|r" end
  local skill = PW.WeaponSkillLine(u.d and u.d.classID, u.d and u.d.subID)
  if skill then extra[#extra + 1] = skill end
  local ok = u.now and u.price <= res.money and not skill
  return { price = p, needLvl = needLvl, ok = ok, tier = PW.W.tier(u), lines = PW.W.tierLines(u, set, row.worn, row.where, ok, extra) }
end

-- shared with the all-slots table (UpgradeTable.lua)
-- an upgrade's one button (the panel's rows, the Saved list): its words, what a click does, its tooltip. u.src: a
-- waypoint (vendor, quest, drop); none: the AH list
local function actLabel(u)
  if u.src then
    if PW.Pins.Has(u.key) then return ROW_BTN.mapOn, true end
    return (u.src.kind == "vendor" and ROW_BTN.vendor)
      or (u.src.kind == "drop" and (u.src.dungeon and ROW_BTN.dungeon or ROW_BTN.mob)) or ROW_BTN.quest, false
  end
  if PW.Shop.Has(u.key) then return ROW_BTN.ahOn, true end
  return ROW_BTN.ah, false
end
local function actDo(u)
  if not u then return end
  if u.src then
    if PW.Pins.Has(u.key) then PW.Pins.Remove(u.key)
    elseif u.src.map then PW.Pins.Mark(u)
    else
      -- nowhere the map can show (a quest started by an item, a giver inside a dungeon...): say what's known
      -- instead of a greyed button that couldn't even explain itself (user, 2026-12-04)
      local title, lines = PW.World.Describe(u.src, false)
      PW:Print(title .. ": " .. table.concat(lines, " ") .. " (no map location known, so no pin.)")
    end
  elseif PW.Shop.Has(u.key) then PW.Shop.Remove(u.key) else PW.Shop.Add(PW.Shop.FromUpgrade(u)) end
end
local function actTip(owner, u)
  if not u then return end
  PW.TipOwner(owner)
  if u.src then
    local title, lines = PW.World.Describe(u.src, PW.Pins.Has(u.key))
    GameTooltip:SetText(title)
    for _, l in ipairs(lines) do GameTooltip:AddLine(l, .9, .9, .9, true) end
  else
    local on = PW.Shop.Has(u.key)
    GameTooltip:SetText(on and "On your shopping list" or "Add to your shopping list")
    GameTooltip:AddLine(on and "Click to take it off." or "Opens beside the Auction House.", .9, .9, .9, true)
  end
  GameTooltip:Show()
end
-- the button as wide as its longest label (user 2026-12-07: only as wide as it needs, so the text gets the room)
local function actButton(parent, h)
  local b = PW.W.button(parent, 100, h or 22, ROW_BTN.ah)
  local fs = b.GetFontString and b:GetFontString()
  local widest = 0
  if fs and fs.GetStringWidth then
    local was = fs:GetText()
    for _, label in pairs(ROW_BTN) do
      fs:SetText(label)
      local w = fs:GetStringWidth() or 0
      if w > widest then widest = w end
    end
    fs:SetText(was)
  end
  if widest > 0 then b:SetWidth(math.ceil(widest) + 16) end
  return b
end
-- paint it for u (nil: hidden)
local function actPaint(b, u)
  b:SetShown(u ~= nil)
  if not u then return end
  local label, on = actLabel(u)
  b:SetText(label)
  b:SetEnabled(true)
  if on then b:LockHighlight() else b:UnlockHighlight() end
end

PW.CT = { itemEnter = itemEnter, itemLeave = itemLeave, itemButton = itemButton, ROW_BTN = ROW_BTN, actButton = actButton, actPaint = actPaint, actDo = actDo, actTip = actTip }

---------------------------------------------------------------------------
-- trying items on: the model wears them, the slot shows them, and the stats pane shows what they change
---------------------------------------------------------------------------
local function wornDetails(slot)
  local link = call(GetInventoryItemLink, "player", slot)
  if not link then return nil end
  return PW.ItemDetails(PW.keyOf(link), link) or nil
end

PW.HEALTH_PER_STA, PW.MANA_PER_INT = 15, 15
-- stat changes from everything shown (tried on, or your best from the bags/bank), against what's worn in those slots.
-- tryOnly: just the items tried on, against what they replace on screen: your best owned item where one is shown,
-- else what's worn (user 2026-12-05: trying on a staff was compared with the fishing rod in hand, not the bag staff)
function PW.PreviewDelta(tryOnly)
  local delta = {}
  local function add(stats, sign)
    for k, v in pairs(stats or {}) do if k ~= "dps" then delta[k] = (delta[k] or 0) + sign * v end end
  end
  local shown = tryOnly and PW.preview or allShown()
  -- what a slot holds under the items counted: worn, or (tryOnly) your owned best shown there
  local function under(slot)
    local o = tryOnly and PW.ownedShow[slot]
    if o then return o.d end   -- (an emptied off hand: nothing)
    return wornDetails(slot)
  end
  for slot, p in pairs(shown) do
    if p.d then add(p.d.stats, 1) end
    local w = under(slot)
    -- (an off hand left empty by a two-hander: taken off below, with the two-hander)
    if w and not (slot == 17 and p.empty and shown[16]) then add(w.stats, -1) end
    -- a two-hander takes the off hand's place too
    if slot == 16 and p.d and p.d.group == "twohand" and not (shown[17] and shown[17].d) then
      local o = under(17)
      if o then add(o.stats, -1) end
    end
  end
  -- Health and Mana from Stamina and Intellect: 15 each per point in Forever (Wowhead Forever: Stamina raised from 10
  -- to 15 health by the 1 Dec 2026 hotfix; Intellect 15 mana in every guide)
  if delta.sta then delta.health = delta.sta * PW.HEALTH_PER_STA end
  if delta.int then delta.mana = delta.int * PW.MANA_PER_INT end
  for k, v in pairs(delta) do if math.abs(v) < 0.05 then delta[k] = nil end end
  return delta
end

-- the stat rows on Blizzard's stats pane: by their Label/Value fields, or a frame with "Name:" and a number
local STAT_LABELS = { { "ranged attack power", "rap" }, { "attack power", "ap" }, { "spell power", "sp" },
  { "bonus damage", "sp" }, { "spell damage", "sp" }, { "healing", "heal" }, { "strength", "str" }, { "agility", "agi" },
  { "stamina", "sta" }, { "intellect", "int" }, { "spirit", "spi" }, { "armor", "armor" }, { "hit", "hit", "%" },
  { "crit", "crit", "%" }, { "mana regen", "mp5" }, { "mp5", "mp5" }, { "defense", "def" }, { "health", "health" },
  { "mana", "mana" } }
function PW.StatKey(label)
  label = tostring(label or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):lower()
  for _, s in ipairs(STAT_LABELS) do if label:find(s[1], 1, true) then return s[2], s[3] end end
end
-- Forever draws its own stats (General, Primary Attributes, ...) in place of Blizzard's CharacterStatsPane, which it
-- keeps hidden, so the rows are found anywhere on the Character window that's showing (2026-12-04)
local function statRows(root, out, depth, all)
  if not root or depth > 10 or root == pane then return out end
  if root.IsVisible and not root:IsVisible() then return out end
  local lab, val = tbl(root.Label), tbl(root.Value)
  if not (lab and val) and root.GetRegions then
    local fs = {}
    for _, r in ipairs({ root:GetRegions() }) do
      if r.IsObjectType and r:IsObjectType("FontString") and r:IsShown() and r ~= root.pwDelta then fs[#fs + 1] = r end
    end
    if #fs == 2 then
      if (fs[1]:GetText() or ""):find(":%s*$") then lab, val = fs[1], fs[2]
      elseif (fs[2]:GetText() or ""):find(":%s*$") then lab, val = fs[2], fs[1] end
    end
  end
  if lab and val and lab.GetText and (all or PW.StatKey(lab:GetText())) then out[#out + 1] = { frame = root, label = lab, value = val } end
  if root.GetChildren then
    for _, k in ipairs({ root:GetChildren() }) do statRows(k, out, depth + 1, all) end
  end
  return out
end
PW.StatRows = function(all) return statRows(G("CharacterFrame"), {}, 0, all) end

-- a try-on's changes as one line: "+19 Arcane Spell Damage, -9 Intellect, -9 Stamina"
local DELTA_ORDER = { "sp", "sp_arcane", "sp_fire", "sp_frost", "sp_shadow", "sp_nature", "sp_holy", "heal", "ap", "rap",
  "hit", "crit", "int", "agi", "str", "sta", "spi", "mp5", "def", "armor" }
function PW.DeltaText(delta)
  local parts = {}
  for _, k in ipairs(DELTA_ORDER) do
    local v = delta[k]
    if v then
      local name = (PW.WEIGHT_NAMES and PW.WEIGHT_NAMES[k] or k):gsub(" %(per 1%%%)", "")
      local pct = (k == "hit" or k == "crit") and "%" or ""
      parts[#parts + 1] = (v > 0 and (GREEN .. "+") or RED) .. ((v == math.floor(v)) and tostring(v) or ("%.1f"):format(v)) .. pct .. " " .. name .. "|r"
    end
  end
  return table.concat(parts, ", ")
end

local deltaTexts = {}
local cachedDelta = {}   -- the try-on's stat changes, worked out once per change (refreshDelta)
-- the change for a stat row: "+damage and healing" items raise both Spell Damage and Spell Healing
local function rowDelta(delta, key)
  if key == "heal" then
    local v = (delta.heal or 0) + (delta.sp or 0)
    return v ~= 0 and v or nil
  end
  return delta[key]
end
PW.RowDelta = rowDelta

-- the stat's tooltip gets what the try-on changes (2026-12-04). Hooked once per row frame; works out the stat at
-- hover time, because Forever reuses rows for other stats.
local function num(t) return tonumber((tostring(t or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):match("%-?[%d,]*%.?%d+") or ""):gsub(",", ""), 10) end
local function fmtNum(x) return (x == math.floor(x)) and tostring(x) or ("%.1f"):format(x) end
local function signed(x) return (x > 0 and (GREEN .. "+") or RED) .. fmtNum(x) .. "|r" end
function PW.StatTipLines(label, valueText, delta)
  local key, pct = PW.StatKey(label)
  local v = key and rowDelta(delta, key)
  if not v then return nil end
  local name = tostring(label):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub(":%s*$", "")
  local cur = num(valueText)
  local lines = {}
  if cur then
    lines[#lines + 1] = "Trying on: " .. name .. " " .. fmtNum(cur) .. (pct or "") .. " -> " .. fmtNum(cur + v) .. (pct or "") .. "  (" .. signed(v) .. ")"
  else
    lines[#lines + 1] = "Trying on: " .. name .. " " .. signed(v)
  end
  if key == "sta" then
    lines[#lines + 1] = "Health " .. signed(v * PW.HEALTH_PER_STA) .. " (" .. PW.HEALTH_PER_STA .. " per Stamina)"
  elseif key == "int" then
    lines[#lines + 1] = "Mana " .. signed(v * PW.MANA_PER_INT) .. " (" .. PW.MANA_PER_INT .. " per Intellect)"
  end
  return lines
end
local function hookTip(r)
  local f = r.frame
  f.pwLabel, f.pwValue = r.label, r.value
  if f.pwTipHooked or not f.HookScript then return end
  f.pwTipHooked = true
  f:HookScript("OnEnter", function(self)
    if not (active and next(PW.preview)) then return end
    local lines = PW.StatTipLines(self.pwLabel:GetText(), self.pwValue:GetText(), cachedDelta)
    if not lines or not GameTooltip:IsShown() then return end
    if self.pwSchoolsHidden then lines[#lines + 1] = "By school: " .. self.pwSchoolsHidden end
    GameTooltip:AddLine(" ")
    -- (the change line whole: wrapped, it split "(-54)" over two lines; user 2026-12-11 screenshot)
    for i, l in ipairs(lines) do GameTooltip:AddLine(l, .4, 1, .4, i > 1) end
    GameTooltip:Show()
  end)
end

-- (+N)/(-N) right after the stat's name, so it never runs into the number. The changes are worked out once per
-- try-on (refreshDelta); each row's bracket is redrawn the moment its label is set, because Forever's stat list reuses
-- rows as it scrolls (2026-12-04: brackets used to ride along with a reused row until the next check)
local function refreshDelta()
  cachedDelta = (active and (next(PW.preview) or next(PW.ownedShow))) and PW.PreviewDelta() or {}
end

-- spell damage for one school has no row of its own: it shows on the Spell Damage row as "(+19 Arcane)"
-- (2026-12-04, user: trying on an Arcane-only hat showed no + anywhere)
local SCHOOLS = { "arcane", "fire", "frost", "shadow", "nature", "holy" }
local function schoolText(delta)
  local parts = {}
  for _, s in ipairs(SCHOOLS) do
    local v = delta["sp_" .. s]
    if v then parts[#parts + 1] = (v > 0 and (GREEN .. "(+") or (RED .. "(")) .. fmtNum(v) .. " " .. s:sub(1, 1):upper() .. s:sub(2) .. ")|r" end
  end
  return table.concat(parts, " ")
end

local function num0(v) return type(v) == "number" and v or 0 end
local function paintRow(f)
  local label = f.pwLabel
  local key, pct
  if active and next(cachedDelta) and label and label.GetText then
    key, pct = PW.StatKey(label:GetText())
  end
  local v = key and rowDelta(cachedDelta, key)
  local extra = key == "sp" and schoolText(cachedDelta) or ""
  local d = f.pwDelta
  if not v and extra == "" then
    if d then d:Hide() end
    return
  end
  if not d then
    d = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.pwDelta = d
    deltaTexts[#deltaTexts + 1] = d
  end
  d:ClearAllPoints()
  local lw = num0(label.GetStringWidth and label:GetStringWidth())
  d:SetPoint("LEFT", label, "LEFT", lw + 6, 0)
  local main = v and ((v > 0 and (GREEN .. "(+") or (RED .. "(")) .. fmtNum(v) .. (pct or "") .. ")|r") or ""
  -- never over the stat's number (user 2026-12-11 screenshot: "(+14 Shadow)" ran over Spell Damage's 199): the room
  -- is the row less its name and its number; the schools go when they don't fit (the row's tooltip lists them)
  local room
  local fw, vw = num0(f.GetWidth and f:GetWidth()), num0(f.pwValue and f.pwValue.GetStringWidth and f.pwValue:GetStringWidth())
  if fw > 0 then room = fw - lw - 6 - vw - 8 end
  if d.SetWordWrap then d:SetWordWrap(false) end
  d:SetWidth(0)
  local full = main .. ((main ~= "" and extra ~= "") and " " or "") .. extra
  d:SetText(full)
  f.pwSchoolsHidden = nil
  if room and num0(d.GetStringWidth and d:GetStringWidth()) > room then
    if main ~= "" and extra ~= "" then d:SetText(main); f.pwSchoolsHidden = extra end
    if num0(d.GetStringWidth and d:GetStringWidth()) > room then d:SetWidth(math.max(room, 1)) end
  end
  d:Show()
end

-- every stat row: remember its label, and redraw its bracket whenever the game sets that label
local function attachRow(r)
  local f = r.frame
  f.pwLabel, f.pwValue = r.label, r.value
  if not f.pwWatched and hooksecurefunc and r.label then
    f.pwWatched = true
    local function relabel() paintRow(f) end
    pcall(hooksecurefunc, r.label, "SetText", relabel)
    pcall(hooksecurefunc, r.label, "SetFormattedText", relabel)
  end
  hookTip(r)
end

-- find the rows (new ones appear as the list grows) and draw every bracket from the worked-out changes
local function decorateStats()
  local rows = PW.StatRows(true)
  for _, r in ipairs(rows) do attachRow(r) end
  for _, d in ipairs(deltaTexts) do
    local f = d:GetParent()
    if f then paintRow(f) else d:Hide() end
  end
  for _, r in ipairs(rows) do paintRow(r.frame) end
end

-- the character model wears what's tried on (whichever model this client has)
local function redress()
  local m
  local scene = G("CharacterModelScene")
  if scene and scene.GetPlayerActor then
    local ok, a = pcall(scene.GetPlayerActor, scene)
    if ok then m = tbl(a) end
  end
  m = m or G("CharacterModelFrame")
  if not m then return end
  if m.Dress then pcall(m.Dress, m) end
  if m.TryOn then
    -- a two-hander first, so a one-hander or off hand over it still shows
    local list = {}
    for slot, p in pairs(allShown()) do if p.d and p.d.link then list[#list + 1] = { slot = slot, p = p } end end
    table.sort(list, function(a, b) return a.slot < b.slot end)
    for _, e in ipairs(list) do pcall(m.TryOn, m, e.p.d.link) end
  end
end

function PW:TryOn(slot, u)
  PW.preview[slot] = u and { d = u.d, price = u.price, key = u.key, src = u.src } or nil
  if u then PW.lastTryOn, PW.panelPick = slot, slot end   -- (the expanded view's panel shows it in detail)
  redress()
  refreshDelta()
  PW:PaintCharacterTab()
  decorateStats()
end
local function clearPreviews()
  if next(PW.preview) then PW.preview = {}; redress() end
  refreshDelta()
  decorateStats()
end
PW.ClearTryOn = function() clearPreviews(); PW:PaintCharacterTab() end
-- dress in the best you own for this build (or nothing, leaving the tab): only when it changed
local function ownedKey(m)
  local parts = {}
  for slot, o in pairs(m) do parts[#parts + 1] = slot .. "=" .. (o.empty and "-" or tostring(o.d and o.d.link)) end
  table.sort(parts)
  return table.concat(parts, ",")
end
local function setOwnedShow(set)
  local m = {}
  if active and set and set.bestOwned then
    for slot, o in pairs(set.bestOwned) do
      if o.empty then
        if call(GetInventoryItemLink, "player", slot) then m[slot] = o end
      -- (just equipped from the bags: the list catches up after, but it's worn now)
      elseif o.where ~= "worn" and o.d and o.d.link ~= call(GetInventoryItemLink, "player", slot) then m[slot] = o end
    end
  end
  if ownedKey(m) == ownedKey(PW.ownedShow) then return end
  PW.ownedShow = m
  redress()
  refreshDelta()
  decorateStats()
end
PW.SetOwnedShow = setOwnedShow

-- the panel sits under the Character window, as wide as it (2026-12-04: the user wanted it to read as part of the
-- window). Kept on screen: on a short screen it overlaps the window's bottom edge rather than going off it.
-- LEFT_NUDGE: Forever's Character window draws its left edge a little outside the frame, so ours starts that much
-- further left to line up (2026-12-04 screenshot: ours sat ~5 units inside on the left, the right side matched)
-- (287: was 262, plus a second row of slot buttons, user 2026-12-09; the expanded view is anchored to its bottom,
-- so it grows with it)
local PANE_H, LEFT_NUDGE = 287, -5
local function placePane()
  if not pane then return end
  pane:ClearAllPoints()
  pane:SetPoint("TOPLEFT", CharacterFrame, "BOTTOMLEFT", LEFT_NUDGE, 2)
  pane:SetPoint("TOPRIGHT", CharacterFrame, "BOTTOMRIGHT", 0, 2)
  pane:SetHeight(PANE_H)
end

local function tip(b, head, body)
  b:SetScript("OnEnter", function(self)
    PW.TipOwner(self); GameTooltip:SetText(head)
    GameTooltip:AddLine(body, .9, .9, .9, true); GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function buildPane()
  local cf = G("CharacterFrame") or UIParent
  -- Blizzard's own panel template (the Character window's frame), without its portrait, close button or button bar
  local tmpl
  pane, tmpl = tryCreate("Frame", "PathwayUpgradesPane", cf, { "ButtonFrameTemplate", "BasicFrameTemplate" })
  pane:SetSize(640, PANE_H)
  pane:SetPoint("TOPLEFT", cf, "BOTTOMLEFT", 0, 2)
  if pane.SetClampedToScreen then pane:SetClampedToScreen(true) end
  pane:SetFrameLevel((cf.GetFrameLevel and cf:GetFrameLevel() or 1) + 5)
  pane:Hide()
  if tmpl == "ButtonFrameTemplate" then
    if ButtonFrameTemplate_HidePortrait then pcall(ButtonFrameTemplate_HidePortrait, pane) end
    if ButtonFrameTemplate_HideButtonBar then pcall(ButtonFrameTemplate_HideButtonBar, pane) end
  end
  local close = tbl(pane.CloseButton) or G("PathwayUpgradesPaneCloseButton")
  if close and close.Hide then close:Hide() end
  if not tmpl then
    local bg = pane:CreateTexture(nil, "BACKGROUND", nil, -8); bg:SetAllPoints(); bg:SetColorTexture(0.06, 0.05, 0.04, 0.97)
  end
  pane:EnableMouse(true)
  if pane.SetTitle then pcall(pane.SetTitle, pane, "Upgrades")
  else local head = text(pane, "GameFontNormal"); head:SetPoint("TOP", 0, -6); head:SetText("Upgrades") end

  -- top row: the builds on the left, Take off all and Settings on the right
  -- the game's own buttons (2026-12-04: the classic Blizzard look)
  -- Settings and Expand in the title bar, right edge (user 2026-12-09); placed by dockTop
  -- (user 2026-12-11: a cog and an expand icon, not word buttons)
  settingsBtn = PW.W.iconButton(pane, 18, "Interface\\Buttons\\UI-OptionsButton")
  settingsBtn:SetText("Settings")
  pane.settingsBtn = settingsBtn
  settingsBtn:SetPoint("TOPRIGHT", -8, -2)
  settingsBtn:SetScript("OnClick", function() PW:Toggle(1) end)
  tip(settingsBtn, "Settings", "Your spec, what you play, where to look, stat priorities and tooltips.")
  -- every slot at once, beside the Character window (user 2026-12-09, option B of 2026-12-07)
  -- (user 2026-12-09: says "Expand"; "Collapse" while it's open). Only when UpgradeTable.lua is loaded: the GitHub
  -- main branch leaves it out until it's finished (spec/DEV.md, test and main branches)
  if PW.UpgradeTable then
    pane.allBtn = PW.W.iconButton(pane, 24, "Interface\\Buttons\\UI-Panel-BiggerButton-Up", "Interface\\Buttons\\UI-Panel-BiggerButton-Down",
      function(t)
        if t == "Collapse" then return "Interface\\Buttons\\UI-Panel-SmallerButton-Up", "Interface\\Buttons\\UI-Panel-SmallerButton-Down" end
        return "Interface\\Buttons\\UI-Panel-BiggerButton-Up", "Interface\\Buttons\\UI-Panel-BiggerButton-Down"
      end)
    pane.allBtn:SetText("Expand")
    pane.allBtn:SetPoint("RIGHT", settingsBtn, "LEFT", -4, 0)
    pane.allBtn:SetScript("OnClick", function() PW.UpgradeTable.Toggle() end)
    -- greyed while there's no room beside the Character window, its tooltip saying why (user 2026-12-10: not a chat line)
    if pane.allBtn.SetMotionScriptsWhileDisabled then pane.allBtn:SetMotionScriptsWhileDisabled(true) end
    pane.allBtn:SetScript("OnEnter", function(self)
      PW.TipOwner(self)
      if not PW.UpgradeTable.HasRoom() then
        GameTooltip:SetText("No room to expand")
        GameTooltip:AddLine("Close the window beside the Character window first.", .9, .9, .9, true)
      else
        -- (user 2026-12-11: short; the panel shows every slot too now)
        local open = PW.UpgradeTable.Showing()
        GameTooltip:SetText(open and "Collapse" or "Expanded view")

      end
      GameTooltip:Show()
    end)
    pane.allBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
  end
  -- the Key on the collapsed panel too (user 2026-12-13), in the title bar; the expanded view has its own
  pane.keyBtn = PW.W.keyButton(pane, function()
    local G = GREEN
    local out = {}
    for _, l in ipairs(PW.W.actionKeyLines("an Auction House item", "vendor, quest giver, dungeon or mob", { "vendor", "quest", "drop" })) do out[#out + 1] = l end
    out[#out + 1] = { G .. "+2.5%|r", "how much better your gear gets: you can have it now" }
    out[#out + 1] = { WARN .. "+2.5%|r", "for later: above your level, or more gold than you have" }
    out[#out + 1] = { RED .. "Lvl 40|r", "the level you can use it from" }
    out[#out + 1] = { G .. "Green edge|r", "the best buy today" }
    out[#out + 1] = { PW.W.iconText(PW.W.STAR), "saved for later: they're on the Saved tab" }
    out[#out + 1] = "|cff999999Click an item to try it on, again to take it off. Click a slot's name for all its options. "
      .. "The arrows: its best upgrade, from one (small) to three (big).|r"
    return out
  end)
  pane.keyBtn:SetSize(40, 18)
  resetBtn = PW.W.button(pane, 100, 22, "Take off all")
  resetBtn:SetPoint("TOPRIGHT", -12, -30)
  -- everything being tried on, onto the shopping list
  pane.listAll = PW.W.button(pane, 110, 22, "List tried-on")
  pane.listAll:SetPoint("RIGHT", resetBtn, "LEFT", -4, 0)
  pane.listAll:SetScript("OnClick", function()
    local n = 0
    for _, p in pairs(PW.preview) do
      if not p.src and not PW.Shop.Has(p.key) then   -- vendor and quest items aren't bought on the AH
        PW.Shop.Add(PW.Shop.FromUpgrade({ key = p.key, d = p.d, price = p.price })); n = n + 1
      end
    end
    PW:Print(n > 0 and ("added %d item%s to your shopping list; it opens beside the Auction House."):format(n, n == 1 and "" or "s")
      or "everything you're trying on is already on your shopping list.")
  end)
  tip(pane.listAll, "Add what you're trying on to your shopping list", "It opens beside the Auction House next time you're there.")
  pane.listAll:Hide()
  resetBtn:SetScript("OnClick", function() PW.ClearTryOn() end)
  tip(resetBtn, "Take off what you're trying on", "Nothing is really equipped; this puts your own gear back on the model and stats.")
  resetBtn:Hide()
  -- the builds as tabs: the activity's icon and name, the chosen one lit with a gold edge (2026-12-04: were red
  -- buttons with "> ... <" round the chosen one)
  for i = 1, 4 do
    local b = PW.W.tab(pane, "")
    b:SetScript("OnClick", function()
      -- (the tab you're on again: back to its Best page)
      if PW.setIndex == i and PW.panelView == nil then PW.charSel = nil end
      PW.setIndex = i; PW.panelView = nil; PW:PaintCharacterTab()
    end)
    -- (user 2026-12-11: just "Dungeon Arcane Build" and where to change it)
    b:SetScript("OnEnter", function(self)
      if not self.set then return end
      local bd = self.set.build
      local act = bd and bd.activity
      GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
      GameTooltip:SetText(((act and (act.tipName or act.short)) or "") .. " " .. ((bd and bd.spec and bd.spec.name) or "") .. " Build")
      -- what it looks for, at a glance (user 2026-12-17: hard to see what stats count since ForeverDB)
      if bd and bd.priority and bd.priority ~= "" then GameTooltip:AddLine(bd.priority, 1, .82, 0, true) end

      GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    buildBtns[i] = b
  end
  -- the Saved tab, after the builds (user 2026-12-09): what you starred, with how each stands now
  -- (user 2026-12-11: Saved and Preview flat, so they don't look like the build tabs: they do something else)
  pane.savedTab = PW.W.flatTab(pane, "Saved")
  pane.savedTab:SetScript("OnClick", function() PW.panelView = "saved"; PW:PaintCharacterTab() end)
  pane.savedTab:SetScript("OnEnter", function(self)
    -- (user 2026-12-11: cut right down)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM"); GameTooltip:SetText("Saved: items you've starred")
    GameTooltip:Show()
  end)
  pane.savedTab:SetScript("OnLeave", function() GameTooltip:Hide() end)
  -- the Preview tab, beside Saved (user 2026-12-09): what you're trying on, as the expanded view's panel shows it
  if PW.UpgradeTable then
    pane.previewTab = PW.W.flatTab(pane, "Preview")
    pane.previewTab:SetScript("OnClick", function() PW.panelView = "preview"; PW:PaintCharacterTab() end)
    pane.previewTab:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_BOTTOM"); GameTooltip:SetText("Preview: what you're trying on")
      GameTooltip:Show()
    end)
    pane.previewTab:SetScript("OnLeave", function() GameTooltip:Hide() end)
  end
  -- (user 2026-12-11: the strip of slot buttons went, too many buttons and tooltips; the Best page lists each slot's
  -- top pick instead, and a slot opens from there or from its slot on the Character window)
  -- a slot's page: Back to the Best page, the slot's name, then its options in two columns of three
  pane.back = PW.W.button(pane, 70, 20, "< Best")
  pane.back:SetPoint("TOPLEFT", pane, "TOPLEFT", 14, -59)
  pane.back:SetScript("OnClick", function() PW.charSel = nil; PW:PaintCharacterTab() end)
  pane.back:Hide()
  title = text(pane, "GameFontNormal"); title:SetPoint("LEFT", pane.back, "RIGHT", 10, 0)
  -- View 2: the strip of slot buttons (as before 0.39.57)
  pane.strip = CreateFrame("Frame", nil, pane)
  pane.strip:SetPoint("TOPLEFT", pane, "TOPLEFT", 14, -59); pane.strip:SetSize(1, 24)
  -- the Best page: each slot's top pick on one page (user 2026-12-11)
  pane.best = CreateFrame("Frame", nil, pane)
  -- (user 2026-12-11: from -64, the top rows clipped the header at -58)
  pane.best:SetPoint("TOPLEFT", pane, "TOPLEFT", 12, -64); pane.best:SetPoint("BOTTOMRIGHT", pane, "BOTTOMRIGHT", -12, 28)
  pane.best:Hide()
  now = text(pane, "GameFontDisableSmall"); now:SetPoint("LEFT", title, "RIGHT", 8, 0); now:SetPoint("RIGHT", pane, "RIGHT", -14, 0)
  for i = 1, 6 do
    local r = CreateFrame("Frame", nil, pane)
    r:SetHeight(46)
    -- ranked down the left column, then the right (2026-12-04: row by row read confusingly); the sixth place is
    -- the best one for a later level
    local col, row = math.floor((i - 1) / 3), (i - 1) % 3
    r.col, r.line = col, row
    -- placed by placeOptRows (they move down when the slot buttons take two rows)
    r.place = function(down)
      r:ClearAllPoints()
      if col == 1 then
        r:SetPoint("TOPLEFT", pane, "TOP", 3, -86 - down - row * 49)
        r:SetPoint("RIGHT", pane, "RIGHT", -12, 0)
      else
        r:SetPoint("TOPLEFT", pane, "TOPLEFT", 12, -86 - down - row * 49)
        r:SetPoint("RIGHT", pane, "CENTER", -3, 0)
      end
    end
    r.place(0)
    r.bg = r:CreateTexture(nil, "BACKGROUND"); r.bg:SetAllPoints(); r.bg:SetColorTexture(1, 1, 1, 0.04)
    r.icon = itemButton(r, 34); r.icon:SetPoint("LEFT", 5, 0)
    -- the rank on the icon's corner; "Lvl N" across its foot for the later-level one
    r.rank = r.icon:CreateFontString(nil, "OVERLAY", "NumberFontNormal"); r.rank:SetPoint("TOPLEFT", -2, 3)
    r.lvl = r.icon:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall"); r.lvl:SetPoint("BOTTOM", 0, 1)
    -- clicking an option (its icon or the row) tries it on in the selected slot; again takes it off
    local function pick()
      if not r.u then return end
      local p = PW.preview[r.slot]
      PW:TryOn(r.slot, not (p and p.key == r.u.key) and r.u or nil)
      -- its tooltip says so straight away (user 2026-12-07: it kept "Click to try it on" until hovered again)
      if GameTooltip:IsOwned(r.icon) then
        local enter = r.icon:GetScript("OnEnter")
        if enter then enter(r.icon) end
      end
    end
    r.icon.onPick = pick
    r:EnableMouse(true)
    r:SetScript("OnMouseUp", pick)
    -- how big an upgrade it is: arrows over the word (2026-12-04: was "+N" points)
    r.arrows = PW.W.arrows(r, 12); r.arrows:SetPoint("TOPRIGHT", -6, -7)
    r.gain = text(r, "GameFontNormalSmall", "RIGHT"); r.gain:SetPoint("TOPRIGHT", -4, -23); r.gain:SetWidth(42)
    -- one button that says what it does (user 2026-12-07: Try on went, the row and icon already try it on; "+ List",
    -- "Quest", "Drop" didn't say what they did): Add to AH list / On AH list, or Add Vendor / Quest / Dungeon / Mob
    -- Waypoint / Waypoint Added (user 2026-12-07: as the Professions page; "Map the drop" didn't say where it goes).
    -- Wider, in the middle of the row's height, so the name and details get the room the Try on button took.
    -- (user 2026-12-07: only as wide as its longest label, right up to the arrows, so the text gets the room)
    r.list = actButton(r, 22)
    -- in the bottom right corner, left of the gain word (user 2026-12-07: in the middle it cut the name short)
    r.list:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", -48, 3)
    r.list:SetScript("OnClick", function() actDo(r.u) end)
    r.list:SetScript("OnEnter", function(self) actTip(self, r.u) end)
    r.list:SetScript("OnLeave", function() GameTooltip:Hide() end)
    -- two lines: the name, then the price (user 2026-12-07: the front clean; the stats are in the game's tooltip, where
    -- to get it and what it needs in ours)
    -- the name across the top up to the arrows; the price under it, left of the button
    r.name = text(r, "GameFontHighlightSmall"); r.name:SetPoint("TOPLEFT", 46, -7); r.name:SetPoint("RIGHT", r.arrows, "LEFT", -6, 0)
    r.price = text(r, "GameFontHighlightSmall"); r.price:SetPoint("BOTTOMLEFT", 46, 8); r.price:SetPoint("RIGHT", r.list, "LEFT", -6, 0)
    -- hovering anywhere on the row shows the item, as the Saved list does (user 2026-12-11)
    r:SetScript("OnEnter", function(self) copyTip(self, self.icon); itemEnter(self) end)
    r:SetScript("OnLeave", itemLeave)
    -- Saved for later: a star on the icon's top right (the rank is on its top left)
    r.star = PW.Saved.Star(r, r.icon, "TOPRIGHT", 5, 5, function() return r.u, r.slot, r.set end, { r, r.icon })
    optRows[i] = r
  end
  pane.savedList = PW.Saved.ListFrame(pane)
  pane.savedList:SetPoint("TOPLEFT", pane, "TOPLEFT", 12, -60); pane.savedList:SetPoint("BOTTOMRIGHT", pane, "BOTTOMRIGHT", -12, 28)
  pane.savedList:Hide()
  -- how fresh the prices are, bottom right (hover: when and from which scan, and when to scan again)
  pane.fresh = CreateFrame("Frame", nil, pane)
  pane.fresh:SetSize(200, 16); pane.fresh:SetPoint("BOTTOMRIGHT", -14, 8)
  pane.fresh.text = text(pane.fresh, "GameFontDisableSmall", "RIGHT"); pane.fresh.text:SetAllPoints()
  pane.fresh:EnableMouse(true)
  -- the bank's age beside the prices' (user 2026-12-05), with the same tooltip look
  pane.bank = CreateFrame("Frame", nil, pane)
  pane.bank:SetSize(130, 16); pane.bank:SetPoint("RIGHT", pane.fresh, "LEFT", -12, 0)
  pane.bank.text = text(pane.bank, "GameFontDisableSmall", "RIGHT"); pane.bank.text:SetAllPoints()
  pane.bank:EnableMouse(true)
  local function freshTipShow(self)
    if not self.tip then return end
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    for i, l in ipairs(self.tip) do
      if type(l) == "table" then GameTooltip:AddDoubleLine(l[1], l[2], 1, 1, 1, 1, 1, 1)
      elseif i == 1 then GameTooltip:SetText(l)
      else GameTooltip:AddLine(l, .9, .9, .9, true) end
    end
    GameTooltip:Show()
  end
  pane.fresh:SetScript("OnEnter", freshTipShow)
  pane.fresh:SetScript("OnLeave", function() GameTooltip:Hide() end)
  pane.bank:SetScript("OnEnter", freshTipShow)
  pane.bank:SetScript("OnLeave", function() GameTooltip:Hide() end)
  note = text(pane, "GameFontDisableSmall"); note:SetPoint("BOTTOMLEFT", 16, 10); note:SetPoint("RIGHT", pane.bank, "LEFT", -10, 0)
  -- empty states (2026-12-04, the first-time journey): a heading, a line on what to do, and a button when there's
  -- something to click (Open settings)
  empty = CreateFrame("Frame", nil, pane)
  empty:SetPoint("TOPLEFT", 20, -64); empty:SetPoint("BOTTOMRIGHT", -20, 14)
  -- centred in the section below the tabs: heading, a line, and the button (2026-12-04: "a Configure Addon button
  -- in the middle")
  empty.body = text(empty, "GameFontHighlight", "CENTER"); empty.body:SetPoint("CENTER", 0, 6)
  empty.body:SetPoint("LEFT", 40, 0); empty.body:SetPoint("RIGHT", -40, 0); empty.body:SetWordWrap(true)
  empty.head = text(empty, "GameFontNormalLarge", "CENTER"); empty.head:SetPoint("BOTTOM", empty.body, "TOP", 0, 10)
  empty.head:SetPoint("LEFT"); empty.head:SetPoint("RIGHT")
  empty.btn = PW.W.button(empty, 170, 24, "Configure Addon")
  empty.btn:SetPoint("TOP", empty.body, "BOTTOM", 0, -16)
  empty.btn:SetScript("OnClick", function() if PW:IsSetUp() then PW:Toggle(1) else PW:Setup() end end)
  empty:Hide()
  -- the gear focus question takes the panel over, as first setup does (user 2026-12-18)
  pane.focus = PW.FocusPanel(pane)
  pane.focus:SetPoint("TOPLEFT", 20, -60); pane.focus:SetPoint("BOTTOMRIGHT", -20, 10)
  msg = empty.head   -- kept for older code paths that set the message text
end

-- the Debug menu (user 2026-12-11, for testing with a friend; on Settings > Advanced since 2026-12-18, plan step 4; that tab only after /pw debug): the
-- panel's view (View 1: the Best page; View 2: the strip of slot buttons, as before 0.39.57), View 1's looks to compare,
-- and the talent question's test
function PW.DebugMenuItems()
  local v = PW.PanelLayout()
  local function pick(n) return function() PathwayDB.panelLayout = n; PW.charSel = nil; PW:PaintCharacterTab() end end
  local items = {
    { header = "Panel view" },
    { text = "View 1: Best page", radio = true, checked = v == 1, onClick = pick(1),
      tip = "Each slot's top pick on one page, the best buy today in green. Click a slot's name for all its options." },
    { text = "View 2: Slot buttons", radio = true, checked = v == 2, onClick = pick(2),
      tip = "The old way: a button for each slot with an upgrade, its options below." },
  }
  -- View 1's look, to compare in game (user 2026-12-11)
  items[#items + 1] = { header = "View 1: see-more mark" }
  -- which side of the slot's name, for every mark below (user 2026-12-11)
  for _, side in ipairs({ { "left", "Left of the name" }, { "right", "Right of the name" } }) do
    items[#items + 1] = { text = side[2], box = true, checked = PW.SeeMoreSide() == side[1],
      onClick = function() PathwayDB.dbgSeeSide = side[1]; PW:PaintCharacterTab() end }
  end
  for i, o in ipairs(PW.SEE_MORE) do
    items[#items + 1] = { text = o.text, radio = true, checked = (PathwayDB.dbgSeeMore or 1) == i,
      onClick = function() PathwayDB.dbgSeeMore = i; PW:PaintCharacterTab() end }
  end
  -- the talent banner's test (user 2026-12-18): pretend points in another tree, then back
  items[#items + 1] = { header = "Talent question (test)" }
  items[#items + 1] = { text = "Show it: 12 points in another tree", radio = true, checked = PW.focusTestMode == "on",
    onClick = function() PW.FocusTest("on") end,
    tip = "Pretends a tree outside your gear focus has 12 points, so Pathway asks which gear to find. Your answer changes your focus until you stop the test." }
  items[#items + 1] = { text = "Show it: that tree your biggest", radio = true, checked = PW.focusTestMode == "top",
    onClick = function() PW.FocusTest("top") end,
    tip = "Pretends the other tree has more points than yours: the case where Pathway asks again after you chose Stay." }
  items[#items + 1] = { text = "Stop the test", radio = true, checked = PW.focusTestMode == nil,
    onClick = function() PW.FocusTest("off") end, tip = "Your own talents and gear focus come back." }
  items[#items + 1] = { header = "View 1: star" }
  for _, o in ipairs(PW.STAR_SPOTS) do
    items[#items + 1] = { text = o.text, radio = true, checked = PW.StarSpot() == o.key,
      onClick = function() PathwayDB.dbgStar = o.key; PW:PaintCharacterTab() end }
  end
  return items
end

-- a build tab: the game's tab button with the activity's short name (the spec is the same on every tab; it's in
-- the tooltip). Width is set by layoutBuildButtons.
paintBuildButton = function(b, s, selected)
  local act = s.build and s.build.activity
  b.pwLabel = act and act.short or s.title
  b:SetText(b.pwLabel)
  PW.W.selectTab(b, selected)
end

-- the build buttons side by side, in the room left of the buttons showing on the right (Settings, and while trying
-- on, Take off all and List tried-on: 2026-12-04, the tabs ran under List tried-on), sharing the room left of Take off all / Settings
-- where the build tabs and the buttons on the right sit: the panel, or the expanded view's top bar while it's open
-- (user 2026-12-09: "the tabs for different builds, the settings and the collapse button ... on the main expanded
-- window on the top bar"). The same buttons move, so they work the same in both.
local topHost
local dockTop
PW.CT.Redock = function() local h = topHost; topHost = nil; if h then dockTop(h) end end   -- (the view changed layer)
function dockTop(host)
  if not host or host == topHost then return end
  topHost = host
  -- above the window's own art: its border and title bar are frames over its children (user 2026-12-09: Settings
  -- and Expand sat behind the title bar, barely visible)
  local lvl = (host.GetFrameLevel and host:GetFrameLevel() or 1) + 3
  for _, k in ipairs({ "NineSlice", "TitleContainer", "TitleBar", "Border" }) do
    local f = tbl(host[k])
    if f and f.GetFrameLevel then lvl = math.max(lvl, (f:GetFrameLevel() or 0) + 3) end
  end
  for _, b in ipairs({ settingsBtn, pane.allBtn or false, pane.keyBtn, resetBtn, pane.listAll, pane.savedTab, pane.previewTab or false, unpack(buildBtns) }) do
    if b then
      b:SetParent(host)
      -- (on the expanded view's layer, under other windows, or back on the panel's)
      if b.SetFrameStrata and host.GetFrameStrata then b:SetFrameStrata(host:GetFrameStrata()) end
      if b.SetFrameLevel then b:SetFrameLevel(lvl) end
    end
  end
  -- Settings and Expand/Collapse in the title bar's right end (left of the expanded view's close button); Take off
  -- all on the tab row's right
  settingsBtn:ClearAllPoints(); settingsBtn:SetPoint("TOPRIGHT", host, "TOPRIGHT", host == pane and -8 or -30, -3)
  if pane.allBtn then pane.allBtn:ClearAllPoints(); pane.allBtn:SetPoint("RIGHT", settingsBtn, "LEFT", -2, 0) end
  -- the Key: left of Expand, on the collapsed panel only (the expanded view's Key is on its own bar)
  pane.keyBtn:ClearAllPoints(); pane.keyBtn:SetPoint("RIGHT", pane.allBtn or settingsBtn, "LEFT", -6, 0)
  pane.keyBtn:SetShown(host == pane)
end
PW.CT.TopHost = function() return topHost or pane end   -- (for tests)

local BUILD_TAB_W, SAVED_TAB_W = 92, 80
local function layoutBuildButtons(n)
  local host = topHost or pane
  local w = (host.GetWidth and host:GetWidth() or 640)
  if w < 300 then w = 640 end
  -- Saved on its own at the right end, small; Take off all and List tried-on just left of it
  local st = pane.savedTab
  local y = function(b) return b.pwFlat and -34 or (b.pwTmpl and -24 or -30) end
  st:ClearAllPoints(); st:SetPoint("TOPRIGHT", host, "TOPRIGHT", -12, y(st))
  PW.W.setTabText(st, st.pwLabel or st:GetText(), SAVED_TAB_W)
  local right = SAVED_TAB_W + 8
  local pt = pane.previewTab
  -- (not while expanded: the panel at the bottom left is the preview there, user 2026-12-09)
  if pt then pt:SetShown(not (PW.UpgradeTable and PW.UpgradeTable.Showing())) end
  if pt and pt:IsShown() then
    pt:ClearAllPoints(); pt:SetPoint("TOPRIGHT", st, "TOPLEFT", -4, 0)
    PW.W.setTabText(pt, pt.pwLabel or "Preview", SAVED_TAB_W)
    right = right + SAVED_TAB_W + 4
  end
  resetBtn:ClearAllPoints(); resetBtn:SetPoint("TOPRIGHT", host, "TOPRIGHT", -12 - right, -30)
  for _, b in ipairs({ resetBtn, pane.listAll }) do
    if b and b:IsShown() then right = right + (b:GetWidth() or 0) + 4 end
  end
  -- the builds: one small size for all (user 2026-12-09), smaller only if they wouldn't fit
  local each = math.min(BUILD_TAB_W, math.floor((w - 24 - right - 8 - (n - 1) * 4) / math.max(n, 1)))
  for i = 1, n do
    local b = buildBtns[i]
    if b then
      b:ClearAllPoints()
      b:SetPoint("TOPLEFT", host, "TOPLEFT", 12 + (i - 1) * (each + 4), y(b))
      PW.W.setTabText(b, b.pwLabel or b:GetText(), each)
    end
  end
end

-- while our tab is open, a cover over each slot: clicking it shows that slot's upgrades instead of picking the item
-- up, and it can't be dragged (2026-12-04). Hidden on Blizzard's tabs, so the slots work as normal there.
local function hideCompare()
  for _, n in ipairs({ "ShoppingTooltip1", "ShoppingTooltip2", "ShoppingTooltip3" }) do
    local t = G(n)
    if t and t.IsShown and t:IsShown() then t:Hide() end
  end
end

local function buildCover(slot, slotButton)
  local c = CreateFrame("Button", nil, slotButton)
  c:SetAllPoints(slotButton)
  c:SetFrameLevel((slotButton.GetFrameLevel and slotButton:GetFrameLevel() or 1) + 3)
  c.sel = c:CreateTexture(nil, "OVERLAY"); c.sel:SetAllPoints(); c.sel:SetTexture("Interface\\Buttons\\CheckButtonHilight")
  c.sel:SetBlendMode("ADD"); c.sel:Hide()
  c.hl = c:CreateTexture(nil, "HIGHLIGHT"); c.hl:SetAllPoints(); c.hl:SetTexture("Interface\\Buttons\\ButtonHilight-Square")
  c.hl:SetBlendMode("ADD")
  -- an item being tried on shows on the slot, with a green ring
  c.prev = c:CreateTexture(nil, "ARTWORK"); c.prev:SetPoint("TOPLEFT", 1, -1); c.prev:SetPoint("BOTTOMRIGHT", -1, 1); c.prev:Hide()
  c.ring = c:CreateTexture(nil, "OVERLAY"); c.ring:SetTexture("Interface\\Buttons\\UI-ActionButton-Border"); c.ring:SetBlendMode("ADD")
  c.ring:SetPoint("CENTER"); c.ring:SetSize(68, 68); c.ring:SetVertexColor(0.2, 1, 0.2); c.ring:Hide()
  -- how big its best upgrade is: 1-3 arrows (2026-12-04: was "+N" points, which meant nothing at a glance)
  c.arrows = PW.W.arrows(c, 13); c.arrows:SetPoint("BOTTOMRIGHT", -1, 1)
  c.slot = slot
  -- no build-by-build block on the dressed slots (user 2026-12-18: Ring 1 led with the AoE build while on Dungeons,
  -- and Ring 2 was measured against Ring 1): the slot says where the item is, the panel and table do the comparing
  c.pwItem = true
  c:RegisterForClicks("AnyUp")
  c:SetScript("OnClick", function(self, button)
    if button == "RightButton" and PW.preview[self.slot] then PW:TryOn(self.slot, nil) return end
    PW.charSel = self.slot
    -- expanded: the table opens that slot too, straight from another one (user 2026-12-11: took two clicks)
    if PW.UpgradeTable then PW.UpgradeTable.SelectSlot(self.slot) end
    PW:PaintCharacterTab()
  end)
  -- the item you're wearing, without the "Equipped" comparison next to it (it would compare the item with itself);
  -- the upgrades in the panel keep their comparison
  c:SetScript("OnEnter", function(self)
    self.cmp = GameTooltip.supportsItemComparison
    GameTooltip.supportsItemComparison = false
    PW.TipOwner(self)
    local p = PW.preview[self.slot]
    local o = PW.ownedShow[self.slot]
    if p then
      pcall(GameTooltip.SetHyperlink, GameTooltip, p.d.link)
      PW.W.tipAddOurs(GameTooltip, "Trying on. Right-click to take it off.", .4, 1, .4, true)
    elseif o and o.empty then
      GameTooltip:SetText(SLOT_LABEL[self.slot] or "")
      GameTooltip:AddLine("Empty: your best weapon is a two-hander.", 1, .82, 0, true)
    elseif o then
      pcall(GameTooltip.SetHyperlink, GameTooltip, o.d.link)
      -- only where it is (user 2026-12-18: it's here because it's your best for the build, so saying so adds nothing)
      GameTooltip:AddLine(o.where == "bank" and "In your bank" or "In your bags", 1, .5, .1, true)
    else
      if not (GameTooltip.SetInventoryItem and GameTooltip:SetInventoryItem("player", self.slot)) then
        GameTooltip:SetText(SLOT_LABEL[self.slot] or "")
      else
        GameTooltip:AddLine("Equipped", .4, 1, .4, true)
      end
      GameTooltip:AddLine("Click for upgrades", .7, .7, .7, true)
    end
    GameTooltip:Show()
    hideCompare()
  end)
  c:SetScript("OnUpdate", function(self) if GameTooltip:IsOwned(self) then hideCompare() end end)
  c:SetScript("OnLeave", function(self)
    GameTooltip.supportsItemComparison = self.cmp
    GameTooltip:Hide()
  end)
  c:Hide()
  covers[slot] = c
end

-- In the expanded view the slots round the model step aside (user 2026-12-09: they repeat the table's Your best
-- column and don't pick slots there): they fade out in a quarter of a second, sliding a little outwards, and stop
-- taking the mouse; collapsing (or leaving the tab) fades them back. Only alpha and the mouse change, and the slide
-- is drawn by an animation (it doesn't move the buttons), so it's safe in combat; the slide is left out in combat.
local FADE_TIME, FADE_SLIDE = 0.25, 14
local EXTRA_SLOTS = { "CharacterShirtSlot", "CharacterTabardSlot", "CharacterAmmoSlot" }
local SLIDE_DIR = { [1] = -1, [2] = -1, [3] = -1, [15] = -1, [5] = -1, [9] = -1, CharacterShirtSlot = -1, CharacterTabardSlot = -1,
  [10] = 1, [6] = 1, [7] = 1, [8] = 1, [11] = 1, [12] = 1, [13] = 1, [14] = 1 }   -- (the rest, the weapons: down)
local fader, slotsFaded
-- what fades: each slot button, our cover on it, and anything else drawn on the slot (user 2026-12-09 screenshot: the
-- slots' frames and our arrows stayed; Forever draws its own slot frame beside the button): a frame or texture of the
-- slot's parent or grandparent whose middle is on the slot's and that is about its size
local function onSlotRaw(r, cx, cy, w)
  local x, y = r:GetCenter()
  local rw = r:GetWidth()
  if not (x and y and rw and rw > 0) then return false end
  return math.abs(x - cx) <= 6 and math.abs(y - cy) <= 6 and rw <= w * 2 and rw >= w * 0.6
end
local function onSlot(r, cx, cy, w)
  if not (r and r.GetCenter and r.GetWidth) then return false end
  -- (pcall: some of the game's frames give "secret" numbers that can't be compared; 2026-12-11 saved error)
  local ok, hit = pcall(onSlotRaw, r, cx, cy, w)
  return ok and hit or false
end
-- everything drawn in the Character window, frames and textures (not inside the slot buttons, ours or the model):
-- where Forever's own slot frames are found (user 2026-12-09: not beside the buttons, so the whole window is looked at)
local function drawnInWindow(skip)
  local out = {}
  local function walk(f, depth)
    if depth > 8 or skip[f] then return end
    for _, r in ipairs(f.GetRegions and { f:GetRegions() } or {}) do out[#out + 1] = r end
    for _, c in ipairs(f.GetChildren and { f:GetChildren() } or {}) do
      if not skip[c] then out[#out + 1] = c; walk(c, depth + 1) end
    end
  end
  local cf = G("CharacterFrame")
  if cf then walk(cf, 1) end
  return out
end
local function fadeButtons()
  local out, seen = {}, {}
  -- key: the slot it's on (which way it slides); mouse: whether it takes the mouse; slide: drawn moving (not the
  -- cover, which moves with its button)
  local function add(b, key, mouse, slide)
    if b and not seen[b] then seen[b] = true; out[#out + 1] = { b = b, key = key, mouse = mouse, slide = slide } end
  end
  local slots, skip = {}, { [pane or false] = true, [G("CharacterModelFrame") or false] = true, [G("CharacterModelScene") or false] = true }
  if PW.UpgradeTable and PW.UpgradeTable.Frame() then skip[PW.UpgradeTable.Frame()] = true end
  for _, sl in ipairs(SLOTS) do local b = G(sl[2]); if b then slots[#slots + 1] = { b = b, key = sl[1] } end end
  for _, n in ipairs(EXTRA_SLOTS) do local b = G(n); if b then slots[#slots + 1] = { b = b, key = n } end end
  for _, e in ipairs(slots) do
    skip[e.b] = true
    add(e.b, e.key, true, true)
    if covers[e.key] then add(covers[e.key], e.key, true, false) end
  end
  local drawn = drawnInWindow(skip)
  for _, e in ipairs(slots) do
    local b = e.b
    if b.GetCenter then
      local cx, cy = b:GetCenter()   -- (not "b.GetCenter and b:GetCenter()": that keeps only the first value)
      local w = b.GetWidth and b:GetWidth()
      if cx and cy and w and w > 0 then
        for _, r in ipairs(drawn) do if onSlot(r, cx, cy, w) then add(r, e.key, false, true) end end
      end
    end
  end
  return out
end
-- /pw slotframes (user 2026-12-09: Forever's slot frames still showed): everything anywhere in the UI drawn on the
-- Head slot, with its name, parents, size and layer, and whether the fade finds it
function PW.SlotFramesReport()
  local head = G("CharacterHeadSlot")
  if not (head and head.GetCenter) then return "no Head slot" end
  local cx, cy = head:GetCenter()
  local w = head:GetWidth() or 0
  if not (cx and cy) then return "the Head slot has no position (open the Character window first)" end
  local fading = {}
  for _, e in ipairs(fadeButtons()) do fading[e.b] = true end
  local function nameOf(f)
    local n = f.GetName and f:GetName()
    if n then return n end
    local p = f.GetParent and f:GetParent()
    return "(" .. (f.GetObjectType and f:GetObjectType() or "?") .. " of " .. (p and (p.GetName and p:GetName() or "?") or "-") .. ")"
  end
  local function chain(f)
    local t, p = {}, f.GetParent and f:GetParent()
    while p and #t < 8 do t[#t + 1] = (p.GetName and p:GetName()) or "?"; p = p.GetParent and p:GetParent() end
    return table.concat(t, " < ")
  end
  -- (every touch guarded: the walk meets frames the game locks from addons, which throw)
  local on, n, locked = {}, 0, 0
  local function entry(r)
    local x, y = r:GetCenter()
    local rw = r:GetWidth() or 0
    if not (x and y and math.abs(x - cx) <= 10 and math.abs(y - cy) <= 10 and rw <= w * 3 and #on < 60) then return end
    local tex = r.GetTexture and r:GetTexture()
    on[#on + 1] = { name = nameOf(r), parents = chain(r), w = rw, h = r:GetHeight() or 0,
      kind = r.GetObjectType and r:GetObjectType(), layer = r.GetDrawLayer and r:GetDrawLayer() or nil,
      tex = tex and tostring(tex) or nil, alpha = r.GetAlpha and r:GetAlpha(), shown = r.IsVisible and r:IsVisible(),
      fades = fading[r] == true }
  end
  local function look(f, depth)
    if depth > 12 or n > 20000 then return end
    n = n + 1
    local ok, regs, kids = pcall(function() return { f:GetRegions() }, { f:GetChildren() } end)
    if not ok then locked = locked + 1 return end
    for _, r in ipairs(regs) do if not pcall(entry, r) then locked = locked + 1 end end
    for _, c in ipairs(kids) do if not pcall(entry, c) then locked = locked + 1 end end
    for _, c in ipairs(kids) do look(c, depth + 1) end
  end
  look(UIParent, 1)
  local nf = 0
  for _ in pairs(fading) do nf = nf + 1 end
  return { at = time(), on = on, fading = nf, head = { x = cx, y = cy, w = w }, looked = n, locked = locked }
end
-- set an opacity ourselves (the hold below lets our own changes through)
local function setA(b, a) b.pwOwnSet = true; b:SetAlpha(a); b.pwOwnSet = nil end
-- hold a faded frame at its target: the game or Forever sets slots back to full opacity when they update (user
-- 2026-12-09 /pw slotframes: the Head slot at 1 while expanded, a button inside it still 0), which brought them back
local function hold(b)
  if b.pwHooked or not hooksecurefunc then return end
  b.pwHooked = true
  pcall(hooksecurefunc, b, "SetAlpha", function(self, a)
    if self.pwOwnSet or self.pwHoldA == nil or a == self.pwHoldA then return end
    setA(self, self.pwHoldA)
  end)
end
-- one slot's slide: out (sliding away and fading) or back in (from where it went, to its own opacity), in dur seconds
local function slide(b, key, out, dur, toA)
  local g = b.pwSlide
  if not g then
    g = b:CreateAnimationGroup()
    b.pwSlide = g
    g.jump = g:CreateAnimation("Translation")   -- (back in: first to where it slid to, at once)
    g.jump:SetOrder(1)
    g.move = g:CreateAnimation("Translation")
    g.move:SetOrder(2)
    if g.move.SetSmoothing then g.move:SetSmoothing("OUT") end
    g.fade = g:CreateAnimation("Alpha")
    g.fade:SetOrder(2)
    g:SetToFinalAlpha(true)
    g:SetScript("OnFinished", function()
      setA(b, g.endA)
      if slotsFaded then b.pwHoldA = 0 end
    end)
  end
  local d = SLIDE_DIR[key]
  local dx, dy = d and d * FADE_SLIDE or 0, d and 0 or -FADE_SLIDE
  local fromA = out and ((b.GetAlpha and b:GetAlpha()) or 1) or 0
  g.jump:SetDuration(0.001)
  g.jump:SetOffset(out and 0 or dx, out and 0 or dy)
  g.move:SetDuration(dur)
  g.move:SetOffset(out and dx or -dx, out and dy or -dy)
  g.fade:SetDuration(dur)
  g.fade:SetFromAlpha(fromA)
  g.fade:SetToAlpha(toA)
  g.endA = toA
  g:Stop(); g:Play()
end
local function setSlotsFaded(faded, animate)
  if slotsFaded == faded then return end
  slotsFaded = faded
  local list = fadeButtons()
  -- each back to the opacity it had (a frame Forever keeps half see-through stays so)
  for _, e in ipairs(list) do
    -- (kept from the first time: a fade begun mid-fade would otherwise take a half-faded opacity as its own)
    if faded and not e.b.pwBaseA then e.b.pwBaseA = (e.b.GetAlpha and e.b:GetAlpha()) or 1 end
    e.target = faded and 0 or (e.b.pwBaseA or 1)
    hold(e.b)
    e.b.pwHoldA = nil   -- (let go while it moves; held again at the end of a fade out)
  end
  for _, e in ipairs(list) do
    local b = e.b
    if e.mouse and b.EnableMouse then b:EnableMouse(not faded) end
    -- the slide: an animation, drawn only (out of combat, and only when animating). It carries the fade too: when an
    -- animation ends the game puts the frame back as it was when it began, opacity included (user 2026-12-09: the
    -- slots slid out, then came back), so the fade is its own Alpha animation, kept at its end. A kept opacity then
    -- stays over the frame's own until another animation's replaces it (stopping doesn't clear it: collapsing left
    -- the slots hidden for good), so coming back is an animation too: in from where it slid to, or at once
    local inCombat = InCombatLockdown and InCombatLockdown()
    if e.slide and b.CreateAnimationGroup and (b.pwSlide or (faded and animate and not inCombat)) then
      e.anim = pcall(slide, b, e.key, faded, (animate and not inCombat) and FADE_TIME or 0.001, e.target)
    end
  end
  if not animate then
    for _, e in ipairs(list) do setA(e.b, e.target); if faded and not e.anim then e.b.pwHoldA = 0 end end
    if fader then fader:SetScript("OnUpdate", nil) end
    return
  end
  -- the fade: each from where it is now to the target, eased
  local tween = {}
  for _, e in ipairs(list) do if not e.anim then tween[#tween + 1] = e end end
  list = tween
  for _, e in ipairs(list) do e.from = e.b:GetAlpha() or (1 - e.target) end
  fader = fader or CreateFrame("Frame")
  local t = 0
  fader:SetScript("OnUpdate", function(self, el)
    t = t + (el or 0)
    local k = math.min(1, t / FADE_TIME)
    k = 1 - (1 - k) * (1 - k)
    for _, e in ipairs(list) do setA(e.b, e.from + (e.target - e.from) * k) end
    if k >= 1 then
      if faded then for _, e in ipairs(list) do e.b.pwHoldA = 0 end end
      self:SetScript("OnUpdate", nil)
    end
  end)
end
PW.CT.SlotsFaded = function() return slotsFaded == true end   -- (for tests)
PW.CT.SetSlotsFaded = function(f, a) setSlotsFaded(f, a) end   -- (for tests)

-- Blizzard's own pop-out arrows (Equipment Manager's), hidden while our tab is open
local function hideBlizzardArrows()
  for _, s in ipairs(SLOTS) do
    local b = G(s[2])
    local pb = b and tbl(b.popoutButton)
    if pb and pb.Hide then pb:Hide() end
  end
  local ef = G("EquipmentFlyoutFrame")
  if ef and ef.Hide then ef:Hide() end
end

---------------------------------------------------------------------------
-- switching between Blizzard's panes and ours
---------------------------------------------------------------------------
-- leaving our pane: if the game didn't give any of its buttons the selected look back (we took it off them), give it
-- to the one whose pane is showing
local GAME_PANES = { "CharacterStatsPane", "PaperDollTitlesPane", "PaperDollEquipmentManagerPane" }
local function restoreGameLook()
  if active then return end
  for i = 1, 6 do
    local t = G("PaperDollSidebarTab" .. i)
    local ov = t and t ~= tab and selOverlay(t)
    if ov and ov:IsShown() then return end
  end
  for i, n in ipairs(GAME_PANES) do
    local p, t = G(n), G("PaperDollSidebarTab" .. i)
    if p and t and p:IsShown() then setTabLook(t, true) return end
  end
end
-- the Character page (not Reputation, Skills, PvP...) is the one showing
local function onPage()
  local pd = G("PaperDollFrame")
  return not pd or (pd.IsVisible and pd:IsVisible()) and true or false
end
-- off the Character page with Upgrades open: our panel (and the expanded view on it) and the slot covers step away;
-- Upgrades stays picked, so they come back with the page
local function awayFromPage()
  if pane then pane:Hide() end
  for _, c in pairs(covers) do c:Hide() end
end
local switching = false
local placeTab, enforceLooks   -- defined below; setActive re-places the buttons once the stats are laid out
local function setActive(on)
  -- (user 2026-12-18: the game's sidebar (Character stats, Titles, Equipment Manager) is left as it is and stays usable
  -- while Upgrades is open, to switch gear sets without closing Pathway; it used to be put back on the stats view and
  -- any of its buttons closed Upgrades)
  active = on
  syncSide()
  if tab and tab.sel then tab.sel:SetShown(on and not tab.blizz) end
  if tab and tab.blizz then setTabLook(tab, on) end
  if not pane then return end
  if on then
    hideBlizzardArrows()
    placePane()
    pane:Show()
    for _, c in pairs(covers) do c:Show() end
    if not pane.ticking then
      pane.ticking, pane.since = true, 0
      -- its cost is kept for /pw mem (2026-12-04: measuring the tab's idle cost)
      local clock = debugprofilestop or function() return GetTime() * 1000 end
      pane:SetScript("OnUpdate", function(self, el)
        local t0 = clock()
        enforceLooks()
        if next(modeUnlit) or #modeTabs > 0 then syncSide() end   -- (the game re-lighting its Character tab: off again)
        self.since = self.since + (el or 0)
        if self.since >= 0.5 then
          self.since = 0
          if next(PW.preview) then
            local t1 = clock()
            decorateStats()
            PW.tabStatsMs, PW.tabStatsRuns = (PW.tabStatsMs or 0) + (clock() - t1), (PW.tabStatsRuns or 0) + 1
          end
        end
        PW.tabMs, PW.tabFrames = (PW.tabMs or 0) + (clock() - t0), (PW.tabFrames or 0) + 1
        local worst = clock() - t0
        if worst > (PW.tabWorstMs or 0) then PW.tabWorstMs = worst end
      end)
    end
    PW:Recompute()
    PW:PaintCharacterTab()
    C_Timer.After(0, function() hideBlizzardArrows(); refreshDelta(); decorateStats(); placeTab(); enforceLooks() end)
  else
    pane:Hide()
    setSlotsFaded(false, false)   -- (Blizzard's tabs get their slots back at once)
    C_Timer.After(0, restoreGameLook)
    for _, c in pairs(covers) do c:Hide() end
    clearPreviews()
    PW.SetOwnedShow(nil)
  end
end
PW.CharacterTabActive = function() return active and pane ~= nil and pane:IsVisible() end

-- Our button goes on the far LEFT of the game's sidebar buttons (the user's wish, 2026-12-04): the game's own buttons
-- are left exactly where it puts them, so switching between Character, Equipment Manager and Upgrades never moves
-- anything (moving the game's buttons made the row jump whenever the game laid them out again).
local function firstSidebarTab()
  for i = 1, 6 do
    local t = G("PaperDollSidebarTab" .. i)
    if t and t ~= tab and (not t.IsShown or t:IsShown()) then return t end
  end
end

-- our button is made like the game's: its size, the icon as big as theirs (Character's portrait is 35x32 inside the
-- 42x41 frame; ours filled the whole button and spilled over the frame, 2026-12-04, as the template's Icon is sized
-- for retail's smaller button), and its own copy of their selected overlay (the yellow border)
local function matchGameTab()
  if not (tab and tab.blizz) then return end
  local ref = G("PaperDollSidebarTab1") or firstSidebarTab()
  if not ref then return end
  local w, h = ref:GetWidth(), ref:GetHeight()
  if w and w > 0 and h and h > 0 then tab:SetSize(w, h) end
  local ri = tbl(ref.Icon)
  local iw, ih = ri and ri:GetWidth() or 0, ri and ri:GetHeight() or 0
  if not (iw > 0 and ih > 0) then iw, ih = 35, 32 end
  local side = math.min(iw, ih)   -- a square icon, so it isn't stretched
  tab.Icon:ClearAllPoints(); tab.Icon:SetPoint("CENTER", tab, "CENTER", 0, 0); tab.Icon:SetSize(side, side)
  local ov = selOverlay(ref)
  if ov and not tab.selTex then
    local t = tab:CreateTexture(nil, "OVERLAY")
    local atlas = ov.GetAtlas and ov:GetAtlas()
    if atlas then t:SetAtlas(atlas) else t:SetTexture(ov:GetTexture()); t:SetTexCoord(ov:GetTexCoord()) end
    if ov.GetBlendMode then t:SetBlendMode(ov:GetBlendMode()) end
    if ov.GetVertexColor then t:SetVertexColor(ov:GetVertexColor()) end
    t:SetAllPoints(tab); t:Hide()
    tab.selTex = t
    setTabLook(tab, active)
  end
end

-- Forever's Character window has its own column of big tabs down its right edge (Character, Reputation, Skills, PvP,
-- Currency, ...; user's screenshot 2026-12-05): ours goes under the lowest one, at its size, as ForeverCore puts
-- Pathway's under the Professions window's column. Found by where they sit: shown buttons whose left edge is at the
-- window's right edge.
local function isOurs(k)
  local o = k
  for _ = 1, 6 do
    if not o then return false end
    if o == sideTab then return true end
    o = o.GetParent and o:GetParent() or nil
  end
  return false
end
-- every shown frame near the window's right edge: (all = true) anything within 150 of it, for /pw frames; otherwise
-- the column's tabs: left edge within 20 of the edge, tab-sized. Any frame type and parent: Forever's tabs aren't
-- Buttons on CharacterFrame (0.28.1 found none that way).
-- a name plate over someone in the world (they move with the camera: one near the window's edge was taken for a tab
-- and ours followed it off the window; user 2026-12-11)
local function inPlate(k)
  local o = k
  for _ = 1, 8 do
    if not o then return false end
    local n = o.GetName and o:GetName()
    if type(n) == "string" and n:find("^NamePlate") then return true end
    if rawget(o, "namePlateUnitToken") or rawget(o, "UnitFrame") then return true end
    o = o.GetParent and o:GetParent() or nil
  end
  return false
end
local function nearEdge(k, right, top, all)
  if not (k.IsVisible and k:IsVisible()) or isOurs(k) then return false end
  if not all and inPlate(k) then return false end
  local l, t = k:GetLeft(), k:GetTop()
  if not (l and t) then return false end
  local w, h = k:GetWidth() or 0, k:GetHeight() or 0
  if all then return l >= right - 40 and l <= right + 150 and t <= top + 20 and t >= top - 700 and w < 300 end
  return math.abs(l - right) <= 20 and w >= 30 and w <= 120 and h >= 30 and h <= 140 and t <= top + 10 and t >= top - 700
end
local function sideColumn(all)
  local right, top = CharacterFrame.GetRight and CharacterFrame:GetRight(), CharacterFrame.GetTop and CharacterFrame:GetTop()
  if not (right and top) or type(EnumerateFrames) ~= "function" then return {} end
  local found = {}
  -- timed for /pw mem (2026-12-05 perf pass: its cost is the game's calls on every frame, which tests can't measure)
  local clock = debugprofilestop or function() return GetTime() * 1000 end
  local t0 = clock()
  local k = EnumerateFrames()
  local guard = 0
  while k and guard < 200000 do
    guard = guard + 1
    -- (one function for every frame, the frame passed in: no closure made per frame)
    local ok, hit = pcall(nearEdge, k, right, top, all)
    if ok and hit then found[#found + 1] = k end
    k = EnumerateFrames(k)
  end
  local ms = clock() - t0
  PW.edgeRuns, PW.edgeMs, PW.edgeFrames = (PW.edgeRuns or 0) + 1, (PW.edgeMs or 0) + ms, guard
  if ms > (PW.edgeWorstMs or 0) then PW.edgeWorstMs = ms end
  table.sort(found, function(a, b) return a:GetTop() > b:GetTop() end)
  if all then return found end
  -- the column only: the first tab near the window's top, then each one that starts just under the one before (a
  -- tab and the frame inside it overlap); anything further down isn't one of the window's tabs
  local col, bottom = {}, nil
  for _, k in ipairs(found) do
    local t, b = k:GetTop(), k:GetBottom()
    if not bottom then
      if t >= top - 160 then col[1] = k; bottom = b end
    elseif t >= bottom - 30 then
      col[#col + 1] = k
      if b < bottom then bottom = b end
    else
      break
    end
  end
  return col
end
-- while the expanded view is behind another window (UpgradeTable's LOW layer), the window's side column (Forever's
-- Reputation, Skills, PvP... tabs, and ours) would draw over it (user 2026-12-11): they go to the same layer under it,
-- and back as they were once it's in front or closed. Not in combat for a protected one.
local sideWas = {}
function PW.CT.SideBehind(on)
  if on then
    if next(sideWas) then return end   -- (already under it: no new search through every frame on each click)
    local list = {}
    pcall(function() list = sideColumn() end)
    if sideTab then list[#list + 1] = sideTab end
    local tf = PW.UpgradeTable and PW.UpgradeTable.Frame()
    local lvl = tf and tf.GetFrameLevel and math.max(1, (tf:GetFrameLevel() or 2) - 1) or 1
    for _, k in ipairs(list) do
      local locked = InCombatLockdown and InCombatLockdown() and k.IsProtected and k:IsProtected()
      if not locked and not sideWas[k] and k.GetFrameStrata then
        sideWas[k] = { k:GetFrameStrata(), k:GetFrameLevel() }
        pcall(k.SetFrameStrata, k, "LOW"); pcall(k.SetFrameLevel, k, lvl)
      end
    end
  else
    for k, was in pairs(sideWas) do
      local locked = InCombatLockdown and InCombatLockdown() and k.IsProtected and k:IsProtected()
      if not locked then
        pcall(k.SetFrameStrata, k, was[1]); pcall(k.SetFrameLevel, k, was[2])
        sideWas[k] = nil
      end
    end
  end
end
local function placeSide()
  if not sideTab then return end
  -- found once, then kept while it's still shown at the edge (looking through every frame costs a few ms)
  local c = PW.sideCached
  local okC = c and c.IsVisible and c:IsVisible() and c:GetLeft() and CharacterFrame:GetRight()
    and math.abs(c:GetLeft() - CharacterFrame:GetRight()) <= 20 and c:GetTop() == PW.sideCachedTop
  local col = okC and { c } or sideColumn()
  -- the lowest one (a tab and the frame inside it can both match: the lowest bottom wins)
  local last
  for _, k in ipairs(col) do if not last or k:GetBottom() < last:GetBottom() then last = k end end
  sideTab:ClearAllPoints()
  PW.sideCached = last
  PW.sideCachedTop = last and last:GetTop() or nil   -- (moved since: looked for again)
  -- what it sits under, for Claude on the PC if it's ever seen off the window again (saved at the next /reload)
  if last and PathwayDB then
    local n = last.GetName and last:GetName()
    local p = last.GetParent and last:GetParent()
    PathwayDB.sideAnchor = { at = time(), name = n, parent = p and p.GetName and p:GetName() or nil,
      left = last:GetLeft(), top = last:GetTop(), w = last:GetWidth(), h = last:GetHeight(), count = #col,
      frameRight = CharacterFrame:GetRight(), frameTop = CharacterFrame:GetTop() }
  end
  if last then
    sideTab:SetPoint("TOPLEFT", last, "BOTTOMLEFT", 0, -2)
    local w, h = last:GetWidth(), last:GetHeight()
    if not sideTab.blizz and w and h and w > 0 and h > 0 then
      sideTab:SetSize(w, h); sideTab.Icon:SetSize(math.floor(math.min(w, h) * 0.62), math.floor(math.min(w, h) * 0.62))
    end
    if sideTab.SetFrameLevel and last.GetFrameLevel then sideTab:SetFrameLevel(last:GetFrameLevel() + 1) end
  else
    sideTab:SetPoint("TOPLEFT", CharacterFrame, "TOPRIGHT", 0, -40)
  end
  PW.sideColumnCount = #col
end

placeTab = function()
  pcall(placeSide)
  if not tab then return end
  local first = firstSidebarTab()
  pcall(matchGameTab)
  tab:ClearAllPoints()
  if first then tab:SetPoint("RIGHT", first, "LEFT", 0, 0)
  else tab:SetPoint("TOPRIGHT", CharacterFrame, "TOPRIGHT", -40, -30) end
  -- hidden: the Pathway side tab on the window's right edge is the one way in (user 2026-12-05: "remove the anvil
  -- from the top tab bar"). It's still made, unseen, so the game's own buttons lose their selected look while ours is
  -- open, as before
  tab:Hide()
end

-- the hidden button's selected look while our pane shows. The game's sidebar buttons keep theirs (user 2026-12-18:
-- they stay in use beside Upgrades, so the one whose pane shows stays lit)
enforceLooks = function()
  if not (active and tab and tab.blizz) then return end
  setTabLook(tab, true)
end

local function ensure()
  if built or not G("CharacterFrame") then return built end
  built = true
  buildPane()
  for _, s in ipairs(SLOTS) do
    local b = G(s[2])
    if b then buildCover(s[1], b) end
  end
  -- the sidebar button, left of the game's own
  local parent = G("PaperDollSidebarTabs") or G("PaperDollFrame") or CharacterFrame
  local last = firstSidebarTab()
  -- Blizzard's own tab template, so it matches the other three (frame, dark overlay, yellow border when selected)
  local tmpl
  tab, tmpl = tryCreate("Button", "PathwaySidebarTab", parent, { "PaperDollSidebarTabTemplate" })
  tab.blizz = tmpl ~= nil and tbl(tab.Icon) ~= nil
  if last and last.GetWidth then tab:SetSize(last:GetWidth(), last:GetHeight()) else tab:SetSize(42, 41) end
  placeTab()
  if tab.blizz then
    tab.Icon:SetTexture(UPGRADES_ICON); tab.Icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    setTabLook(tab, false)
  else
    tab.bg = tab:CreateTexture(nil, "BACKGROUND"); tab.bg:SetAllPoints(); tab.bg:SetColorTexture(0, 0, 0, 0.6)
    tab.icon = tab:CreateTexture(nil, "ARTWORK"); tab.icon:SetPoint("TOPLEFT", 3, -3); tab.icon:SetPoint("BOTTOMRIGHT", -3, 3)
    tab.icon:SetTexture(UPGRADES_ICON); tab.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    tab.sel = tab:CreateTexture(nil, "OVERLAY"); tab.sel:SetAllPoints(); tab.sel:SetColorTexture(1, .82, 0, .25); tab.sel:Hide()
    tab.hl = tab:CreateTexture(nil, "HIGHLIGHT"); tab.hl:SetAllPoints(); tab.hl:SetColorTexture(1, 1, 1, .15)
  end
  tab:SetScript("OnShow", nil)   -- the template's own handlers expect one of Blizzard's panes
  local function openUpgrades()
    -- from Reputation or Skills: back to the Character page first (ToggleCharacter on the page showing would close it)
    local pd = G("PaperDollFrame")
    if pd and not pd:IsVisible() and type(ToggleCharacter) == "function" then pcall(ToggleCharacter, "PaperDollFrame") end
    hookModeTabs()   -- (the window's tabs may be made after ours)
    local ok, err = pcall(setActive, true)
    if not ok then
      PW:Print("the Upgrades tab hit an error (kept in Pathway's saved data): " .. tostring(err))
      PathwayDB.tabError = { at = time(), err = tostring(err) }
    end
    syncSide()
    C_Timer.After(0.2, function() pcall(PW.DescribeTabs, PW) end)
  end
  tab:SetScript("OnClick", openUpgrades)
  -- the side tab opens Upgrades, and closes it again when it's open (the game's sidebar buttons no longer do)
  local function toggleUpgrades()
    if active and pane and pane:IsVisible() then setActive(false); syncSide() else openUpgrades() end
  end
  -- one of the window's own tabs clicked while Upgrades is open: Upgrades closes and that tab's page shows, lit
  closeFromModeTab = function(t)
    setActive(false)
    syncSide()
    if t == modeTabs[1] and t.SetChecked then
      local pd = G("PaperDollFrame")
      if pd and pd:IsVisible() then pcall(t.SetChecked, t, true) end
    end
  end
  hookModeTabs()
  -- the Pathway side tab, as on the Professions window (ForeverCore's ProfessionTabs builds those from the client's
  -- LargeSideTabButtonTemplate, the first one under the window's top-right corner)
  local tmpl2
  sideTab, tmpl2 = tryCreate("Button", "PathwayCharacterSideTab", CharacterFrame, { "LargeSideTabButtonTemplate" })
  sideTab.blizz = tmpl2 ~= nil and tbl(sideTab.Icon) ~= nil
  placeSide()
  local TIP = "Gear upgrades for your build."
  if sideTab.blizz then
    sideTab.Icon:SetTexture(UPGRADES_ICON)
    if sideTab.SetFillToInterior then pcall(sideTab.SetFillToInterior, sideTab, true) end
    sideTab.tooltipText = TIP
  else
    sideTab:SetSize(43, 55)
    sideTab.bg = sideTab:CreateTexture(nil, "BACKGROUND"); sideTab.bg:SetAllPoints(); sideTab.bg:SetColorTexture(0, 0, 0, 0.7)
    sideTab.Icon = sideTab:CreateTexture(nil, "ARTWORK"); sideTab.Icon:SetSize(32, 32); sideTab.Icon:SetPoint("CENTER")
    sideTab.Icon:SetTexture(UPGRADES_ICON)
    sideTab.sel = sideTab:CreateTexture(nil, "OVERLAY"); sideTab.sel:SetAllPoints(); sideTab.sel:SetColorTexture(1, .82, 0, .25); sideTab.sel:Hide()
    sideTab.hl = sideTab:CreateTexture(nil, "HIGHLIGHT"); sideTab.hl:SetAllPoints(); sideTab.hl:SetColorTexture(1, 1, 1, .15)
    sideTab:SetScript("OnEnter", function(self)
      PW.TipOwner(self); GameTooltip:SetText("Pathway")
      GameTooltip:AddLine(TIP, .9, .9, .9, true); GameTooltip:Show()
    end)
    sideTab:SetScript("OnLeave", function() GameTooltip:Hide() end)
  end
  if sideTab.EnableMouse then sideTab:EnableMouse(true) end
  if sideTab.blizz and sideTab.SetCustomOnMouseUpHandler then
    sideTab:SetCustomOnMouseUpHandler(function(_, mouseButton, upInside)
      if mouseButton == "LeftButton" and upInside then toggleUpgrades() else syncSide() end
    end)
  else
    sideTab:SetScript("OnClick", toggleUpgrades)
  end
  sideTab:SetShown(PW.UpgradesOn())
  syncSide()
  -- Reputation, Skills or PvP in front: the tab isn't lit; back on the Character page it is again if Upgrades is open.
  -- Our panel and the expanded view belong to the Character page: they go with it and come back with it (user
  -- 2026-12-10: pressing H for PvP, a page of the same window, left them up, and reopening on PvP drew the game's
  -- stats over it)
  local pd = G("PaperDollFrame")
  if pd and pd.HookScript then
    pd:HookScript("OnShow", function()
      syncSide()
      if active then C_Timer.After(0, function() if active and onPage() then setActive(true) end end) end
    end)
    pd:HookScript("OnHide", function()
      syncSide()
      if active then awayFromPage() end
    end)
  end
  tab:SetScript("OnEnter", function(self)
    PW.TipOwner(self); GameTooltip:SetText("Upgrades")
    GameTooltip:AddLine("Gear upgrades for your build.", .9, .9, .9, true)
    GameTooltip:AddLine(PW.W.TIER_HELP, .6, .6, .6, true); GameTooltip:Show()
  end)
  tab:SetScript("OnLeave", function() GameTooltip:Hide() end)
  -- the game redraws its sidebar buttons (selected look on the stats one): ours stays selected while on it
  if type(PaperDollFrame_UpdateSidebarTabs) == "function" and hooksecurefunc then
    hooksecurefunc("PaperDollFrame_UpdateSidebarTabs", function()
      if not active then return end
      setTabLook(tab, true)
      for i = 1, 6 do local t = G("PaperDollSidebarTab" .. i); if t and t ~= tab then setTabLook(t, false) end end
    end)
  end
  -- a click on a game sidebar button always leaves that one selected and the others not (theirs flip on each click)
  for i = 1, 6 do
    local t = G("PaperDollSidebarTab" .. i)
    if t and t.HookScript then
      t:HookScript("OnClick", function(self)
        for j = 1, 6 do local o = G("PaperDollSidebarTab" .. j); if o then setTabLook(o, o == self) end end
      end)
    end
  end
  -- a Blizzard sidebar button shows its pane; Upgrades stays open under the window (user 2026-12-18). Back on the
  -- stats, the try-on changes are drawn on them again
  if type(PaperDollFrame_SetSidebar) == "function" and hooksecurefunc then
    hooksecurefunc("PaperDollFrame_SetSidebar", function(_, index)
      if active and not switching and index == 1 then C_Timer.After(0, function() refreshDelta(); decorateStats() end) end
    end)
  end
  -- keep our pane on top when the window reopens on it
  if CharacterFrame.HookScript then
    CharacterFrame:HookScript("OnShow", function()
      placeTab(); C_Timer.After(0, placeTab); C_Timer.After(0.5, function() PW.sideCached = nil; placeTab() end)
      -- (opened on the Character page: its OnShow above brings ours back; on another page: ours stays away, and the
      -- game isn't told to show its stats there)
      if active and not G("PaperDollFrame") then C_Timer.After(0, function() setActive(true) end)
      elseif active then C_Timer.After(0, function() if active and not onPage() then awayFromPage() end end) end
    end)
    CharacterFrame:HookScript("OnHide", function()
      for _, c in pairs(covers) do c:Hide() end
      clearPreviews()
      PW.SetOwnedShow(nil)
    end)
  end
  -- the stats pane redraws its numbers; put the changes back beside them
  if type(PaperDollFrame_UpdateStats) == "function" and hooksecurefunc then
    hooksecurefunc("PaperDollFrame_UpdateStats", function() if active then decorateStats() end end)
  end
  return built
end
-- really equipping something ends the try-on (the stats pane then shows real numbers)
PW:On("PLAYER_EQUIPMENT_CHANGED", function() if active then clearPreviews(); PW:PaintCharacterTab() end end)
PW:On("PLAYER_LOGIN", ensure)
PW:On("ADDON_LOADED", function(name) if name == "Pathway" then ensure() end end)

---------------------------------------------------------------------------
-- painting
---------------------------------------------------------------------------
-- View 2 (Debug menu): the strip, as before 0.39.57
-- a slot on the panel's strip: a small game button with the slot's name (2026-12-04: names, not icons); the
-- chosen one stays lit. Placed by the paint, as the widths follow the names.
local stripTextW = {}   -- each slot name's width on the strip, measured once at full size
local STRIP_H, STRIP_GAP, STRIP_ARROW = 22, 3, 11   -- the slot buttons' height, the gap between rows, the arrows' size
stripButton = function(i)
  if stripBtns[i] then return stripBtns[i] end
  local b = PW.W.button(pane.strip, 50, STRIP_H, "")
  if b.SetNormalFontObject then pcall(b.SetNormalFontObject, b, "GameFontNormalSmall"); pcall(b.SetHighlightFontObject, b, "GameFontHighlightSmall") end
  -- the slot's best upgrade as arrows after its name (user 2026-12-09: bigger buttons, two rows if need be)
  b.arrows = PW.W.arrows(b, STRIP_ARROW)
  b.arrows:SetPoint("RIGHT", b, "RIGHT", -5, 0)
  b:SetScript("OnClick", function(self) PW.charSel = self.slot; PW:PaintCharacterTab() end)
  -- a green border when the slot's best is a Big upgrade you can get and afford now (user 2026-12-09)
  -- (user 2026-12-11: drawn with the button's own highlight art in green, so it follows the button's rounded edge;
  -- it was a square box around it)
  b.glow = b:CreateTexture(nil, "OVERLAY")
  local hl = b.GetHighlightTexture and b:GetHighlightTexture()
  local file = hl and hl.GetTexture and hl:GetTexture()
  if type(file) ~= "string" and type(file) ~= "number" then file = nil end
  if file then
    b.glow:SetTexture(file)
    local c = { hl:GetTexCoord() }
    if #c == 8 then b.glow:SetTexCoord(c[1], c[7], c[2], c[8])
    elseif #c == 4 then b.glow:SetTexCoord(c[1], c[2], c[3], c[4]) end
  else
    b.glow:SetTexture("Interface\\Buttons\\UI-Panel-Button-Highlight")
    b.glow:SetTexCoord(0, 0.625, 0, 0.6875)
  end
  b.glow:SetAllPoints(b)
  b.glow:SetBlendMode("ADD")
  b.glow:SetVertexColor(0.2, 1, 0.2, 1)
  b.glow:Hide()
  b:SetScript("OnEnter", function(self)
    local e = self.e
    if not e then return end
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:SetText(SLOT_LABEL[e.slot] .. ": " .. e.n .. (e.n == 1 and " upgrade" or " upgrades"))
    GameTooltip:AddLine("Best: " .. e.gain .. "  " .. qualityHex(e.best.d.q) .. e.best.d.name .. "|r", 1, 1, 1, true)
    GameTooltip:AddLine("About " .. (e.best.pct or 0) .. "% better gear", .9, .9, .9, true)
    if self.glow:IsShown() then GameTooltip:AddLine("A big upgrade you can get now", .25, 1, .25, true) end
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  stripBtns[i] = b
  return b
end

-- a row on the Best page (user 2026-12-11): the slot, its top pick's icon and name, +%, price and one icon button.
-- Clicking the row (name or icon) tries it on, again takes it off, as the Saved and Preview lists do; only the slot's
-- name, gold with an arrow, opens the slot's page (user 2026-12-11). Hovering the row shows the item.
local BEST_H = 21
bestRow = function(i)
  if bestRows[i] then return bestRows[i] end
  local f = CreateFrame("Frame", nil, pane.best)
  f:SetHeight(BEST_H - 1)
  f.bg = f:CreateTexture(nil, "BACKGROUND"); f.bg:SetAllPoints(); f.bg:SetColorTexture(1, 1, 1, 0.04)
  -- the best buy today: a green edge (user 2026-12-11)
  f.edge = PW.W.border(f, 1, "OVERLAY"); f.edge:SetAllPoints(); f.edge:SetColor(0.3, 1, 0.3, 1); f.edge:Hide()
  -- the slot's name: a link to its page (gold, an arrow after it, white on hover)
  f.slotBtn = CreateFrame("Button", nil, f)
  f.slotBtn:SetPoint("TOPLEFT", 0, 0); f.slotBtn:SetPoint("BOTTOMLEFT", 0, 0); f.slotBtn:SetWidth(76)
  f.slotName = text(f.slotBtn, "GameFontNormalSmall"); f.slotName:SetPoint("LEFT", 4, 0)
  f.slotArrow = f.slotBtn:CreateTexture(nil, "ARTWORK"); f.slotArrow:SetSize(10, 10)
  f.slotArrow:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow")
  f.slotArrow:SetPoint("LEFT", f.slotName, "RIGHT", 2, 0)
  f.slotBtn.hl = f.slotBtn:CreateTexture(nil, "HIGHLIGHT"); f.slotBtn.hl:SetAllPoints(); f.slotBtn.hl:SetColorTexture(1, 0.82, 0, 0.12)
  f.slotBtn:SetScript("OnEnter", function() f.slotName:SetTextColor(1, 1, 1) end)
  f.slotBtn:SetScript("OnLeave", function() f.slotName:SetTextColor(1, 0.82, 0) end)
  f.slotBtn:SetScript("OnClick", function() if f.slot then PW.charSel = f.slot; PW:PaintCharacterTab() end end)
  f.icon = itemButton(f, 18); f.icon:SetPoint("LEFT", 74, 0)
  local function pick()
    if not f.u then return end
    local p = PW.preview[f.slot]
    PW:TryOn(f.slot, not (p and p.key == f.u.key) and f.u or nil)
    -- its tooltip says so straight away
    for _, o in ipairs({ f, f.icon }) do
      if GameTooltip:IsOwned(o) then
        if o == f then copyTip(f, f.icon) end
        itemEnter(o)
      end
    end
  end
  f.icon.onPick = pick
  f.act = CreateFrame("Button", nil, f)
  f.act:SetSize(14, 14); f.act:SetPoint("RIGHT", -4, 0)
  f.act.icon = f.act:CreateTexture(nil, "ARTWORK"); f.act.icon:SetAllPoints()
  f.act.hl = f.act:CreateTexture(nil, "HIGHLIGHT"); f.act.hl:SetAllPoints()
  f.act.hl:SetTexture("Interface\\Buttons\\ButtonHilight-Square"); f.act.hl:SetBlendMode("ADD")
  f.act:SetScript("OnClick", function() actDo(f.u); PW:PaintCharacterTab() end)
  f.act:SetScript("OnEnter", function(self) actTip(self, f.u) end)
  f.act:SetScript("OnLeave", function() GameTooltip:Hide() end)
  f.price = text(f, "GameFontHighlightSmall", "RIGHT"); f.price:SetPoint("RIGHT", f.act, "LEFT", -6, 0); f.price:SetWidth(70)
  f.pct = text(f, "GameFontNormalSmall", "RIGHT"); f.pct:SetPoint("RIGHT", f.price, "LEFT", -4, 0); f.pct:SetWidth(42)
  f.name = text(f, "GameFontHighlightSmall"); f.name:SetPoint("LEFT", f.icon, "RIGHT", 5, 0); f.name:SetPoint("RIGHT", f.pct, "LEFT", -4, 0)
  f:EnableMouse(true)
  f:SetScript("OnMouseUp", pick)
  -- the part a click tries on, lit yellow while hovered, from the icon to the end of the price, as the slot's name
  -- is (user 2026-12-11: so it's clear clicking there tries it on and off); not the star or the AH/waypoint icon
  f.hover = f:CreateTexture(nil, "BACKGROUND", nil, 1)
  f.hover:SetColorTexture(1, 0.82, 0, 0.12)
  f.hover:SetPoint("TOP", f, "TOP", 0, 0); f.hover:SetPoint("BOTTOM", f, "BOTTOM", 0, 0)
  f.hover:SetPoint("LEFT", f.icon, "LEFT", -2, 0); f.hover:SetPoint("RIGHT", f.price, "RIGHT", 2, 0)
  f.hover:Hide()
  f:SetScript("OnEnter", function(self) f.hover:Show(); copyTip(self, self.icon); itemEnter(self) end)
  f:SetScript("OnLeave", function(self) f.hover:Hide(); itemLeave(self) end)
  f.icon:HookScript("OnEnter", function() f.hover:Show() end)
  f.icon:HookScript("OnLeave", function() f.hover:Hide() end)
  -- Saved for later: a star left of the item, or on its icon's corner (Debug menu, user 2026-12-11)
  local function get() return f.u, f.slot, f.set end
  f.starLeft = PW.Saved.Star(f, f, "LEFT", 78, 0, get, { f, f.icon })
  f.starIcon = PW.Saved.Star(f, f.icon, "TOPRIGHT", 6, 6, get, { f, f.icon })
  bestRows[i] = f
  return f
end

-- the best buy today: of each slot's top pick, one you can have and afford now, the biggest +%; the cheaper on a tie
local function bestBuy(withUps)
  local top
  for _, e in ipairs(withUps) do
    if e.ok then
      local p, tp = e.best.pct or 0, top and (top.best.pct or 0)
      if not top or p > tp or (p == tp and (e.best.price or 0) < (top.best.price or 0)) then top = e end
    end
  end
  return top
end
PW.CT.BestBuy = bestBuy   -- (for tests)

-- what you're trying on, under the panel
local function tryNote(n, cost)
  return GREEN .. "Trying on " .. n .. (n == 1 and " item" or " items") .. "|r (" .. money(cost) .. "). "
    .. "Right-click a slot to take one off."
end
local function paintBest(res, set, withUps)
  local w = (pane.best.GetWidth and pane.best:GetWidth() or 0)
  if not w or w < 100 then w = 616 end
  local colW = math.floor((w - 6) / 2)
  local perCol = math.max(1, math.ceil(#withUps / 2))
  local top = bestBuy(withUps)
  local sm, spot = PW.SeeMore(), PW.StarSpot()   -- (the Debug menu's looks, read once)
  local onLeft = PW.SeeMoreSide() == "left"
  for i, e in ipairs(withUps) do
    local f = bestRow(i)
    local u = e.best
    f.u, f.slot, f.e, f.set = u, e.slot, e, set
    local col, line = math.floor((i - 1) / perCol), (i - 1) % perCol
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", pane.best, "TOPLEFT", col * (colW + 6), -line * BEST_H)
    f:SetWidth(colW)
    -- the see-more mark and the star's spot (Debug menu)
    local label = SLOT_LABEL[e.slot] or ""
    f.slotName:SetText(sm.tex and label or (onLeft and ("» " .. label) or (label .. " »")))
    f.slotArrow:SetShown(sm.tex ~= nil)
    if sm.tex then f.slotArrow:SetTexture(sm.tex); f.slotArrow:SetSize(sm.size, sm.size) end
    f.slotArrow:ClearAllPoints(); f.slotName:ClearAllPoints()
    if onLeft and sm.tex then
      f.slotArrow:SetPoint("LEFT", f.slotBtn, "LEFT", 2, 0)
      f.slotName:SetPoint("LEFT", f.slotArrow, "RIGHT", 2, 0)
    else
      f.slotName:SetPoint("LEFT", f.slotBtn, "LEFT", 4, 0)
      f.slotArrow:SetPoint("LEFT", f.slotName, "RIGHT", 2, 0)
    end
    f.starLeft.off, f.starIcon.off = spot ~= "left", spot ~= "icon"
    f.starLeft.Refresh(false); f.starIcon.Refresh(false)
    f.icon:ClearAllPoints(); f.icon:SetPoint("LEFT", spot == "left" and 98 or 80, 0)
    f.icon.link = u.d.link
    local p = PW.preview[e.slot]
    local tried = p and p.key == u.key
    f.icon.extra = tried and "Trying this on. Click to take it off." or "Click to try it on."
    if SetItemButtonTexture then pcall(SetItemButtonTexture, f.icon, u.d.icon or 134400) elseif f.icon.icon then f.icon.icon:SetTexture(u.d.icon or 134400) end
    if SetItemButtonQuality then pcall(SetItemButtonQuality, f.icon, u.d.q, u.d.link) end
    local info = PW.UpgradeInfo(u, res, set, e.row)
    f.icon.tierLines = info.lines
    PW.W.setCompare(f.icon, e.row)
    f.slotName:SetTextColor(1, 0.82, 0)
    setFit(f.name, qualityHex(u.d.q) .. u.d.name .. "|r")
    f.pct:SetText(PW.W.pctText(u, info.ok))
    setFit(f.price, u.now and info.price or (RED .. "Lvl " .. info.needLvl .. "|r"))
    local on = u.src and PW.Pins.Has(u.key) or (not u.src and PW.Shop.Has(u.key))
    PW.W.tintIcon(f.act.icon, on and PW.W.TICK or (u.src and PW.W.DIAMOND or PW.W.LIST_ICON), u.src and u.src.kind)
    f.bg:SetColorTexture(tried and 0.2 or 1, 1, tried and 0.2 or 1, tried and 0.15 or 0.04)
    f.isBest = e == top
    f.edge:SetShown(f.isBest)
    f:SetAlpha(u.now and 1 or 0.7)
    f:Show()
  end
  for i = #withUps + 1, #bestRows do bestRows[i]:Hide() end
  return top
end

local function paintTab()
  if not (pane and active and pane:IsShown()) then return end
  local res = PW.result
  -- while a new list is worked out, the last finished one stays on screen (no "Working out upgrades..." flash)
  if res and res.working and PW.lastDone and PW.lastDone.class == res.class and #(PW.lastDone.sets or {}) > 0 then
    res = PW.lastDone
  end
  local sets = res and res.sets or {}
  -- expanded, Preview isn't a tab (the panel is the preview): back to the build
  if PW.UpgradeTable and PW.UpgradeTable.Showing() and PW.panelView == "preview" then PW.panelView = nil end
  PW.setIndex = math.min(PW.setIndex or 1, math.max(1, #sets))
  local set = sets[PW.setIndex]
  for i, b in ipairs(buildBtns) do
    local s = sets[i]
    b:SetShown(s ~= nil)
    b.set = s
    -- (not while Preview or Saved is picked: the build tab goes back to a tab to click, user 2026-12-09)
    if s then paintBuildButton(b, s, i == PW.setIndex and PW.panelView == nil) end
  end
  if pane.savedTab then
    local n = PW.Saved and #PW.Saved.List() or 0
    pane.savedTab.pwLabel = n > 0 and ("Saved (" .. n .. ")") or "Saved"
    pane.savedTab:SetText(pane.savedTab.pwLabel)
    PW.W.selectTab(pane.savedTab, PW.panelView == "saved")
  end
  if pane.previewTab then
    -- how many you're trying on, as Saved counts what's saved (user 2026-12-09)
    local nTry = 0
    for _, p in pairs(PW.preview) do if p.d then nTry = nTry + 1 end end
    pane.previewTab.pwLabel = nTry > 0 and ("Preview (" .. nTry .. ")") or "Preview"
    pane.previewTab:SetText(pane.previewTab.pwLabel)
    PW.W.selectTab(pane.previewTab, PW.panelView == "preview")
  end
  layoutBuildButtons(math.max(#sets, 1))
  local scanAt = PW:PriceAge()
  local freshText, freshTip = PW.W.priceFreshness()
  pane.fresh.text:SetText(freshText); pane.fresh.tip = freshTip
  pane.fresh:SetShown(PW:CharData().spec ~= nil and scanAt ~= nil)   -- the empty states already say what's missing
  local bankText, bankTip = PW.W.bankFreshness()
  pane.bank.text:SetText(bankText); pane.bank.tip = bankTip
  pane.bank:SetShown(PW:CharData().spec ~= nil)
  -- each label as wide as its text, so the two sit side by side
  local function fit(f) local w = f.text.GetStringWidth and f.text:GetStringWidth() or 0; if w and w > 0 then f:SetWidth(w + 2) end end
  fit(pane.bank)
  if pane.fresh:IsShown() then fit(pane.fresh) else pane.fresh:SetWidth(1) end
  PathwayDB.seen = PathwayDB.seen or {}
  local message, body, withButton
  -- no spec, or no activity ticked (no build tabs): nothing to work out, so the way to settings
  if PW:CharData().spec == nil or #PW:ActiveBuilds() == 0 then
    message, body, withButton = "Set up Pathway", "Tell it your spec and what you play, and it'll find you upgrades.", true
  elseif not scanAt and not (function() local w = PW.World.Sources() return w.vendor or w.quest or w.drop end)() then
    message, body = "No Auction House prices yet", "Visit an Auction House and click Pathway Scan, or scan with Auctionator."
  elseif not set then
    message, body = "Working out upgrades...", ""
  end
  -- your talents moved outside the gear focus: the question takes both views over
  -- (expanded: only the view beside the window asks; the panel under it shows what it shows when expanded, user
  -- 2026-12-18: the same question in both was duplicative)
  local focusQ = message == nil and PW:FocusQuestion() or nil
  local expandedNow = PW.UpgradeTable ~= nil and PW.UpgradeTable.Showing()
  local tableMessage = focusQ and PW.FocusWords(focusQ).head or message
  if focusQ and not expandedNow then message = tableMessage end
  pane.focus:Paint(not expandedNow and focusQ or nil)
  empty.head:SetText(message or ""); empty.body:SetText(body or ""); empty.btn:SetShown(withButton == true)
  empty:SetShown(message ~= nil and not focusQ)
  PW.W.busy(pane, message == nil and PW.UpgradesSettling())
  title:SetShown(message == nil); now:SetShown(message == nil)
  note:SetShown(message == nil)
  -- which slots have an upgrade, and the best one for each (affordable now first): its gain on the slot itself and
  -- its row on the Best page
  local firstUp, withUps = nil, {}
  for _, sl in ipairs(SLOTS) do
    local slot = sl[1]
    local row = set and rowFor(set, slot)
    local ups = (row and row.slot == slot) and row.ups or {}
    local best
    for _, u in ipairs(ups) do if u.now and u.price <= res.money then best = u break end end
    best = best or ups[1]
    local c = covers[slot]
    if best and not message then
      local ok = best.now and best.price <= res.money
      local t = PW.W.tier(best)
      withUps[#withUps + 1] = { slot = slot, best = best, n = #ups, ok = ok, tier = t, gain = (ok and GREEN or WARN) .. t.label .. "|r",
        name = sl[2], row = row }
      if c then PW.W.setArrows(c.arrows, t.n, ok) end
      if not firstUp and ok then firstUp = slot end
    elseif c then
      PW.W.setArrows(c.arrows, 0)
    end
  end
  if not firstUp and withUps[1] then firstUp = withUps[1].slot end
  -- what's being tried on shows on its slot
  local tryCount, tryCost = 0, 0
  setOwnedShow(not message and set or nil)
  for slot, c in pairs(covers) do
    local p = PW.preview[slot]
    local o = PW.ownedShow[slot]
    if p then
      c.prev:SetTexture(p.d.icon or 134400); c.prev:SetDesaturated(false); c.prev:Show()
      c.ring:SetVertexColor(0.2, 1, 0.2); c.ring:Show()
      tryCount, tryCost = tryCount + 1, tryCost + (p.price or 0)
    elseif o then
      -- your own gear from the bags or bank, unmarked (where it is shows on hover, in orange); an emptied slot greyed out
      c.prev:SetTexture(o.empty and "Interface\\Paperdoll\\UI-PaperDoll-Slot-SecondaryHand" or (o.d.icon or 134400))
      c.prev:SetDesaturated(o.empty == true); c.prev:Show()
      -- no ring (gold means other things elsewhere) and no mark on it (user 2026-12-05)
      c.ring:Hide()
    else
      c.prev:Hide(); c.ring:Hide()
    end
  end
  -- Take off all and List tried-on: not shown where Preview is (user 2026-12-09: it has Remove all, a "-" per item and
  -- Add all per source); a build without the expanded view (no Preview) keeps them
  local hasPreview = PW.UpgradeTable ~= nil
  if resetBtn then resetBtn:SetShown(tryCount > 0 and not hasPreview) end
  if pane.listAll then pane.listAll:SetShown(tryCount > 0 and not hasPreview) end
  layoutBuildButtons(math.max(#sets, 1))   -- again, now the right-hand buttons are settled
  if PW.UpgradeTable then PW.UpgradeTable.Paint(res, set, tableMessage, focusQ) end
  -- (a build without the table ignores it; no room beside the Character window: as collapsed until there is)
  local expanded = PW.UpgradeTable ~= nil and PW.UpgradeTable.Showing()
  if pane.allBtn then
    pane.allBtn:SetText(expanded and "Collapse" or "Expand")
    pane.allBtn:SetEnabled(PW.UpgradeTable.HasRoom())
  end
  -- the build tabs and buttons: on the expanded view's top bar while it's open, else on the panel
  dockTop(expanded and PW.UpgradeTable.Frame() or pane)
  setSlotsFaded(expanded, true)
  layoutBuildButtons(math.max(#sets, 1))
  -- expanded: the table beside the window has every slot, so the panel's slot list steps aside for what you're
  -- trying on: its total, the picked item in detail, and the items by source (UpgradeTable.lua, user 2026-12-09)
  -- the panel's view: the slot list (nil), what you're trying on ("preview": always so while expanded) or Saved
  local view = not message and PW.panelView or nil
  -- (expanded: Saved shows in the table; the panel stays on Preview, user 2026-12-09)
  local savedView = view == "saved" and not expanded
  local previewView = PW.UpgradeTable ~= nil and not message and (view == "preview" or expanded)
  if PW.UpgradeTable then PW.UpgradeTable.PaintPanel(pane, res, set, previewView, not expanded) end
  pane.savedList:SetShown(savedView)
  local function clearSlotPage()
    title:SetText(""); now:SetText(""); note:SetText("")
    for _, r in ipairs(optRows) do r:Hide() end
    pane.back:Hide(); pane.best:Hide(); pane.strip:Hide()
  end
  if savedView then
    empty:Hide()
    clearSlotPage()
    for _, c in pairs(covers) do c.sel:Hide() end
    pane.savedList.Paint()
    return
  end
  if previewView then
    empty:Hide()
    clearSlotPage()
    for _, c in pairs(covers) do c.sel:Hide() end   -- no slot is "picked" here
    return
  end
  if message then
    clearSlotPage()
    return
  end
  local sel
  if PW.PanelLayout() == 2 then
    sel = PW.charSel
    pane.back:Hide(); pane.best:Hide(); pane.strip:Show()
    title:ClearAllPoints(); title:SetPoint("LEFT", pane.strip, "RIGHT", 10, 0)
    -- no slot picked yet: open on the best upgrade (2026-12-04: a "Pick a slot" prompt with an empty panel looked
    -- like nothing had loaded)
    if not sel or not SLOT_GROUP[sel] then sel = firstUp or 1 end
    PW.charShown = sel   -- (the expanded view lights it in All)
    for slot, c in pairs(covers) do c.sel:SetShown(slot == sel) end
    -- the slot strip: one icon per slot with an upgrade; the chosen one lit
    -- (each name measured once, at full size: measured while the strip was shrunk, the width came back a little
    -- different, so every redraw picked another size; user 2026-12-09: clicking a star made the names grow and shrink)
    pane.strip:SetScale(1)
    local avail = (pane:GetWidth() or 0) - 28
    local x, line, widest = 0, 0, 0
    for i, e in ipairs(withUps) do
      local b = stripButton(i)
      b.slot, b.e = e.slot, e
      local label = SLOT_LABEL[e.slot]
      b:SetText(label)
      local tw = stripTextW[label]
      if not tw then
        local fs = b.GetFontString and b:GetFontString()
        tw = fs and fs.GetStringWidth and fs:GetStringWidth() or 0
        if not tw or tw <= 0 then tw = #label * 6 else stripTextW[label] = tw end
      end
      -- the name, then the best upgrade's arrows (user 2026-12-09: bigger buttons with the arrows, a second row when
      -- they don't fit on one; 2026-12-04 the arrows had made a one-row strip shrink and its text too small)
      local n = e.tier and e.tier.n or 0
      PW.W.setArrows(b.arrows, n, e.ok)
      b.arrows:SetShown(n > 0)
      local aw = n > 0 and (n * (STRIP_ARROW - 2) + 2 + 4) or 0
      if b.GetFontString then
        local fs = b:GetFontString()
        if fs and fs.ClearAllPoints then fs:ClearAllPoints(); fs:SetPoint("LEFT", b, "LEFT", 7, 0) end
      end
      local w = math.floor(tw + 14 + aw)
      b:SetSize(w, STRIP_H)
      if x > 0 and avail > 0 and x + w > avail and line == 0 then x, line = 0, 1 end   -- (two rows at most)
      b:ClearAllPoints(); b:SetPoint("TOPLEFT", pane.strip, "TOPLEFT", x, -line * (STRIP_H + STRIP_GAP))
      x = x + w + 3
      widest = math.max(widest, x - 3)
      if e.slot == sel then b:LockHighlight() else b:UnlockHighlight() end
      b.selected = e.slot == sel
      b.glow:SetShown(e.ok and e.tier and e.tier.n == 3 or false)
      b:Show()
    end
    for i = #withUps + 1, #stripBtns do stripBtns[i]:Hide() end
    local lines = (#withUps > 0) and (line + 1) or 1
    pane.strip:SetSize(math.max(1, widest), lines * STRIP_H + (lines - 1) * STRIP_GAP)
    -- still too many for two rows (2026-12-04: "Ranged" ran past the panel's edge): the strip shrinks to fit
    local sc = (avail > 0 and widest > avail) and (avail / widest) or 1
    pane.strip:SetScale(sc)
    pane.strip:ClearAllPoints()
    pane.strip:SetPoint("TOPLEFT", pane, "TOPLEFT", 14 / sc, -58 / sc)
    pane.stripScale = sc
    pane.stripLines = lines
    -- the options move down for a second row
    local down = math.floor((lines - 1) * (STRIP_H + STRIP_GAP) * sc + 0.5)
    if pane.optDown ~= down then
      pane.optDown = down
      for _, r in ipairs(optRows) do r.place(down) end
    end
  else
    -- no slot picked: the Best page (user 2026-12-11), each slot's top pick with the best buy today marked; a slot
    -- opens from its row there or from its slot on the Character window
    sel = PW.charSel
    if sel and not SLOT_GROUP[sel] then sel = nil end
    pane.strip:Hide()
    title:ClearAllPoints(); title:SetPoint("LEFT", pane.back, "RIGHT", 10, 0)
    if pane.optDown ~= 0 then
      pane.optDown = 0
      for _, r in ipairs(optRows) do r.place(0) end
    end
    PW.charShown = sel   -- (the expanded view lights it in All)
    for slot, c in pairs(covers) do c.sel:SetShown(slot == sel) end
    pane.back:SetShown(sel ~= nil)
    pane.best:SetShown(sel == nil)
    if not sel then
      title:SetText(""); now:SetText("")
      for _, r in ipairs(optRows) do r:Hide() end
      local top = paintBest(res, set, withUps)
      if tryCount > 0 then
        note:SetText(tryNote(tryCount, tryCost))
      elseif #withUps == 0 then
        note:SetText("Nothing better for any slot right now.")
      elseif top then
        note:SetText(GREEN .. "Best buy today:|r " .. qualityHex(top.best.d.q) .. top.best.d.name .. "|r ("
          .. PW.W.pctText(top.best, true) .. "). Click a row for more.")
      else
        note:SetText("Nothing you can get and afford right now. Click a row for more.")
      end
      -- ForeverDB's credit, always, once for the panel (its terms; user 2026-12-18: not on every tooltip)
      note:SetText(note:GetText() .. "\n" .. GREY .. PW.W.FDB_CREDIT .. "|r")
      return
    end
  end
  local row = rowFor(set, sel)
  -- (View 2: the strip lights the slot, so no name unless the strip is empty)
  title:SetText((PW.PanelLayout() == 2 and #withUps > 0) and "" or (SLOT_LABEL[sel] or ""))
  now:SetText("")   -- what you wear there: shown when hovering an option (2026-12-04: the line ran off the panel)
  local ups = row and row.ups or {}
  local fdbShown = false   -- a ForeverDB vendor or boss drop on show: its credit goes under the list (its terms; user 2026-12-05)
  for i, r in ipairs(optRows) do
    local u = ups[i]
    r.u, r.slot, r.set = u, sel, set
    r.star.Refresh(false)
    if u then
      r.icon.link = u.d.link
      local p = PW.preview[sel]
      local tried = p and p.key == u.key
      r.icon.extra = tried and "Trying this on. Click to take it off." or "Click to try it on."
      -- (a drop: the dungeon's entrance, or the mob out in the world)
      actPaint(r.list, u)
      if tried then r.bg:SetColorTexture(0.2, 1, 0.2, 0.15) else r.bg:SetColorTexture(1, 1, 1, 0.04) end
      if SetItemButtonTexture then pcall(SetItemButtonTexture, r.icon, u.d.icon or 134400) else r.icon.icon:SetTexture(u.d.icon or 134400) end
      if SetItemButtonQuality then pcall(SetItemButtonQuality, r.icon, u.d.q, u.d.link) end
      setFit(r.name, qualityHex(u.d.q) .. u.d.name .. "|r")
      -- the row: the price only, red when it's over your budget. A quest, a drop or an unpriced vendor shows none: the
      -- button already says which (user 2026-12-07: "Quest reward" repeated it). Where, the drop chance, the quest's
      -- level and chain, and the level to wear it: in the tooltip
      local info = PW.UpgradeInfo(u, res, set, row)
      if u.src and u.src.fdb then fdbShown = true end
      local needLvl, ok, t = info.needLvl, info.ok, info.tier
      setFit(r.price, info.price)
      PW.W.setArrows(r.arrows, t.n, ok)
      r.gain:SetText(PW.W.pctText(u, ok))   -- (user 2026-12-09: the number, was Small / Good / Big)
      r.icon.tierLines = info.lines
      PW.W.setCompare(r.icon, row)
      if u.now then
        r.rank:SetText(i); r.lvl:SetText(""); r:SetAlpha(1)
      else
        r.rank:SetText(""); r.lvl:SetText(RED .. "Lvl " .. needLvl .. "|r"); r:SetAlpha(0.7)
      end
      r:Show()
    else
      r:Hide()
    end
  end
  if tryCount > 0 then
    -- how many and what they cost; no stat list (user 2026-12-07: the stats pane and tooltips show it enough)
    note:SetText(tryNote(tryCount, tryCost) .. "\n" .. GREY .. PW.W.FDB_CREDIT .. "|r")
  else
    local w = PW.World.Sources()
    local where = (w.vendor and w.quest and "on the Auction House, from vendors or quests") or (w.vendor and "on the Auction House or from vendors")
      or (w.quest and "on the Auction House or from quests") or "on the Auction House"
    note:SetText((#ups == 0 and ("Nothing better for this slot " .. where .. " right now.\n") or "") .. GREY .. PW.W.FDB_CREDIT .. "|r")
  end
end
-- an error while drawing the panel is kept (PathwayDB.paintError, read on the PC after a /reload) and said once in chat
-- (user 2026-12-11: View 1 showed nothing in game, with no error to go on)
function PW:PaintCharacterTab()
  local ok, err = xpcall(paintTab, function(e) return tostring(e) .. "\n" .. (debugstack and debugstack(2, 12, 0) or "") end)
  if not ok then
    if rawget(_G, "STUB") then error(err, 0) end   -- (the tests: fail loudly)
    PathwayDB.paintError = { at = time(), err = err }
    if not PW.paintErrorSaid then
      PW.paintErrorSaid = true
      PW:Print("the Upgrades panel hit an error (kept in Pathway's saved data after a /reload): " .. tostring(err):match("^[^\n]*"))
    end
  end
end
PW:OnChange(function() if active then PW:PaintCharacterTab() end end)

-- Upgrades turned on or off (Pathway settings): the side tab shown or hidden, the panel and expanded view closed
PW:OnHalves(function()
  if not built then return end
  local on = PW.UpgradesOn()
  if sideTab then sideTab:SetShown(on) end
  if not on and active then
    setActive(false)
    local tf = PW.UpgradeTable and PW.UpgradeTable.Frame()
    if tf and tf.Hide then tf:Hide() end
  end
  if on then PW.stale = true; PW:Recompute() end
end)

-- /pw: the Character window, on the Upgrades tab
function PW:OpenCharacterTab()
  if not PW.UpgradesOn() then
    PW:Print("Upgrades are turned off. Turn them on in Pathway's settings (/pw settings).")
    if PW.Options then PW.Options.Open("main") end
    return
  end
  if not ensure() then PW:Toggle(1) return end
  if not CharacterFrame:IsShown() then
    if type(ToggleCharacter) == "function" then pcall(ToggleCharacter, "PaperDollFrame") else CharacterFrame:Show() end
  end
  local ok, err = pcall(setActive, true)
  if not ok then
    PW:Print("the Upgrades tab hit an error (kept in Pathway's saved data): " .. tostring(err))
    PathwayDB.tabError = { at = time(), err = tostring(err) }
  end
end

-- /pw frames: what was found on this client, if the button or arrows land in the wrong place. Also lists every
-- icon-sized button on the Character window (name, size, position), to find the sidebar buttons Forever uses.
local function describeButtons(root, depth, out)
  if not root or depth > 4 or not root.GetChildren then return end
  local ok, kids = pcall(function() return { root:GetChildren() } end)
  for _, k in ipairs(ok and kids or {}) do
    local w, h = (k.GetWidth and k:GetWidth() or 0), (k.GetHeight and k:GetHeight() or 0)
    if k.IsObjectType and k:IsObjectType("Button") and w >= 24 and w <= 48 and h >= 24 and h <= 48 and k:IsShown() then
      local name = k.GetName and k:GetName() or nil
      local parentName = k.GetParent and k:GetParent() and k:GetParent().GetName and k:GetParent():GetName() or "?"
      local x, y = 0, 0
      if k.GetLeft and k:GetLeft() and CharacterFrame:GetLeft() then x, y = math.floor(k:GetLeft() - CharacterFrame:GetLeft()), math.floor(CharacterFrame:GetTop() - k:GetTop()) end
      if not (name and name:find("^Character.+Slot$")) then
        -- the icon on it, to tell the buttons apart (first texture with a file)
        local icon
        local okR, regions = pcall(function() return { k:GetRegions() } end)
        for _, r in ipairs(okR and regions or {}) do
          if not icon and r.GetTexture then local t = r:GetTexture(); if t then icon = tostring(t) end end
        end
        local p1, rel, p2 = k:GetPoint(1)
        local relName = rel and rel.GetName and rel:GetName() or (rel and "unnamed" or "-")
        out[#out + 1] = ("%s | parent %s | %dx%d at %d,%d | anchor %s to %s %s | icon %s | id %s"):format(name or "unnamed",
          parentName or "?", w, h, x, y, tostring(p1), relName, tostring(p2), icon or "-", tostring(k.GetID and k:GetID() or "-"))
      end
    end
    describeButtons(k, depth + 1, out)
  end
end

-- what each sidebar button is made of (2026-12-04: our icon spilled over its border and the yellow border never
-- showed on ours): every texture's key, layer, file, coords, size, place and whether it shows, for a game button and
-- ours. Saved each time our button is clicked; read on the PC after a /reload.
local function describeTab(t)
  if not t then return { "missing" } end
  local keys = {}
  for k, v in pairs(t) do if type(k) == "string" and type(v) == "table" then keys[v] = k end end
  local out = { ("%s %dx%d shown=%s blizz=%s"):format(t.GetName and t:GetName() or "?", t:GetWidth() or 0, t:GetHeight() or 0,
    tostring((t:IsShown())), tostring(t.blizz)) }
  local ok, regions = pcall(function() return { t:GetRegions() } end)
  for _, r in ipairs(ok and regions or {}) do
    local line = { keys[r] or "?", r.GetObjectType and r:GetObjectType() or "?" }
    if r.GetDrawLayer then local l, sub = r:GetDrawLayer(); line[#line + 1] = tostring(l) .. "/" .. tostring(sub) end
    if r.GetTexture then line[#line + 1] = "tex " .. tostring((r:GetTexture())) end
    if r.GetTexCoord then
      local c = { r:GetTexCoord() }
      for i = 1, #c do c[i] = ("%.3f"):format(c[i]) end
      line[#line + 1] = "coords " .. table.concat(c, ",")
    end
    line[#line + 1] = ("%dx%d"):format(r:GetWidth() or 0, r:GetHeight() or 0)
    for i = 1, (r.GetNumPoints and r:GetNumPoints() or 0) do
      local p, rel, rp, x, y = r:GetPoint(i)
      local rn = rel == t and "self" or (rel and keys[rel]) or (rel and rel.GetName and rel:GetName()) or tostring(rel)
      line[#line + 1] = ("%s>%s.%s(%d,%d)"):format(tostring(p), tostring(rn), tostring(rp), x or 0, y or 0)
    end
    line[#line + 1] = "shown=" .. tostring((r:IsShown()))
    if r.GetVertexColor then local cr, cg, cb, ca = r:GetVertexColor(); line[#line + 1] = ("color %.2f,%.2f,%.2f,%.2f"):format(cr or 0, cg or 0, cb or 0, ca or 0) end
    if r.GetAlpha then line[#line + 1] = ("a %.2f"):format(r:GetAlpha() or 0) end
    out[#out + 1] = table.concat(line, " | ")
  end
  return out
end
function PW:DescribeTabs()
  local rep = { at = time(), active = active }
  for i = 1, 4 do local ok, r = pcall(describeTab, G("PaperDollSidebarTab" .. i)); rep["tab" .. i] = ok and r or { tostring(r) } end
  local ok, r = pcall(describeTab, tab); rep.ours = ok and r or { tostring(r) }
  PathwayDB.tabReport = rep
end

function PW:DescribeFrames()
  local found = {}
  for _, n in ipairs({ "CharacterFrame", "PaperDollFrame", "PaperDollSidebarTabs", "PaperDollSidebarTab1", "PaperDollSidebarTab2",
      "PaperDollSidebarTab3", "PaperDollSidebarTab4", "CharacterStatsPane", "PaperDollEquipmentManagerPane", "PaperDollTitlesPane",
      "CharacterHeadSlot", "CharacterRangedSlot" }) do
    found[#found + 1] = n .. (G(n) and "" or " (missing)")
  end
  PathwayDB.frameNames = table.concat(found, ", ") .. "; PaperDollFrame_SetSidebar " .. (type(PaperDollFrame_SetSidebar) == "function" and "yes" or "no")
  if G("CharacterFrame") and CharacterFrame:IsShown() then
    local out = {}
    describeButtons(CharacterFrame, 0, out)
    local stats = {}
    for _, r in ipairs(PW.StatRows()) do
      local k = PW.StatKey(r.label:GetText())
      stats[#stats + 1] = tostring(r.label:GetText()) .. " = " .. tostring(r.value:GetText()) .. " -> " .. tostring(k)
    end
    local col = {}
    for _, k in ipairs(sideColumn(true)) do
      local par = k.GetParent and k:GetParent()
      col[#col + 1] = ("%s (%s) parent %s %dx%d at %d,%d level %d mouse %s"):format(k.GetName and k:GetName() or "unnamed",
        k.GetObjectType and k:GetObjectType() or "?", par and par.GetName and par:GetName() or (par and "unnamed" or "-"),
        k:GetWidth(), k:GetHeight(), math.floor(k:GetLeft() - CharacterFrame:GetLeft()), math.floor(CharacterFrame:GetTop() - k:GetTop()),
        k:GetFrameLevel() or 0, tostring(k.IsMouseEnabled and k:IsMouseEnabled()))
    end
    col.frameRight = math.floor(CharacterFrame:GetRight() - CharacterFrame:GetLeft())
    col.placed = PW.sideColumnCount
    local st = sideTab
    local side = st and ("%s %dx%d at %s,%s shown %s visible %s level %s strata %s template %s"):format(st.GetName and st:GetName() or "?",
      st:GetWidth() or 0, st:GetHeight() or 0, tostring(st:GetLeft() and math.floor(st:GetLeft() - CharacterFrame:GetLeft())),
      tostring(st:GetTop() and math.floor(CharacterFrame:GetTop() - st:GetTop())), tostring(st:IsShown()), tostring(st:IsVisible()),
      tostring(st:GetFrameLevel()), tostring(st.GetFrameStrata and st:GetFrameStrata()), tostring(st.blizz)) or "not built"
    PathwayDB.frameReport = { at = time(), lines = out, stats = stats, column = col, sideTab = side,
      popout = tbl(G("CharacterHeadSlot") and CharacterHeadSlot.popoutButton) and "yes" or "no" }
    PW:Print(("found %d icon buttons on the Character window; saved. Type /reload so Claude can read them."):format(#out))
  else
    PW:Print("open the Character window (C) and type /pw frames again to list its icon buttons.")
  end
end
