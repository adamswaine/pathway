-- Small UI helpers shared by the window (UI.lua) and the Character window's Upgrades tab (CharacterTab.lua):
-- Blizzard templates with a fallback, text that steps down a font size instead of ending in "...", money, item
-- quality colours, slot names and the advice row for a slot.
local _, NS = ...
local PW = NS.PW
local call = PW.call
local W = {}
PW.W = W

W.GREEN, W.WARN, W.RED, W.GREY = "|cff20ff20", "|cffffd100", "|cffff4040", "|cff9d9d9d"

function W.tbl(x) return type(x) == "table" and x or nil end
function W.G(name) return W.tbl(rawget(_G, name)) end

-- a frame from the first template this client has, or a plain one; second value: the template used
function W.tryCreate(kind, name, parent, templates)
  for _, t in ipairs(templates) do
    local ok, fr = pcall(CreateFrame, kind, name, parent, t)
    if ok and fr then return fr, t end
  end
  return CreateFrame(kind, name, parent), nil
end

-- Blizzard font objects; too-long text steps down to smaller ones instead of "..."
local SMALLER = { GameFontHighlight = "GameFontHighlightSmall", GameFontHighlightSmall = "GameFontHighlightExtraSmall",
  GameFontNormal = "GameFontNormalSmall", GameFontNormalSmall = "GameFontNormalTiny", GameFontNormalLarge = "GameFontNormal",
  GameFontDisableSmall = "GameFontDisableTiny" }
W.SMALLER = SMALLER   -- (pages add their own fonts' smaller sizes)
function W.text(parent, fontObject, justify)
  local fs = parent:CreateFontString(nil, "OVERLAY", fontObject or "GameFontHighlight")
  fs:SetJustifyH(justify or "LEFT")
  fs:SetWordWrap(false)
  fs.pwFont = fontObject or "GameFontHighlight"
  return fs
end
function W.setFit(fs, s)
  fs:SetFontObject(fs.pwFont)
  fs:SetText(s or "")
  local w = fs:GetWidth() or 0
  if w <= 0 then return true end
  local measure = fs.GetUnboundedStringWidth or fs.GetStringWidth
  local obj = fs.pwFont
  for _ = 1, 2 do
    if (measure(fs) or 0) <= w + 0.5 then return true end
    obj = SMALLER[obj or ""]
    if not obj or not _G[obj] then return false end
    fs:SetFontObject(obj)
    fs:SetText(s)
  end
  return (measure(fs) or 0) <= w + 0.5   -- false: still too long, even two sizes smaller
end

-- money with the game's coin icons (user 2026-12-06: "g s c" letters didn't match the game's own pages; this client
-- has no GetCoinTextureString, so the icons are put in here: the textures the game's money frames use). Like PW.coins:
-- gold and silver when there's gold, silver and copper below that.
local GOLD, SILVER, COPPER = "|TInterface\\MoneyFrame\\UI-GoldIcon:0:0:2:0|t", "|TInterface\\MoneyFrame\\UI-SilverIcon:0:0:2:0|t",
  "|TInterface\\MoneyFrame\\UI-CopperIcon:0:0:2:0|t"
function W.money(c)
  if not c then return "?" end
  local a = math.floor(math.abs(c) + 0.5)
  local g, sv, cp = math.floor(a / 10000), math.floor(a / 100) % 100, a % 100
  local s
  if g > 0 then s = g .. GOLD .. (sv > 0 and (" " .. sv .. SILVER) or "")   -- (no zero parts, as the game shows money)
  elseif sv > 0 then s = sv .. SILVER .. (cp > 0 and (" " .. cp .. COPPER) or "")
  else s = cp .. COPPER end
  return (c < 0 and a > 0 and "-" or "") .. s
end

function W.qualityHex(q)
  local c = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q or 1]
  if c and c.hex then return c.hex end
  local fallback = { [0] = "|cff9d9d9d", [1] = "|cffffffff", [2] = "|cff1eff00", [3] = "|cff0070dd", [4] = "|cffa335ee", [5] = "|cffff8000" }
  return fallback[q or 1] or "|cffffffff"
