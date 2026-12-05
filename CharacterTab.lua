-- Upgrades on the game's own Character window (spec/SPEC-pw-character.md): an "Upgrades" button after the sidebar
-- buttons. On it, the game's stats stay and Pathway's panel sits under the window, in Blizzard's panel frame.
-- The panel's slot strip has a small button, named, for each slot with an upgrade (the best gain shows on the slot
-- itself; green: affordable now, yellow: not); clicking one shows that slot's options below (2026-12-04: replaced the side arrows on the slots and
-- their pop-out, to keep the clicking in one place). Picking an option TRIES IT ON: the slot and the model show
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
local BLIZZ_PANES = { "PaperDollTitlesPane", "PaperDollEquipmentManagerPane" }


local built, active, tab, pane, covers = false, false, nil, nil, {}
local resetBtn, stripBtns = nil, {}
local stripButton
PW.charSel = nil
PW.preview = {}   -- slot -> { d, price, key }: items tried on (not really equipped)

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
local UPGRADES_ICON = "Interface\\Icons\\Trade_BlackSmithing"   -- an anvil: improving your gear


---------------------------------------------------------------------------
-- the panel
---------------------------------------------------------------------------
local buildBtns, optRows = {}, {}
local paintBuildButton   -- defined with the build tabs' layout
local title, now, note, msg, settingsBtn
local empty   -- the panel's empty states (set up / no prices / working)

local function itemButton(parent, size)
  local b, tmpl = tryCreate("Button", nil, parent, { "ItemButtonTemplate" })
  if not tmpl or not b.icon then b.icon = b:CreateTexture(nil, "ARTWORK"); b.icon:SetAllPoints() end
  b:SetSize(size, size)
  if b.SetScale and tmpl then b:SetScale(size / 37); b:SetSize(37, 37) end
  b:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if self.link then pcall(GameTooltip.SetHyperlink, GameTooltip, self.link) elseif self.label then GameTooltip:SetText(self.label) end
    if self.tierLines then
      GameTooltip:AddLine(" ")
      for i, l in ipairs(self.tierLines) do
        if type(l) == "table" then GameTooltip:AddDoubleLine(l[1], l[2], 1, .82, 0, 1, .82, 0)
        else GameTooltip:AddLine(l, i == #self.tierLines and .6 or .9, i == #self.tierLines and .6 or .9, i == #self.tierLines and .6 or .9, true) end
      end
    end
    if self.extra then GameTooltip:AddLine(self.extra, .4, 1, .4, true) end
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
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

---------------------------------------------------------------------------
-- trying items on: the model wears them, the slot shows them, and the stats pane shows what they change
---------------------------------------------------------------------------
local function wornDetails(slot)
  local link = call(GetInventoryItemLink, "player", slot)
  if not link then return nil end
  return PW.ItemDetails(PW.keyOf(link), link) or nil
end

PW.HEALTH_PER_STA, PW.MANA_PER_INT = 15, 15
-- stat changes from everything tried on, against what's worn in those slots
function PW.PreviewDelta()
  local delta = {}
  local function add(stats, sign)
    for k, v in pairs(stats or {}) do if k ~= "dps" then delta[k] = (delta[k] or 0) + sign * v end end
  end
  for slot, p in pairs(PW.preview) do
    add(p.d.stats, 1)
    local w = wornDetails(slot)
    if w then add(w.stats, -1) end
    -- a two-hander takes the off hand's place too
    if slot == 16 and p.d.group == "twohand" and not PW.preview[17] then
      local o = wornDetails(17)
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
    GameTooltip:AddLine(" ")
    for _, l in ipairs(lines) do GameTooltip:AddLine(l, .4, 1, .4, true) end
    GameTooltip:Show()
  end)
end

