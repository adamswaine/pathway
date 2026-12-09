-- The all-slots table (spec/SPEC-pw-character.md, user 2026-12-09, option B of 2026-12-07): beside the Character
-- window while the Upgrades tab is open, one row per slot and one column per source ticked in settings (Auction House,
-- Vendor, Quest, Drop). Each cell is that source's best upgrade for the slot: icon, name, price (or the level it's for),
-- the tier arrows, and one small button in its corner (Add to AH list, or the waypoint). Hover: the same tooltip as the
-- panel's options. Click: try it on. Opened with the panel's "Expand" button; stays open until closed. While it's
-- open the panel's own slot list steps aside (CharacterTab.lua).
local _, NS = ...
local PW = NS.PW
local W = PW.W
local text, setFit, tryCreate = W.text, W.setFit, W.tryCreate
local GREEN, WARN, RED = W.GREEN, W.WARN, W.RED

local T = {}
PW.UpgradeTable = T

local COLS = {
  { key = "ah", label = "Auction House" },
  { key = "vendor", label = "Vendor" },
  { key = "quest", label = "Quest" },
  { key = "drop", label = "Drop" },
}
local SLOT_W, WORN_W, CELL_W, ROW_H, GAP, TOP, LEFT = 66, 150, 172, 36, 2, 58, 12
local MAX_ROWS = 15
local ROW_H_MAX, FOOT = 48, 34   -- rows grow into the height the frame has, up to this; the note's strip at the foot
local JOIN_X = -6
local DIAMOND = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_3"   -- (our map pins' look)
local LIST_ICON = "Interface\\Icons\\INV_Misc_Note_01"
local TICK = "Interface\\RaidFrame\\ReadyCheck-Ready"

local frame, heads, rows = nil, {}, {}
local stretched = false   -- anchored top and bottom (beside the Upgrades panel): its height comes from the anchors

local function open() return PathwayDB and PathwayDB.tableOpen == true end

-- the columns on show: the sources ticked in settings that have data
local function columns()
  local want = PW.World.Sources()
  local out = {}
  for _, c in ipairs(COLS) do
    local has = (c.key == "ah") or (c.key == "vendor" and PW.World.HasVendors())
      or (c.key == "quest" and PW.World.Available()) or (c.key == "drop" and PW.World.HasDrops())
    if want[c.key] and has then out[#out + 1] = c end
  end
  return out
end

local function cellAction(cell)
  local u = cell.u
  if not u then return end
  if u.src then
    if PW.Pins.Has(u.key) then PW.Pins.Remove(u.key)
    elseif u.src.map then PW.Pins.Mark(u)
    else
      local title, lines = PW.World.Describe(u.src, false)
      PW:Print(title .. ": " .. table.concat(lines, " ") .. " (no map location known, so no pin.)")
    end
  elseif PW.Shop.Has(u.key) then PW.Shop.Remove(u.key) else PW.Shop.Add(PW.Shop.FromUpgrade(u)) end
  PW:Changed()
end

-- what the corner button does, in words: its tooltip (the button is an icon, the table has no room for words)
local function actionWords(u)
  local B = PW.CT.ROW_BTN
  if not u.src then return PW.Shop.Has(u.key) and "On your AH list: click to take it off" or B.ah end
  if PW.Pins.Has(u.key) then return "Waypoint added: click to take it off" end
  return (u.src.kind == "vendor" and B.vendor) or (u.src.kind == "drop" and (u.src.dungeon and B.dungeon or B.mob)) or B.quest
end

local function makeCell(parent)
  local c = CreateFrame("Frame", nil, parent)
  c:SetSize(CELL_W, ROW_H)
  c.bg = c:CreateTexture(nil, "BACKGROUND"); c.bg:SetAllPoints(); c.bg:SetColorTexture(1, 1, 1, 0.04)
  c.icon = PW.CT.itemButton(c, 30); c.icon:SetPoint("LEFT", 3, 0)
  c.arrows = W.arrows(c, 10); c.arrows:SetPoint("TOPRIGHT", -4, -4)
  c.name = text(c, "GameFontHighlightSmall"); c.name:SetPoint("TOPLEFT", 38, -5); c.name:SetPoint("RIGHT", c.arrows, "LEFT", -4, 0)
  c.act = CreateFrame("Button", nil, c)
  c.act:SetSize(16, 16); c.act:SetPoint("BOTTOMRIGHT", -3, 3)
  c.act.icon = c.act:CreateTexture(nil, "ARTWORK"); c.act.icon:SetAllPoints()
  c.act.hl = c.act:CreateTexture(nil, "HIGHLIGHT"); c.act.hl:SetAllPoints(); c.act.hl:SetTexture("Interface\\Buttons\\ButtonHilight-Square"); c.act.hl:SetBlendMode("ADD")
  c.act:SetScript("OnClick", function() cellAction(c) end)
  c.act:SetScript("OnEnter", function(self)
    if not c.u then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); GameTooltip:SetText(actionWords(c.u))
    if c.u.src then
      local title, lines = PW.World.Describe(c.u.src, PW.Pins.Has(c.u.key))
      GameTooltip:AddLine(title, 1, .82, 0)
      for _, l in ipairs(lines) do GameTooltip:AddLine(l, .9, .9, .9, true) end
    end
    GameTooltip:Show()
  end)
  c.act:SetScript("OnLeave", function() GameTooltip:Hide() end)
  c.price = text(c, "GameFontHighlightSmall"); c.price:SetPoint("BOTTOMLEFT", 38, 5); c.price:SetPoint("RIGHT", c.act, "LEFT", -4, 0)
  -- clicking the cell or its icon tries it on in the slot; again takes it off
  local function pick()
    if not (c.u and c.slot) then return end
    local p = PW.preview[c.slot]
    PW:TryOn(c.slot, not (p and p.key == c.u.key) and c.u or nil)
  end
  c.icon.onPick = pick
  c:EnableMouse(true)
  c:SetScript("OnMouseUp", pick)
  c.empty = text(c, "GameFontDisableSmall", "CENTER"); c.empty:SetPoint("CENTER")
  return c