end

-- a weight or other short number: 1, 0.8, 0.65 (no trailing zeros)
function W.shortNum(x) return (("%.2f"):format(x):gsub("0+$", ""):gsub("%.$", "")) end

-- equipment slots: the advice group each belongs to, and its name
W.SLOT_GROUP = { [1] = "head", [2] = "neck", [3] = "shoulder", [15] = "back", [5] = "chest", [9] = "wrist",
  [10] = "hands", [6] = "waist", [7] = "legs", [8] = "feet", [11] = "ring", [12] = "ring", [13] = "trinket",
  [14] = "trinket", [16] = "weapons", [17] = "offhand", [18] = "ranged" }
W.SLOT_LABEL = { [1] = "Head", [2] = "Neck", [3] = "Shoulders", [15] = "Back", [5] = "Chest", [4] = "Shirt",
  [19] = "Tabard", [9] = "Wrists", [10] = "Hands", [6] = "Waist", [7] = "Legs", [8] = "Feet", [11] = "Ring",
  [12] = "Ring", [13] = "Trinket", [14] = "Trinket", [16] = "Main hand", [17] = "Off hand", [18] = "Ranged" }

-- a build's advice row for an equipment slot
function W.rowFor(set, slot)
  local g = W.SLOT_GROUP[slot]
  for _, row in ipairs(set and set.rows or {}) do if row.group == g then return row end end
end


---------------------------------------------------------------------------
-- the shared look of Settings and the Upgrades panel: the game's own Blizzard pieces (2026-12-04: the user prefers
-- the classic Blizzard UI to the custom flat style tried before). Buttons are UIPanelButtonTemplate, tabs the
-- game's tab buttons, choices radio buttons and checkboxes, and settings are grouped in inset boxes under a header
-- banner like the Character window's "General".
---------------------------------------------------------------------------
local BS = string.char(92)
local I = "Interface" .. BS .. "Icons" .. BS
W.ACT_ICON = { quest = I .. "INV_Misc_Map_01", dungeon = I .. "INV_Misc_Bone_HumanSkull_01",
  aoe = I .. "Spell_Fire_SelfDestruct", raid = I .. "INV_Misc_Head_Dragon_01" }
W.SPEC_ICON = {
  MAGE = { arcane = "Spell_Holy_MagicalSentry", fire = "Spell_Fire_FireBolt02", frost = "Spell_Frost_FrostBolt02" },
  HUNTER = { bm = "Ability_Hunter_BeastTaming", mm = "Ability_Marksmanship", sv = "Ability_Hunter_SwiftStrike" },
  WARRIOR = { arms = "Ability_Rogue_Eviscerate", fury = "Ability_Warrior_InnerRage", prot = "INV_Shield_06" },
  PALADIN = { holy = "Spell_Holy_HolyBolt", prot = "Spell_Holy_DevotionAura", ret = "Spell_Holy_AuraOfLight" },
  ROGUE = { assa = "Ability_Rogue_Eviscerate", combat = "Ability_BackStab", sub = "Ability_Stealth" },
  PRIEST = { holy = "Spell_Holy_HolyBolt", disc = "Spell_Holy_WordFortitude", shadow = "Spell_Shadow_ShadowWordPain" },
  SHAMAN = { ele = "Spell_Nature_Lightning", enh = "Spell_Nature_LightningShield", resto = "Spell_Nature_MagicImmunity" },
  WARLOCK = { aff = "Spell_Shadow_DeathCoil", demo = "Spell_Shadow_Metamorphosis", destro = "Spell_Shadow_RainOfFire" },
  DRUID = { balance = "Spell_Nature_StarFall", cat = "Ability_Druid_CatForm", bear = "Ability_Racial_BearForm",
    resto = "Spell_Nature_HealingTouch" },
}
function W.specIcon(class, key)
  local n = W.SPEC_ICON[class or ""] and W.SPEC_ICON[class][key or ""]
  return I .. (n or "INV_Misc_QuestionMark")
end
W.ICON_PATH = I

