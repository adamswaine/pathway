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
function W.setFit(fs, s, quiet)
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
  local fits = (measure(fs) or 0) <= w + 0.5   -- false: still too long, even two sizes smaller
  if not fits and not quiet and not fs.pwMeasure then W.noteCutoff(s) end   -- (not a measuring string, nor a first try)
  return fits
end
-- text cut off: kept for /pw cutoff (user 2026-12-07), at most 100, by its text without colours and icons
function W.noteCutoff(s)
  local db = PathwayDB
  if not (db and s) then return end
  local plain = tostring(s):gsub("|T.-|t", "*"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  if plain == "" then return end
  db.cutoffs = db.cutoffs or {}
  local e = db.cutoffs[plain]
  if e then e.n = e.n + 1 return end
  local n = 0
  for _ in pairs(db.cutoffs) do n = n + 1 end
  if n >= 100 then return end
  db.cutoffs[plain] = { n = 1, at = time and time() or 0 }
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

-- the action icons, the same on every page (user 2026-12-09: icons, with a Key on each page saying what they are):
-- a list (add to the AH shopping list), a diamond (a waypoint: our map pins' look), a tick on either once it's done
W.LIST_ICON = "Interface\\Icons\\INV_Misc_Note_01"
W.DIAMOND = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_3"
W.TICK = "Interface\\RaidFrame\\ReadyCheck-Ready"
-- a diamond's colour says where it leads (user 2026-12-13: variety for quests, drops and so on, the Key to match):
-- the Upgrades table's source colours, and green for a trainer (the pins' first colour). The diamond is greyed, then
-- tinted, as on the map, so the colours read the same in a row, on the map and in the Key.
W.SRC_COLOR = {
  ah = { 0.35, 0.65, 1 }, vendor = { 1, 0.6, 0.25 }, quest = { 1, 0.85, 0.2 }, drop = { 0.75, 0.5, 1 },
  trainer = { 0.2, 1, 0.3 },
}
W.SRC_NAME = { vendor = "Vendor", quest = "Quest giver", drop = "Where it drops (or the dungeon)", trainer = "Trainer" }
W.DIAMOND_ORDER = { "vendor", "quest", "drop", "trainer" }
function W.diamondColor(kind) return W.SRC_COLOR[kind] or W.SRC_COLOR.trainer end
-- a texture showing the diamond in a source's colour, or (kind false) any other icon as it is
function W.tintIcon(tex, path, kind)
  if not tex then return end
  tex:SetTexture(path)
  local diamond = path == W.DIAMOND
  if tex.SetDesaturated then tex:SetDesaturated(diamond) end
  if diamond then local c = W.diamondColor(kind); tex:SetVertexColor(c[1], c[2], c[3]) else tex:SetVertexColor(1, 1, 1) end
end
-- ForeverDB's credit, wherever its data shows (its terms)
W.FDB_CREDIT = "Data from ForeverDB.net (https://foreverdb.net)"
-- what an item's tooltip is compared with: your best from the bags or bank (cmpLink, cmpWhere), what you wear (wornLink)
function W.setCompare(btn, row)
  local owned = row and row.worn and row.where and row.where ~= "worn" and row.worn.link
  btn.cmpLink = owned or nil
  btn.cmpWhere = owned and row.where or nil
  btn.wornLink = row and row.worn and row.worn.link or nil
end
W.STAR = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_1"   -- (saved for later)
-- an icon in text, and a coloured square (r, g, b from 0 to 1) for a colour's meaning
function W.iconText(path, size) return "|T" .. path .. ":" .. (size or 14) .. ":" .. (size or 14) .. "|t" end
function W.swatch(r, g, b)
  return ("|TInterface\\Buttons\\WHITE8X8:12:12:0:0:8:8:0:8:0:8:%d:%d:%d|t"):format(r * 255, g * 255, b * 255)
end
-- the Key's lines for the three action icons, the same on every page; each page says what its list and map are for
-- (kinds: which diamonds the page shows, default every source; each gets a line, its diamond in its colour)
function W.actionKeyLines(listWhat, mapWhat, kinds)
  local out = { { W.iconText(W.LIST_ICON) .. "  Add to AH list", listWhat },
    { "Add waypoint", mapWhat .. "; the diamond's colour says which" } }
  for _, k in ipairs(kinds or W.DIAMOND_ORDER) do
    out[#out + 1] = { "    " .. W.SRC_NAME[k], "", diamond = k }
  end
  out[#out + 1] = { W.iconText(W.TICK) .. "  On it already", "click again to take it off" }
  return out
end
-- a plain border: four lines just inside the frame it returns (its sides .t[1..4]: top, bottom, left, right, for a
-- side left off); b:SetColor(r, g, b, a) colours them all
local function setBorderColor(b, r, g, bl, a) for _, t in ipairs(b.t) do t:SetColorTexture(r, g, bl, a) end end
function W.border(parent, thickness, layer)
  local b = CreateFrame("Frame", nil, parent)
  b.t = {}
  for k = 1, 4 do b.t[k] = b:CreateTexture(nil, layer or "OVERLAY") end
  local t = b.t
  t[1]:SetPoint("TOPLEFT"); t[1]:SetPoint("TOPRIGHT"); t[1]:SetHeight(thickness)
  t[2]:SetPoint("BOTTOMLEFT"); t[2]:SetPoint("BOTTOMRIGHT"); t[2]:SetHeight(thickness)
  t[3]:SetPoint("TOPLEFT"); t[3]:SetPoint("BOTTOMLEFT"); t[3]:SetWidth(thickness)
  t[4]:SetPoint("TOPRIGHT"); t[4]:SetPoint("BOTTOMRIGHT"); t[4]:SetWidth(thickness)
  b.SetColor = setBorderColor
  return b
end
-- the Key's coloured diamonds, on the tooltip's lines (marks: { line number, source kind }); hidden with no marks
local keyMarks = {}
function W.keyDiamonds(marks)
  for _, t in ipairs(keyMarks) do t:Hide() end
  for i, m in ipairs(marks) do
    local line = rawget(_G, "GameTooltipTextLeft" .. m[1])
    if line then
      local t = keyMarks[i]
      if not t then t = GameTooltip:CreateTexture(nil, "OVERLAY"); t:SetSize(14, 14); keyMarks[i] = t end
      W.tintIcon(t, W.DIAMOND, m[2])
      t:ClearAllPoints(); t:SetPoint("LEFT", line, "LEFT", 14, 0)
      t:Show()
    end
  end
end
if GameTooltip and GameTooltip.HookScript then GameTooltip:HookScript("OnHide", function() W.keyDiamonds({}) end) end
-- a small "Key" button: hover it for what the page's icons and colours mean. lines: a function giving the tooltip's
-- lines after its title, each a string or { left, right }
function W.keyButton(parent, lines)
  local b = W.button(parent, 46, 20, "Key")
  b.keyLines = lines   -- (for tests)
  if b.SetNormalFontObject then pcall(b.SetNormalFontObject, b, "GameFontNormalSmall"); pcall(b.SetHighlightFontObject, b, "GameFontHighlightSmall") end
  b:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
    GameTooltip:SetText("Key")
    local n, marks = 1, {}
    for _, l in ipairs(lines() or {}) do
      n = n + 1
      if type(l) == "table" then
        -- (a diamond line: room left for the diamond, drawn in its colour at the line's start; a texture in the text
        -- can't be greyed first, so its colour would come out wrong)
        GameTooltip:AddDoubleLine(l.diamond and ("      " .. l[1]) or l[1], l[2], 1, 1, 1, .85, .85, .85)
        if l.diamond then marks[#marks + 1] = { n, l.diamond } end
      else GameTooltip:AddLine(l, .85, .85, .85, true) end
    end
    GameTooltip:Show()
    W.keyDiamonds(marks)
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide(); W.keyDiamonds({}) end)
  return b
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
  [10] = "hands", [6] = "waist", [7] = "legs", [8] = "feet", [11] = "ring1", [12] = "ring2", [13] = "trinket1",
  [14] = "trinket2", [16] = "weapons", [17] = "offhand", [18] = "ranged" }
W.SLOT_LABEL = { [1] = "Head", [2] = "Neck", [3] = "Shoulders", [15] = "Back", [5] = "Chest", [4] = "Shirt",
  [19] = "Tabard", [9] = "Wrists", [10] = "Hands", [6] = "Waist", [7] = "Legs", [8] = "Feet", [11] = "Ring 1",
  [12] = "Ring 2", [13] = "Trinket 1", [14] = "Trinket 2", [16] = "Main hand", [17] = "Off hand", [18] = "Ranged" }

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
-- an upgrade's size as a number (user 2026-12-09: "+%" beside the panel's buttons and on the expanded view's items):
-- how much better your whole gear gets for the build, the "+N% gear" in its tooltip; green when you can have it now
function W.pctText(u, ok)
  local p = u and u.pct or 0
  local s = p >= 10 and tostring(math.floor(p + 0.5)) or string.format("%.1f", p)
  return (ok and W.GREEN or W.WARN) .. "+" .. s .. "%|r"
end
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
-- tooltip lines for an upgrade (user's friend 2026-12-07: a wall of text, the game's own comparison already lists
-- each stat's + and -): who says it and for which build, the tier and its share of your gear in colour, then a bar
-- with the gain over the item it replaces. Green when you can use it now, yellow for later or over budget.
-- Tables are left/right pairs; colours are in the text.
local function bar(frac, r, g, b)
  local W_ = 90
  local fill = math.floor(W_ * math.max(0, math.min(1, frac)) + 0.5)
  local function seg(w, cr, cg, cb)
    if w <= 0 then return "" end
    return "|TInterface\\Buttons\\WHITE8X8:8:" .. w .. ":0:0:8:8:0:8:0:8:" .. cr .. ":" .. cg .. ":" .. cb .. "|t"
  end
  return seg(fill, r, g, b) .. seg(W_ - fill, 60, 60, 60)
end
W.tooltipBar = bar
-- a grey cover over a view while Pathway works out upgrades after a scan (user 2026-12-19: rows moved about as the
-- list settled): the view shows through, dimmed, clicks wait, and one line says why. Same in the panel and the
-- expanded view.
W.BUSY_TEXT = "Pathway is working out upgrades from your recent scan..."
function W.busy(parent, on)
  if not parent then return end
  local c = parent.pwBusy
  if not c then
    if not on then return end
    c = CreateFrame("Frame", nil, parent)
    c:SetAllPoints(parent)
    if c.SetFrameLevel and parent.GetFrameLevel then c:SetFrameLevel((parent:GetFrameLevel() or 0) + 50) end
    if c.EnableMouse then c:EnableMouse(true) end
    c.shade = c:CreateTexture(nil, "BACKGROUND")
    c.shade:SetAllPoints(c)
    c.shade:SetColorTexture(0, 0, 0, 0.6)
    c.text = c:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    c.text:SetPoint("CENTER", c, "CENTER", 0, 0)
    c.text:SetWidth(220)
    c.text:SetText(W.BUSY_TEXT)
    parent.pwBusy = c
  end
  c:SetShown(on == true)
end
-- extra: lines about where to get it (user 2026-12-07: the row says only the price; the rest is in the tooltip), put
-- between the size line and the bar so they sit inside the block
function W.tierLines(u, set, worn, where, now, extra)
  local t = W.tier(u)
  local col, r, g, b = "|cff40ff40", 64, 255, 64
  if now == false then col, r, g, b = "|cffffd100", 255, 209, 0 end
  local out = {}
  out[#out + 1] = { "|TInterface\\AddOns\\Pathway\\Media\\Pathway:14:14|t |cffffd100Pathway|r", "|cff999999" .. (set and set.title or "") .. "|r" }
  out[#out + 1] = { col .. t.label .. "|r", col .. "+" .. (u.pct or 0) .. "% gear|r" }
  local what
  if worn and worn.name then
    what = (u.over and ("+" .. u.over .. "% over ") or "over ") .. worn.name
      .. ((where == "bank" and " (bank)") or (where == "bags" and " (bags)") or "")
  else
    what = "fills an empty slot"
  end
  for _, l in ipairs(extra or {}) do out[#out + 1] = l end
  -- full at 10% of your gear (Big starts at 5%: half way)
  out[#out + 1] = bar((u.pct or 0) / 10, r, g, b) .. "  |cffe6e6e6" .. what .. "|r"
  return out
end
-- a coloured block behind our lines in a tooltip (user 2026-12-07: item tooltips are see-through, our section didn't
-- stand out): a dark blue fill with a gold edge, from line first to line last. On the tooltip itself at ARTWORK -8, so
-- above its backdrop and below its text; hidden when the tooltip clears or hides.
-- It follows our lines, not their numbers (user 2026-12-14 screenshot: ItemTree keeps its hint the tooltip's last
-- line by moving the text of the lines under it up one, after we've drawn, so the block sat over RestedXP's lines
-- below ours): a child frame checks each frame that our first line still holds our text, and if not finds it again
-- (first and last line's text, same distance apart) and moves the block there, or hides it when our lines are gone.
local blocks = {}
local function lineText(name, side, n)
  local fs = _G[name .. side .. n]
  -- ("" and nil alike: ItemTree writes an empty right half as "" when it moves lines, the game's own may read nil)
  return fs and fs.GetText and fs:GetText() or ""
end
local function placeBlock(b, top, bottom, tt)
  local f = b.fill
  f:ClearAllPoints()
  f:SetPoint("TOPLEFT", top, "TOPLEFT", -5, 5)
  f:SetPoint("RIGHT", tt, "RIGHT", -5, 0)
  -- with our short blank line under ours (b.spacerBelow) the edge sits in its gap; without one, 2 px under the last
  -- line, as the game leaves only ~2 px between lines (5 cut through the line under ours, user 2026-12-17)
  f:SetPoint("BOTTOM", bottom, "BOTTOM", 0, b.spacerBelow and -4 or -2)
end
local function ours(b, name, at)
  return lineText(name, "TextLeft", at) == b.firstL and lineText(name, "TextRight", at) == b.firstR
    and lineText(name, "TextLeft", at + b.span) == b.lastL
end
-- ItemTree's "... for the full tree" hint, in its own language (its locale table, so any client language), as patterns
local hintPats
local function itemTreeHints()
  if hintPats ~= nil then return hintPats or nil end
  local it = rawget(_G, "ItemTree")
  local L = type(it) == "table" and type(it.L) == "table" and it.L
  if not L then return nil end   -- (not loaded yet, or not installed: asked again next time)
  hintPats = {}
  for _, k in ipairs({ "%s or %s for the full tree", "%s for the full tree", "Press %s for the full tree",
      "Click for the full tree", "Set a gamepad key for the full tree in Settings" }) do
    local s = rawget(L, k) or k
    if type(s) == "string" and s ~= "" then
      hintPats[#hintPats + 1] = s:gsub("[%^%$%(%)%.%[%]%*%+%-%?%%]", "%%%0"):gsub("%%%%s", ".-")
    end
  end
  return hintPats
end
local function isHint(text)
  local pats = text ~= "" and itemTreeHints()
  if not pats then return false end
  for _, p in ipairs(pats) do if text:find(p) then return true end end
  return false
end
W.tooltipIsItemTreeHint = isHint   -- (for tests)
local function readHalf(fs)
  if not fs then return nil end
  local r, g, bl, a
  if fs.GetTextColor then r, g, bl, a = fs:GetTextColor() end
  return { text = fs.GetText and fs:GetText() or "", r = r, g = g, b = bl, a = a, shown = fs.IsShown and fs:IsShown() }
end
local function writeHalf(fs, h)
  if not (fs and h) then return end
  fs:SetText(h.text or "")
  if h.r and fs.SetTextColor then fs:SetTextColor(h.r, h.g, h.b, h.a or 1) end
  if h.shown and h.text ~= "" then fs:Show() else fs:Hide() end
end
-- below ItemTree (user 2026-12-15 screenshot: ItemTree's verdict, us, then its hint read as one section split by
-- ours): when its hint is under our lines, our lines go under the hint instead, by moving the text as ItemTree does.
-- ItemTree moves its hint at most twice, and stops for that tooltip once its line holds other text, so this sticks.
-- a short blank line above our lines (user 2026-12-15: the block's edge cut through the line above, the game leaves
-- only ~2 px between lines): its own small font, given back to the game's when the line moves or the tooltip clears,
-- as the tooltip's lines are reused for every item
W.TIP_SPACER = " "
local spacerFont
-- our short blank lines: the one above ours (b.spacer) and the one under them (b.spacerBelow, user 2026-12-17: lines
-- under our block, ours or another addon's, were cut by its edge). Lines no longer ours get the game's font back.
local function applySpacers(b, name, off)
  local want = {}
  if not off then
    if b.spacer then want[b.at - 1] = true end
    if b.spacerBelow then want[b.at + b.span + 1] = true end
  end
  local normal = rawget(_G, "GameTooltipText")
  for idx in pairs(b.spIdxs or {}) do
    local fs = not want[idx] and _G[name .. "TextLeft" .. idx]
    if fs and fs.SetFontObject and normal then fs:SetFontObject(normal) end
  end
  if not spacerFont and next(want) and CreateFont then
    spacerFont = CreateFont("PathwayTipSpacerFont")
    if spacerFont and spacerFont.SetFont then spacerFont:SetFont(rawget(_G, "STANDARD_TEXT_FONT") or "Fonts\\FRIZQT__.TTF", 5, "") end
  end
  local now = {}
  for idx in pairs(want) do
    local fs = _G[name .. "TextLeft" .. idx]
    if fs and fs.SetFontObject and spacerFont then fs:SetFontObject(spacerFont); now[idx] = true end
  end
  b.spIdxs = now
end
local function sinkBelowHint(b, tt, name)
  local n = tt.NumLines and tt:NumLines() or 0
  local last = b.at + b.span + (b.spacerBelow and 1 or 0)   -- (our blank lines go with ours)
  local start = b.at - (b.spacer and 1 or 0)
  for h = last + 1, n do
    if isHint(lineText(name, "TextLeft", h)) then
      local rec = {}
      for i = start, h do
        rec[i] = { readHalf(_G[name .. "TextLeft" .. i]), readHalf(_G[name .. "TextRight" .. i]) }
      end
      -- the lines between ours and the hint, and the hint, move up; ours go under them
      local order = {}
      for i = last + 1, h do order[#order + 1] = i end
      for i = start, last do order[#order + 1] = i end
      for k, from in ipairs(order) do
        local i = start + k - 1
        writeHalf(_G[name .. "TextLeft" .. i], rec[from][1])
        writeHalf(_G[name .. "TextRight" .. i], rec[from][2])
      end
      b.at = h - (last - start) + (b.spacer and 1 or 0)
      applySpacers(b, name)
      placeBlock(b, _G[name .. "TextLeft" .. b.at], _G[name .. "TextLeft" .. (b.at + b.span)], tt)
      if tt.Show then pcall(tt.Show, tt) end   -- (re-measures the lines; our follow then finds ours where they are)
      return true
    end
  end
end
local function follow(b, tt)
  if not b.fill:IsShown() then return end
  local name = tt.GetName and tt:GetName()
  if not name then return end
  if not ours(b, name, b.at) then
    local n = tt.NumLines and tt:NumLines() or 0
    local found
    for at = 1, n - b.span do
      if ours(b, name, at) then found = at break end
    end
    if not found then b.hide() return end
    b.at = found
    -- (another addon moved the text, not the font: the small font goes where our blank line now is)
    applySpacers(b, name)
    placeBlock(b, _G[name .. "TextLeft" .. found], _G[name .. "TextLeft" .. (found + b.span)], tt)
  end
  -- (usually nothing under ours once moved, so this checks no lines a frame)
  sinkBelowHint(b, tt, name)
end
W.tooltipBlockFollow = follow   -- (for tests)
-- spacer: line first - 1 is our blank line (W.TIP_SPACER), made short; below: so is line last + 1
function W.tooltipBlock(tt, first, last, spacer, below)
  if not (tt and first and last and last >= first) then return end
  local name = tt.GetName and tt:GetName()
  local top, bottom = name and _G[name .. "TextLeft" .. first], name and _G[name .. "TextLeft" .. last]
  if not (top and bottom) then return end
  local b = blocks[tt]
  if not b then
    b = { fill = tt:CreateTexture(nil, "ARTWORK", nil, -8), edges = {} }
    b.fill:SetColorTexture(0.05, 0.11, 0.18, 1)
    for i = 1, 4 do
      local e = tt:CreateTexture(nil, "ARTWORK", nil, -7); e:SetColorTexture(1, 0.82, 0, 0.7); b.edges[i] = e
    end
    local function hide()
      b.fill:Hide(); for _, e in ipairs(b.edges) do e:Hide() end
      local nm = tt.GetName and tt:GetName()
      if nm then applySpacers(b, nm, true) end
    end
    b.hide = hide
    if tt.HookScript then
      tt:HookScript("OnHide", hide)
      pcall(tt.HookScript, tt, "OnTooltipCleared", hide)
    end
    -- (a child of the tooltip, so it runs only while the tooltip shows; one text compare a frame while all is well)
    b.watch = CreateFrame("Frame", nil, tt)
    b.watch:SetScript("OnUpdate", function() follow(b, tt) end)
    -- and at once when the tooltip resizes: ItemTree moves the lines from its OnSizeChanged, and this hook, added
    -- after its own, runs straight after, so the block is never drawn a frame in the old place (user 2026-12-14:
    -- it flickered)
    if tt.HookScript then pcall(tt.HookScript, tt, "OnSizeChanged", function() follow(b, tt) end) end
    blocks[tt] = b
  end
  b.at, b.span = first, last - first
  b.spacer = spacer and first > 1 and lineText(name, "TextLeft", first - 1) == W.TIP_SPACER or nil
  b.spacerBelow = below and lineText(name, "TextLeft", last + 1) == W.TIP_SPACER or nil
  applySpacers(b, name)
  b.firstL, b.firstR = lineText(name, "TextLeft", first), lineText(name, "TextRight", first)
  b.lastL = lineText(name, "TextLeft", last)
  placeBlock(b, top, bottom, tt)
  local f = b.fill
  local e = b.edges
  e[1]:ClearAllPoints(); e[1]:SetPoint("TOPLEFT", f, "TOPLEFT"); e[1]:SetPoint("TOPRIGHT", f, "TOPRIGHT"); e[1]:SetHeight(1)
  e[2]:ClearAllPoints(); e[2]:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT"); e[2]:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT"); e[2]:SetHeight(1)
  e[3]:ClearAllPoints(); e[3]:SetPoint("TOPLEFT", f, "TOPLEFT"); e[3]:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT"); e[3]:SetWidth(1)
  e[4]:ClearAllPoints(); e[4]:SetPoint("TOPRIGHT", f, "TOPRIGHT"); e[4]:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT"); e[4]:SetWidth(1)
  f:Show(); for _, x in ipairs(e) do x:Show() end
  return b
end
-- the block grows to the tooltip's last line (a line added under it some other way)
function W.tooltipBlockExtend(tt)
  local b = blocks[tt]
  if not (b and b.fill:IsShown()) then return end
  local n = tt.NumLines and tt:NumLines() or 0
  if n > b.at + b.span then return W.tooltipBlock(tt, b.at, n, b.spacer) end
end
function W.tooltipBlockShown(tt)
  local b = blocks[tt]
  return b ~= nil and b.fill:IsShown()
end
-- EVERY line Pathway adds under its own block goes through here, so it's inside the block, never under its edge (user
-- 2026-12-17: "lock this down": the slot's click hint, then its bags/bank lines, each sat under the edge in turn).
-- Our blank line under the block becomes this line, and a new blank line goes under it. No block: a plain line.
function W.tipAddOurs(tt, text, r, g, bl, wrap)
  local b = blocks[tt]
  local name = tt.GetName and tt:GetName()
  local n = tt.NumLines and tt:NumLines() or 0
  if not (b and b.fill:IsShown() and name) then tt:AddLine(text, r, g, bl, wrap) return end
  local below = b.spacerBelow and b.at + b.span + 1
  local fs = below == n and _G[name .. "TextLeft" .. n]
  if fs and fs.SetText then
    local normal = rawget(_G, "GameTooltipText")
    if fs.SetFontObject and normal then fs:SetFontObject(normal) end
    fs:SetText(text)
    if fs.SetTextColor then fs:SetTextColor(r or 1, g or 1, bl or 1) end
    tt:AddLine(W.TIP_SPACER)
    return W.tooltipBlock(tt, b.at, n, b.spacer, true)
  end
  tt:AddLine(text, r, g, bl, wrap)
  return W.tooltipBlockExtend(tt)
end
W.TIER_HELP = "Big: 5%+ better gear. Good: 2-5%. Small: under 2%."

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
      pcall(menu.SetBackdrop, menu, { bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 16, insets = { left = 4, right = 4, top = 4, bottom = 4 } })
      if menu.SetBackdropColor then menu:SetBackdropColor(0, 0, 0, 0.92) end
    end
    -- a solid backing under the border (user 2026-12-06: the tooltip template's own was see-through, the page read through it)
    menu.solid = menu:CreateTexture(nil, "BACKGROUND", nil, -8)
    menu.solid:SetPoint("TOPLEFT", 3, -3); menu.solid:SetPoint("BOTTOMRIGHT", -3, 3)
    menu.solid:SetColorTexture(0.04, 0.035, 0.03, 0.97)
    -- above the professions page even when it's raised (no ForeverCore: HIGH or DIALOG), below tooltips
    menu:SetFrameStrata("FULLSCREEN_DIALOG")
    if menu.SetIgnoreParentAlpha then menu:SetIgnoreParentAlpha(true) end   -- (opaque even when the UI is see-through)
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
      r.check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
      r.text = W.text(r, "GameFontHighlight"); r.text:SetPoint("LEFT", 26, 0)
      r.hl = r:CreateTexture(nil, "HIGHLIGHT"); r.hl:SetAllPoints(); r.hl:SetColorTexture(1, 0.82, 0, 0.15)
      r:SetScript("OnClick", function(self)
        if self.item and self.item.header then return end   -- (a heading: not a choice)
        -- a tick box in a pick-several list (user 2026-12-18: one or more specs): the menu stays open, ticks redrawn
        if self.item and self.item.keepOpen then
          local anchor, again = menu.anchor, menu.again
          if self.item.onClick then self.item.onClick() end
          menu:Hide()
          if anchor and again then W.menu(anchor, again(anchor)); menu.again = again end
          return
        end
        menu:Hide()
        if self.item and self.item.onClick then self.item.onClick() end
      end)
      r:SetScript("OnEnter", function(self)
        if self.item and self.item.tip and GameTooltip then
          PW.TipOwner(self)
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
    -- the selection box (user 2026-12-06: shown whether picked or not): the game's own radio button for one-of, its tick
    -- box for on/off, as the settings window's spec and activity choices (loose textures didn't show in this client).
    -- Only drawn: the row takes the click.
    local kind = it.radio and "radio" or (it.box and "check") or nil
    if kind and (not r.cb or r.cbKind ~= kind) then
      if r.cb then r.cb:Hide() end
      r.cbs = r.cbs or {}
      if not r.cbs[kind] then
        local cb = W.tryCreate("CheckButton", nil, r, kind == "radio" and { "UIRadioButtonTemplate", "UICheckButtonTemplate" }
          or { "UICheckButtonTemplate" })
        cb:SetSize(kind == "radio" and 16 or 20, kind == "radio" and 16 or 20)
        cb:SetPoint("CENTER", r, "LEFT", 14, 0)
        cb:EnableMouse(false)
        r.cbs[kind] = cb
      end
      r.cb, r.cbKind = r.cbs[kind], kind
    end
    if kind then
      r.cb:SetChecked(it.checked == true); r.cb:Show()
      r.check:Hide()
    else
      if r.cb then r.cb:Hide() end
      r.cbKind = nil
      r.check:SetShown(it.checked == true)
    end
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
  if b.pwFlat then b.pwPaint() return end
  if b.pwTmpl and PanelTemplates_SelectTab and PanelTemplates_DeselectTab then
    pcall(selected and PanelTemplates_SelectTab or PanelTemplates_DeselectTab, b)
    -- and by hand (user 2026-12-09: a build tab stayed looking picked, and couldn't be clicked, after Saved was): the
    -- picked look's pieces (Active on top tabs, Disabled on bottom ones) shown or hidden, the plain ones the other
    -- way, and a tab not picked always clickable
    for _, side in ipairs({ "Left", "Middle", "Right" }) do
      local plain = W.tbl(b[side])
      local on = W.tbl(b[side .. "Active"]) or W.tbl(b[side .. "Disabled"])
      if plain and on and plain.SetShown and on.SetShown then plain:SetShown(not selected); on:SetShown(selected and true or false) end
    end
    if not selected and b.Enable then b:Enable() end
  else
    -- plain buttons: the chosen one is shown pressed (disabled), as the game's own option buttons do
    b:SetEnabled(not selected)
  end
end

-- a flat tab (user 2026-12-11: Preview and Saved look different from the build tabs, as they do something else): a
-- dark box with a thin gold edge and gold text; picked, the edge and the box light up. SetText/SetWidth as a tab.
function W.flatTab(parent, label)
  local b = CreateFrame("Button", nil, parent)
  b.pwFlat = true
  b:SetHeight(20)
  b.bg = b:CreateTexture(nil, "BACKGROUND"); b.bg:SetAllPoints()
  b.edge = W.border(b, 1, "BORDER"); b.edge:SetAllPoints()
  b.hl = b:CreateTexture(nil, "HIGHLIGHT"); b.hl:SetAllPoints(); b.hl:SetColorTexture(1, 0.82, 0, 0.12)
  b.label = W.text(b, "GameFontNormalSmall", "CENTER"); b.label:SetPoint("LEFT", 4, 0); b.label:SetPoint("RIGHT", -4, 0)
  b.SetText = function(self, t) self.pwText = t; self.label:SetText(t or "") end
  b.GetText = function(self) return self.pwText end
  b.pwPaint = function()
    if b.selected then
      b.bg:SetColorTexture(0.35, 0.27, 0.05, 0.75); b.edge:SetColor(1, 0.82, 0, 1)
      b.label:SetTextColor(1, 1, 1)
    else
      b.bg:SetColorTexture(0, 0, 0, 0.55); b.edge:SetColor(0.6, 0.5, 0.2, 0.8)
      b.label:SetTextColor(1, 0.82, 0)
    end
  end
  b:SetText(label or "")
  b.pwPaint()
  return b
end

-- a button that is only an icon (user 2026-12-11: Expand and Settings as icons): its picture, pressed and lit looks;
-- greyed when disabled. SetText/GetText keep a word for it (its tooltip says what it does), and onText can swap the
-- picture with the word (Expand / Collapse).
function W.iconButton(parent, size, up, down, onText)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(size, size)
  local function set(u, d)
    b:SetNormalTexture(u); b:SetPushedTexture(d or u)
    b:SetDisabledTexture(u)
    local dt = b.GetDisabledTexture and b:GetDisabledTexture()
    if dt and dt.SetDesaturated then dt:SetDesaturated(true); dt:SetVertexColor(0.6, 0.6, 0.6) end
  end
  set(up, down)
  b:SetHighlightTexture("Interface\\Buttons\\UI-Panel-MinimizeButton-Highlight", "ADD")
  b.SetText = function(self, t)
    self.pwText = t
    if onText then local u, d = onText(t); if u then set(u, d) end end
  end
  b.GetText = function(self) return self.pwText end
  return b
end

-- an item tooltip on a solid background (user 2026-12-11: see-through, the text behind made it hard to read). A dark
-- backing under the tooltip's own art, as the menus have (0.39.58 tinted the art's centre, which made no difference in
-- game); it goes when the tooltip hides or is cleared for something else
local function solidOff(t) if t.pwSolid then t.pwSolid:Hide() end end
function W.solidTip(t)
  if not (t and t.CreateTexture) then return end
  if not t.pwSolid then
    t.pwSolid = t:CreateTexture(nil, "BACKGROUND", nil, -8)
    t.pwSolid:SetPoint("TOPLEFT", 3, -3); t.pwSolid:SetPoint("BOTTOMRIGHT", -3, 3)
    t.pwSolid:SetColorTexture(0.03, 0.03, 0.05, 1)
    if t.HookScript then
      pcall(t.HookScript, t, "OnHide", solidOff)
      pcall(t.HookScript, t, "OnTooltipCleared", solidOff)
    end
  end
  t.pwSolid:Show()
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

-- a plain group for the settings (user 2026-12-18: "do away with the long brown banner and sections"): a gold heading,
-- a thin rule under it, and the content from W.GROUP_TOP down. b:SetTitle(label) changes the heading.
W.GROUP_TOP = -30
function W.group(parent, label)
  local b = CreateFrame("Frame", nil, parent)
  b.title = W.text(b, "GameFontNormal"); b.title:SetPoint("TOPLEFT", 2, -2); b.title:SetText(label or "")
  b.rule = b:CreateTexture(nil, "ARTWORK"); b.rule:SetHeight(1)
  b.rule:SetPoint("TOPLEFT", 0, -20); b.rule:SetPoint("TOPRIGHT", 0, -20)
  b.rule:SetColorTexture(1, 0.82, 0, 0.25)
  function b:SetTitle(t) self.title:SetText(t or "") end
  return b
end
-- a drop-down: a button showing the choice, with the game's down arrow; a click opens W.menu with items() (radio rows)
function W.dropdown(parent, w, items)
  local b = W.button(parent, w, 22, "")
  b.arrow = b:CreateTexture(nil, "OVERLAY"); b.arrow:SetSize(16, 16); b.arrow:SetPoint("RIGHT", -4, 0)
  b.arrow:SetTexture("Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Up")
  local fs = b.GetFontString and b:GetFontString()
  if fs and fs.ClearAllPoints then
    fs:ClearAllPoints(); fs:SetPoint("LEFT", 8, 0); fs:SetPoint("RIGHT", -22, 0)
    if fs.SetJustifyH then fs:SetJustifyH("LEFT") end
  end
  b:SetScript("OnClick", function(self) W.menu(self, items(self)); if menu then menu.again = items end end)
  return b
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
    return W.WARN .. "Bank not seen yet|r", { "Your bank", "Open it once so its gear counts." }
  end
  local stale = (time() - at) / 86400 >= W.BANK_STALE_DAYS
  local n = #(cd.bankGear or {})
  return (stale and "|cffff8020" or W.GREY) .. "Bank " .. PW.ago(at) .. "|r",
    { "Your bank", { "Seen", PW.ago(at) }, { "Gear in it", tostring(n) }, "Open it again to update." }
end

function W.priceFreshness()
  local at, source = PW:PriceAge()
  if not at then
    return W.RED .. "No prices yet|r", { "No Auction House prices", "Scan at an Auction House." }
  end
  local hours = (time() - at) / 3600
  local colour, nudge = W.GREY, nil
  if hours >= W.STALE_HOURS then colour, nudge = "|cffff8020", "scan again"
  elseif hours >= W.FRESH_HOURS then colour, nudge = W.WARN, nil end
  local textOut = colour .. "Prices " .. PW.ago(at) .. (nudge and (" · " .. nudge) or "") .. "|r"
  local tip = { "Auction House prices", { "Scanned", PW.ago(at) }, { "From", (source or "?") .. " scan" } }
  if hours >= W.FRESH_HOURS then tip[#tip + 1] = "Scan again next time you're at an Auction House." end
  return textOut, tip, hours
end