-- (+N)/(-N) right after the stat's name, so it never runs into the number. The changes are worked out once per
-- try-on (refreshDelta); each row's bracket is redrawn the moment its label is set, because Forever's stat list reuses
-- rows as it scrolls (2026-12-04: brackets used to ride along with a reused row until the next check)
local function refreshDelta()
  cachedDelta = (active and next(PW.preview)) and PW.PreviewDelta() or {}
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
  d:SetPoint("LEFT", label, "LEFT", (label.GetStringWidth and label:GetStringWidth() or 0) + 6, 0)
  local main = v and ((v > 0 and (GREEN .. "(+") or (RED .. "(")) .. fmtNum(v) .. (pct or "") .. ")|r") or ""
  d:SetText(main .. ((main ~= "" and extra ~= "") and " " or "") .. extra)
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
  if m.TryOn then for _, p in pairs(PW.preview) do pcall(m.TryOn, m, p.d.link) end end
end

function PW:TryOn(slot, u)
  PW.preview[slot] = u and { d = u.d, price = u.price, key = u.key, src = u.src } or nil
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

-- the panel sits under the Character window, as wide as it (2026-12-04: the user wanted it to read as part of the
-- window). Kept on screen: on a short screen it overlaps the window's bottom edge rather than going off it.
-- LEFT_NUDGE: Forever's Character window draws its left edge a little outside the frame, so ours starts that much
-- further left to line up (2026-12-04 screenshot: ours sat ~5 units inside on the left, the right side matched)
local PANE_H, LEFT_NUDGE = 262, -5
local function placePane()
  if not pane then return end
  pane:ClearAllPoints()
  pane:SetPoint("TOPLEFT", CharacterFrame, "BOTTOMLEFT", LEFT_NUDGE, 2)
  pane:SetPoint("TOPRIGHT", CharacterFrame, "BOTTOMRIGHT", 0, 2)
  pane:SetHeight(PANE_H)
end