-- how big an upgrade is, by its share of your whole gear's score for the build (u.pct): 1-3 arrows and a word
-- (2026-12-04, user: the +points numbers meant nothing to a general player)
W.TIERS = { { min = 5, n = 3, label = "Big upgrade", short = "Big" }, { min = 2, n = 2, label = "Good upgrade", short = "Good" },
  { min = -math.huge, n = 1, label = "Small upgrade", short = "Small" } }
function W.tier(u)
  local pct = u and u.pct or 0
  for _, t in ipairs(W.TIERS) do if pct >= t.min then return t end end
end
-- three small up-arrows, right-aligned; W.setArrows shows n of them, green (buy now) or yellow (later / over budget).
-- The game's bag upgrade arrow, greyed then tinted so it can be either colour; an older client's scroll arrow if not.
function W.arrows(parent, size)
  local f = CreateFrame("Frame", nil, parent)
  f:SetSize(size * 3, size)
  f.tex = {}
  for i = 1, 3 do
    local t = f:CreateTexture(nil, "OVERLAY")
    t:SetSize(size, size)
    t:SetPoint("RIGHT", f, "RIGHT", -(i - 1) * (size - 2), 0)
    local ok, res = false, nil
    if t.SetAtlas then ok, res = pcall(t.SetAtlas, t, "bags-greenarrow") end
    if not ok or res == false or (t.GetAtlas and not t:GetAtlas()) then t:SetTexture("Interface\\Buttons\\Arrow-Up-Up") end
    if t.SetDesaturated then t:SetDesaturated(true) end
    t:Hide()
    f.tex[i] = t
  end
  return f
end
function W.setArrows(f, n, now)
  for i, t in ipairs(f.tex) do
    t:SetShown(i <= (n or 0))
    if now then t:SetVertexColor(0.25, 1, 0.25) else t:SetVertexColor(1, 0.82, 0) end
  end
  f:SetWidth(math.max(1, (n or 0) * ((f.tex[1] and f.tex[1]:GetWidth() or 10) - 2) + 2))