end

local function build()
  local cf = PW.W.G("CharacterFrame") or UIParent
  local parent = PW.W.G("PathwayUpgradesPane") or cf
  local tmpl
  frame, tmpl = tryCreate("Frame", "PathwayUpgradesTable", parent, { "ButtonFrameTemplate", "BasicFrameTemplate" })
  -- flush against the Character window, from its top to the Upgrades panel's bottom (user 2026-12-09 screenshot: a
  -- ~10-unit gap showed between the two, and the table stopped well above the panel's foot). JOIN_X: the template's
  -- left border draws inside the frame, so it starts that far left to meet the window's border.
  frame:SetPoint("TOPLEFT", cf, "TOPRIGHT", JOIN_X, 0)
  if parent ~= cf then frame:SetPoint("BOTTOMLEFT", parent, "BOTTOMRIGHT", JOIN_X, 0); stretched = true end
  if frame.SetClampedToScreen then frame:SetClampedToScreen(true) end
  frame:SetFrameLevel((cf.GetFrameLevel and cf:GetFrameLevel() or 1) + 6)
  frame:EnableMouse(true)
  if tmpl == "ButtonFrameTemplate" then
    if ButtonFrameTemplate_HidePortrait then pcall(ButtonFrameTemplate_HidePortrait, frame) end
    if ButtonFrameTemplate_HideButtonBar then pcall(ButtonFrameTemplate_HideButtonBar, frame) end
  end
  if not tmpl then
    local bg = frame:CreateTexture(nil, "BACKGROUND", nil, -8); bg:SetAllPoints(); bg:SetColorTexture(0.06, 0.05, 0.04, 0.97)
  end
  local close = PW.W.tbl(frame.CloseButton) or PW.W.G("PathwayUpgradesTableCloseButton")
  if close and close.SetScript then close:SetScript("OnClick", function() T.Toggle(false) end) end
  frame.title = text(frame, "GameFontNormal", "CENTER"); frame.title:SetPoint("TOP", 0, -6)
  if frame.SetTitle then frame.title:Hide() end
  -- column heads
  heads.slot = text(frame, "GameFontNormalSmall"); heads.slot:SetPoint("TOPLEFT", LEFT, -38); heads.slot:SetText("Slot")
  heads.worn = text(frame, "GameFontNormalSmall"); heads.worn:SetPoint("TOPLEFT", LEFT + SLOT_W, -38); heads.worn:SetText("Your best")
  for i, c in ipairs(COLS) do heads[i] = text(frame, "GameFontNormalSmall"); heads[i]:SetText(c.label) end
  for r = 1, MAX_ROWS do
    local row = CreateFrame("Frame", nil, frame)
    row:SetHeight(ROW_H)
    row:SetPoint("TOPLEFT", LEFT, -TOP - (r - 1) * (ROW_H + GAP))
    row.label = text(row, "GameFontNormalSmall"); row.label:SetPoint("LEFT", 2, 0); row.label:SetWidth(SLOT_W - 4)
    -- what you have there now: your best owned (worn, bags or bank)
    row.worn = CreateFrame("Frame", nil, row)
    row.worn:SetSize(WORN_W - 4, ROW_H); row.worn:SetPoint("LEFT", SLOT_W, 0)
    row.worn.icon = PW.CT.itemButton(row.worn, 30); row.worn.icon:SetPoint("LEFT", 0, 0)
    row.worn.name = text(row.worn, "GameFontHighlightSmall"); row.worn.name:SetPoint("LEFT", 36, 0); row.worn.name:SetPoint("RIGHT", -2, 0)
    row.cells = {}
    for i = 1, #COLS do row.cells[i] = makeCell(row) end
    rows[r] = row
  end
  frame.note = text(frame, "GameFontDisableSmall"); frame.note:SetPoint("BOTTOMLEFT", LEFT + 4, 10); frame.note:SetPoint("RIGHT", -14, 0)
  frame:Hide()
