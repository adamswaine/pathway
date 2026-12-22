-- The expanded Upgrades view (spec/SPEC-pw-character.md, user 2026-12-09, option B of 2026-12-07): beside the
-- Character window while the Upgrades tab is open. A row per slot: its name in the slot's colour with its best
-- upgrade's arrows beside it, and your best there; a border of the slot's colour round the row.
--   All: then one column per source ticked in settings (Auction House, Vendor, Quest, Drop), each cell that
--        source's best upgrade for the slot.
--   a slot (click its name): the other slots greyed to their name only, and each source's column listing its
--        options for the slot, one per row (Gear.lua sourceLists). Show all (or the name again) goes back.
-- Each source has its own tint (user 2026-12-09: "the columns seem a mess"). A cell: icon, name, price (or the
-- level it's for), its +%, and one small button in its corner (Add to AH list, or the waypoint). Hover: the same
-- tooltip as the panel's options, without the game's comparison (your best from the bags or bank still shows
-- beside it). Click: try it on, as in the panel. Opened with the panel's "Expand" button; stays open until closed.
-- While it's open the panel shows what you're trying on (T.PaintPanel, below).
local _, NS = ...
local PW = NS.PW
local W = PW.W
local text, setFit, tryCreate = W.text, W.setFit, W.tryCreate
local GREEN, WARN, RED = W.GREEN, W.WARN, W.RED

local T = {}
PW.UpgradeTable = T

-- the sources, each with its colour: the heading, a line under it, and a tint on its cells
local COLS = {
  -- (the colours: Widgets.lua's, the same as each source's diamond)
  { key = "ah", label = "Auction House", color = PW.W.SRC_COLOR.ah },
  { key = "vendor", label = "Vendor", color = PW.W.SRC_COLOR.vendor },
  { key = "quest", label = "Quest", color = PW.W.SRC_COLOR.quest },
  { key = "drop", label = "Drop", color = PW.W.SRC_COLOR.drop },
}
-- (ROW_H 30, the icons 26, the gaps between slots 6: 17 rows with rings and trinkets one per slot, user 2026-12-09;
-- rows still grow into the room the window has, up to ROW_H_MAX)
local SLOT_W, WORN_W, CELL_W, ROW_H, GAP, LEFT = 100, 62, 172, 30, 2, 12   -- (SLOT_W: the name and its arrows; WORN_W: an icon)
local MAX_ROWS = 18                    -- (rings and trinkets one row per slot: user 2026-12-09; +1 for the picked slot on top)
local LIST_MAX = 15                    -- a slot's options per source, one per row (Gear.lua: up to 14 now, one for later)
local MIN_OVERLAP = 24   -- (/pw room: how far over the Character window counts as no room)
-- its layer (user 2026-12-10, in place of collapsing): over the usual windows (MEDIUM) when in front, under them behind
local FRONT, BACK = "HIGH", "LOW"
local ROW_SEP, EDGE = 6, 2
local ICON = 26                        -- the item icons in the cells and Your best             -- the space between slots, and the width of the border round each
-- each slot's colour (user 2026-12-09: "coloured borders around each of the armor item types"): a border round its
-- row (its name stays the usual gold), round the colour wheel in slot order, soft enough to sit beside the sources' tints
local SLOT_COLOR = {}
do
  local function hsv(h, sat, v)
    local i = math.floor(h * 6); local f = h * 6 - i
    local p, q, t = v * (1 - sat), v * (1 - f * sat), v * (1 - (1 - f) * sat)
    i = i % 6
    if i == 0 then return v, t, p elseif i == 1 then return q, v, p elseif i == 2 then return p, v, t
    elseif i == 3 then return p, q, v elseif i == 4 then return t, p, v else return v, p, q end
  end
  for i, g in ipairs(PW.ROW_ORDER) do
    local r, gg, b = hsv((i - 1) / #PW.ROW_ORDER, 0.28, 0.86)   -- (user 2026-12-09: muted pastels)
    SLOT_COLOR[g] = { r, gg, b }
  end
end
local ROW_H_MAX, FOOT = 48, 34          -- rows grow into the height the frame has, up to this; the note at the foot
local JOIN_X = -6
local LABEL_W = SLOT_W + WORN_W - 4   -- a row's name and your best: lit when picked, bordered in the one-slot view
local function colX(i) return SLOT_W + WORN_W + (i - 1) * (CELL_W + GAP) end   -- a source column's x, from LEFT
local BAR_Y = 60                      -- the bar: just under the top bar (build tabs, Settings, Collapse)
local HEAD_Y = 94                     -- the heads: under that bar
local ARROW = 12
local DIAMOND, LIST_ICON, TICK = W.DIAMOND, W.LIST_ICON, W.TICK   -- (the same on every page: Widgets.lua)

local frame, heads, rows = nil, {}, {}
local stretched = false   -- anchored top and bottom (beside the Upgrades panel): its height comes from the anchors
local slotView            -- the one-slot view: its columns of cells (and all of them in one list)

local function open() return PathwayDB and PathwayDB.tableOpen == true end
-- the room beside the Character window (user 2026-12-10, option 1): with too little (Professions on the left pushes
-- the Character window to the middle), it shrinks to fit, down to MIN_FIT; with less than that it steps aside until
-- there's room again, still expanded (no collapse, no chat line). fitScale: its scale now; nil: stepped aside
local MIN_FIT = 0.8
local fitScale = 1
-- its width at full size, for the columns on show (as T.Paint sets it)
local columns
local function fullWidth() return LEFT * 2 + SLOT_W + WORN_W + #columns() * (CELL_W + GAP) end
-- the scale it fits at (1: full size), or nil if not even MIN_FIT fits. Unknown positions: full size.
local function fitFor()
  local cf, ui, pane = PW.W.G("CharacterFrame"), rawget(_G, "UIParent"), PW.W.G("PathwayUpgradesPane")
  if not (cf and ui and cf.GetRight and ui.GetRight) then return 1 end
  local cr, sr = cf:GetRight(), ui:GetRight()
  if not (cr and sr) then return 1 end
  local cs = cf.GetEffectiveScale and cf:GetEffectiveScale() or 1
  local us = ui.GetEffectiveScale and ui:GetEffectiveScale() or 1
  local ps = (pane and pane.GetEffectiveScale and pane:GetEffectiveScale()) or cs
  local room = sr * us - cr * cs - JOIN_X * ps           -- (pixels, from the window's right edge to the screen's)
  local need = fullWidth() * ps
  if need <= 0 then return 1 end
  local sc = room / need
  if sc >= 1 then return 1 end
  if sc < MIN_FIT then return nil end
  return math.floor(sc * 100) / 100
end
-- whether it's showing: expanded, and room for it (the panel acts as collapsed meanwhile, its buttons on the panel)
function T.Showing() return open() and fitScale ~= nil end
-- room beside the Character window for it, open or not (the Expand button is greyed without)
function T.HasRoom() return fitScale ~= nil end
function T.Scale() return fitScale end

-- the columns on show: the sources ticked in settings that have data
function columns()
  local want = PW.World.Sources()
  local out = {}
  for _, c in ipairs(COLS) do
    local has = (c.key == "ah") or (c.key == "vendor" and PW.World.HasVendors())
      or (c.key == "quest" and (PW.World.HasQuests() or PW.World.Available())) or (c.key == "drop" and PW.World.HasDrops())
    if want[c.key] and has then out[#out + 1] = c end
  end
  return out
end

-- an upgrade's action: on the AH list (no source) or a waypoint (a vendor, quest or drop); listed: done already
local function listed(u) if u.src then return PW.Pins.Has(u.key) end return PW.Shop.Has(u.key) end
-- do it (addOnly: never take it off, for the panel's Add all buttons)
local function act(u, addOnly)
  if listed(u) then
    if addOnly then return end
    if u.src then PW.Pins.Remove(u.key) else PW.Shop.Remove(u.key) end
  elseif not u.src then PW.Shop.Add(PW.Shop.FromUpgrade(u))
  elseif u.src.map then PW.Pins.Mark(u)
  elseif not addOnly then
    local title, lines = PW.World.Describe(u.src, false)
    PW:Print(title .. ": " .. table.concat(lines, " ") .. " (no map location known, so no pin.)")
  end
end
local function cellAction(cell)
  if not cell.u then return end
  act(cell.u)
  PW:Changed()
end
-- its button's words (the panel's detail button: the same as the Upgrades panel's rows)
local function actionLabel(u)
  local B, on = PW.CT.ROW_BTN, listed(u)
  if not u.src then return on and B.ahOn or B.ah end
  if on then return B.mapOn end
  return (u.src.kind == "vendor" and B.vendor) or (u.src.kind == "drop" and (u.src.dungeon and B.dungeon or B.mob)) or B.quest
end

-- what the corner button does, in words: its tooltip (the button is an icon, the table has no room for words)
local function actionWords(u)
  local B = PW.CT.ROW_BTN
  if not u.src then return PW.Shop.Has(u.key) and "On your AH list: click to take it off" or B.ah end
  if PW.Pins.Has(u.key) then return "Waypoint added: click to take it off" end
  return (u.src.kind == "vendor" and B.vendor) or (u.src.kind == "drop" and (u.src.dungeon and B.dungeon or B.mob)) or B.quest
end

-- a source's heading: its name in its colour, a line in its colour under it
local function makeHead(parent)
  local h = CreateFrame("Frame", nil, parent)
  h:SetSize(CELL_W, 18)
  h.text = text(h, "GameFontNormalSmall"); h.text:SetPoint("LEFT", 4, 1)
  h.line = h:CreateTexture(nil, "ARTWORK"); h.line:SetHeight(2)
  h.line:SetPoint("BOTTOMLEFT", 0, 0); h.line:SetPoint("BOTTOMRIGHT", 0, 0)
  return h
end
local function paintHead(h, c)
  local r, g, b = c.color[1], c.color[2], c.color[3]
  h.text:SetText(c.label); h.text:SetTextColor(r, g, b)
  h.line:SetColorTexture(r, g, b, 0.8)
end

local function makeCell(parent)
  local c = CreateFrame("Frame", nil, parent)
  c:SetSize(CELL_W, ROW_H)
  c.bg = c:CreateTexture(nil, "BACKGROUND"); c.bg:SetAllPoints(); c.bg:SetColorTexture(1, 1, 1, 0.04)
  -- trying it on: a green wash over the column's tint and a bright green border, above the gold one (user 2026-12-09:
  -- the gold of Highlight best hid which item was picked)
  c.tried = c:CreateTexture(nil, "BORDER"); c.tried:SetAllPoints(); c.tried:SetColorTexture(0.2, 1, 0.2, 0.22); c.tried:Hide()
  c.triedEdge = W.border(c, 2, "OVERLAY"); c.triedEdge:SetAllPoints(); c.triedEdge:SetColor(0.3, 1, 0.3, 1); c.triedEdge:Hide()
  -- (c.best, the gold border round a slot's top pick: made by markBest the first time a cell is one)
  c.icon = PW.CT.itemButton(c, ICON); c.icon:SetPoint("LEFT", 3, 0)
  c.icon.noCompare = true
  -- how big an upgrade, as a number (user 2026-12-09: in place of the arrows; the slot buttons keep theirs)
  c.pct = text(c, "GameFontNormalSmall", "RIGHT"); c.pct:SetPoint("TOPRIGHT", -4, -3)
  c.name = text(c, "GameFontHighlightSmall"); c.name:SetPoint("TOPLEFT", ICON + 7, -3); c.name:SetPoint("RIGHT", c.pct, "LEFT", -4, 0)
  c.act = CreateFrame("Button", nil, c)
  c.act:SetSize(14, 14); c.act:SetPoint("BOTTOMRIGHT", -3, 2)
  c.act.icon = c.act:CreateTexture(nil, "ARTWORK"); c.act.icon:SetAllPoints()
  c.act.hl = c.act:CreateTexture(nil, "HIGHLIGHT"); c.act.hl:SetAllPoints(); c.act.hl:SetTexture("Interface\\Buttons\\ButtonHilight-Square"); c.act.hl:SetBlendMode("ADD")
  c.act:SetScript("OnClick", function() cellAction(c) end)
  c.act:SetScript("OnEnter", function(self)
    if not c.u then return end
    PW.TipOwner(self); GameTooltip:SetText(actionWords(c.u))
    -- (user 2026-12-11: short: what it does and where; the item's tooltip has the rest)
    if c.u.src then
      local title = PW.World.Describe(c.u.src, PW.Pins.Has(c.u.key))
      GameTooltip:AddLine(title, 1, .82, 0)
    end
    GameTooltip:Show()
  end)
  c.act:SetScript("OnLeave", function() GameTooltip:Hide() end)
  c.price = text(c, "GameFontHighlightSmall"); c.price:SetPoint("BOTTOMLEFT", ICON + 7, 3); c.price:SetPoint("RIGHT", c.act, "LEFT", -4, 0)
  -- clicking the cell or its icon tries it on in the slot; again takes it off (as the panel's options)
  local function pick()
    if not (c.u and c.slot) then return end
    local p = PW.preview[c.slot]
    PW:TryOn(c.slot, not (p and p.key == c.u.key) and c.u or nil)
    -- its tooltip says so straight away
    if GameTooltip:IsOwned(c.icon) then
      local enter = c.icon:GetScript("OnEnter")
      if enter then enter(c.icon) end
    end
  end
  c.icon.onPick = pick
  c:EnableMouse(true)
  c:SetScript("OnMouseUp", pick)
  -- Saved for later (user 2026-12-09): a star on the icon's corner, gold once saved; on hover only until then
  c.star = PW.Saved.Star(c, c.icon, "TOPLEFT", -5, 5, function() return c.u, c.slot, c.set end, { c, c.icon })
  c.starShow = c.star.Refresh
  -- in the Saved view a "-" in the star's place takes it off the list (user 2026-12-10: no quick way to)
  c.minus = PW.Saved.Minus(c, function() return c.savedKey end)
  c.minus:SetPoint("TOPLEFT", c.icon, "TOPLEFT", -5, 5)
  if c.minus.SetFrameLevel and c.icon.GetFrameLevel then c.minus:SetFrameLevel((c.icon:GetFrameLevel() or 1) + 3) end
  c.minus:Hide()
  c.empty = text(c, "GameFontDisableSmall", "CENTER"); c.empty:SetPoint("CENTER")
  return c
end

-- the worn (or owned) item: icon and name; no comparison on hover
local function makeWorn(parent)
  local f = CreateFrame("Frame", nil, parent)
  f:SetSize(WORN_W - 4, ROW_H)
  -- just its icon (user 2026-12-09); the name is in its tooltip, and an orange "bags"/"bank" on it when it's not worn
  f.icon = PW.CT.itemButton(f, ICON); f.icon:SetPoint("LEFT", 8, 0)
  f.icon.noCompare = true
  f.where = text(f.icon, "NumberFontNormalSmall", "CENTER"); f.where:SetPoint("BOTTOM", f.icon, "BOTTOM", 0, 1)
  f.where:SetTextColor(1, 0.5, 0)
  return f
end
local function paintWorn(f, data)
  local worn = data.worn
  f.icon.link = worn and worn.link or nil
  f.icon.label = not worn and "Nothing" or nil
  if SetItemButtonTexture then pcall(SetItemButtonTexture, f.icon, worn and worn.icon or nil)
  elseif f.icon.icon then f.icon.icon:SetTexture(worn and worn.icon or nil) end
  if SetItemButtonQuality then pcall(SetItemButtonQuality, f.icon, worn and worn.q, worn and worn.link) end
  local away = worn and (data.where == "bags" or data.where == "bank") and data.where or nil
  f.where:SetText(away or "")
  f.icon.extra = away and ("Your best here is in your " .. away .. ", not worn.") or nil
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
  -- its layer: on top when it opens, behind a window opened after it, and a click decides from then on (T.SetLayer)
  if frame.SetFrameStrata then frame:SetFrameStrata(FRONT) end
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
  -- the heads, and a row per slot: its name and your best there, then (All) its best from each source
  heads.slot = text(frame, "GameFontNormalSmall"); heads.slot:SetText("Slot")
  -- the bar under the top buttons (user 2026-12-09): Show all, a line saying what this is, Highlight best and the Key
  frame.showAll = W.button(frame, 84, 22, "Show all")
  frame.showAll:SetPoint("TOPLEFT", LEFT, -BAR_Y)
  frame.showAll:SetScript("OnClick", function() PW.tableSel = nil; PW:PaintCharacterTab() end)
  -- Highlight best: left of the Key
  frame.bestBtn = W.check(frame, "Highlight best")
  frame.bestBtn:SetSize(20, 20)
  frame.bestBtn.label:SetFontObject("GameFontNormalSmall")
  frame.bestBtn.label:ClearAllPoints(); frame.bestBtn.label:SetPoint("RIGHT", frame.bestBtn, "LEFT", -1, 1)
  if frame.bestBtn.SetHitRectInsets then frame.bestBtn:SetHitRectInsets(-80, 0, 0, 0) end
  frame.bestBtn:SetScript("OnClick", function(self)
    PathwayDB.tableBest = self:GetChecked() and true or false
    PW:PaintCharacterTab()
  end)
  frame.bestBtn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:SetText("Highlight best")
    GameTooltip:AddLine("Gold border on each slot's top pick.", .9, .9, .9, true)
    GameTooltip:Show()
  end)
  frame.bestBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
  heads.worn = text(frame, "GameFontNormalSmall"); heads.worn:SetText("Your best")
  for i = 1, #COLS do heads[i] = makeHead(frame) end
  for r = 1, MAX_ROWS do
    local row = CreateFrame("Frame", nil, frame)
    row:SetHeight(ROW_H)
    -- the picked slot, in the one-slot view: lit, the others greyed
    row.selBg = row:CreateTexture(nil, "BACKGROUND"); row.selBg:SetColorTexture(1, 0.82, 0, 0.12); row.selBg:Hide()
    row.selBg:SetPoint("TOPLEFT", 0, 0); row.selBg:SetPoint("BOTTOMLEFT", 0, 0); row.selBg:SetWidth(LABEL_W)
    -- the slot's name: click it to see that slot, again (or Show all) for every slot
    row.labelBtn = CreateFrame("Button", nil, row)
    row.labelBtn:SetPoint("TOPLEFT", 0, 0); row.labelBtn:SetPoint("BOTTOMLEFT", 0, 0); row.labelBtn:SetWidth(SLOT_W - 2)
    row.labelBtn.hl = row.labelBtn:CreateTexture(nil, "HIGHLIGHT"); row.labelBtn.hl:SetAllPoints(); row.labelBtn.hl:SetColorTexture(1, 1, 1, 0.08)
    row.labelBtn:SetScript("OnClick", function()
      if row.group then PW.tableSel = (PW.tableSel ~= row.group) and row.group or nil; PW:PaintCharacterTab() end
    end)
    row.labelBtn:SetScript("OnEnter", function(self)
      if not row.group then return end
      -- (user 2026-12-11: short)
      PW.TipOwner(self)
      GameTooltip:SetText(row.label:GetText() or "")
      GameTooltip:AddLine(PW.tableSel == row.group and "Click for every slot" or "Click for all its options", .9, .9, .9, true)
      GameTooltip:Show()
    end)
    row.labelBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    row.label = text(row, "GameFontNormalSmall"); row.label:SetPoint("LEFT", 2, 0); row.label:SetWidth(SLOT_W - 4 - 3 * (ARROW - 2) - 6)
    -- its best upgrade's arrows, beside the name (were on the slot buttons)
    row.arrows = W.arrows(row, ARROW); row.arrows:SetPoint("RIGHT", row, "LEFT", SLOT_W - 6, 0)
    -- what you have there now: your best owned (worn, bags or bank)
    row.worn = makeWorn(row); row.worn:SetPoint("LEFT", SLOT_W, 0)
    row.cells = {}
    for i = 1, #COLS do row.cells[i] = makeCell(row) end
    -- a border round the slot and its items, in the slot's colour (user 2026-12-09: the slots ran together; a
    -- line between them first, then a border each), just outside the row
    row.box = W.border(row, EDGE)
    row.box:SetPoint("TOPLEFT", row, "TOPLEFT", -EDGE - 1, EDGE + 1)
    row.box:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", -EDGE - 1, -EDGE - 1)
    rows[r] = row
  end
  -- one slot: each source's options down its column, a cell per row's height
  slotView = { cols = {}, all = {} }   -- (all: every column's cells in one list, for markBest)
  for i = 1, #COLS do
    local col = {}
    for k = 1, LIST_MAX do col[k] = makeCell(frame); slotView.all[#slotView.all + 1] = col[k] end
    slotView.cols[i] = col
  end
  -- a faint outline round each source's column, heading to last row, in its colour (user 2026-12-09)
  frame.colBox = {}
  for i = 1, #COLS do
    frame.colBox[i] = W.border(frame, 1, "BORDER")
  end
  -- the Key (user 2026-12-09): what the icons, colours and numbers mean, bottom right
  frame.key = W.keyButton(frame, function()
    local out = {}
    -- (only the sources shown: without QuestieDB, just the Auction House)
    for _, c in ipairs(columns()) do out[#out + 1] = { W.swatch(c.color[1], c.color[2], c.color[3]) .. "  " .. c.label, "where it comes from" } end
    for _, l in ipairs(W.actionKeyLines("an Auction House item", "vendor, quest giver, dungeon or mob", { "vendor", "quest", "drop" })) do out[#out + 1] = l end
    out[#out + 1] = { GREEN .. "+2.5%|r", "how much better your gear gets: you can have it now" }
    out[#out + 1] = { WARN .. "+2.5%|r", "for later: above your level, or more gold than you have" }
    out[#out + 1] = { RED .. "Lvl 40|r", "the level you can use it from" }
    out[#out + 1] = { "|cffffd100Gold border|r", "each slot's top pick (Highlight best)" }
    out[#out + 1] = { W.iconText and W.iconText(W.STAR) or "Star", "saved for later: hover an item and click its star; they're on the Saved tab" }
    out[#out + 1] = { "|cff40ff40Green border|r", "what you're trying on: click an item to try it, again to take it off" }
    out[#out + 1] = "|cff999999The arrows by a slot's name: its best upgrade, from one (small) to three (big).|r"
    return out
  end)
  frame.key:SetPoint("TOPRIGHT", -LEFT, -BAR_Y - 1)
  frame.bestBtn:SetPoint("RIGHT", frame.key, "LEFT", -12, 0)
  frame.intro = text(frame, "GameFontHighlightSmall"); frame.intro:SetPoint("LEFT", frame.showAll, "RIGHT", 12, 0)
  frame.intro:SetPoint("RIGHT", frame.bestBtn, "LEFT", -96, 0)
  -- the gear focus question takes the view over (user 2026-12-18), under the bar
  frame.focus = PW.FocusPanel(frame)
  -- the foot: ForeverDB's credit, when its data shows
  frame.note = text(frame, "GameFontDisableSmall"); frame.note:SetPoint("BOTTOMLEFT", LEFT + 4, 10); frame.note:SetPoint("RIGHT", -14, 0)
  frame:HookScript("OnShow", function() T.SetLayer(true) end)
  frame:HookScript("OnHide", function() if PW.CT.SideBehind then PW.CT.SideBehind(false) end end)
  frame:Hide()
end

local function paintCell(c, u, res, set, row, slot, color)
  c.u, c.slot, c.set = u, slot, set
  c.starShow(false)
  c.minus:SetShown(c.savedKey ~= nil)   -- (the Saved view: set by T.Paint)
  local r, g, b = color[1], color[2], color[3]
  if not u then
    c.icon:Hide(); c.pct:SetText(""); c.act:Hide(); c.name:SetText(""); c.price:SetText("")
    c.empty:SetText("-"); c.bg:SetColorTexture(r, g, b, 0.03); c.tried:Hide(); c.triedEdge:Hide(); c:SetAlpha(1)
    if c.best then c.best:Hide() end
    c.ok, c.baseA = nil, 1
    return
  end
  c.empty:SetText("")
  c.icon:Show(); c.act:Show()
  c.icon.link = u.d.link
  local p = PW.preview[slot]
  local tried = p and p.key == u.key
  c.icon.extra = tried and "Trying this on. Click to take it off." or "Click to try it on."
  if SetItemButtonTexture then pcall(SetItemButtonTexture, c.icon, u.d.icon or 134400) elseif c.icon.icon then c.icon.icon:SetTexture(u.d.icon or 134400) end
  if SetItemButtonQuality then pcall(SetItemButtonQuality, c.icon, u.d.q, u.d.link) end
  setFit(c.name, W.qualityHex(u.d.q) .. u.d.name .. "|r")
  local info = PW.UpgradeInfo(u, res, set, row)
  c.icon.tierLines = info.lines
  -- compared with your best from the bags or bank, else what you wear (user 2026-12-11: the expanded view too)
  W.setCompare(c.icon, row)
  -- the row's one number: its price, or the level it's for (a quest or drop has no price: the column says which)
  setFit(c.price, u.now and info.price or (RED .. "Lvl " .. info.needLvl .. "|r"))
  c.pct:SetText(W.pctText(u, info.ok))
  local on = listed(u)
  W.tintIcon(c.act.icon, on and TICK or (u.src and DIAMOND or LIST_ICON), u.src and u.src.kind)
  c.bg:SetColorTexture(r, g, b, 0.09)
  c.tried:SetShown(tried == true); c.triedEdge:SetShown(tried == true)
  c.isTried = tried == true
  c.ok, c.baseA = info.ok and true or false, u.now and 1 or 0.7
  c:SetAlpha(c.baseA)
  if c.best then c.best:Hide() end
end

-- Highlight best (user 2026-12-09: "hard to tell for each slot ... is the best upgrade"): of the cells given, the
-- one to get: one you can have and afford now before one you can't, then the biggest +%. It gets a thin gold border
-- and the others fade a little (user 2026-12-09: a heavy gold border and deep fade were too much, and hid which item
-- was tried on; that one keeps its green border and never fades).
local function markBest(cells)
  if PathwayDB.tableBest == false then return end
  local top
  for _, c in ipairs(cells) do
    if c:IsShown() and c.u then
      if not top or (c.ok and not top.ok) or (c.ok == top.ok and (c.u.pct or 0) > (top.u.pct or 0)) then top = c end
    end
  end
  for _, c in ipairs(cells) do
    if c:IsShown() and c.u then
      if c == top then
        if not c.best then c.best = W.border(c, 1); c.best:SetAllPoints(); c.best:SetColor(1, 0.82, 0, 0.7) end
        c.best:SetShown(not c.isTried)
      else
        if c.best then c.best:Hide() end
        if not c.isTried then c:SetAlpha((c.baseA or 1) * 0.6) end
      end
    end
  end
end

-- a slot's best upgrade, for the arrows by its name: the best you can have now and afford, else its best (as the panel's strip)
local function bestOf(row, money)
  local ups = row.ups or {}
  for _, u in ipairs(ups) do if u.now and u.price <= money then return u, true end end
  return ups[1], false
end

-- res, set: what the panel shows (PW:PaintCharacterTab); message: the panel's empty state, if any
-- a saved item in a cell: as any upgrade while it still is one; else its icon greyed, its name and how it stands
-- (gone from the Auction House, or you have better), not tried on by a click; its star takes it off the list
local function paintSavedCell(c, e, st, res, set, color)
  if st.state == "upgrade" and st.row then
    paintCell(c, st.u, res, set, st.row, st.row.slot, color)
    return
  end
  paintCell(c, nil, res, set, {}, nil, color)
  c.empty:SetText("")
  local _, _, _, _, icon = PW.call(C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant, tonumber(tostring(e.key):match("^%d+")))
  c.u, c.slot, c.set = { key = e.key, d = { name = e.name, q = e.q } }, nil, set
  c.icon:Show()
  c.icon.link = PW.linkOf and PW.linkOf(e.key) or nil
  c.icon.tierLines, c.icon.cmpLink, c.icon.wornLink = nil, nil, nil
  c.icon.extra = PW.Saved.StatusText(e, st)
  if SetItemButtonTexture then pcall(SetItemButtonTexture, c.icon, icon or 134400) elseif c.icon.icon then c.icon.icon:SetTexture(icon or 134400) end
  if SetItemButtonDesaturated then pcall(SetItemButtonDesaturated, c.icon, true) end
  setFit(c.name, W.qualityHex(e.q) .. (e.name or "?") .. "|r")
  setFit(c.price, st.state == "gone" and ("|cffff8040Gone|r" .. (e.price and ("  |cff999999last " .. W.money(e.price) .. "|r") or ""))
    or "|cff808080You have better|r")
  c.pct:SetText("")
  c.bg:SetColorTexture(color[1], color[2], color[3], 0.06)
  c.ok, c.baseA = false, 0.8
  c:SetAlpha(0.8)
  c.starShow(false)
  -- sold on the AH: its button still puts it on your list, so it's there when it's back; you have better: none
  local t = PW.Saved.Target(e, st)
  if t then
    c.u = t
    c.act:Show(); W.tintIcon(c.act.icon, listed(t) and TICK or LIST_ICON)
  end
end
-- the saved view's rows (user 2026-12-09: the Saved tab while expanded shows the saved items in the table's columns):
-- a slot with saved items gets as many rows as its fullest column; its name and your best on the first
local function savedRows(set, cols)
  local bySlot = {}
  for _, e in ipairs(PW.Saved.List()) do
    local g = e.slot and W.SLOT_GROUP[e.slot]
    if g then
      local t = bySlot[g] or {}
      bySlot[g] = t
      local k = e.kind or "ah"
      t[k] = t[k] or {}
      t[k][#t[k] + 1] = e
    end
  end
  local out = {}
  for _, g in ipairs(PW.ROW_ORDER) do
    local t = bySlot[g]
    if t then
      local n = 0
      for _, c in ipairs(cols) do n = math.max(n, #(t[c.key] or {})) end
      local real
      for _, r in ipairs(set and set.rows or {}) do if r.group == g then real = r end end
      for k = 1, n do
        out[#out + 1] = { group = g, slot = real and real.slot, worn = real and real.worn, where = real and real.where,
          ups = {}, first = k == 1, saved = t, k = k }
      end
    end
  end
  return out
end

function T.Paint(res, set, message, focusQ)
  fitScale = fitFor()   -- (collapsed too: the Expand button is greyed without room)
  if not open() or not fitScale then if frame then frame:Hide() end return end
  if not frame then build() end
  if frame.SetScale and frame:GetScale() ~= fitScale then frame:SetScale(fitScale) end
  frame:Show()
  W.busy(frame, message == nil and PW.UpgradesSettling())
  local cols = columns()
  local width = SLOT_W + WORN_W + #cols * (CELL_W + GAP)
  frame:SetWidth(LEFT * 2 + width)
  -- the Saved tab: the saved items in the same columns (the small panel stays as it is)
  local savedMode = PW.panelView == "saved" and not message
  local list = savedMode and savedRows(set, cols) or (not message and set and set.rows) or {}
  local n = math.min(#list, MAX_ROWS)
  -- the slot picked at the top (or by its name), if it's still there
  local selRow
  if not savedMode then for _, data in ipairs(list) do if data.group == PW.tableSel then selRow = data end end end
  if not selRow and not savedMode then PW.tableSel = nil end
  -- the picked slot on its own row at the top of the Slot column, level with its options, and every slot below it in
  -- its usual place, the picked one too (user 2026-12-11: rather than moving it up, which reshuffled the column)
  if selRow then
    local shifted = { selRow }
    for _, data in ipairs(list) do shifted[#shifted + 1] = data end
    list = shifted
    n = math.min(#list, MAX_ROWS)   -- (the extra row counted: the last slot was cut off; review 2026-12-11)
  end
  T.selSlot = selRow and selRow.slot or nil
  local fromPanel = not selRow and not savedMode and PW.charShown and W.SLOT_GROUP[PW.charShown]   -- (All: the panel's slot, lit)
  local title = (savedMode and "Saved for later") or (selRow and ((selRow.group == "ranged" and res and res.rangedName) or PW.SLOT_NAMES[selRow.group]) or "All slots")
    .. (set and set.title and (" · " .. set.title) or "")
  if frame.SetTitle then pcall(frame.SetTitle, frame, title) else frame.title:SetText(title) end
  frame.showAll:SetEnabled(selRow ~= nil)
  local headY = HEAD_Y
  -- the same layout either way (user 2026-12-09): the heads, then a row per slot
  heads.slot:ClearAllPoints(); heads.slot:SetPoint("TOPLEFT", LEFT + 2, -headY - 3)
  heads.worn:ClearAllPoints(); heads.worn:SetPoint("TOPLEFT", LEFT + SLOT_W, -headY - 3)
  for i = 1, #COLS do
    local c = cols[i]
    heads[i]:SetShown(c ~= nil)
    if c then
      paintHead(heads[i], c)
      heads[i]:SetWidth(CELL_W)
      heads[i]:ClearAllPoints(); heads[i]:SetPoint("TOPLEFT", LEFT + colX(i), -headY)
    end
  end
  local top = headY + 22
  -- anchored top and bottom, the frame is as tall as the window and panel together: the rows share that height
  local fh = stretched and frame:GetHeight() or 0
  local rowH = ROW_H
  if fh and fh > 0 and n > 0 then rowH = math.max(ROW_H, math.min(ROW_H_MAX, math.floor((fh - top - FOOT) / n) - ROW_SEP)) end
  local fdb = false
  for r, row in ipairs(rows) do
    local data = list[r]
    row:SetShown(data ~= nil and r <= n)
    row:SetHeight(rowH)
    row:ClearAllPoints(); row:SetPoint("TOPLEFT", LEFT, -top - (r - 1) * (rowH + ROW_SEP))
    row.worn:SetHeight(rowH)
    for _, cell in ipairs(row.cells) do cell:SetHeight(rowH) end
    if data and r <= n then
      row.group = data.group
      row:SetWidth(width)
      local shown1 = not savedMode or data.first   -- (saved: a slot's name and your best on its first row only)
      row.label:SetText(shown1 and ((data.group == "ranged" and res and res.rangedName) or PW.SLOT_NAMES[data.group] or data.group) or "")
      paintWorn(row.worn, data)
      -- one slot picked: its name and your best lit, the others greyed (the lists on the right aren't per slot).
      local picked = selRow ~= nil and r == 1   -- (the top row; its usual one below stays plain)
      row.selBg:SetShown(picked or data.group == fromPanel)
      local a = (selRow and not picked) and 0.35 or 1
      row.label:SetAlpha(a); row.arrows:SetAlpha(a)
      local best, ok = bestOf(data, res and res.money or 0)
      row.best, row.n = best, #(data.ups or {})
      if best then
        local t = W.tier(best)
        row.gain = (ok and GREEN or WARN) .. t.label .. "|r"
        W.setArrows(row.arrows, t.n, ok)
      else
        W.setArrows(row.arrows, 0)
      end
      -- the other slots show only their name, to click (user 2026-12-09: their items beside the picked slot's lists
      -- were confusing); the picked one keeps what you have there
      row.worn:SetShown((not selRow or picked) and shown1)
      if savedMode then W.setArrows(row.arrows, 0) end
      -- its border: round the whole row; in the one-slot view round its name and your best only, the picked one
      -- bright and the others faint
      local sc = SLOT_COLOR[data.group] or { 0.8, 0.7, 0.5 }
      local ba = (selRow and not picked) and 0.2 or 0.75
      row.box:SetColor(sc[1], sc[2], sc[3], ba)
      -- (user 2026-12-09: no right side, and no bottom line under the last slot)
      row.box.t[4]:Hide()
      -- (saved: a slot's rows share one border: a line only under its last)
      row.box.t[2]:SetShown(r < n and not (savedMode and list[r + 1] and not list[r + 1].first))
      row.box.t[1]:SetShown(not savedMode or data.first)
      row.box:SetWidth((selRow and LABEL_W or width) + 2 * (EDGE + 1))
      for i, cell in ipairs(row.cells) do
        local c = cols[i]
        cell:SetShown(c ~= nil and not selRow)
        if c and not selRow then
          cell:SetWidth(CELL_W)
          cell:ClearAllPoints(); cell:SetPoint("LEFT", colX(i), 0)
          local e = savedMode and data.saved[c.key] and data.saved[c.key][data.k] or nil
          cell.star.off, cell.savedKey = e ~= nil, e and e.key or nil
          if savedMode then
            if e then paintSavedCell(cell, e, PW.Saved.Status(e), res, set, c.color)
            else paintCell(cell, nil, res, set, data, data.slot, c.color) end
          else
            local u = data.bySource and data.bySource[c.key]
            if u and u.src and u.src.fdb then fdb = true end
            paintCell(cell, u, res, set, data, data.slot, c.color)
          end
        end
      end
      if not selRow and not savedMode then markBest(row.cells) end
    end
  end
  -- one slot: each source's options for it, down its column, a cell per row
  local lists = selRow and selRow.sourceLists or {}
  for i = 1, #COLS do
    local c = cols[i]
    local l = {}
    if selRow and c then
      l = lists[c.key] or (selRow.bySource and selRow.bySource[c.key] and { selRow.bySource[c.key] }) or {}
    end
    for k, cell in ipairs(slotView.cols[i]) do
      -- a column with nothing shows one empty cell; the others only as many as it has (no more than the rows)
      local show = selRow ~= nil and c ~= nil and k <= math.max(n, 1) and (k <= #l or (k == 1 and #l == 0))
      cell:SetShown(show)
      if show then
        cell:SetSize(CELL_W, rowH)
        cell:ClearAllPoints(); cell:SetPoint("TOPLEFT", frame, "TOPLEFT", LEFT + colX(i), -top - (k - 1) * (rowH + ROW_SEP))
        local u = l[k]
        if u and u.src and u.src.fdb then fdb = true end
        paintCell(cell, u, res, set, selRow, selRow.slot, c.color)
      end
    end
  end
  -- the columns' outlines: from the heading down to the last row (in a slot, its column's last option)
  for i = 1, #COLS do
    local c, b = cols[i], frame.colBox[i]
    local rowsDown = n
    if selRow and c then
      rowsDown = 0
      for k, cell in ipairs(slotView.cols[i]) do if cell:IsShown() then rowsDown = k end end
    end
    b:SetShown(c ~= nil and rowsDown > 0)
    if c and rowsDown > 0 then
      b:SetColor(c.color[1], c.color[2], c.color[3], 0.3)
      b:ClearAllPoints()
      b:SetPoint("TOPLEFT", frame, "TOPLEFT", LEFT + colX(i) - 2, -headY + 2)
      b:SetSize(CELL_W + 4, (top - headY) + rowsDown * (rowH + ROW_SEP) - ROW_SEP + 2)
    end
  end
  if selRow then markBest(slotView.all) end
  if frame.bestBtn.SetChecked then frame.bestBtn:SetChecked(PathwayDB.tableBest ~= false) end
  if not stretched then frame:SetHeight(top + math.max(n, 1) * (rowH + ROW_SEP) + FOOT) end
  -- the bar's line (user 2026-12-09: a short intro to the view, in place of the hint at the foot)
  local slotName = selRow and ((selRow.group == "ranged" and res and res.rangedName) or PW.SLOT_NAMES[selRow.group])
  frame.showAll:SetEnabled(selRow ~= nil and not savedMode)
  -- the gear focus question: in place of the heads and rows
  if frame.focus:Paint(focusQ) then
    frame.focus:ClearAllPoints()
    frame.focus:SetPoint("TOPLEFT", LEFT, -(BAR_Y + 40)); frame.focus:SetPoint("RIGHT", frame, "RIGHT", -LEFT, 0)
    frame.focus:SetHeight(200)
    heads.slot:Hide(); heads.worn:Hide()
    for i = 1, #COLS do heads[i]:Hide(); frame.colBox[i]:Hide() end
    if frame:GetHeight() < BAR_Y + 40 + 200 + FOOT then frame:SetHeight(BAR_Y + 40 + 200 + FOOT) end
  else
    heads.slot:Show(); heads.worn:Show()
  end
  frame.intro:SetShown(not focusQ)
  frame.intro:SetText(message
    or (savedMode and (n == 0 and "Nothing saved yet: click the star on an upgrade to keep it here."
      or "What you've saved, by slot and where it comes from. Click one to try it on; its star takes it off the list."))
    or (n == 0 and "Nothing to show yet.")
    or (selRow and ("Every " .. tostring(slotName):lower() .. " upgrade, by where it comes from. Click one to try it on.")
    or "Each slot's best upgrade from every source. Click a slot for more, an item to try it on."))
  -- ForeverDB's credit, always, once for the whole view (user 2026-12-18: not on every tooltip)
  frame.note:SetText(W.FDB_CREDIT)
end

-- open or close (on: true / false / nil to flip); remembered between sessions
-- what carries over (user 2026-12-09): expanding always opens on All, with the slot the panel was showing lit;
-- collapsing takes the panel to the slot picked in the expanded view, or (picked nothing: All) back where it was
function T.Toggle(on)
  if on == nil then on = not T.Showing() end
  if on and not T.HasRoom() then return end   -- (the Expand button is greyed then, its tooltip says why)
  if on then T.HookWindows() end
  if on and not open() then PW.tableSel = nil
  elseif not on and open() and PW.tableSel and T.selSlot then PW.charSel = T.selSlot end
  PathwayDB.tableOpen = on and true or nil
  if not on and frame then frame:Hide() end
  PW:PaintCharacterTab()   -- (closed: the panel's own slot list comes back)
end
function T.Frame() return frame end
-- a slot clicked on the Character window while the table shows: that slot opens in it (rings and trinkets by their
-- own slot; user 2026-12-11: straight from another slot)
function T.SelectSlot(slot)
  if not (open() and frame and frame:IsShown()) then return end
  local set = PW.result and PW.result.sets and PW.result.sets[PW.setIndex or 1]
  for _, data in ipairs(set and set.rows or {}) do if data.slot == slot then PW.tableSel = data.group return end end
end

---------------------------------------------------------------------------
-- layering (user 2026-12-10: "I don't like the auto collapsing anymore"; it collapsed on another window, then when
-- there was no room beside the Character window). Never collapses on its own now. It opens on top of other windows
-- (expanding, or the Character window opening with it expanded); a window opened after it goes over it; a click on it,
-- the Character window or Pathway's panel brings it back in front, a click on another window puts it behind.
-- A window: one of the game's panels (UIPanelWindows), one Escape closes (UISpecialFrames: most addons' windows), a
-- bag, or a vendor, trainer, bank, mail or Auction House opening.
---------------------------------------------------------------------------
function T.SetLayer(front)
  if not frame then return end
  local want = front and FRONT or BACK
  if frame:GetFrameStrata() ~= want then
    frame:SetFrameStrata(want)
    if PW.CT.Redock then PW.CT.Redock() end   -- (the build tabs and buttons on its top bar follow it)
  end
  if PW.CT.SideBehind then PW.CT.SideBehind(not front) end   -- (the window's side tabs under it while it's behind)
  if front and frame.Raise then frame:Raise() end
end
function T.InFront() return frame ~= nil and frame:GetFrameStrata() == FRONT end
-- whether a frame is part of Pathway's Character window app: the view, the Character window, Pathway's panel
local function ours(f)
  local cf, pane = PW.W.G("CharacterFrame"), PW.W.G("PathwayUpgradesPane")
  local n = 0
  while type(f) == "table" and n < 50 do
    if f == frame or (cf and f == cf) or (pane and f == pane) then return true end
    f = f.GetParent and f:GetParent() or nil
    n = n + 1
  end
  return false
end
T.Ours = ours
-- a click anywhere: on ours, in front; on another window, behind (the game world: as it was)
function T.OnClickAnywhere()
  if not (frame and frame:IsVisible()) then return end
  local foci = rawget(_G, "GetMouseFoci")
  local focus = (type(foci) == "function" and (foci() or {})[1]) or (rawget(_G, "GetMouseFocus") and GetMouseFocus()) or nil
  if not focus then return end
  if ours(focus) then T.SetLayer(true)
  elseif focus ~= rawget(_G, "WorldFrame") then T.SetLayer(false) end
end
PW:On("GLOBAL_MOUSE_DOWN", function() T.OnClickAnywhere() end)
-- a window opening after it: behind
local function behind() if frame and frame:IsVisible() then T.SetLayer(false) end end
local hookedShow = {}
local function hookShow(name)
  if type(name) ~= "string" or hookedShow[name] then return end
  local f = PW.W.G(name)
  if type(f) ~= "table" or not f.HookScript or f == frame or ours(f) then return end
  hookedShow[name] = true
  f:HookScript("OnShow", behind)
end
function T.HookWindows()
  for _, n in ipairs(UISpecialFrames or {}) do pcall(hookShow, n) end
  for n in pairs(UIPanelWindows or {}) do pcall(hookShow, n) end
  for i = 1, 13 do pcall(hookShow, "ContainerFrame" .. i) end
end
PW:On("PLAYER_LOGIN", function() T.HookWindows() end)
PW:On("ADDON_LOADED", function() T.HookWindows() end)   -- (windows that come with an addon or a game part loading later)
for _, ev in ipairs({ "MERCHANT_SHOW", "AUCTION_HOUSE_SHOW", "BANKFRAME_OPENED", "MAIL_SHOW", "GOSSIP_SHOW", "TRAINER_SHOW",
  "TRADE_SKILL_SHOW", "CRAFT_SHOW", "QUEST_DETAIL", "QUEST_GREETING", "TAXIMAP_OPENED", "TRADE_SHOW", "GUILDBANKFRAME_OPENED" }) do
  PW:On(ev, behind)
end

local function rect(f)
  local l, r, t, b = f.GetLeft and f:GetLeft(), f.GetRight and f:GetRight(), f.GetTop and f:GetTop(), f.GetBottom and f:GetBottom()
  if not (l and r and t and b) then return end
  local sc = f.GetEffectiveScale and f:GetEffectiveScale() or 1
  return l * sc, r * sc, t * sc, b * sc
end
local BAGS = {}   -- (for /pw room)
for i = 1, 13 do BAGS[i] = "ContainerFrame" .. i end
-- whether there's no room for it beside the Character window (/pw room only: it no longer collapses, user 2026-12-10)
function T.Blocker()
  if not (frame and frame:IsVisible()) then return end
  local l = rect(frame)
  if not l then return end
  -- no room beside the Character window (user 2026-12-09 /pw room: Professions took the left, the Character window
  -- moved to the middle, and the screen's edge pushed this back over it): it starts well left of the window's edge
  local cf = PW.W.G("CharacterFrame")
  local cr
  if cf then local _; _, cr = rect(cf) end   -- (not "cf and rect(cf)": that keeps only the first value)
  if cr and l < cr - MIN_OVERLAP then return cf, "CharacterFrame", true end
end
local function windowName(f, name)
  local tt = f.TitleText or f.TitleContainer and f.TitleContainer.TitleText or f.title
  local s = type(tt) == "table" and tt.GetText and tt:GetText()
  if type(s) == "string" and s ~= "" then return s end
  return (name:gsub("Frame%d*$", ""):gsub("(%l)(%u)", "%1 %2"))
end
-- /pw room: the expanded view's place and every window it checks that's showing, with how much they overlap
function T.RoomReport()
  if not (frame and frame:IsVisible()) then return "the expanded view isn't open" end
  local l, r, t, b = rect(frame)
  if not l then return "the expanded view has no position yet" end
  local out = { at = time(), me = { l, r, t, b }, shown = {} }
  local seen = {}
  local function look(n)
    if type(n) ~= "string" or seen[n] then return end
    seen[n] = true
    local ok, err = pcall(function()
      local f = PW.W.G(n)
      if type(f) ~= "table" or not (f.IsVisible and f:IsVisible()) then return end
      local l2, r2, t2, b2 = rect(f)
      out.shown[#out.shown + 1] = { name = n, rect = l2 and { l2, r2, t2, b2 } or nil, alpha = f.GetAlpha and f:GetAlpha(),
        overlapX = l2 and (math.min(r, r2) - math.max(l, l2)) or nil, overlapY = l2 and (math.min(t, t2) - math.max(b, b2)) or nil }
    end)
    if not ok then out.shown[#out.shown + 1] = { name = n, error = tostring(err) } end
  end
  for _, n in ipairs(UISpecialFrames or {}) do look(n) end
  for n in pairs(UIPanelWindows or {}) do look(n) end
  for _, n in ipairs(BAGS) do look(n) end
  local f, name, noRoom = T.Blocker()
  out.blocker = noRoom and "no room beside the Character window" or name
  return out
end
-- room coming or going while it's open (a window on the Character window's left opening or closing): four times a
-- second, only while Pathway's panel is showing
local watch = CreateFrame("Frame")
local since = 0
watch:SetScript("OnUpdate", function(_, dt)
  since = since + (dt or 0)
  if since < 0.25 then return end
  since = 0
  local pane = PW.W.G("PathwayUpgradesPane")
  if not (pane and pane:IsVisible()) then return end
  local now = fitFor()
  if now == fitScale then return end
  -- (collapsed, only room coming or going matters: the Expand button)
  local was = fitScale
  fitScale = now
  if open() or (was == nil) ~= (now == nil) then PW:PaintCharacterTab() end
end)
T.Watch = watch
-- (never collapses on its own any more: T.SetLayer)
function T.MakeRoom() return false end

---------------------------------------------------------------------------
-- the Upgrades panel while the expanded view is open (user 2026-12-09, ideas 1-3): a line at the top (what to do,
-- or what you're trying on adds up to), the item you last picked in detail on the left, and what you're trying on
-- grouped by source on the right, each group with its total and one button for all of it
---------------------------------------------------------------------------
local panel
local INTRO = "Click an upgrade to try it on: what it adds up to, its details and where to get it show here."
local LINE_H = 17
local INSET_Y = -47      -- where the panel's inner border starts while expanded (from the panel template's top; it's -60)
local WHEEL = 2 * LINE_H -- how far one turn of the mouse wheel scrolls the groups

-- the upgrade behind something you're trying on (the try-on keeps only its item, price and source)
local function findUp(row, key)
  if not row then return end
  for _, u in ipairs(row.ups or {}) do if u.key == key then return u end end
  for _, l in pairs(row.sourceLists or {}) do for _, u in ipairs(l) do if u.key == key then return u end end end
  for _, u in pairs(row.bySource or {}) do if u.key == key then return u end end
end

-- an upgrade's stats against your best there: the changes that matter most to the build first
local function statLines(u, row, w)
  local new, old = u.d and u.d.stats or {}, row and row.worn and row.worn.stats or {}
  local diffs = {}
  for k in pairs(PW.WEIGHT_NAMES) do
    local dlt = (new[k] or 0) - (old[k] or 0)
    if math.abs(dlt) >= 0.05 then diffs[#diffs + 1] = { k = k, d = dlt, v = math.abs(dlt * ((w and w[k]) or 0)) } end
  end
  table.sort(diffs, function(a, b) if a.v ~= b.v then return a.v > b.v end return math.abs(a.d) > math.abs(b.d) end)
  local out = {}
  for i = 1, math.min(#diffs, 6) do
    local x = diffs[i]
    local name = PW.WEIGHT_NAMES[x.k]:gsub(" %(per 1%%%)", "")
    local num = (math.floor(x.d * 10 + 0.5) / 10)
    local s = (x.d > 0 and "+" or "") .. tostring(num):gsub("%.0$", "") .. ((x.k == "hit" or x.k == "crit") and "%" or "")
    out[#out + 1] = (x.d > 0 and GREEN or RED) .. s .. " " .. name .. "|r"
  end
  return out
end

local function sourceKey(u) return u.src and u.src.kind or "ah" end

local function buildPanel(pane)
  panel = CreateFrame("Frame", nil, pane)
  panel:SetPoint("TOPLEFT", pane, "TOPLEFT", 14, -30)
  panel:SetPoint("BOTTOMRIGHT", pane, "BOTTOMRIGHT", -14, 30)
  -- the top line, small and on the left; Remove all on its right (user 2026-12-09)
  panel.removeAll = W.button(panel, 90, 20, "Remove all")
  panel.removeAll:SetPoint("TOPRIGHT", 0, 3)
  panel.removeAll:SetScript("OnClick", function() PW.ClearTryOn() end)
  panel.removeAll:SetScript("OnEnter", function(self)
    PW.TipOwner(self); GameTooltip:SetText("Take off everything you're trying on")
    GameTooltip:Show()
  end)
  panel.removeAll:SetScript("OnLeave", function() GameTooltip:Hide() end)
  panel.head = text(panel, "GameFontNormalSmall"); panel.head:SetPoint("TOPLEFT", 0, -2)
  panel.head:SetPoint("RIGHT", panel.removeAll, "LEFT", -8, 0)
  -- the panel template's inner border sits under the top bar (-60); here it moves up under the line above (user
  -- 2026-12-09 screenshot: it cut through the groups' first heading), and goes back when the view collapses
  local inset = PW.W.tbl(pane.Inset)
  if inset and inset.GetNumPoints and inset.GetPoint then
    panel.inset, panel.insetPts = inset, {}
    for i = 1, inset:GetNumPoints() or 0 do panel.insetPts[i] = { inset:GetPoint(i) } end
  end
  -- the picked item, in detail (left)
  local d = CreateFrame("Frame", nil, panel)
  d:SetPoint("TOPLEFT", 0, INSET_Y + 30 - 7); d:SetPoint("BOTTOMLEFT", 0, 0); d:SetWidth(296)   -- (the panel is 30 down)
  d.bg = d:CreateTexture(nil, "BACKGROUND"); d.bg:SetAllPoints(); d.bg:SetColorTexture(1, 1, 1, 0.04)
  d.icon = PW.CT.itemButton(d, 30); d.icon:SetPoint("TOPLEFT", 6, -6); d.icon.noCompare = true
  -- every word shown (user 2026-12-09: "all information you need", no "..."): the lines wrap, each one below the
  -- last; the name and where-from beside the icon, then the gain, then the stats
  d.name = text(d, "GameFontHighlight"); d.name:SetPoint("TOPLEFT", 42, -8); d.name:SetPoint("RIGHT", -6, 0)
  d.where = text(d, "GameFontHighlightSmall"); d.where:SetPoint("TOPLEFT", d.name, "BOTTOMLEFT", 0, -3); d.where:SetPoint("RIGHT", -6, 0)
  -- (the gain under the icon or the where-from line, whichever ends lower)
  d.under = CreateFrame("Frame", nil, d); d.under:SetSize(1, 1)
  d.size = text(d, "GameFontHighlightSmall"); d.size:SetPoint("TOPLEFT", d.under, "BOTTOMLEFT", 0, -8); d.size:SetPoint("RIGHT", -6, 0)
  for _, fs in ipairs({ d.name, d.where, d.size }) do fs:SetWordWrap(true); if fs.SetNonSpaceWrap then fs:SetNonSpaceWrap(true) end end
  d.stats = {}
  for i = 1, 6 do
    local s = text(d, "GameFontHighlightSmall")
    s:SetPoint("TOPLEFT", d.size, "BOTTOMLEFT", ((i - 1) % 2) * 144, -8 - math.floor((i - 1) / 2) * 15); s:SetWidth(140)
    d.stats[i] = s
  end
  d.btn = W.button(d, 150, 22, "")
  d.btn:SetPoint("BOTTOMLEFT", 6, 6)
  d.btn:SetScript("OnClick", function() if d.u then cellAction(d) end end)
  panel.detail = d
  -- what you're trying on, by source (right)
  -- (user 2026-12-09: scrolls with the mouse wheel when there's more than fits, a thin bar on its right showing where)
  local g = CreateFrame("ScrollFrame", nil, panel)
  g:SetPoint("TOPLEFT", d, "TOPRIGHT", 10, 0); g:SetPoint("BOTTOMRIGHT", 0, 0)
  g.child = CreateFrame("Frame", nil, g)
  g.child:SetSize(300, 10)
  if g.SetScrollChild then g:SetScrollChild(g.child) end
  g.heads, g.lines = {}, {}
  g.scroll, g.max = 0, 0
  g.bar = g:CreateTexture(nil, "OVERLAY"); g.bar:SetWidth(3); g.bar:SetColorTexture(1, 0.82, 0, 0.5)
  g.track = g:CreateTexture(nil, "ARTWORK"); g.track:SetWidth(3); g.track:SetColorTexture(1, 1, 1, 0.08)
  g.track:SetPoint("TOPRIGHT", 0, 0); g.track:SetPoint("BOTTOMRIGHT", 0, 0)
  function g.ScrollTo(y)
    g.scroll = math.max(0, math.min(g.max, math.floor(y + 0.5)))
    if g.SetVerticalScroll then g:SetVerticalScroll(g.scroll) end
    local h = g.room or 0
    if g.max > 0 and h > 0 then
      local bh = math.max(16, math.floor(h * h / (h + g.max)))
      g.bar:SetHeight(bh)
      g.bar:ClearAllPoints(); g.bar:SetPoint("TOPRIGHT", g, "TOPRIGHT", 0, -math.floor((h - bh) * g.scroll / g.max))
    end
  end
  if g.EnableMouseWheel then g:EnableMouseWheel(true) end
  g:SetScript("OnMouseWheel", function(_, delta) g.ScrollTo(g.scroll - delta * WHEEL) end)
  panel.groups = g
  panel:Hide()
end

local function groupHead(g, i)
  local h = g.heads[i]
  if h then return h end
  h = CreateFrame("Frame", nil, g.child)
  h:SetHeight(22)
  h.text = text(h, "GameFontNormalSmall"); h.text:SetPoint("LEFT", 2, 0)
  h.line = h:CreateTexture(nil, "ARTWORK"); h.line:SetHeight(2); h.line:SetPoint("BOTTOMLEFT", 0, 0); h.line:SetPoint("BOTTOMRIGHT", 0, 0)
  h.btn = W.button(h, 130, 18, "")
  h.btn:SetPoint("RIGHT", 0, 1)
  h.btn:SetScript("OnClick", function()
    for _, it in ipairs(h.items or {}) do act(it.u, true) end
    PW:Changed()
  end)
  g.heads[i] = h
  return h
end
local function groupLine(g, i)
  local l = g.lines[i]
  if l then return l end
  l = CreateFrame("Button", nil, g.child)
  l:SetHeight(LINE_H)
  l.sel = l:CreateTexture(nil, "BACKGROUND"); l.sel:SetAllPoints(); l.sel:SetColorTexture(1, 0.82, 0, 0.14)
  l.hl = l:CreateTexture(nil, "HIGHLIGHT"); l.hl:SetAllPoints(); l.hl:SetColorTexture(1, 1, 1, 0.08)
  -- a "-" before the icon takes it off (user 2026-12-09: quick removal)
  l.minus = CreateFrame("Button", nil, l)
  l.minus:SetSize(14, 14); l.minus:SetPoint("LEFT", 2, 0)
  l.minus:SetNormalTexture("Interface\\Buttons\\UI-MinusButton-Up")
  l.minus:SetPushedTexture("Interface\\Buttons\\UI-MinusButton-Down")
  l.minus:SetHighlightTexture("Interface\\Buttons\\UI-PlusButton-Hilight", "ADD")
  l.minus:SetScript("OnClick", function() if l.slot then PW:TryOn(l.slot, nil) end end)
  l.minus:SetScript("OnEnter", function(self)
    PW.TipOwner(self); GameTooltip:SetText("Remove Item"); GameTooltip:Show()
  end)
  l.minus:SetScript("OnLeave", function() GameTooltip:Hide() end)
  l.icon = l:CreateTexture(nil, "ARTWORK"); l.icon:SetSize(LINE_H - 2, LINE_H - 2); l.icon:SetPoint("LEFT", 19, 0)
  l.num = text(l, "GameFontHighlightSmall", "RIGHT"); l.num:SetPoint("RIGHT", -2, 0)
  l.name = text(l, "GameFontHighlightSmall"); l.name:SetPoint("LEFT", LINE_H + 21, 0); l.name:SetPoint("RIGHT", l.num, "LEFT", -6, 0)
  -- click: its details on the left
  l:SetScript("OnClick", function(self) PW.panelPick = self.slot; PW:PaintCharacterTab() end)
  g.lines[i] = l
  return l
end

-- pane: the Upgrades panel; show: whether the expanded view is open (and the panel isn't showing a message)
local function placeInset(up)
  local inset = panel and panel.inset
  if not inset or panel.insetUp == up then return end
  panel.insetUp = up
  inset:ClearAllPoints()
  for _, p in ipairs(panel.insetPts) do
    local pt, rel, rp, x, y = p[1], p[2], p[3], p[4], p[5]
    if up and pt and pt:find("^TOP") then y = INSET_Y end
    inset:SetPoint(pt, rel, rp, x, y)
  end
end
-- low: the tabs are on the panel (the collapsed view's Preview tab): it starts under them, the inner border stays
function T.PaintPanel(pane, res, set, show, low)
  if not show then if panel then panel:Hide(); placeInset(false) end return end
  if not panel then buildPanel(pane) end
  panel:Show()
  panel:ClearAllPoints()
  panel.low = low and true or false
  panel:SetPoint("TOPLEFT", pane, "TOPLEFT", 14, low and -62 or -30)
  panel:SetPoint("BOTTOMRIGHT", pane, "BOTTOMRIGHT", -14, 30)
  placeInset(not low)
  -- what you're trying on, with the upgrade behind each
  local items = {}
  for slot, p in pairs(PW.preview) do
    if p.d then
      local row = W.rowFor(set, slot)
      local u = findUp(row, p.key) or { key = p.key, d = p.d, price = p.price, src = p.src, now = true }
      items[#items + 1] = { slot = slot, u = u, row = row }
    end
  end
  table.sort(items, function(a, b) return a.slot < b.slot end)
  local d, g = panel.detail, panel.groups
  panel.removeAll:SetShown(#items > 0)
  if #items == 0 then
    panel.head:SetText(INTRO)
    d:Hide(); g:Hide()
    PW.panelPick = nil
    return
  end
  -- the top line: how many, how much better, what it costs of your gold (idea 2)
  local pct, cost, money = 0, 0, res and res.money or 0
  for _, it in ipairs(items) do
    pct = pct + (it.u.pct or 0)
    if not it.u.src or it.u.src.kind == "vendor" then cost = cost + (it.u.price or 0) end
  end
  local afford = cost <= money
  panel.head:SetText(("Trying on %d item%s: about %s for %s. %s"):format(#items, #items == 1 and "" or "s",
    W.pctText({ pct = pct }, true), set and set.title or "this build",
    cost > 0 and ((afford and "" or RED) .. "Costs " .. W.money(cost) .. " of your " .. W.money(money) .. (afford and "" or "|r"))
      or "Nothing to buy."))
  -- the item in detail: the one picked from the list, else the last one tried on (idea 3)
  local pick
  for _, it in ipairs(items) do if it.slot == PW.panelPick then pick = it end end
  if not pick then
    for _, it in ipairs(items) do if it.slot == PW.lastTryOn then pick = it end end
    pick = pick or items[#items]
  end
  PW.panelPick = pick.slot
  local u, row = pick.u, pick.row
  d:Show()
  d.u, d.slot = u, pick.slot
  d.icon.link = u.d.link
  W.setCompare(d.icon, row)
  if SetItemButtonTexture then pcall(SetItemButtonTexture, d.icon, u.d.icon or 134400) elseif d.icon.icon then d.icon.icon:SetTexture(u.d.icon or 134400) end
  if SetItemButtonQuality then pcall(SetItemButtonQuality, d.icon, u.d.q, u.d.link) end
  d.name:SetText(W.qualityHex(u.d.q) .. u.d.name .. "|r")
  local info = row and PW.UpgradeInfo(u, res, set, row)
  local where = u.src and PW.World.Short(u.src) or ("Auction House" .. (info and (" · " .. info.price) or ""))
  if u.src and u.src.kind == "vendor" and info then where = where .. " · " .. info.price end
  if info and not u.now then where = where .. "  " .. RED .. "for level " .. info.needLvl .. "|r" end
  d.where:SetText(where)
  local function h(fs) return (fs.GetStringHeight and fs:GetStringHeight()) or 0 end
  d.under:ClearAllPoints()
  d.under:SetPoint("TOPLEFT", d, "TOPLEFT", 8, -math.max(36, math.ceil(8 + h(d.name) + 3 + h(d.where))) + 1)
  local ok = info and info.ok
  d.size:SetText(W.pctText(u, ok) .. " gear" .. (u.over and row and row.worn and ("  ·  +" .. u.over .. "% over " .. row.worn.name) or ""))
  local sl = statLines(u, row, set and set.w)
  for i, s in ipairs(d.stats) do s:SetText(sl[i] or "") end
  if #sl == 0 then d.stats[1]:SetText("|cff808080No stat changes known.|r") end
  d.btn:SetText(actionLabel(u))
  local fs = d.btn.GetFontString and d.btn:GetFontString()
  local tw = fs and fs.GetStringWidth and fs:GetStringWidth() or 0
  d.btn:SetWidth(math.max(120, math.floor((tw or 0) + 24)))
  -- the groups (idea 1): a head per source with its total and one button, then its items
  g:Show()
  local room = math.floor(((g.GetHeight and g:GetHeight() or 0) > 0 and g:GetHeight() or 180))
  local gw = (g.GetWidth and g:GetWidth() or 0) > 0 and g:GetWidth() or 300
  g.child:SetWidth(gw - 8)   -- (room on the right for the scroll bar)
  local y, hi, li = 0, 0, 0
  for _, c in ipairs(COLS) do
    local its = {}
    for _, it in ipairs(items) do if sourceKey(it.u) == c.key then its[#its + 1] = it end end
    if #its > 0 then
      do
        hi = hi + 1
        local h = groupHead(g, hi)
        h.items = its
        local total = 0
        local allDone = true
        for _, it in ipairs(its) do
          total = total + (it.u.price or 0)
          if not listed(it.u) then allDone = false end
        end
        local r, gg, b = c.color[1], c.color[2], c.color[3]
        h.text:SetText(c.label .. "  |cffe6e6e6" .. ((c.key == "ah" or c.key == "vendor") and total > 0 and W.money(total) or (#its .. (#its == 1 and " item" or " items"))) .. "|r")
        h.text:SetTextColor(r, gg, b)
        h.line:SetColorTexture(r, gg, b, 0.8)
        local ah = c.key == "ah"
        h.btn:SetText(allDone and (ah and "All on AH list" or "Waypoints added") or (ah and "Add all to AH list" or "Add all waypoints"))
        h.btn:SetEnabled(not allDone)
        h:ClearAllPoints(); h:SetPoint("TOPLEFT", g.child, "TOPLEFT", 0, -y); h:SetPoint("RIGHT", g.child, "RIGHT", 0, 0)
        h:Show()
        y = y + 24
        for _, it in ipairs(its) do
          do
            li = li + 1
            local l = groupLine(g, li)
            l.slot = it.slot
            l.icon:SetTexture(it.u.d.icon or 134400)
            setFit(l.name, W.qualityHex(it.u.d.q) .. it.u.d.name .. "|r")
            local inf = it.row and PW.UpgradeInfo(it.u, res, set, it.row)
            l.num:SetText(inf and (it.u.now and inf.price or (RED .. "Lvl " .. inf.needLvl .. "|r")) or "")
            l.sel:SetShown(it.slot == PW.panelPick)
            l:ClearAllPoints(); l:SetPoint("TOPLEFT", g.child, "TOPLEFT", 0, -y); l:SetPoint("RIGHT", g.child, "RIGHT", 0, 0)
            l:Show()
            y = y + LINE_H
          end
        end
        y = y + 4
      end
    end
  end
  for i = hi + 1, #g.heads do g.heads[i]:Hide() end
  for i = li + 1, #g.lines do g.lines[i]:Hide() end
  -- scroll: as far as the list runs past the room; the bar only when it does
  g.child:SetHeight(math.max(y, 1))
  g.room, g.max = room, math.max(0, y - room)
  g.bar:SetShown(g.max > 0); g.track:SetShown(g.max > 0)
  g.ScrollTo(g.scroll)
end
function T.Panel() return panel end   -- (for tests)
-- (for tests) the one-slot view's cells by column
function T.SlotCells() return slotView and slotView.cols end