end
-- tooltip lines for an upgrade: its tier, its share of your gear, and the stats it changes against what you wear
function W.tierLines(u, set, worn, where)
  local t = W.tier(u)
  local out = { { t.label, (u.pct and ("+" .. u.pct .. "%") or "") } }
  out[#out + 1] = "Makes your " .. (set and set.title or "build") .. " gear about " .. (u.pct or 0) .. "% better."
  local w = set and set.w or {}
  local mine, theirs = worn and worn.stats or {}, u.d and u.d.stats or {}
  local parts = {}
  for _, k in ipairs({ "sp", "sp_arcane", "sp_fire", "sp_frost", "sp_shadow", "sp_nature", "sp_holy", "heal", "ap", "rap",
      "hit", "crit", "int", "agi", "str", "sta", "spi", "mp5", "def", "dps" }) do
    local d = (theirs[k] or 0) - (mine[k] or 0)
    local weighs = (w[k] or 0) > 0 or (k == "dps" and ((w.mdps or 0) > 0 or (w.rdps or 0) > 0))
    if d ~= 0 and weighs then
      local name = k == "dps" and "weapon DPS" or ((PW.WEIGHT_NAMES and PW.WEIGHT_NAMES[k]) or k)
      parts[#parts + 1] = (d > 0 and "+" or "") .. (math.floor(d * 10 + 0.5) / 10) .. " " .. name
    end
  end
  if #parts > 0 then out[#out + 1] = table.concat(parts, ", ") .. (worn and (" compared with " .. ((where == nil or where == "worn") and "what you wear"
    or ("your " .. (worn.name or "item") .. (where == "bank" and " in your bank" or " in your bags"))) .. ".") or ".") end
  out[#out + 1] = "Big: 5% or more. Good: 2-5%. Small: under 2%."
  return out
end

-- the game's standard button
function W.button(parent, w, h, label)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(w, h or 22)
  b:SetText(label or "")
  return b
end

-- a small dropdown list under a button, in the game's tooltip look (user 2026-12-06: Sell price options). items:
-- { text, checked, tip, onClick }. One at a time; closes on a choice, on clicking its button again, on a click anywhere
-- else, or when its button hides.
local menu
function W.menu(anchor, items)
  if menu and menu:IsShown() and menu.anchor == anchor then menu:Hide() return end
  if not menu then
    menu = W.tryCreate("Frame", nil, UIParent, { "TooltipBackdropTemplate", "BackdropTemplate" })
    if menu.SetBackdrop and not menu.NineSlice then
      pcall(menu.SetBackdrop, menu, { bgFile = "Interface\Tooltips\UI-Tooltip-Background",
        edgeFile = "Interface\Tooltips\UI-Tooltip-Border", edgeSize = 16, insets = { left = 4, right = 4, top = 4, bottom = 4 } })
      if menu.SetBackdropColor then menu:SetBackdropColor(0, 0, 0, 0.92) end
    end
    -- a solid backing under the border (user 2026-12-06: the tooltip template's own was see-through, the page read through it)
    menu.solid = menu:CreateTexture(nil, "BACKGROUND", nil, -8)
    menu.solid:SetPoint("TOPLEFT", 3, -3); menu.solid:SetPoint("BOTTOMRIGHT", -3, 3)
    menu.solid:SetColorTexture(0.04, 0.035, 0.03, 0.97)
    menu:SetFrameStrata("DIALOG")
    menu:EnableMouse(true)
    menu.rows = {}
    menu:Hide()
    pcall(menu.RegisterEvent, menu, "GLOBAL_MOUSE_DOWN")
    menu:SetScript("OnEvent", function(self)
      if self:IsShown() and not (self:IsMouseOver() or (self.anchor and self.anchor:IsMouseOver())) then self:Hide() end
    end)
    menu:SetScript("OnUpdate", function(self) if self.anchor and not self.anchor:IsVisible() then self:Hide() end end)
  end
  local w = 0
  for i, it in ipairs(items) do
    local r = menu.rows[i]
    if not r then
      r = CreateFrame("Button", nil, menu)
      r:SetHeight(20)
      r.check = r:CreateTexture(nil, "ARTWORK"); r.check:SetSize(16, 16); r.check:SetPoint("LEFT", 6, 0)
      r.check:SetTexture("Interface\Buttons\UI-CheckBox-Check")
      r.text = W.text(r, "GameFontHighlight"); r.text:SetPoint("LEFT", 26, 0)
      r.hl = r:CreateTexture(nil, "HIGHLIGHT"); r.hl:SetAllPoints(); r.hl:SetColorTexture(1, 0.82, 0, 0.15)
      r:SetScript("OnClick", function(self)
        if self.item and self.item.header then return end   -- (a heading: not a choice)
        menu:Hide()
        if self.item and self.item.onClick then self.item.onClick() end
      end)
      r:SetScript("OnEnter", function(self)
        if self.item and self.item.tip and GameTooltip then
          GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
          GameTooltip:AddLine(self.item.text, 1, 0.82, 0)
          GameTooltip:AddLine(self.item.tip, 1, 1, 1, true)
          GameTooltip:Show()
        end
      end)
      r:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
      menu.rows[i] = r
    end
    r.item = it
    -- a heading (user 2026-12-06: Settings' "Route" part): gold, from the left edge, not lit on hover
    r.text:ClearAllPoints(); r.text:SetPoint("LEFT", it.header and 8 or 26, 0)
    r.text:SetText(it.header and ("|cffffd100" .. it.header .. "|r") or it.text)
    r.hl:SetShown(not it.header)
    r.check:SetShown(it.checked == true)
    r:ClearAllPoints(); r:SetPoint("TOPLEFT", 6, -6 - (i - 1) * 20); r:SetPoint("RIGHT", menu, "RIGHT", -6, 0)
    r:Show()
    w = math.max(w, (r.text.GetStringWidth and r.text:GetStringWidth() or 150) + 40)
  end
  for i = #items + 1, #menu.rows do menu.rows[i]:Hide() end
  menu.anchor = anchor
  menu:SetSize(math.max(w + 12, anchor:GetWidth() or 0), 12 + #items * 20)
  -- opens towards the middle of the screen (user 2026-12-06: Settings, on the left of the window, ran off the screen's edge)
  local cx = anchor.GetCenter and anchor:GetCenter()
  local sw = UIParent and UIParent.GetWidth and UIParent:GetWidth()
  local onLeft = cx and sw and cx < sw / 2
  menu:ClearAllPoints()
  if onLeft then menu:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
  else menu:SetPoint("TOPRIGHT", anchor, "BOTTOMRIGHT", 0, -2) end
  menu:Show()
  return menu
end

-- the game's tab button (as on its windows' top tabs); select with W.selectTab
function W.tab(parent, label, width)
  local b, tmpl = W.tryCreate("Button", nil, parent, { "PanelTopTabButtonTemplate", "TabButtonTemplate" })
  b.pwTmpl = tmpl
  if not tmpl then
    b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  end
  b:SetText(label or "")
  b:SetHeight(tmpl and 32 or 22)
  if width then b:SetWidth(width) end
  return b
end
function W.setTabText(b, label, width)
  b:SetText(label or "")
  if b.pwTmpl and PanelTemplates_TabResize then pcall(PanelTemplates_TabResize, b, 0, width, width) end
  if width then b:SetWidth(width) end
end
function W.selectTab(b, selected)
  b.selected = selected
  if b.pwTmpl and PanelTemplates_SelectTab and PanelTemplates_DeselectTab then
    pcall(selected and PanelTemplates_SelectTab or PanelTemplates_DeselectTab, b)
  else
    -- plain buttons: the chosen one is shown pressed (disabled), as the game's own option buttons do
    b:SetEnabled(not selected)
  end
end

-- a choice with its icon: radio buttons for one-of (spec), checkboxes for any-of (activities)
local function choice(parent, kind, label, icon)
  local tmpls = kind == "radio" and { "UIRadioButtonTemplate", "UICheckButtonTemplate" } or { "UICheckButtonTemplate" }
  local c = W.tryCreate("CheckButton", nil, parent, tmpls)
  c:SetSize(24, 24)
  c.icon = c:CreateTexture(nil, "ARTWORK"); c.icon:SetSize(20, 20); c.icon:SetPoint("LEFT", c, "RIGHT", 2, 0)
  c.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  if icon then c.icon:SetTexture(icon) end
  c.label = W.text(c, "GameFontHighlight"); c.label:SetPoint("LEFT", c.icon, "RIGHT", 6, 0)
  c.label:SetText(label or "")
  -- the label and icon are part of the click area
  if c.SetHitRectInsets then c:SetHitRectInsets(0, -130, 0, 0) end
  return c
end
function W.radio(parent, label, icon) return choice(parent, "radio", label, icon) end
function W.check(parent, label, icon) return choice(parent, "check", label, icon) end

-- the header banner of the Character window's stat groups ("General", "Primary Attributes"): copied from the game's
-- own when it can be found, so it matches exactly; otherwise its retail atlas, otherwise a dark bar
local headerArt
local function findHeaderArt()
  if headerArt then return headerArt end   -- found ones are kept; not found yet: looked for again next time
  local pane = W.G("CharacterStatsPane")
  local function scan(f, depth)
    if headerArt or not f or depth > 4 then return end
    local okR, regions = pcall(function() return { f:GetRegions() } end)
    local isHeader = false
    for _, r in ipairs(okR and regions or {}) do
      if r.GetObjectType and r:GetObjectType() == "FontString" and r:GetText() == "General" then isHeader = true end
    end
    if isHeader then
      local best, bestW = nil, 0
      for _, r in ipairs(regions) do
        if r.GetObjectType and r:GetObjectType() == "Texture" and r:IsShown() then
          local w = r:GetWidth() or 0
          if w > bestW then best, bestW = r, w end
        end
      end
      if best then
        local atlas = best.GetAtlas and best:GetAtlas()
        -- its size too: stretched across a wide box its shaped ends blurred (user, 2026-12-04)
        local bh = best.GetHeight and best:GetHeight() or 0
        if atlas then headerArt = { atlas = atlas, w = bestW, h = bh }
        elseif best:GetTexture() then headerArt = { file = best:GetTexture(), coords = { best:GetTexCoord() }, w = bestW, h = bh } end
      end
      return
    end
    local okC, kids = pcall(function() return { f:GetChildren() } end)
    for _, k in ipairs(okC and kids or {}) do scan(k, depth + 1) end
  end
  pcall(scan, pane, 0)
  return headerArt
end
-- The banner spans the whole box in three pieces (user, 2026-12-04: the centred one looked too short, the stretched one
-- blurred its ends): its two shaped ends at the game's own size, and only the plain middle stretched sideways.
function W._setHeaderArt(art) headerArt = art end   -- tests
-- the art as a file and its part of it (left, right, top, bottom). An atlas is looked up (C_Texture.GetAtlasInfo):
-- 0.23.1 read it back with GetTexCoord after SetAtlas, and in game nothing was drawn (user, 2026-12-04).
local function source(art)
  if art.atlas then
    local api = rawget(_G, "C_Texture")
    local ok, info = false, nil
    if api and type(api.GetAtlasInfo) == "function" then ok, info = pcall(api.GetAtlasInfo, art.atlas) end
    if ok and type(info) == "table" and (info.file or info.filename) and info.leftTexCoord then
      return info.file or info.filename, info.leftTexCoord, info.rightTexCoord, info.topTexCoord, info.bottomTexCoord, info.width, info.height
    end
    return nil
  end
  local c = art.coords or {}
  if #c >= 8 then return art.file, c[1], c[5], c[2], c[4] end
  if #c == 4 then return art.file, c[1], c[2], c[3], c[4] end
  return art.file, 0, 1, 0, 1
end
W.bannerReport = {}
local function threeSlice(h, art, w, hh)
  local file, L, R, T, B, aw, ah = source(art)
  W.bannerReport = { art = art.atlas or tostring(art.file), file = tostring(file), L = L, R = R, T = T, B = B, w = w, hh = hh }
  if not (file and L and R and T and B) then return false end
  local pieces = { h.bg, h.mid, h.right }
  for _, t in ipairs(pieces) do t:SetTexture(file) end
  if (not w or w < 20) and aw and aw >= 20 then w = aw end
  if (not hh or hh <= 4) and ah and ah > 4 then hh = ah end
  local height = (hh and hh > 4) and hh or h:GetHeight()
  if not height or height <= 4 then height = 24 end
  local room = h.GetWidth and h:GetWidth() or 0
  if not w or w < 20 then w = (room and room >= 20) and room or 200 end
  -- an end: about its height wide, at most 30% of the art
  local cap = math.min(w * 0.3, math.max(24, height * 1.2))
  if room > 0 and cap * 2 + 4 > room then cap = math.max(4, room / 2 - 2) end
  local sx = (R - L) * (cap / w)
  for _, t in ipairs(pieces) do t:ClearAllPoints(); t:Show() end
  h.bg:SetTexCoord(L, L + sx, T, B); h.bg:SetPoint("LEFT", h, "LEFT", 0, 0); h.bg:SetSize(cap, height)
  h.right:SetTexCoord(R - sx, R, T, B); h.right:SetPoint("RIGHT", h, "RIGHT", 0, 0); h.right:SetSize(cap, height)
  h.mid:SetTexCoord(L + sx, R - sx, T, B)
  h.mid:SetPoint("LEFT", h.bg, "RIGHT", 0, 0); h.mid:SetPoint("RIGHT", h.right, "LEFT", 0, 0); h.mid:SetHeight(height)
  h.sliced = { cap = cap, height = height }
  W.bannerReport.cap, W.bannerReport.height, W.bannerReport.room = cap, height, room
  return true
end
local function paintHeader(h)
  local art = findHeaderArt()
  if art and (art.atlas or art.file) and threeSlice(h, art, art.w, art.h) then return end
  -- not found on the Character window (not opened yet): the retail atlas for those banners, at its own size
  if threeSlice(h, { atlas = "UI-Character-Info-Title" }, nil, nil) then return end
  h.sliced = nil
  h.mid:Hide(); h.right:Hide()
  h.bg:ClearAllPoints(); h.bg:SetAllPoints()
  h.bg:SetColorTexture(0.2, 0.15, 0.08, 0.9)
end

-- a section's title changed after it was made: its banner is sized again to suit
function W.setSectionTitle(box, label)
  box.header.text:SetText(label or "")
  paintHeader(box.header)
end

-- a group of settings: an inset box with the header banner across its top
function W.section(parent, label)
  local box = W.tryCreate("Frame", nil, parent, { "InsetFrameTemplate" })
  local h = CreateFrame("Frame", nil, box)
  h:SetHeight(28)
  h:SetPoint("TOPLEFT", 6, -4); h:SetPoint("TOPRIGHT", -6, -4)
  h.bg = h:CreateTexture(nil, "ARTWORK"); h.bg:SetAllPoints()   -- the left end (or the whole bar without art)
  h.mid = h:CreateTexture(nil, "ARTWORK"); h.mid:Hide()
  h.right = h:CreateTexture(nil, "ARTWORK"); h.right:Hide()
  h.text = W.text(h, "GameFontHighlight", "CENTER"); h.text:SetPoint("CENTER", 0, 0)
  h.text:SetText(label or "")
  box.header = h
  if box.HookScript then box:HookScript("OnShow", function() paintHeader(h) end) end
  if h.HookScript then h:HookScript("OnSizeChanged", function() paintHeader(h) end) end
  paintHeader(h)
  return box
end

-- how fresh the prices are (2026-12-04: so it's clear when to scan again). Under 3 hours: grey; under a day: yellow;
-- older: orange with "scan again". Returns the short text, and tooltip lines.
W.FRESH_HOURS, W.STALE_HOURS = 3, 24
-- how old Pathway's copy of your bank is: the game only shows an addon the bank while it's open (user 2026-12-05)
W.BANK_STALE_DAYS = 7
function W.bankFreshness()
  local cd = PW:CharData()
  local at = cd.bankAt
  if not at then
    return W.WARN .. "Bank not seen yet|r", { "Your bank", "Open your bank once so the gear in it counts: Pathway can only "
      .. "see your bank while it's open, and remembers it after." }
  end
  local stale = (time() - at) / 86400 >= W.BANK_STALE_DAYS
  local n = #(cd.bankGear or {})
  return (stale and "|cffff8020" or W.GREY) .. "Bank " .. PW.ago(at) .. "|r",
    { "Your bank", { "Seen", PW.ago(at) }, { "Gear in it", tostring(n) },
      "Upgrades count the best gear you own, your bank as it was when you last opened it. Moved gear in or out since? "
      .. "Open the bank again to update it." }
end

function W.priceFreshness()
  local at, source = PW:PriceAge()
  if not at then
    return W.RED .. "No prices yet|r", { "No Auction House prices", "Scan at an Auction House: the Pathway Scan button there, or Auctionator's scan." }
  end
  local hours = (time() - at) / 3600
  local colour, nudge = W.GREY, nil
  if hours >= W.STALE_HOURS then colour, nudge = "|cffff8020", "scan again"
  elseif hours >= W.FRESH_HOURS then colour, nudge = W.WARN, nil end
  local textOut = colour .. "Prices " .. PW.ago(at) .. (nudge and (" · " .. nudge) or "") .. "|r"
  local tip = { "Auction House prices", { "Scanned", PW.ago(at) }, { "From", (source or "?") .. " scan" } }
  if hours >= W.FRESH_HOURS then
    tip[#tip + 1] = "Prices change through the day and items sell: scan again next time you're at an Auction House "
      .. "(the Pathway Scan button there, or Auctionator's scan)."
  else
    tip[#tip + 1] = "Fresh enough. Items listed since may be missing."
  end
  return textOut, tip, hours
end