end

local function paintCell(c, u, res, set, row, slot)
  c.u, c.slot = u, slot
  if not u then
    c.icon:Hide(); c.arrows:Hide(); c.act:Hide(); c.name:SetText(""); c.price:SetText("")
    c.empty:SetText("-"); c.bg:SetColorTexture(1, 1, 1, 0.02); c:SetAlpha(1)
    return
  end
  c.empty:SetText("")
  c.icon:Show(); c.arrows:Show(); c.act:Show()
  c.icon.link = u.d.link
  local p = PW.preview[slot]
  local tried = p and p.key == u.key
  c.icon.extra = tried and "Trying this on. Click to take it off." or "Click to try it on."
  if SetItemButtonTexture then pcall(SetItemButtonTexture, c.icon, u.d.icon or 134400) elseif c.icon.icon then c.icon.icon:SetTexture(u.d.icon or 134400) end
  if SetItemButtonQuality then pcall(SetItemButtonQuality, c.icon, u.d.q, u.d.link) end
  setFit(c.name, W.qualityHex(u.d.q) .. u.d.name .. "|r")
  local info = PW.UpgradeInfo(u, res, set, row)
  c.icon.tierLines = info.lines
  local owned = row.worn and row.where and row.where ~= "worn" and row.worn.link
  c.icon.cmpLink = owned or nil
  c.icon.cmpWhere = owned and row.where or nil
  -- the row's one number: its price, or the level it's for (a quest or drop has no price: the column says which)
  setFit(c.price, u.now and info.price or (RED .. "Lvl " .. info.needLvl .. "|r"))
  W.setArrows(c.arrows, info.tier.n, info.ok)
  local on = u.src and PW.Pins.Has(u.key) or (not u.src and PW.Shop.Has(u.key))
  c.act.icon:SetTexture(on and TICK or (u.src and DIAMOND or LIST_ICON))
  if tried then c.bg:SetColorTexture(0.2, 1, 0.2, 0.15) else c.bg:SetColorTexture(1, 1, 1, 0.04) end
  c:SetAlpha(u.now and 1 or 0.7)
end