local function tip(b, head, body)
  b:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); GameTooltip:SetText(head)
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
  settingsBtn = PW.W.button(pane, 90, 22, "Settings")
  settingsBtn:SetPoint("TOPRIGHT", -12, -30)
  settingsBtn:SetScript("OnClick", function() PW:Toggle(1) end)
  tip(settingsBtn, "Choose your builds", "Spec and what you'll use it for (questing, dungeons, AoE farming, raiding).")
  resetBtn = PW.W.button(pane, 100, 22, "Take off all")
  resetBtn:SetPoint("RIGHT", settingsBtn, "LEFT", -4, 0)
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
    b:SetScript("OnClick", function() PW.setIndex = i; PW:PaintCharacterTab() end)
    b:SetScript("OnEnter", function(self)
      if not self.set then return end
      GameTooltip:SetOwner(self, "ANCHOR_BOTTOM"); GameTooltip:SetText(self.set.title)
      local bd = self.set.build
      if bd and bd.priority then GameTooltip:AddLine(bd.priority, .9, .9, .9, true) end
      GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    buildBtns[i] = b
  end
  -- the slot strip (an icon per slot with an upgrade), the chosen slot's name and what you wear there, then its
  -- options in two columns of three
  pane.strip = CreateFrame("Frame", nil, pane)
  pane.strip:SetPoint("TOPLEFT", pane, "TOPLEFT", 14, -59); pane.strip:SetSize(1, 24)
  title = text(pane, "GameFontNormal"); title:SetPoint("LEFT", pane.strip, "RIGHT", 10, 0)
  now = text(pane, "GameFontDisableSmall"); now:SetPoint("LEFT", title, "RIGHT", 8, 0); now:SetPoint("RIGHT", pane, "RIGHT", -14, 0)
  for i = 1, 6 do
    local r = CreateFrame("Frame", nil, pane)
    r:SetHeight(46)
    -- ranked down the left column, then the right (2026-12-04: row by row read confusingly); the sixth place is
    -- the best one for a later level
    local col, row = math.floor((i - 1) / 3), (i - 1) % 3
    r.col, r.line = col, row
    r:SetPoint("TOPLEFT", pane, "TOPLEFT", 12, -86 - row * 49)
    r:SetPoint("RIGHT", pane, "CENTER", -3, 0)
    if col == 1 then
      r:ClearAllPoints()
      r:SetPoint("TOPLEFT", pane, "TOP", 3, -86 - row * 49)
      r:SetPoint("RIGHT", pane, "RIGHT", -12, 0)
    end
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
    end
    r.icon.onPick = pick
    r:EnableMouse(true)
    r:SetScript("OnMouseUp", pick)
    -- how big an upgrade it is: arrows over the word (2026-12-04: was "+N" points)
    r.arrows = PW.W.arrows(r, 12); r.arrows:SetPoint("TOPRIGHT", -6, -7)
    r.gain = text(r, "GameFontNormalSmall", "RIGHT"); r.gain:SetPoint("TOPRIGHT", -4, -23); r.gain:SetWidth(42)
    -- Try on / Take off, left of the gain (2026-12-04: the row being clickable wasn't obvious). "Try on", not
    -- "Equip": nothing is really equipped, it's shown on your model and stats.
    r.try = PW.W.button(r, 80, 20, "Try on")
    r.try:SetPoint("TOPRIGHT", r, "TOPRIGHT", -48, -3)
    r.try:SetScript("OnClick", pick)
    -- the second button: + Auction (onto the shopping list; again: off it), or Vendor / Quest / Drop (a pin on the map;
    -- again: off it). Short labels: "Show vendor" ran past the button (user, 2026-12-04).
    r.list = PW.W.button(r, 80, 20, "+ List")
    r.list:SetPoint("TOPRIGHT", r.try, "BOTTOMRIGHT", 0, -1)
    r.list:SetScript("OnClick", function()
      local u = r.u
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
    end)
    r.list:SetScript("OnEnter", function(self)
      local u = r.u
      if not u then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      if u.src then
        local title, lines = PW.World.Describe(u.src, PW.Pins.Has(u.key))
        GameTooltip:SetText(title)
        for _, l in ipairs(lines) do GameTooltip:AddLine(l, .9, .9, .9, true) end
      else
        local on = PW.Shop.Has(u.key)
        GameTooltip:SetText(on and "On your shopping list" or "Add to your shopping list")
        GameTooltip:AddLine(on and "Click to take it off the list." or "It opens beside the Auction House next time you're there.", .9, .9, .9, true)
      end
      GameTooltip:Show()
    end)
    r.list:SetScript("OnLeave", function() GameTooltip:Hide() end)
    r.name = text(r, "GameFontHighlightSmall"); r.name:SetPoint("TOPLEFT", 46, -4); r.name:SetPoint("RIGHT", r.try, "LEFT", -6, 0)
    r.stats = text(r, "GameFontDisableSmall"); r.stats:SetPoint("TOPLEFT", 46, -18); r.stats:SetPoint("RIGHT", r.try, "LEFT", -6, 0)
    r.price = text(r, "GameFontHighlightSmall"); r.price:SetPoint("TOPLEFT", 46, -31); r.price:SetPoint("RIGHT", r.try, "LEFT", -6, 0)
    optRows[i] = r
  end
  -- how fresh the prices are, bottom right (hover: when and from which scan, and when to scan again)
  pane.fresh = CreateFrame("Frame", nil, pane)
  pane.fresh:SetSize(200, 16); pane.fresh:SetPoint("BOTTOMRIGHT", -14, 8)
  pane.fresh.text = text(pane.fresh, "GameFontDisableSmall", "RIGHT"); pane.fresh.text:SetAllPoints()
  pane.fresh:EnableMouse(true)
  pane.fresh:SetScript("OnEnter", function(self)
    if not self.tip then return end
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    for i, l in ipairs(self.tip) do
      if type(l) == "table" then GameTooltip:AddDoubleLine(l[1], l[2], 1, 1, 1, 1, 1, 1)
      elseif i == 1 then GameTooltip:SetText(l)
      else GameTooltip:AddLine(l, .9, .9, .9, true) end
    end
    GameTooltip:Show()
  end)
  pane.fresh:SetScript("OnLeave", function() GameTooltip:Hide() end)
  note = text(pane, "GameFontDisableSmall"); note:SetPoint("BOTTOMLEFT", 16, 10); note:SetPoint("RIGHT", pane.fresh, "LEFT", -10, 0)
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
  empty.btn:SetScript("OnClick", function() PW:Toggle(1) end)
  empty:Hide()
  msg = empty.head   -- kept for older code paths that set the message text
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
local function layoutBuildButtons(n)
  local w = (pane.GetWidth and pane:GetWidth() or 640)
  if w < 300 then w = 640 end
  local right = 0
  for _, b in ipairs({ settingsBtn, resetBtn, pane.listAll }) do
    if b and b:IsShown() then right = right + (b:GetWidth() or 0) + 4 end
  end
  local each = math.min(180, math.floor((w - 24 - right - 8 - (n - 1) * 4) / math.max(n, 1)))
  for i, b in ipairs(buildBtns) do
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", pane, "TOPLEFT", 12 + (i - 1) * (each + 4), b.pwTmpl and -24 or -30)
    PW.W.setTabText(b, b.pwLabel or b:GetText(), each)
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
  c:RegisterForClicks("AnyUp")
  c:SetScript("OnClick", function(self, button)
    if button == "RightButton" and PW.preview[self.slot] then PW:TryOn(self.slot, nil) return end
    PW.charSel = self.slot
    PW:PaintCharacterTab()
  end)
  -- the item you're wearing, without the "Equipped" comparison next to it (it would compare the item with itself);
  -- the upgrades in the panel keep their comparison
  c:SetScript("OnEnter", function(self)
    self.cmp = GameTooltip.supportsItemComparison
    GameTooltip.supportsItemComparison = false
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    local p = PW.preview[self.slot]
    if p then
      pcall(GameTooltip.SetHyperlink, GameTooltip, p.d.link)
      GameTooltip:AddLine("Trying on (not equipped). Right-click to take it off.", .4, 1, .4, true)
    else
      if not (GameTooltip.SetInventoryItem and GameTooltip:SetInventoryItem("player", self.slot)) then
        GameTooltip:SetText(SLOT_LABEL[self.slot] or "")
      end
      GameTooltip:AddLine("Click to see upgrades for this slot.", .4, 1, .4, true)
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
local switching = false
local placeTab, enforceLooks   -- defined below; setActive re-places the buttons once the stats are laid out
local function setActive(on)
  -- show the game's stats view first (as its first sidebar button does), so Equipment Manager's list isn't left there
  if on and type(PaperDollFrame_SetSidebar) == "function" and G("PaperDollSidebarTab1") then
    switching = true
    pcall(PaperDollFrame_SetSidebar, PaperDollSidebarTab1, 1)
    switching = false
  end
  active = on
  if tab and tab.sel then tab.sel:SetShown(on and not tab.blizz) end
  if tab and tab.blizz then
    setTabLook(tab, on)
    if on then for i = 1, 6 do local t = G("PaperDollSidebarTab" .. i); if t and t ~= tab then setTabLook(t, false) end end end
  end
  if not pane then return end
  if on then
    for _, n in ipairs(BLIZZ_PANES) do local p = G(n); if p then p:Hide() end end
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
    C_Timer.After(0, restoreGameLook)
    for _, c in pairs(covers) do c:Hide() end
    clearPreviews()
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

placeTab = function()
  if not tab then return end
  local first = firstSidebarTab()
  pcall(matchGameTab)
  tab:ClearAllPoints()
  if first then tab:SetPoint("RIGHT", first, "LEFT", 0, 0)
  else tab:SetPoint("TOPRIGHT", CharacterFrame, "TOPRIGHT", -40, -30) end
  tab:Show()
end

-- the selected look: ours while our pane shows, none on the game's buttons. The game redraws its buttons from more
-- places than the one function we hook (the Character button kept its yellow border, 2026-12-04), so this is applied
-- again every frame while our pane is open.
enforceLooks = function()
  if not (active and tab and tab.blizz) then return end
  setTabLook(tab, true)
  for i = 1, 6 do local t = G("PaperDollSidebarTab" .. i); if t and t ~= tab then setTabLook(t, false) end end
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
  tab:SetScript("OnClick", function()
    local ok, err = pcall(setActive, true)
    if not ok then
      PW:Print("the Upgrades tab hit an error (saved for Claude): " .. tostring(err))
      PathwayDB.tabError = { at = time(), err = tostring(err) }
    end
    C_Timer.After(0.2, function() pcall(PW.DescribeTabs, PW) end)
  end)
  tab:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); GameTooltip:SetText("Upgrades")
    GameTooltip:AddLine("Pathway: Auction House upgrades for your build, slot by slot.", .9, .9, .9, true); GameTooltip:Show()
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
        if active then return end
        for j = 1, 6 do local o = G("PaperDollSidebarTab" .. j); if o then setTabLook(o, o == self) end end
      end)
    end
  end
  -- a Blizzard sidebar button switches back to their pane
  if type(PaperDollFrame_SetSidebar) == "function" and hooksecurefunc then
    hooksecurefunc("PaperDollFrame_SetSidebar", function() if active and not switching then setActive(false) end end)
  end
  -- keep our pane on top when the window reopens on it
  if CharacterFrame.HookScript then
    CharacterFrame:HookScript("OnShow", function()
      placeTab(); C_Timer.After(0, placeTab)
      if active then C_Timer.After(0, function() setActive(true) end) end
    end)
    CharacterFrame:HookScript("OnHide", function()
      for _, c in pairs(covers) do c:Hide() end
      clearPreviews()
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
-- a slot on the panel's strip: a small game button with the slot's name (2026-12-04: names, not icons); the
-- chosen one stays lit. Placed by the paint, as the widths follow the names.
stripButton = function(i)
  if stripBtns[i] then return stripBtns[i] end
  local b = PW.W.button(pane.strip, 50, 20, "")
  if b.SetNormalFontObject then pcall(b.SetNormalFontObject, b, "GameFontNormalSmall"); pcall(b.SetHighlightFontObject, b, "GameFontHighlightSmall") end
  b:SetScript("OnClick", function(self) PW.charSel = self.slot; PW:PaintCharacterTab() end)
  b:SetScript("OnEnter", function(self)
    local e = self.e
    if not e then return end
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:SetText(SLOT_LABEL[e.slot] .. ": " .. e.n .. (e.n == 1 and " upgrade" or " upgrades"))
    GameTooltip:AddLine("Best: " .. e.gain .. "  " .. qualityHex(e.best.d.q) .. e.best.d.name .. "|r", 1, 1, 1, true)
    GameTooltip:AddLine("Makes your gear about " .. (e.best.pct or 0) .. "% better.", .9, .9, .9, true)
    GameTooltip:AddLine("Click to see them.", .7, .7, .7, true)
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  stripBtns[i] = b
  return b
end

function PW:PaintCharacterTab()
  if not (pane and active and pane:IsShown()) then return end
  local res = PW.result
  -- while a new list is worked out, the last finished one stays on screen (no "Working out upgrades..." flash)
  if res and res.working and PW.lastDone and PW.lastDone.class == res.class and #(PW.lastDone.sets or {}) > 0 then
    res = PW.lastDone
  end
  local sets = res and res.sets or {}
  PW.setIndex = math.min(PW.setIndex or 1, math.max(1, #sets))
  local set = sets[PW.setIndex]
  for i, b in ipairs(buildBtns) do
    local s = sets[i]
    b:SetShown(s ~= nil)
    b.set = s
    if s then paintBuildButton(b, s, i == PW.setIndex) end
  end
  layoutBuildButtons(math.max(#sets, 1))
  local scanAt = PW:PriceAge()
  local freshText, freshTip = PW.W.priceFreshness()
  pane.fresh.text:SetText(freshText); pane.fresh.tip = freshTip
  pane.fresh:SetShown(PW:CharData().spec ~= nil and scanAt ~= nil)   -- the empty states already say what's missing
  PathwayDB.seen = PathwayDB.seen or {}
  local message, body, withButton
  -- no spec, or no activity ticked (no build tabs): nothing to work out, so the way to settings
  if PW:CharData().spec == nil or #PW:ActiveBuilds() == 0 then
    message, body, withButton = "Set up Pathway", "Tell it your spec and what you play, and it'll find upgrades on the Auction House.", true
  elseif not scanAt and not (function() local w = PW.World.Sources() return w.vendor or w.quest or w.drop end)() then
    message, body = "No Auction House prices yet", "Visit an Auction House and click Pathway Scan, or scan with Auctionator."
  elseif not set then
    message, body = "Working out upgrades...", ""
  end
  empty.head:SetText(message or ""); empty.body:SetText(body or ""); empty.btn:SetShown(withButton == true)
  empty:SetShown(message ~= nil)
  title:SetShown(message == nil); now:SetShown(message == nil); note:SetShown(message == nil)
  -- which slots have an upgrade, and the best one for each (affordable now first): its gain on the slot itself and
  -- on the slot strip in the panel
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
  for slot, c in pairs(covers) do
    local p = PW.preview[slot]
    if p then
      c.prev:SetTexture(p.d.icon or 134400); c.prev:Show(); c.ring:Show()
      tryCount, tryCost = tryCount + 1, tryCost + (p.price or 0)
    else
      c.prev:Hide(); c.ring:Hide()
    end
  end
  if resetBtn then resetBtn:SetShown(tryCount > 0) end
  if pane.listAll then pane.listAll:SetShown(tryCount > 0) end
  layoutBuildButtons(math.max(#sets, 1))   -- again, now the right-hand buttons are settled
  if message then
    title:SetText(""); now:SetText(""); note:SetText("")
    for _, r in ipairs(optRows) do r:Hide() end
    for _, b in ipairs(stripBtns) do b:Hide() end
    return
  end
  local sel = PW.charSel
  -- no slot picked yet: open on the best upgrade (2026-12-04: a "Pick a slot" prompt with an empty panel looked
  -- like nothing had loaded)
  if not sel or not SLOT_GROUP[sel] then sel = firstUp or 1 end
  for slot, c in pairs(covers) do c.sel:SetShown(slot == sel) end
  -- the slot strip: one icon per slot with an upgrade; the chosen one lit
  local x = 0
  for i, e in ipairs(withUps) do
    local b = stripButton(i)
    b.slot, b.e = e.slot, e
    local label = SLOT_LABEL[e.slot]
    b:SetText(label)
    local fs = b.GetFontString and b:GetFontString()
    local tw = fs and fs.GetStringWidth and fs:GetStringWidth() or 0
    if not tw or tw <= 0 then tw = #label * 6 end
    -- just the slot's name (2026-12-04, user: arrows here made the strip shrink and its text too small; the arrows
    -- stay on the slots and the options)
    local w = math.floor(tw + 12)
    b:SetWidth(w)
    b:ClearAllPoints(); b:SetPoint("LEFT", pane.strip, "LEFT", x, 0)
    x = x + w + 2
    if e.slot == sel then b:LockHighlight() else b:UnlockHighlight() end
    b.selected = e.slot == sel
    b:Show()
  end
  for i = #withUps + 1, #stripBtns do stripBtns[i]:Hide() end
  pane.strip:SetWidth(math.max(1, x - 2))
  -- many slots (2026-12-04: "Ranged" ran past the panel's edge): the row shrinks to fit, its middle where it was
  local avail = (pane:GetWidth() or 0) - 28
  local sc = (avail > 0 and x - 2 > avail) and (avail / (x - 2)) or 1
  pane.strip:SetScale(sc)
  pane.strip:ClearAllPoints()
  pane.strip:SetPoint("TOPLEFT", pane, "TOPLEFT", 14 / sc, (-71 + 12 * sc) / sc)
  pane.stripScale = sc
  local row = rowFor(set, sel)
  title:SetText(#withUps > 0 and "" or SLOT_LABEL[sel])
  now:SetText("")   -- what you wear there: shown when hovering an option (2026-12-04: the line ran off the panel)
  local ups = row and row.ups or {}
  for i, r in ipairs(optRows) do
    local u = ups[i]
    r.u, r.slot = u, sel
    if u then
      r.icon.link = u.d.link
      local p = PW.preview[sel]
      local tried = p and p.key == u.key
      r.icon.extra = tried and "Trying this on. Click to take it off." or "Click to try it on."
      r.try:SetText(tried and "Take off" or "Try on")
      if tried then r.try:LockHighlight() else r.try:UnlockHighlight() end
      local listed
      if u.src then
        listed = PW.Pins.Has(u.key)
        r.list:SetText(listed and "On map" or ((u.src.kind == "vendor" and "Vendor") or (u.src.kind == "drop" and "Drop") or "Quest"))
        r.list:SetEnabled(true)
      else
        listed = PW.Shop.Has(u.key)
        r.list:SetText(listed and "Listed" or "+ List")
        r.list:SetEnabled(true)
      end
      if listed then r.list:LockHighlight() else r.list:UnlockHighlight() end
      if tried then r.bg:SetColorTexture(0.2, 1, 0.2, 0.15) else r.bg:SetColorTexture(1, 1, 1, 0.04) end
      if SetItemButtonTexture then pcall(SetItemButtonTexture, r.icon, u.d.icon or 134400) else r.icon.icon:SetTexture(u.d.icon or 134400) end
      if SetItemButtonQuality then pcall(SetItemButtonQuality, r.icon, u.d.q, u.d.link) end
      setFit(r.name, qualityHex(u.d.q) .. u.d.name .. "|r")
      setFit(r.stats, PW.statText(u.d.stats, row.group == "ranged"))
      local p = u.src and PW.World.Short(u.src) or money(u.price)
      if not u.now then p = p .. "  " .. RED .. "lvl " .. u.d.req .. "|r" elseif u.price > res.money then p = p .. "  " .. RED .. "over budget|r"
      elseif u.src and u.src.kind == "quest" and (u.src.req or 0) > res.level then p = p .. "  " .. RED .. "quest at lvl " .. u.src.req .. "|r" end
      setFit(r.price, p)
      local t = PW.W.tier(u)
      local ok = u.now and u.price <= res.money
      PW.W.setArrows(r.arrows, t.n, ok)
      r.gain:SetText((ok and GREEN or WARN) .. t.short .. "|r")
      r.icon.tierLines = PW.W.tierLines(u, set, row.worn)
      if u.now then
        r.rank:SetText(i); r.lvl:SetText(""); r:SetAlpha(1)
      else
        r.rank:SetText(""); r.lvl:SetText(RED .. "Lvl " .. u.d.req .. "|r"); r:SetAlpha(0.7)
      end
      r:Show()
    else
      r:Hide()
    end
  end
  if tryCount > 0 then
    -- every stat it changes, here too: some (spell damage for one school) have no row on the stats pane
    local summary = PW.DeltaText(PW.PreviewDelta())
    note:SetText(GREEN .. "Trying on " .. tryCount .. (tryCount == 1 and " item" or " items") .. "|r (" .. money(tryCost) .. "): "
      .. (summary ~= "" and summary or "no stat changes") .. ". Right-click a slot to take one off.")
  else
    note:SetText(#ups == 0 and ("Nothing better for this slot " .. (PW.World.Available() and "on the Auction House, from vendors or quests" or "on the Auction House") .. " right now.") or "")
  end
end
PW:OnChange(function() if active then PW:PaintCharacterTab() end end)

-- /pw: the Character window, on the Upgrades tab
function PW:OpenCharacterTab()
  if not ensure() then PW:Toggle(1) return end
  if not CharacterFrame:IsShown() then
    if type(ToggleCharacter) == "function" then pcall(ToggleCharacter, "PaperDollFrame") else CharacterFrame:Show() end
  end
  local ok, err = pcall(setActive, true)
  if not ok then
    PW:Print("the Upgrades tab hit an error (saved for Claude): " .. tostring(err))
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
    PathwayDB.frameReport = { at = time(), lines = out, stats = stats,
      popout = tbl(G("CharacterHeadSlot") and CharacterHeadSlot.popoutButton) and "yes" or "no" }
    PW:Print(("found %d icon buttons on the Character window; saved. Type /reload so Claude can read them."):format(#out))
  else
    PW:Print("open the Character window (C) and type /pw frames again to list its icon buttons.")
  end
end