-- res, set: what the panel shows (PW:PaintCharacterTab); message: the panel's empty state, if any
function T.Paint(res, set, message)
  if not open() then if frame then frame:Hide() end return end
  if not frame then build() end
  frame:Show()
  local title = "All slots" .. (set and set.title and (" · " .. set.title) or "")
  if frame.SetTitle then pcall(frame.SetTitle, frame, title) else frame.title:SetText(title) end
  local cols = columns()
  for i = 1, #COLS do
    local c = cols[i]
    heads[i]:SetShown(c ~= nil)
    if c then
      heads[i]:SetText(c.label)
      heads[i]:ClearAllPoints(); heads[i]:SetPoint("TOPLEFT", LEFT + SLOT_W + WORN_W + (i - 1) * (CELL_W + GAP) + 4, -38)
    end
  end
  local list = (not message and set and set.rows) or {}
  local n = math.min(#list, MAX_ROWS)
  -- anchored top and bottom, the frame is as tall as the window and panel together: the rows share that height
  local fh = stretched and frame:GetHeight() or 0
  local rowH = ROW_H
  if fh and fh > 0 and n > 0 then
    rowH = math.max(ROW_H, math.min(ROW_H_MAX, math.floor((fh - TOP - FOOT) / n) - GAP))
  end
  for r, row in ipairs(rows) do
    local data = list[r]
    row:SetShown(data ~= nil and r <= n)
    row:SetHeight(rowH)
    row:ClearAllPoints(); row:SetPoint("TOPLEFT", LEFT, -TOP - (r - 1) * (rowH + GAP))
    row.worn:SetHeight(rowH)
    for _, cell in ipairs(row.cells) do cell:SetHeight(rowH) end
    if data and r <= n then
      row:SetWidth(SLOT_W + WORN_W + #cols * (CELL_W + GAP))
      row.label:SetText((data.group == "ranged" and res and res.rangedName) or PW.SLOT_NAMES[data.group] or data.group)
      local worn = data.worn
      row.worn.icon.link = worn and worn.link or nil
      row.worn.icon.label = not worn and "Nothing" or nil
      if SetItemButtonTexture then pcall(SetItemButtonTexture, row.worn.icon, worn and worn.icon or nil)
      elseif row.worn.icon.icon then row.worn.icon.icon:SetTexture(worn and worn.icon or nil) end
      if SetItemButtonQuality then pcall(SetItemButtonQuality, row.worn.icon, worn and worn.q, worn and worn.link) end
      setFit(row.worn.name, worn and (W.qualityHex(worn.q) .. worn.name .. "|r"
        .. ((data.where == "bags" and " |cffff8000(bags)|r") or (data.where == "bank" and " |cffff8000(bank)|r") or "")) or "|cff808080empty|r")
      for i, cell in ipairs(row.cells) do
        local c = cols[i]
        cell:SetShown(c ~= nil)
        if c then
          cell:ClearAllPoints(); cell:SetPoint("LEFT", SLOT_W + WORN_W + (i - 1) * (CELL_W + GAP), 0)
          paintCell(cell, data.bySource and data.bySource[c.key], res, set, data, data.slot)
        end
      end
    end
  end
  frame:SetWidth(LEFT * 2 + SLOT_W + WORN_W + #cols * (CELL_W + GAP))
  if not stretched then frame:SetHeight(TOP + math.max(n, 1) * (rowH + GAP) + FOOT) end
  if message then frame.note:SetText(message)
  else
    local fdb = false
    for _, row in ipairs(list) do for _, u in pairs(row.bySource or {}) do if u.src and u.src.fdb then fdb = true end end end
    frame.note:SetText(n == 0 and "Nothing to show yet." or ("Hover an item for where it's from; click it to try it on."
      .. (fdb and "  |cff808080Data from ForeverDB.net (https://foreverdb.net)|r" or "")))
  end
end

-- open or close (on: true / false / nil to flip); remembered between sessions
function T.Toggle(on)
  if on == nil then on = not open() end
  PathwayDB.tableOpen = on and true or nil
  if not on and frame then frame:Hide() end
  PW:PaintCharacterTab()   -- (closed: the panel's own slot list comes back)
end
function T.Frame() return frame end
