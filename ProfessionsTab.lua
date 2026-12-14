-- Professions inside the game's profession window (spec/SPEC-pw-professions.md). User 2026-12-04: a Pathway tab
-- under the profession tabs (under Cooking), and its page using the window's own space. Forever's core addon has
-- exactly that: ForeverCore.ProfessionTabs.Register puts our tab in the column under the client's profession tabs and
-- shows our page in place of the profession page while it is selected (the window widens to 850). Without
-- ForeverCore, a Pathway button on the window's title bar shows the page over the profession page instead.
-- The page: your professions on the left (the one the window last showed is picked when the tab opens; Herbalism,
-- Fishing and Skinning have no window of their own, so this list is how to reach them), Level up / Money makers
-- (Where to go / What sells for gathering) and the list on the right, as many rows as the window has room for.
local _, NS = ...
local PW = NS.PW
local call = PW.call
local Widgets = PW.W
local tbl, G, tryCreate, text, setFit = Widgets.tbl, Widgets.G, Widgets.tryCreate, Widgets.text, Widgets.setFit

-- the game's own recipe page's text (measured in game 2026-12-05 with /pw proffont; user: match its font, spacing and
-- colour): recipe names GameFontHighlight_NoShadow in a warm off-white (0.89, 0.86, 0.84), no shadow; category
-- headings Game15Font_Shadow in gold; details GameFontHighlightSmall. Pathway's rows used GameFontHighlight (pure
-- white, shadowed) and grey shadowed sub-lines.
local function makeFont(name, base, fallback, r, g, b, noShadow)
  if _G[name] then return name end
  if not _G[base] then return fallback end
  if type(CreateFont) ~= "function" then return base end
  local f = CreateFont(name)
  f:CopyFontObject(_G[base])
  if r then f:SetTextColor(r, g, b) end
  if noShadow then f:SetShadowOffset(0, 0) end
  return name
end
local ROW_FONT = makeFont("PathwayRowFont", "GameFontHighlight_NoShadow", "GameFontHighlight", .89, .86, .84)
local ROW_SMALL = makeFont("PathwayRowSmallFont", "GameFontHighlightSmall", "GameFontHighlightSmall", .89, .86, .84, true)
local SUB_FONT = makeFont("PathwaySubFont", "GameFontDisableSmall", "GameFontDisableSmall", nil, nil, nil, true)
local HEAD_FONT = makeFont("PathwayHeadFont", "Game15Font_Shadow", "GameFontNormal")
Widgets.SMALLER[ROW_FONT] = Widgets.SMALLER[ROW_FONT] or ROW_SMALL
Widgets.SMALLER[ROW_SMALL] = Widgets.SMALLER[ROW_SMALL] or "GameFontHighlightExtraSmall"
Widgets.SMALLER[SUB_FONT] = Widgets.SMALLER[SUB_FONT] or "GameFontDisableTiny"
local money = Widgets.money
local GREEN, WARN, GREY, RED = Widgets.GREEN, Widgets.WARN, Widgets.GREY, Widgets.RED
-- Make back against what the step costs (user 2026-12-05): green when it makes a profit, yellow around break-even
-- (within 10% of the cost either way), red at a loss
local YELLOW = "|cffffff00"
local function backColour(back, cost)
  if not cost or cost <= 0 or back >= cost * 1.1 then return GREEN end
  if back >= cost * 0.9 then return YELLOW end
  return RED
end
PW.BackColour = backColour

local function showTip(owner, lines)
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
  -- every line, past any left out (nil) in the middle: a note after an optional line still shows (the Classic mark)
  lines = lines or {}
  for i = 1, table.maxn(lines) do
    local l = lines[i]
    -- { "", text }: a detail under the line above, wrapped (user 2026-12-06: as a double line its long right side
    -- didn't wrap and ran over the lines around it)
    if type(l) == "table" and (l[1] == nil or l[1] == "") then GameTooltip:AddLine(l[2] or "", .75, .75, .75, true)
    elseif type(l) == "table" then GameTooltip:AddDoubleLine(l[1], l[2], 1, 1, 1, 1, 1, 1)
    elseif i == 1 then GameTooltip:SetText(l or "", 1, .82, 0)
    elseif l and l ~= "" then GameTooltip:AddLine(l, .9, .9, .9, true) end
  end
  GameTooltip:Show()
end
local function hideTip() GameTooltip:Hide() end
local function button(parent, w, label)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(w, 22); b:SetText(label)
  return b
end
local function itemIcon(id) return call(C_Item and C_Item.GetItemIconByID or GetItemIcon, id) or 134400 end


-- sizes (2026-12-04, user: "very bland, no distinction of sections": framed boxes with banner headers, as the
-- settings window). Left: Your professions. Right: Level up / Money makers tabs, then one box per part of the list
-- (Route, Shopping list, ...). TOP_Y: where the boxes start, below the portrait (which sits over the page's top-left
-- corner: 2026-12-04 screenshot, it covered the title).
local PAD, PROF_W, TITLE_X, TOP_Y, FOOT_H, LINE_H, HEAD_H, MAX_LINES, MAX_BOXES = 12, 170, 76, -66, 10, 26, 36, 40, 4
local INFO_ICON = "Interface\\FriendsFrame\\InformationIcon"
local LIST_X = PAD + PROF_W + 10
local LIST_BASE_W = 673 - 8 - LIST_X - PAD   -- the list's width on a 673-wide page (the game's own profession page)
local built, page, fallbackBtn, usingCore = false, nil, nil, false
local profBtns, viewBtns, allLines, boxes = {}, {}, {}, {}
local inactiveBtns, inactiveHead = {}, nil
-- a box with more rows than room scrolls with the mouse wheel (user 2026-12-04: was "+N more"); where each box is,
-- by its title, for the profession shown
local scrollAt, scrollProf, lastList = {}, nil, nil
local setLines
local addRouteBtn, profHead, profBox, measurer, unavailBox, creditFs, goldFs, modeBtn, goalBox
local waitingNames = false   -- an item name the game hadn't loaded yet: paint again when it arrives
local TAB_KEY = "Pathway"
-- Pathway's own icon, as on the Character window's tab (user 2026-12-05: the official logo; was a recipe book)
local TAB_ICON = "Interface\\AddOns\\Pathway\\Media\\Pathway"

-- a round picture over a window's portrait, for a page drawn above the window: our icon in the portrait's place
-- (or where portraits sit, if it has none we can find), and the window's corner ring copied on top of it
PW.PORTRAIT_INSET = 4
function PW.PortraitOver(page, win, icon)
  local f = CreateFrame("Frame", nil, page)
  f:SetFrameLevel(math.min(9900, (page.GetFrameLevel and page:GetFrameLevel() or 1) + 20))
  local pc = tbl(win.PortraitContainer)
  local port = (pc and tbl(pc.portrait)) or tbl(win.portrait) or tbl(win.Portrait)
    or (win.GetName and win:GetName() and G(win:GetName() .. "Portrait")) or nil
  if port and not (port.GetObjectType and port:GetObjectType() == "Texture") then port = nil end
  f.icon = f:CreateTexture(nil, "ARTWORK")
  -- a little inside the portrait's area (user 2026-12-10 screenshot: at its full size it spilled past the ring's
  -- bottom): PORTRAIT_INSET on each side
  local I = PW.PORTRAIT_INSET
  if port then
    f.icon:SetPoint("TOPLEFT", port, "TOPLEFT", I, -I)
    f.icon:SetPoint("BOTTOMRIGHT", port, "BOTTOMRIGHT", -I, I)
  else f.icon:SetSize(60 - 2 * I, 60 - 2 * I); f.icon:SetPoint("TOPLEFT", win, "TOPLEFT", -5 + I, 7 - I) end
  f.icon:SetTexture(icon)
  local m = f.CreateMaskTexture and f.icon.AddMaskTexture and f:CreateMaskTexture() or nil
  if m then
    m:SetAllPoints(f.icon)
    m:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    f.icon:AddMaskTexture(m)
    f.mask = m
  end
  -- the ring: the window's top-left corner piece, the same picture in the same place
  local ns = tbl(win.NineSlice)
  local corner = ns and tbl(ns.TopLeftCorner)
  if corner and corner.GetObjectType and corner:GetObjectType() == "Texture" then
    f.ring = f:CreateTexture(nil, "OVERLAY")
    f.ring:SetAllPoints(corner)
    local atlas = corner.GetAtlas and corner:GetAtlas()
    if atlas and f.ring.SetAtlas then f.ring:SetAtlas(atlas)
    else
      f.ring:SetTexture(corner.GetTexture and corner:GetTexture())
      if corner.GetTexCoord then f.ring:SetTexCoord(corner:GetTexCoord()) end
    end
  end
  f.port = port
  return f
end

local function tabsAPI()
  local core = rawget(_G, "ForeverCore")
  local t = type(core) == "table" and type(core.ProfessionTabs) == "table" and core.ProfessionTabs or nil
  return t and type(t.Register) == "function" and t or nil
end

-- the profession the game's window shows (or last showed)
local function openProfession()
  local info = call(C_TradeSkillUI and C_TradeSkillUI.GetBaseProfessionInfo)
  if type(info) == "table" and info.professionName then return info.professionName end
  local pf = G("ProfessionsFrame")
  local pi = pf and tbl(pf.professionInfo)
  if pi and pi.parentProfessionName then return pi.parentProfessionName end
  if pi and pi.professionName then return pi.professionName end
  local name = call(GetTradeSkillLine)
  return type(name) == "string" and name or nil
end
local function pickOpen()
  local name = openProfession()
  for _, p in ipairs(PW:MyProfessions()) do if p.name == name then PW.profName = name end end
end

---------------------------------------------------------------------------
-- the page
---------------------------------------------------------------------------
local function buildPage(pf)
  -- below the title bar, so the window's close button and title stay reachable. Well above the native page: ForeverCore
  -- only makes it invisible (alpha 0), and its recipe list still took clicks meant for ours (2026-12-04: professions
  -- needed several clicks). The level is set before any child is made, so they all sit above it too.
  page = CreateFrame("Frame", "PathwayProfessionsPage", pf)
  page:SetPoint("TOPLEFT", pf, "TOPLEFT", 4, -24)
  page:SetPoint("BOTTOMRIGHT", pf, "BOTTOMRIGHT", -4, 4)
  page:SetFrameLevel(math.min(9000, (pf.GetFrameLevel and pf:GetFrameLevel() or 1) + 400))
  -- one layer (strata) above the window, at least HIGH, so none of its own parts can draw over ours (user's friend
  -- 2026-12-06: the profession overview's skill bars and icons drew over the page. ForeverCore hides the recipe, book,
  -- specialisation and orders pages when our tab is picked, not the overview; and without ForeverCore nothing does).
  -- Menus are FULLSCREEN_DIALOG, so they stay above it.
  do
    local ORDER = { "BACKGROUND", "LOW", "MEDIUM", "HIGH", "DIALOG" }
    local at = 3
    local cur = pf.GetFrameStrata and pf:GetFrameStrata()
    for i, sname in ipairs(ORDER) do if sname == cur then at = i end end
    if page.SetFrameStrata then page:SetFrameStrata(ORDER[math.min(#ORDER, math.max(4, at + 1))]) end
  end
  page:EnableMouse(true)
  -- fully opaque whatever the window's own transparency (user 2026-12-06, /pw layers: ProfessionsFrame at alpha 0.85, so
  -- our page, its child, was 85% too and the game's page showed through it)
  if page.SetIgnoreParentAlpha then page:SetIgnoreParentAlpha(true) end
  page:Hide()
  -- the window's round portrait, top left (user 2026-12-10: our page, on a higher layer, cut the hammer in half):
  -- Pathway's logo there instead while our page shows, over the page, with the window's corner ring copied over it.
  -- On our page, so the game's portrait comes back with the other tabs.
  page.portrait = PW.PortraitOver and PW.PortraitOver(page, pf, TAB_ICON) or nil
  page.wash = page:CreateTexture(nil, "BACKGROUND", nil, -8); page.wash:SetAllPoints()
  -- solid (user 2026-12-06, p1.png: without ForeverCore the game's profession overview showed through the page); the
  -- profession picture is our own copy (page.art), drawn over it
  page.wash:SetColorTexture(0.04, 0.035, 0.03, 1)
  -- the profession's own picture behind the right side, as the game's recipe page shows it (copied from that page
  -- when the tab opens: see theme())
  page.art = page:CreateTexture(nil, "BACKGROUND", nil, -6)
  page.art:SetPoint("TOPLEFT", page, "TOPLEFT", LIST_X, TOP_Y); page.art:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -PAD, FOOT_H)
  page.art:Hide()
  local title = text(page, "GameFontNormalLarge"); title:SetPoint("TOPLEFT", TITLE_X, -10); title:SetText("Pathway")
  -- your gold, top right, always in view (user 2026-12-06: the shopping list scrolls, so its Total row can be out of
  -- sight); kept up to date by PLAYER_MONEY
  goldFs = text(page, ROW_FONT, "RIGHT"); goldFs:SetPoint("TOPRIGHT", page, "TOPRIGHT", -PAD - 4, -14)
  -- the Key (user 2026-12-09): what the row icons mean, left of your gold
  page.key = Widgets.keyButton(page, function()
    local out = Widgets.actionKeyLines("into the profession's folder", "the trainer, vendor or quest giver", { "trainer", "vendor", "quest", "drop" })
    out[#out + 1] = GREY .. "Each icon's own tooltip says exactly what it adds.|r"
    return out
  end)
  page.key:SetPoint("RIGHT", goldFs, "LEFT", -12, 0)
  profHead = text(page, "GameFontHighlight"); profHead:SetPoint("LEFT", title, "RIGHT", 14, -1); profHead:SetPoint("RIGHT", page.key, "LEFT", -12, 0)
  -- how the route is picked: one Route mode button and its menu, each mode explained in its tooltip (user 2026-12-06:
  -- was three checkboxes, Simple route / On a budget / Within my gold). Changing it re-plans the route you're on; each
  -- mode keeps its own saved route (PW.RouteKey).
  modeBtn = Widgets.button(page, 90, 22, "Settings")
  modeBtn:SetPoint("LEFT", title, "RIGHT", 14, -1)
  -- each mode with what it costs for the route on the page (user 2026-12-06: pick knowing the numbers): worked out when
  -- the menu opens (two routes: On a budget and Within my gold pick the same crafts)
  local function gold(c) return BreakUpLargeNumbers and BreakUpLargeNumbers(math.floor(c / 10000 + 0.5)) .. "g"
    or (math.floor(c / 10000 + 0.5) .. "g") end
  local function modeItems()
    local out, cur = {}, PW.RouteMode().key
    -- what each does in a few words (user 2026-12-07: the costs here were out of date and not needed; the route and
    -- shopping list show them)
    for _, m in ipairs(PW.ROUTE_MODES) do
      out[#out + 1] = { text = m.label .. "  " .. GREY .. m.short .. "|r", checked = m.key == cur, radio = true, tip = m.tip,
        onClick = function() PW.SetRouteMode(m.key); PW.routeCache = nil; PW:PaintProfessions() end }
    end
    return out
  end
  -- Settings (user 2026-12-06: one button, its menu the Route part, then Simplify): was Route mode + a Simplify tick box
  local function settingsItems()
    local out = { { header = "Route" } }
    for _, it in ipairs(modeItems()) do out[#out + 1] = it end
    out[#out + 1] = { header = "Other" }
    out[#out + 1] = { text = "Simplify", checked = PW.ProfSimple(), box = true,
      tip = "Fewer different crafts: keeps making one thing while it still levels you well, and when it changes, picks a "
        .. "craft that stays useful longer. About half as many different crafts over a whole profession, for a little more "
        .. "gold. Works with any route.",
      onClick = function() PW.SetSimple(not PW.ProfSimple()); PW.routeCache = nil; PW:PaintProfessions() end }
    return out
  end
  PW._settingsItems = settingsItems   -- (for tests)
  PW._routeModeItems = modeItems   -- (for tests)
  modeBtn:SetScript("OnClick", function(self) Widgets.menu(self, settingsItems()) end)
  modeBtn:SetScript("OnEnter", function(self)
    local m = PW.RouteMode()
    showTip(self, { "Settings", { "Route", m.label }, { "Simplify", PW.ProfSimple() and "on" or "off" },
      GREY .. "Click to choose how the route is picked.|r" })
  end)
  modeBtn:SetScript("OnLeave", hideTip)
  modeBtn:Hide()
  PW._routeModeBtn = modeBtn   -- (for tests)
  -- Next step only / Show all steps, beside Route mode (user 2026-12-06: was a button on a yellow note in the route);
  -- set up each paint (the route's Level up view, not a preview)

  -- left: your professions
  profBox = Widgets.section(page, "Your professions")
  profBox.header.text:SetFontObject(HEAD_FONT)
  -- the recipe list's own background behind the professions (theme())
  profBox.art = profBox:CreateTexture(nil, "BACKGROUND", nil, 2)
  profBox.art:SetPoint("TOPLEFT", 3, -3); profBox.art:SetPoint("BOTTOMRIGHT", -3, 3); profBox.art:Hide()
  profBox:SetPoint("TOPLEFT", PAD, TOP_Y); profBox:SetPoint("BOTTOMLEFT", PAD, FOOT_H); profBox:SetWidth(PROF_W)
  for i = 1, 6 do
    local b = CreateFrame("Button", nil, profBox)
    b:SetSize(PROF_W - 16, 42)
    b:SetPoint("TOPLEFT", 8, -HEAD_H - 2 - (i - 1) * 46)
    b.bg = tryCreate("Frame", nil, b, { "InsetFrameTemplate" }); b.bg:SetAllPoints()
    if b.bg.EnableMouse then b.bg:EnableMouse(false) end   -- the button takes the click, not its frame art
    b.bg:SetFrameLevel(b:GetFrameLevel())
    b.icon = b:CreateTexture(nil, "ARTWORK"); b.icon:SetSize(28, 28); b.icon:SetPoint("LEFT", 7, 0)
    b.name = text(b, "GameFontNormal"); b.name:SetPoint("TOPLEFT", 42, -7); b.name:SetPoint("RIGHT", b, "RIGHT", -6, 0)
    b.rank = text(b, "GameFontHighlightSmall"); b.rank:SetPoint("TOPLEFT", 42, -23)
    b.sel = b:CreateTexture(nil, "OVERLAY"); b.sel:SetAllPoints(); b.sel:SetColorTexture(1, .82, 0, .14)
    b.hl = b:CreateTexture(nil, "HIGHLIGHT"); b.hl:SetAllPoints(); b.hl:SetColorTexture(1, 1, 1, .06)
    b:SetScript("OnClick", function(self)
      PW.profName = self.prof
      call(PlaySound, SOUNDKIT and SOUNDKIT.IG_CHARACTER_INFO_TAB)
      PW:PaintProfessions()
    end)
    profBtns[i] = b
  end
  -- the skill the route plans to (user 2026-12-08: "a simple target level box next to the current level"): one box,
  -- put on the picked profession's row beside its skill; empty or Escape goes back to the usual (the rank's cap)
  goalBox = tryCreate("EditBox", nil, profBox, { "InputBoxTemplate" })
  goalBox:SetSize(34, 18)
  if goalBox.SetAutoFocus then goalBox:SetAutoFocus(false) end
  if goalBox.SetNumeric then goalBox:SetNumeric(true) end
  if goalBox.SetMaxLetters then goalBox:SetMaxLetters(3) end
  if goalBox.SetJustifyH then goalBox:SetJustifyH("CENTER") end
  if goalBox.SetFontObject then goalBox:SetFontObject("GameFontHighlightSmall") end
  goalBox.label = text(profBox, "GameFontDisableSmall"); goalBox.label:SetText("to")   -- (short: "231 / 300  to [250]")
  goalBox.label:SetPoint("RIGHT", goalBox, "LEFT", -7, 0)
  local function setGoal(self)
    if not self.prof then return end
    PW.SetProfGoal(self.prof, tonumber(self:GetText() or ""))
    PW.routeCache = nil
    PW:PaintProfessions()
  end
  goalBox:SetScript("OnEnterPressed", function(self) setGoal(self); if self.ClearFocus then self:ClearFocus() end end)
  goalBox:SetScript("OnEscapePressed", function(self)
    PW.SetProfGoal(self.prof, nil); PW.routeCache = nil
    if self.ClearFocus then self:ClearFocus() end
    PW:PaintProfessions()
  end)
  goalBox:SetScript("OnEditFocusGained", function(self) if self.HighlightText then self:HighlightText() end end)
  goalBox:SetScript("OnEditFocusLost", function(self) if self.HighlightText then self:HighlightText(0, 0) end; setGoal(self) end)
  goalBox:SetScript("OnEnter", function(self)
    showTip(self, { "Goal", "The skill the route plans to. Type one (up to 300) and press Enter; the route and shopping list "
      .. "change to get you there, with any rank to train on the way. Empty it (or press Escape) to plan to your rank's cap again.",
      self.isDefault and (GREY .. "Now: your rank's cap, the usual.|r") or nil })
  end)
  goalBox:SetScript("OnLeave", hideTip)
  goalBox:Hide(); goalBox.label:Hide()
  PW._goalBox = goalBox   -- (for tests)
  -- Not learned (user 2026-12-06): the main professions you don't have, folded under a header line (one line until
  -- opened), each a compact row; picking one shows a preview from skill 1
  inactiveHead = CreateFrame("Button", nil, profBox)
  inactiveHead:SetSize(PROF_W - 16, 20)
  inactiveHead.text = text(inactiveHead, "GameFontNormalSmall"); inactiveHead.text:SetPoint("LEFT", 4, 0)
  inactiveHead.hl = inactiveHead:CreateTexture(nil, "HIGHLIGHT"); inactiveHead.hl:SetAllPoints(); inactiveHead.hl:SetColorTexture(1, 1, 1, .06)
  inactiveHead:SetScript("OnClick", function()
    PathwayDB.showNotLearned = not PathwayDB.showNotLearned or nil
    PW:PaintProfessions()
  end)
  for i = 1, 9 do
    local b = CreateFrame("Button", nil, profBox)
    b:SetSize(PROF_W - 16, 24)
    b.icon = b:CreateTexture(nil, "ARTWORK"); b.icon:SetSize(18, 18); b.icon:SetPoint("LEFT", 6, 0)
    b.icon:SetDesaturated(true)
    b.name = text(b, "GameFontHighlightSmall"); b.name:SetPoint("LEFT", 30, 0); b.name:SetPoint("RIGHT", b, "RIGHT", -6, 0)
    b.sel = b:CreateTexture(nil, "OVERLAY"); b.sel:SetAllPoints(); b.sel:SetColorTexture(1, .82, 0, .14)
    b.hl = b:CreateTexture(nil, "HIGHLIGHT"); b.hl:SetAllPoints(); b.hl:SetColorTexture(1, 1, 1, .06)
    b:SetScript("OnClick", function(self)
      PW.profName = self.prof
      call(PlaySound, SOUNDKIT and SOUNDKIT.IG_CHARACTER_INFO_TAB)
      PW:PaintProfessions()
    end)
    inactiveBtns[i] = b
  end
  -- ForeverDB's credit under the list in Your professions (placed when painted), always in sight (its terms; the list below the boxes
  -- scrolls); shown while a ForeverDB price is on the page
  creditFs = text(profBox, "GameFontDisableSmall")
  creditFs:SetPoint("BOTTOMLEFT", 10, 10); creditFs:SetPoint("BOTTOMRIGHT", -10, 10)
  if creditFs.SetWordWrap then creditFs:SetWordWrap(true) end
  PW._creditFs = creditFs   -- (for tests)
  creditFs:Hide()

  -- Show unavailable: at a rank's cap with the next rank out of reach (your level), what you can't make yet is hidden
  -- so nothing gets bought for it by mistake (user 2026-12-05); ticking it shows those, greyed
  unavailBox = CreateFrame("CheckButton", nil, page, "UICheckButtonTemplate")
  unavailBox:SetSize(24, 24)
  unavailBox:SetPoint("BOTTOMRIGHT", page, "TOPRIGHT", -PAD - 112, TOP_Y + 2)
  unavailBox.label = text(unavailBox, "GameFontNormalSmall"); unavailBox.label:SetPoint("LEFT", unavailBox, "RIGHT", 2, 0)
  unavailBox.label:SetText("Show unavailable")
  unavailBox:SetScript("OnClick", function(self)
    PathwayDB.showUnavailable = self:GetChecked() and true or nil
    PW:PaintProfessions()
  end)
  unavailBox:SetScript("OnEnter", function(self)
    showTip(self, { "Show unavailable", "Steps and crafts past your skill cap that you can't train for yet (your level is too low). "
      .. "Hidden so you don't buy materials for them by mistake; shown greyed when ticked.", self.extra })
  end)
  unavailBox:SetScript("OnLeave", hideTip)
  unavailBox:Hide()

  -- right: the two views as the game's top tabs, sitting on the boxes
  for i, label in ipairs({ "Level up", "Make profit" }) do
    local b = Widgets.tab(page, label, 130)
    b:SetPoint("BOTTOMLEFT", page, "TOPLEFT", LIST_X + 4 + (i - 1) * 134, TOP_Y - 2)
    b:SetScript("OnClick", function()
      PW.profView = i
      call(PlaySound, SOUNDKIT and SOUNDKIT.IG_CHARACTER_INFO_TAB)
      PW:PaintProfessions()
    end)
    viewBtns[i] = b
  end
  -- the route's Auction House shopping, onto the shopping list
  addRouteBtn = button(page, 210, "Add all to shopping list")
  addRouteBtn:SetPoint("BOTTOMRIGHT", page, "TOPRIGHT", -PAD, TOP_Y + 4)
  addRouteBtn:SetScript("OnClick", function(self) PW.AddRouteItems(self.items, self.prof, "the whole route") end)
  addRouteBtn:SetScript("OnEnter", function(self)
    showTip(self, { "Add all to shopping list", "Everything the whole route buys on the Auction House, in the amounts still needed, "
      .. "into this profession's folder. Each step below also has its own button. The list opens beside the Auction House." })
  end)
  addRouteBtn:SetScript("OnLeave", hideTip)
  addRouteBtn:Hide()

  -- one box per part of the list, and the rows that go in them
  for i = 1, MAX_BOXES do
    local bx = Widgets.section(page, "")
    bx.header.text:SetFontObject(HEAD_FONT)
    bx:Hide()
    -- its scroll bar: a thin track and thumb at the right edge, shown when the box scrolls
    bx.track = bx:CreateTexture(nil, "OVERLAY"); bx.track:SetColorTexture(1, 1, 1, .08); bx.track:Hide()
    bx.thumb = bx:CreateTexture(nil, "OVERLAY", nil, 1); bx.thumb:SetColorTexture(1, .82, 0, .6); bx.thumb:Hide()
    bx:SetScript("OnMouseWheel", function(self, delta) if self.scrollKey then PW.ScrollProfBox(self.scrollKey, delta) end end)
    boxes[i] = bx
  end
  for i = 1, MAX_LINES do
    local l = CreateFrame("Frame", nil, page)
    l.icon = l:CreateTexture(nil, "ARTWORK"); l.icon:SetSize(20, 20); l.icon:SetPoint("LEFT", 2, 0)
    -- a dependent row (a step needing the pattern above): an elbow line from the row above to its icon
    l.treeV = l:CreateTexture(nil, "ARTWORK"); l.treeV:SetColorTexture(1, .82, 0, .55); l.treeV:Hide()
    l.treeH = l:CreateTexture(nil, "ARTWORK"); l.treeH:SetColorTexture(1, .82, 0, .55); l.treeH:Hide()
    l.left = text(l, ROW_FONT); l.left:SetPoint("TOPLEFT", 28, -1); l.left:SetPoint("RIGHT", l, "RIGHT", -150, 0)
    -- a gathering band (user 2026-12-05, in place of "you are here" / "click to see"): a thin skill bar under its name,
    -- filled to your skill in your band and empty for the next; a > on rows that open a list below; the row whose list
    -- shows has a gold left edge
    l.barBg = l:CreateTexture(nil, "ARTWORK"); l.barBg:SetColorTexture(0, 0, 0, .55); l.barBg:Hide()
    l.barFill = l:CreateTexture(nil, "ARTWORK", nil, 1); l.barFill:SetColorTexture(.25, .5, 1, .9); l.barFill:Hide()
    l.barText = text(l, "GameFontHighlightSmall"); l.barText:Hide()
    l.chev = l:CreateTexture(nil, "ARTWORK"); l.chev:SetSize(14, 14); l.chev:SetPoint("RIGHT", -6, 0); l.chev:Hide()
    l.chev:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow")
    l.edge = l:CreateTexture(nil, "ARTWORK", nil, 2); l.edge:SetColorTexture(1, .82, 0, .9); l.edge:SetPoint("TOPLEFT"); l.edge:SetPoint("BOTTOMLEFT")
    l.edge:SetWidth(3); l.edge:Hide()
    l.sub = text(l, SUB_FONT); l.sub:SetPoint("TOPLEFT", 28, -14); l.sub:SetPoint("RIGHT", l, "RIGHT", -150, 0)
    l.right = text(l, ROW_FONT, "RIGHT"); l.right:SetPoint("RIGHT", -4, 0); l.right:SetWidth(146)
    -- a second line under it (user 2026-12-05: "Costs X" over "Make back X", beside the shopping buttons)
    l.right2 = text(l, "GameFontHighlightSmall", "RIGHT"); l.right2:Hide()
    l.stripe = l:CreateTexture(nil, "BACKGROUND"); l.stripe:SetAllPoints(); l.stripe:SetColorTexture(1, 1, 1, .035)
    -- a note (tinted gold) or the picked row of a clickable list
    l.tint = l:CreateTexture(nil, "BACKGROUND", nil, 1); l.tint:SetAllPoints(); l.tint:SetColorTexture(1, .82, 0, .10); l.tint:Hide()
    l.hl = l:CreateTexture(nil, "HIGHLIGHT"); l.hl:SetAllPoints(); l.hl:SetColorTexture(1, .82, 0, .08)
    l:EnableMouse(true)
    l:SetScript("OnMouseUp", function(self)
      if self.onClick then call(PlaySound, SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON); self.onClick() end
    end)
    l:SetScript("OnEnter", function(self) if self.tip then showTip(self, self.tip) end end)
    l:SetScript("OnLeave", hideTip)
    l:SetScript("OnMouseWheel", function(self, delta) if self.scrollKey then PW.ScrollProfBox(self.scrollKey, delta) end end)
    l:Hide()
    allLines[i] = l
  end
  -- measures text before the rows are laid out (a row whose text won't fit on one line gets two)
  measurer = text(page, ROW_FONT); measurer:Hide()
end

-- a route's Auction House materials onto the shopping list, in the profession's folder; returns what went on
-- what goes on the list: anything still to buy (user 2026-12-06: a player's Silken Thread wasn't added: none listed at her
-- last scan, so no AH price, and only priced AH materials went on). A vendor's too (user 2026-12-06: "Add to AH List"
-- should still add it; the list's Vendor column says where it's cheaper)
local function forList(it) return it.qty > 0 and it.how ~= "you have them" end
PW.ForShopList = forList
function PW.AddRouteItems(items, prof, what, quiet)
  local n, rec = 0, {}
  for _, it in ipairs(items or {}) do
    if forList(it) then
      local need = math.ceil(it.qty) + (it.have or 0)
      PW.Shop.Add({ key = tostring(it.id), id = it.id, name = PW.itemName(it.id), need = need, kind = "mat",
        price = it.how ~= "vendor" and it.unit or nil, folder = prof })   -- (price: the AH's; the vendor's is looked up)
      rec[it.id] = (rec[it.id] or 0) + need
      n = n + 1
    end
  end
  if not quiet then
    PW:Print(("added %d material%s for %s to the %s folder of your shopping list; it opens beside the Auction House."):format(
      n, n == 1 and "" or "s", what or "the route", prof or "?"))
  end
  return rec
end

-- which route steps are on the list (user 2026-12-04: the button says Added to list, as on the Upgrades tab). Saved per
-- character: { [prof] = { [step] = { [item id] = amount } } }; a step stops counting once any of its items left the list.
local function addedBook(prof)
  local cd = PW:CharData()
  cd.routeAdded = cd.routeAdded or {}
  cd.routeAdded[prof] = cd.routeAdded[prof] or {}
  return cd.routeAdded[prof]
end
function PW.RouteStepAdded(prof, what)
  local book = addedBook(prof)
  local rec = book[what]
  if not rec then return false end
  for id in pairs(rec) do if not PW.Shop.Has(tostring(id), prof) then book[what] = nil return false end end
  return true
end
-- add a step, or take it back off (only the amounts it added: another step may need the same material)
function PW.ToggleRouteStep(items, prof, what, quiet)
  local book = addedBook(prof)
  if PW.RouteStepAdded(prof, what) then
    for id, q in pairs(book[what]) do PW.Shop.Reduce(tostring(id), prof, q) end
    book[what] = nil
    if not quiet then PW:Print(("took %s off your shopping list."):format(what)) end
  else
    book[what] = PW.AddRouteItems(items, prof, what, quiet)
  end
  if PW.PaintProfessions then PW:PaintProfessions() end
end

-- a list, as boxes: each { header = ... } starts a box with that banner and the rows under it go in it. The boxes
-- stack down the right side; each gets the rows it needs while the later ones keep room for a few, the last one
-- reaches the bottom, and a box that can't show all its rows scrolls (mouse wheel; a bar at its right edge).
-- A row: { icon, left, sub, right, tip, onClick, picked } or a note { note = "..." } (gold-tinted, an i icon; notes
-- go first in their box, where the eye lands: user 2026-12-04, the old footer went unseen). A row whose text won't
-- fit on one line, even two font sizes smaller, takes two lines and wraps (user 2026-12-04: sentences were cut off).
local function fitsOne(s, width, font)
  if not s or s == "" then return true end
  measurer.pwFont = font
  measurer.pwMeasure = true   -- (only measuring: not a cut-off for /pw cutoff)
  measurer:SetWidth(width)
  return Widgets.setFit(measurer, s)
end
local function wrapText(fs, s, font, on)
  if fs.SetWordWrap then fs:SetWordWrap(on) end
  if fs.SetMaxLines then fs:SetMaxLines(on and 2 or 1) end
  if on then fs:SetFontObject(font); fs:SetText(s or "") else setFit(fs, s or "") end
end

function PW._setLines(list) setLines(list) end   -- (for tests)
function PW.ScrollProfBox(key, delta)
  scrollAt[key] = (scrollAt[key] or 0) - delta * 2
  hideTip()
  if lastList then setLines(lastList) end
end

-- every row on the page, scrolled out of sight or not (for tests and /pw reports)
function PW.ProfLines() return lastList end

function setLines(list)
  lastList = list
  if scrollProf ~= PW.profName then scrollAt, scrollProf = {}, PW.profName end
  local groups = {}
  for _, e in ipairs(list) do
    if e.header or #groups == 0 then
      groups[#groups + 1] = { title = e.header or (PW.profName or ""), rows = {}, button = e.header and e.button or nil }
    end
    if not e.header then
      -- the Route box (user 2026-12-06: columns as the Shopping list's): what it costs in a column, the button at the
      -- far right, on every row (the cost lines up whether a row has a button or not)
      if groups[#groups].title:find("^Route") and not (e.note or e.cols) then e.costCol = true end
      table.insert(groups[#groups].rows, e)
    end
  end
  while #groups > MAX_BOXES do table.remove(groups) end
  local w, h = page:GetWidth() or 0, page:GetHeight() or 0
  if w < 300 then w = 840 end
  if h < 200 then h = 560 end
  local listW = w - LIST_X - PAD
  -- sizes for the game's own page width (673: list LIST_BASE_W); a wider tab (ForeverCore's 850) gives its extra room
  -- to the columns, the price column and the buttons, not all to the gap after the names (user 2026-12-05: the text
  -- felt stretched; keeping the 673 layout with the picture beside it was tried and not liked)
  local extra = math.max(0, listW - LIST_BASE_W)
  local RW, BW = math.floor(112 + extra * .3), math.floor(120 + extra * .12)   -- (buttons fit "Add all to AH List")
  local bigBtn = BW >= 140   -- room for the normal font on the buttons
  -- columns (user 2026-12-05: the shopping list as columns, less text): Qty, Costs, Make back, right to left before
  -- the button's place, the same on every row of the box so they line up under their headings
  local CW = { math.floor(34 + extra * .1), math.floor(78 + extra * .2), math.floor(78 + extra * .2) }
  -- Make profit's columns (user 2026-12-07: columns as the route's): Sells, Materials, Profit, all money, so all wide
  local CWM = { CW[3], CW[3], CW[3] }
  -- the Shopping list's (user 2026-12-08: three Sell columns, the Add to AH List button a small shopping icon): Qty,
  -- Costs, Sell vendor, vendor + AH, AH; the icon's slot instead of a button's
  local SW = math.floor(64 + extra * .12)
  local CWS = { math.floor(34 + extra * .08), math.floor(66 + extra * .15), SW, SW, SW }
  local IBW = 30
  local function cwOf(e) return e.shop and CWS or e.wide and CWM or CW end
  local function colsW(e) local c, t = cwOf(e), 0 for k = 1, #c do t = t + c[k] end return t end
  local function iconBtn(e) return e.button and (e.shop or e.button.icon) and true or false end
  -- (a row's button slot: the same width for every row of a box, icon or not, so the columns line up under their
  -- heads; an icon sits at the right of the slot a text button would fill)
  local function slotW(e) return e.shop and IBW or BW end
  -- each row's height in lines: two when its text won't fit on one
  for _, g in ipairs(groups) do
    for _, e in ipairs(g.rows) do
      if e.note then
        e.span = fitsOne(e.note, listW - 20 - 32 - (e.button and slotW(e) or 0), "GameFontHighlightSmall") and 1 or 2
      else
        local tw = listW - 20 - 28 - (e.indent or 0) - (e.cols and colsW(e) or ((e.costCol or (e.right and e.right ~= "") or e.right2) and RW or 6))
          - ((e.button or e.cols or e.costCol) and slotW(e) or 0)
        e.span = (fitsOne(e.left, tw, ROW_FONT) and fitsOne(e.sub, tw, SUB_FONT)) and 1 or 2
      end
    end
  end
  local function units(rows, n) local u = 0 for k = 1, n do u = u + (rows[k].span or 1) end return u end
  local bottom = -(h - FOOT_H)   -- the boxes end here (y from the page's top)
  local left = math.floor(((TOP_Y - bottom) - #groups * (HEAD_H + 14)) / LINE_H)   -- lines still free
  -- the lines shared out evenly (user 2026-12-05: a long route squashed the shopping list to a few lines): a box needing
  -- less than its share keeps only what it needs and the rest goes to the others; a box still too long scrolls
  local share, need, open = {}, {}, {}
  for i, g in ipairs(groups) do need[i] = math.max(1, units(g.rows, #g.rows)); open[#open + 1] = i end
  local pool = math.max(#groups, left)
  while #open > 0 do
    local each = math.floor(pool / #open)
    local still = {}
    for _, i in ipairs(open) do
      if need[i] <= each then share[i] = need[i]; pool = pool - need[i] else still[#still + 1] = i end
    end
    if #still == #open then
      for _, i in ipairs(still) do share[i] = math.max(1, each) end
      break
    end
    open = still
  end
  local spare = left
  for i = 1, #groups do spare = spare - share[i] end
  for i = #groups, 1, -1 do
    if spare > 0 and share[i] < need[i] then share[i] = share[i] + spare; spare = 0 end
  end
  local y, used = TOP_Y, 0
  for i, bx in ipairs(boxes) do
    local g = groups[i]
    if not g then bx:Hide()
    else
      local room = share[i]
      -- how many rows fit from row s+1 on
      local function fit(s)
        local n, u = 0, 0
        while s + n < #g.rows and u + (g.rows[s + n + 1].span or 1) <= room do n = n + 1; u = u + (g.rows[s + n].span or 1) end
        return math.max(n, (s < #g.rows) and 1 or 0)
      end
      local key = g.title
      local more = fit(0) < #g.rows
      local s = 0
      if more then
        local maxS = 0
        while maxS < #g.rows - 1 and maxS + fit(maxS) < #g.rows do maxS = maxS + 1 end
        s = math.max(0, math.min(math.floor(scrollAt[key] or 0), maxS))
        scrollAt[key] = s
        bx.track:ClearAllPoints(); bx.track:SetPoint("TOPRIGHT", bx, "TOPRIGHT", -3, -HEAD_H - 2); bx.track:SetSize(3, room * LINE_H - 2); bx.track:Show()
        local th = math.max(12, (room * LINE_H - 2) * fit(s) / #g.rows)
        local ty = (maxS > 0) and ((room * LINE_H - 2 - th) * s / maxS) or 0
        bx.thumb:ClearAllPoints(); bx.thumb:SetPoint("TOPRIGHT", bx, "TOPRIGHT", -3, -HEAD_H - 2 - ty); bx.thumb:SetSize(3, th); bx.thumb:Show()
      else
        bx.track:Hide(); bx.thumb:Hide()
      end
      if bx.EnableMouseWheel then bx:EnableMouseWheel(more) end
      bx.scrollKey = more and key or nil
      local rows = {}
      for r = 1, fit(s) do rows[r] = g.rows[s + r] end
      local u = more and room or units(rows, #rows)
      left = left - u
      local height = HEAD_H + 8 + u * LINE_H
      if i == #groups then height = math.max(height, y - bottom) end
      Widgets.setSectionTitle(bx, g.title)
      -- a button on the banner's right (the Route box's Show all steps / Next step only)
      if g.button then
        if not bx.hbtn then
          bx.hbtn = button(bx.header, 112, g.button.text)
          bx.hbtn:SetScript("OnClick", function(self) if self.act then self.act(self) end end)
          bx.hbtn:SetScript("OnEnter", function(self) if self.tipLines then showTip(self, self.tipLines) end end)
          bx.hbtn:SetScript("OnLeave", hideTip)
        end
        bx.hbtn:ClearAllPoints(); bx.hbtn:SetPoint("RIGHT", bx.header, "RIGHT", -6, 0)
        bx.hbtn:SetHeight(20); bx.hbtn:SetWidth(BW - 6)
        bx.hbtn:SetText(g.button.text); bx.hbtn.act = g.button.onClick; bx.hbtn.tipLines = g.button.tip
        if bx.hbtn.SetNormalFontObject then bx.hbtn:SetNormalFontObject(bigBtn and "GameFontNormal" or "GameFontNormalSmall") end
        if bx.hbtn.SetHighlightFontObject then bx.hbtn:SetHighlightFontObject(bigBtn and "GameFontHighlight" or "GameFontHighlightSmall") end
        if bx.hbtn.SetFrameLevel then bx.hbtn:SetFrameLevel((bx.header.GetFrameLevel and bx.header:GetFrameLevel() or 0) + 2) end
        bx.hbtn:Show()
      elseif bx.hbtn then
        bx.hbtn:Hide()
      end
      bx:ClearAllPoints()
      bx:SetPoint("TOPLEFT", page, "TOPLEFT", LIST_X, y)
      bx:SetSize(listW, height)
      bx:Show()
      local off = 0
      for r, e in ipairs(rows) do
        used = used + 1
        local l = allLines[used]
        if l then
          local span = e.span or 1
          local two = span == 2
          l:ClearAllPoints()
          l:SetPoint("TOPLEFT", page, "TOPLEFT", LIST_X + 10, y - HEAD_H - 2 - off * LINE_H)
          l:SetSize(listW - 20, span * LINE_H - 2)
          if l.SetFrameLevel then l:SetFrameLevel((bx.GetFrameLevel and bx:GetFrameLevel() or 0) + 5) end
          l.stripe:SetShown(not e.note and r % 2 == 0)
          l.tint:SetShown(e.note ~= nil or e.picked == true)
          local icon = e.icon or (e.note and INFO_ICON)
          local ind = e.indent or 0
          l.icon:ClearAllPoints(); l.icon:SetPoint("LEFT", 2 + ind, 0)
          if icon then l.icon:SetTexture(icon); l.icon:Show() else l.icon:Hide() end
          if l.icon.SetDesaturated then l.icon:SetDesaturated(e.dim == true) end
          if e.tree then
            local h = span * LINE_H - 2
            l.treeV:ClearAllPoints(); l.treeV:SetPoint("TOPLEFT", l, "TOPLEFT", 11, 4); l.treeV:SetSize(2, h / 2 + 4); l.treeV:Show()
            l.treeH:ClearAllPoints(); l.treeH:SetPoint("LEFT", l, "LEFT", 11, 0); l.treeH:SetSize(ind - 10, 2); l.treeH:Show()
          else
            l.treeV:Hide(); l.treeH:Hide()
          end
          local rightW = (e.cols and colsW(e) or ((e.costCol or (e.right and e.right ~= "") or e.right2) and RW or 6))
            + ((e.button or e.cols or e.costCol) and slotW(e) or 0)
          l.right:SetWidth(RW - 4)
          l.left:ClearAllPoints(); l.sub:ClearAllPoints()
          if e.note then
            l.left:SetPoint("TOPLEFT", 30, two and -4 or -6)
            l.left:SetPoint("BOTTOMRIGHT", l, "BOTTOMRIGHT", -6 - (e.button and slotW(e) or 0), two and 4 or 6)   -- (a button: beside it)
            wrapText(l.left, "|cffffe7a0" .. e.note .. "|r", "GameFontHighlightSmall", true)
            wrapText(l.sub, "", SUB_FONT, false)
          elseif two then
            -- the name over two lines, then its detail
            l.left:SetPoint("TOPLEFT", 28 + ind, -2); l.left:SetPoint("RIGHT", l, "RIGHT", -rightW, 0)
            l.left:SetHeight(e.sub and 28 or (2 * LINE_H - 8))
            wrapText(l.left, e.left, ROW_SMALL, true)
            l.sub:SetPoint("BOTTOMLEFT", 28 + ind, 3); l.sub:SetPoint("RIGHT", l, "RIGHT", -rightW, 0)
            wrapText(l.sub, e.sub, SUB_FONT, false)
          else
            if e.sub or e.bar then l.left:SetPoint("TOPLEFT", 28 + ind, -1) else l.left:SetPoint("LEFT", 28 + ind, 0) end
            l.left:SetPoint("RIGHT", l, "RIGHT", -rightW, 0)
            if l.left.SetHeight then l.left:SetHeight(0) end
            l.sub:SetPoint("TOPLEFT", 28 + ind, -14); l.sub:SetPoint("RIGHT", l, "RIGHT", -rightW, 0)
            wrapText(l.left, e.left, ROW_FONT, false)
            wrapText(l.sub, e.sub, SUB_FONT, false)
          end
          -- a button at the row's end (Add waypoint, Add to list)
          -- the Shopping list's small shopping icon in place of Add to AH List (user 2026-12-08): a tick once added
          local isIcon = iconBtn(e)
          if isIcon then
            if not l.ibtn then
              l.ibtn = CreateFrame("Button", nil, l)
              l.ibtn:SetSize(22, 22)
              l.ibtn.tex = l.ibtn:CreateTexture(nil, "ARTWORK"); l.ibtn.tex:SetAllPoints(); l.ibtn.tex:SetTexture(Widgets.LIST_ICON)
              l.ibtn.tick = l.ibtn:CreateTexture(nil, "OVERLAY"); l.ibtn.tick:SetSize(16, 16)
              l.ibtn.tick:SetPoint("BOTTOMRIGHT", l.ibtn, "BOTTOMRIGHT", 5, -5); l.ibtn.tick:SetTexture(Widgets.TICK)
              if l.ibtn.SetHighlightTexture then l.ibtn:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD") end
              l.ibtn:SetScript("OnClick", function(self) if self.act then self.act(self) end end)
              l.ibtn:SetScript("OnEnter", function(self) if self.tipLines then showTip(self, self.tipLines) end end)
              l.ibtn:SetScript("OnLeave", hideTip)
            end
            -- (a row with money outside the shopping list: the icon left of the money, as the text button was)
            local iMoney = not e.shop and not e.cols and not e.costCol and ((e.right and e.right ~= "") or e.right2)
            l.ibtn:ClearAllPoints(); l.ibtn:SetPoint("RIGHT", l, "RIGHT", iMoney and -(RW + 6) or -4, 0)
            Widgets.tintIcon(l.ibtn.tex, e.button.icon or Widgets.LIST_ICON, e.button.kind)
            l.ibtn.act = e.button.onClick; l.ibtn.tipLines = e.button.tip; l.ibtn.label = e.button.text
            l.ibtn.tick:SetShown(e.button.on == true)
            if l.ibtn.SetFrameLevel then l.ibtn:SetFrameLevel((l.GetFrameLevel and l:GetFrameLevel() or 0) + 2) end
            l.ibtn:Show()
          elseif l.ibtn then
            l.ibtn:Hide()
          end
          if e.button and not isIcon then
            if not l.btn then
              l.btn = button(l, 112, e.button.text)
              l.btn:SetScript("OnClick", function(self) if self.act then self.act(self) end end)   -- (the button: a menu opens under it)
              l.btn:SetScript("OnEnter", function(self) if self.tipLines then showTip(self, self.tipLines) end end)
              l.btn:SetScript("OnLeave", hideTip)
            end
            -- money always at the row's right edge, the button to its left (user 2026-12-06); a row without money
            -- (or the shopping list's columns, which sit before it) keeps the button at the edge
            -- (the Route box: the button at the far right, its cost before it, user 2026-12-06)
            local money = not e.cols and not e.costCol and ((e.right and e.right ~= "") or e.right2)
            l.btn:ClearAllPoints(); l.btn:SetPoint("RIGHT", l, "RIGHT", money and -(RW + 2) or -2, 0)
            l.btn:SetWidth(BW - 6)
            l.btn:SetText(e.button.text); l.btn.act = e.button.onClick; l.btn.tipLines = e.button.tip
            -- narrow buttons: the small font, so "Add all to AH List" fits (user 2026-12-05)
            -- (and a long label, "Add Pattern to AH List": user 2026-12-07)
            local big = bigBtn and #e.button.text <= 18
            if l.btn.SetNormalFontObject then l.btn:SetNormalFontObject(big and "GameFontNormal" or "GameFontNormalSmall") end
            if l.btn.SetHighlightFontObject then l.btn:SetHighlightFontObject(big and "GameFontHighlight" or "GameFontHighlightSmall") end
            -- done (Added to list, On map): lit, its text white, as on the Upgrades tab
            if e.button.on then l.btn:LockHighlight() else l.btn:UnlockHighlight() end
            if l.btn.SetFrameLevel then l.btn:SetFrameLevel((l.GetFrameLevel and l:GetFrameLevel() or 0) + 2) end
            l.btn:Show()
          end
          -- the right column: one line, or two (right over right2)
          local rAnchor, rPoint, rX = l, "RIGHT", e.costCol and -(slotW(e) + 6) or -4
          if (not e.button or isIcon) and l.btn then l.btn:Hide() end
          local lift = e.right2 and 7 or 0
          l.right:ClearAllPoints(); l.right:SetPoint("RIGHT", rAnchor, rPoint, rX, lift)
          setFit(l.right, (not e.cols) and e.right or "")
          -- the columns, right to left from where the button goes (a row without one keeps its place)
          l.colFs = l.colFs or {}
          -- a thin line down each column's edges (user 2026-12-05), over the rows' 2-pixel gaps so it runs unbroken
          l.colLines = l.colLines or {}
          local function colLine(k, at)
            local ln = l.colLines[k]
            if not ln then
              ln = l:CreateTexture(nil, "ARTWORK"); ln:SetColorTexture(1, 1, 1, .12); ln:SetWidth(1); l.colLines[k] = ln
            end
            if e.cols then
              ln:ClearAllPoints()
              ln:SetPoint("TOP", l, "TOPRIGHT", at, 1); ln:SetPoint("BOTTOM", l, "BOTTOMRIGHT", at, -1)
              ln:Show()
            else
              ln:Hide()
            end
          end
          local x = -(slotW(e) + 2)
          local cw = cwOf(e)
          colLine("edge", x)   -- between the last column and the buttons
          for k = 5, 1, -1 do
            local fs = l.colFs[k]
            if not fs then fs = text(l, ROW_FONT, "RIGHT"); l.colFs[k] = fs end
            if e.cols and cw[k] then
              fs:ClearAllPoints(); fs:SetPoint("RIGHT", l, "RIGHT", x - 4, 0); fs:SetWidth(cw[k] - 8)
              fs.pwFont = ROW_FONT   -- (as before: setFit puts the row font back, headings gold by colour)
              -- a heading too long for its column: its short form, { long, short } (user 2026-12-08)
              local c = e.cols[k] or ""
              if type(c) == "table" then
                if not setFit(fs, c[1], true) then setFit(fs, c[2]) end
              else
                setFit(fs, c)
              end
              fs:Show()
              x = x - cw[k]
              colLine(k, x)   -- the column's left edge
            else
              fs:Hide()
              if l.colLines[k] then l.colLines[k]:Hide() end
            end
          end
          -- a thin line above a step, between one step's materials and the next (user 2026-12-05: separation)
          if not l.div then
            l.div = l:CreateTexture(nil, "ARTWORK"); l.div:SetColorTexture(1, .82, 0, .25)
            l.div:SetPoint("TOPLEFT", l, "TOPLEFT", 0, 1); l.div:SetPoint("TOPRIGHT", l, "TOPRIGHT", 0, 1); l.div:SetHeight(1)
          end
          l.div:SetShown(e.divider == true)
          if e.right2 then
            l.right2:ClearAllPoints(); l.right2:SetPoint("RIGHT", rAnchor, rPoint, rX, -7)
            l.right2:SetWidth(RW - 4)
            setFit(l.right2, e.right2)
            l.right2:Show()
          else
            l.right2:Hide()
          end
          if e.bar then
            local lo, hi, v = e.bar[1], e.bar[2], e.bar[3]
            local barW = 150
            l.barBg:ClearAllPoints(); l.barBg:SetPoint("TOPLEFT", 28 + ind, -17); l.barBg:SetSize(barW, 6); l.barBg:Show()
            local frac = v and math.max(0, math.min(1, (v - lo) / math.max(1, hi - lo))) or 0
            l.barFill:ClearAllPoints(); l.barFill:SetPoint("TOPLEFT", l.barBg, "TOPLEFT"); l.barFill:SetSize(math.max(1, barW * frac), 6)
            l.barFill:SetShown(frac > 0)
            l.barText:ClearAllPoints(); l.barText:SetPoint("LEFT", l.barBg, "RIGHT", 6, 0)
            l.barText:SetText(v and tostring(v) or ""); l.barText:SetShown(v ~= nil)
          else
            l.barBg:Hide(); l.barFill:Hide(); l.barText:Hide()
          end
          l.chev:SetShown(e.chevron == true and not e.button)
          l.chev:SetVertexColor(1, .82, 0, e.picked and 1 or .55)
          l.edge:SetShown(e.chevron == true and e.picked == true)
          l.scrollKey = more and key or nil
          if l.EnableMouseWheel then l:EnableMouseWheel(more) end
          l.tip = e.tip
          l.onClick = e.onClick
          l:Show()
          off = off + span
        end
      end
      y = y - height - 6
    end
  end
  for i = used + 1, #allLines do allLines[i]:Hide() end
end

-- "Add waypoint" / "Waypoint Added" for a place to go (a pattern's vendor, a trainer): marks it on your map, or takes it off
-- (for: what a trainer's pin is for, so it goes once done: { prof, cap } or { spell })
local function waypointButton(pinKey, src, name, icon, id, what, label, forWhat)
  local onMap = PW.Pins.Has(pinKey)
  -- (an icon: the diamond, a tick on it once it's on your map; user 2026-12-09, the Key says what it is)
  return { text = onMap and "Waypoint Added" or (label or "Add waypoint"), icon = Widgets.DIAMOND, kind = src and src.kind or "trainer", on = onMap,
    onClick = function()
      if PW.Pins.Has(pinKey) then PW.Pins.Remove(pinKey)
      else
        local f = forWhat or {}
        PW.Pins.Mark({ key = pinKey, id = id, src = src, d = { name = name, icon = icon }, prof = f.prof, cap = f.cap, spell = f.spell })
      end
      PW:PaintProfessions()
    end,
    tip = (function()
      local t = { what.head or what[1], what.head and (what[1] .. (what[2] and (", " .. what[2]) or "")) or what[2] }
      if what.more then t[#t + 1] = what.more end
      t[#t + 1] = onMap and "On your map (its diamond). Click to take it off." or ("Click to mark " .. what[3] .. " on your map.")
      return t
    end)() }
end

-- "Buy the pattern:" with the vendor, a waypoint and the price where known: a pattern to buy before a craft (a route
-- step, a cooldown craft), the craft hanging under it (user 2026-12-04 / 2026-12-05)
-- The vendor and price come from ForeverDB (bundled, seen in WoW Forever; user 2026-12-05), else QuestieDB's vendor.
local FDB_CREDIT = PW.W.FDB_CREDIT
local usedFDB   -- set while painting when a ForeverDB price is shown: the page then carries the credit line
-- Add Pattern to AH List / Pattern on AH List: a pattern only on the Auction House, into the profession's folder (the
-- route's pattern line and What makes money both use it)
local function patternShopButton(item, profName, price)
  local nm = PW.itemName(item)
  local on = PW.Shop.Has(tostring(item), profName)
  return { text = on and "Pattern on AH List" or "Add Pattern to AH List", on = on, icon = Widgets.LIST_ICON,
    onClick = function()
      if PW.Shop.Has(tostring(item), profName) then PW.Shop.Remove(tostring(item), profName)
      else PW.Shop.Add({ key = tostring(item), id = item, name = nm, need = 1, kind = "mat", price = price, folder = profName }) end
      PW:PaintProfessions()
    end,
    tip = on and { "On your shopping list", "Click to take the pattern back off." }
      or { "Add the pattern to your shopping list", nm .. ", into the " .. profName .. " folder. It may sell before you get there: scan again to check." } }
end

local function patternRow(profName, recipeName, product, fallback, spell)
  local fdb, how, ahPrice = PW.PatternBuy(spell)
  -- no vendor or quest for you, but it's on the Auction House (user 2026-12-06: drop patterns, Tailoring 280-300)
  if how == "ah" then
    usedFDB = true
    local nm = PW.itemName(fdb.item)
    -- (the row: the pattern, its price and a button; where in the tooltip: user 2026-12-07)
    return { icon = itemIcon(fdb.item), picked = true, left = WARN .. "Pattern:|r " .. recipeName,
      right = money(ahPrice),
      button = patternShopButton(fdb.item, profName, ahPrice),
      tip = { nm, "Needed first: you don't know " .. recipeName .. " yet.", "No vendor sells it to you"
          .. ((fdb.none and fdb.drop) and (" (it drops from " .. fdb.drop .. ")") or "") .. ", but it was on the Auction House at your last scan.",
        GREY .. "It may sell before you get there: scan again to check.|r" } }
  end
  -- ForeverDB knows the pattern but no vendor sells it to you in Forever: say so, with where it drops, rather than
  -- QuestieDB's Classic vendor (user 2026-12-05: an Alliance hunter sent to a Horde vendor in Arathi Highlands)
  if fdb and fdb.none and fdb.quest then
    -- a quest gives it: the quest by name, its giver and where, and a waypoint to them (user 2026-12-05)
    usedFDB = true
    local q, nm = fdb.quest, PW.itemName(fdb.item)
    local src = q.map and { kind = "quest", map = q.map, x = q.x, y = q.y, name = q.name, giver = q.giver, zone = q.zone, fdb = true }
    -- what it asks (user 2026-12-06: Wild Leather Helmet wants 2 Nightscape Tunics, 2 Headbands and a Wildvine)
    local hand = {}
    for _, it in ipairs(q.items or {}) do hand[#hand + 1] = (it[2] > 1 and (it[2] .. " ") or "") .. it[1] end
    local asks = {}
    if #hand > 0 then asks[#asks + 1] = "Hand in: " .. table.concat(hand, ", ") .. "." end
    if q.rep then
      local rep = type(q.rep) == "table" and q.rep or { q.rep }
      asks[#asks + 1] = "Needs " .. (rep[3] and (rep[3] .. " with ") or "reputation with ") .. tostring(rep[1]) .. "."
    end
    if q.skill then
      asks[#asks + 1] = "Needs " .. tostring(q.skill[1]):gsub("^%l", string.upper) .. " " .. q.skill[2] .. " " .. PW.CLASSIC_ICON
    end
    if q.prev then
      local done = call(C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted, q.prev[1])
      asks[#asks + 1] = (done and "Done first: " or "Complete first: ") .. q.prev[2] .. " " .. PW.CLASSIC_ICON
    end
    -- (the quest, giver, what it asks and its level: in the tooltip; user 2026-12-07)
    return { icon = itemIcon(fdb.item), picked = true, left = WARN .. "Pattern:|r " .. recipeName,
      right = "",
      button = src and waypointButton("quest:" .. q.id, src, q.name, itemIcon(fdb.item), fdb.item,
        { q.name, (q.giver or "?") .. ", " .. (q.zone or "?"), "the quest giver" }, "Add Quest Waypoint") or nil,
      tip = { nm, "Needed first: you don't know " .. recipeName .. " yet.", "A quest gives it: " .. q.name .. (q.level and (" (level " .. q.level .. (q.req and (", from level " .. q.req) or "") .. ")") or "") .. ".",
        q.giver and ("From " .. q.giver .. ", " .. (q.zone or "?") .. ".")
          or "Where its giver stands isn't known yet.",
        asks[1] and { "", asks[1] } or nil, asks[2] and { "", asks[2] } or nil, asks[3] and { "", asks[3] } or nil,
        q.items and (GREY .. "What it asks: Wowhead Forever.|r") or nil,
        GREY .. FDB_CREDIT .. "|r", (q.classic or q.prev) and PW.CLASSIC_NOTE or nil } }
  end
  if fdb and fdb.none then
    usedFDB = true
    local nm = PW.itemName(fdb.item)
    return { icon = itemIcon(fdb.item), picked = true, left = WARN .. "Pattern:|r " .. recipeName,
      right = "",
      tip = { nm, "Needed first: you don't know " .. recipeName .. " yet.", "No vendor has been seen selling it to your faction in WoW Forever.",
        fdb.drop and ("It drops from " .. fdb.drop .. ".") or "" } }
  end
  local pat = PW.World and PW.World.Pattern(profName, recipeName)
  local price = fdb and fdb.price
  if price then usedFDB = true end
  local src = (fdb and fdb.src) or (pat and pat.src)
  local patId = (fdb and fdb.item) or (pat and pat.id)
  local patName = (pat and pat.name) or (patId and PW.itemName(patId)) or recipeName
  local pinKey = patId and ("pattern:" .. patId)
  local btn = src and src.map and waypointButton(pinKey, src, patName, itemIcon(patId), patId,
    { patName, (src.name or "Vendor") .. (src.title and (" <" .. src.title .. ">") or "") .. ", " .. (src.zone or "?"), "the vendor" }, "Add Vendor Waypoint") or nil
  -- (the vendor and where: in the tooltip; user 2026-12-07)
  return { icon = patId and itemIcon(patId) or product and itemIcon(product), picked = true,
    left = WARN .. "Pattern:|r " .. recipeName,
    right = price and money(price) or "",
    button = btn,
    tip = { patName, "Needed first: you don't know " .. recipeName .. " yet.",
      src and ("Sold by " .. (src.name or "a vendor") .. (src.title and (" <" .. src.title .. ">") or "") .. ", " .. (src.zone or "?") .. ".")
        or (fallback and (fallback:gsub("^%l", string.upper) .. ".")) or (pat and "No vendor for you found in QuestieDB." or "Vendor not found (needs QuestieDB)."),
      price and "Its price is before any reputation discount." or "Pathway doesn't have this pattern's price; the vendor shows it.",
      price and (GREY .. FDB_CREDIT .. "|r") or nil,
      src and src.classic and PW.CLASSIC_NOTE or nil } }
end

-- the trainer to buy a recipe from (user 2026-12-06: "learn from a trainer" left people asking which one): the one
-- for the rank that covers its skill (Apprentice below 75, Journeyman to 150, Expert to 225, Artisan), as on the rank
-- lines: your faction's, seen in Forever first, in your zone first
-- where a profession's saved route is kept: one per way of picking (Simple route, On a budget), so ticking one and
-- back gives you your route again (user 2026-12-06); neither ticked: the profession's name, as before
function PW.RouteKey(prof)
  return prof .. (PW.ProfSimple() and "|simple" or "") .. (PW.ProfBudget() and "|budget" or "")
end

local function recipeTrainer(prof, learn, spell)
  -- who teaches this recipe (ForeverDB), else a trainer of the rank it's learned at
  local own = spell and PW.StepTrainer and PW.StepTrainer(spell)
  if own then return own end
  local cap = (learn or 0) >= 225 and 225 or (learn or 0) >= 150 and 150 or (learn or 0) >= 75 and 75 or 1
  local tr = PW.World and PW.World.Trainer and (PW.World.Trainer(prof, cap) or PW.World.Trainer(prof))
  return tr and tr.name and tr or nil
end

-- the next rank to train at a rank's cap (Forever: Journeyman skill 50 + level 10, Expert 125 + 20, Artisan 200 + 35;
-- wow-forever-notes.md). Costs: ForeverDB's rank prices players saw in Forever (0.35.8; none before).
local RANKS = { [75] = { "Journeyman", 10 }, [150] = { "Expert", 20 }, [225] = { "Artisan", 35 },
  [1] = { "Apprentice", 0 } }   -- (1: learning the profession, for one you haven't learned; no level on Forever's data)
-- shown like the pattern line (user 2026-12-04: less text; the cost in white on the right, a waypoint to a trainer;
-- greyed while your level is too low, as gear you can't wear yet; the details in the tooltip)
-- ranks not taught by a trainer (Wowhead Forever fishing overview): Expert from a book, Artisan from a quest. Only a
-- fallback now: PW.RANK_OTHER (Data_RankTrainers.lua, ForeverDB) has these with places and prices
local RANK_HOW = { Fishing = {
  [150] = { "Learn Expert", "Expert Fishing - The Bass and You: Old Man Heming, Booty Bay" },
  [225] = { "Learn Artisan", "Nat Pagle's quest, Dustwallow Marsh" },
} }
-- at the cap with the next rank out of reach (your level): the next rank's { name, level } and whether that's so
local function rankLock(p)
  local rk = RANKS[p.max]
  return rk, (rk and p.rank >= p.max and (call(UnitLevel, "player") or 0) < rk[2]) and true or false
end
local difficulty   -- a recipe's skill-up colour at a skill (defined below)
-- your route and a cheaper one found since (user 2026-12-06: was messy; less text, both routes compact, the choice
-- at the bottom rather than on the routes' heading lines): Current route and Proposed route boxes, each step's crafts
-- and cost in columns (how it's learned, new steps and the sums in tooltips), then a Choose box with Keep current and
-- Choose proposed, each with what it costs in all
function PW.CompareRoutes(p, rc, saved, bestSig)
  local list = {}
  local mineSpells = {}
  for _, sg in ipairs(rc.mine.segments) do if sg.r then mineSpells[sg.r.spell] = true end end
  local function block(title, route, markNew)
    list[#list + 1] = { header = title }
    list[#list + 1] = { colhead = true, left = "|cffffd100Step|r", cols = { "|cffffd100Crafts|r", "|cffffd100Costs|r", "" } }
    for _, sg in ipairs(route.segments) do
      if sg.r then
        local new = markNew and not mineSpells[sg.r.spell]
        local learn = not sg.known and (sg.r.src == "V" and "Needs its pattern." or "A trainer teaches it.") or nil
        list[#list + 1] = { icon = sg.r.product and itemIcon(sg.r.product),
          left = ("%d-%d   %s%s"):format(sg.from, sg.to, difficulty(sg.r, sg.from) .. sg.r.name .. "|r",
            new and ("  " .. GREEN .. "new|r") or (learn and ("  " .. WARN .. "*|r") or "")),
          cols = { "x" .. sg.crafts, money(sg.cost), "" },
          tip = { sg.r.name, ("Skill %d to %d: about %d crafts."):format(sg.from, sg.to, sg.crafts),
            { "Costs", money(sg.cost) }, learn, new and "Not in your current route." or nil } }
      end
    end
  end
  local mineLearn, bestLearn = PW.RouteLearnCost(rc.mine), PW.RouteLearnCost(rc.best)
  local mineAll, bestAll = rc.mine.total + mineLearn, rc.best.total + bestLearn
  block("Current route", rc.mine)
  block("Proposed route", rc.best, true)
  list[#list + 1] = { header = "Choose" }
  local function sumsTip(title, route, learn, all)
    return { title, { "Materials", money(route.total) }, { "Patterns and training", money(learn) }, { "In all", money(all) },
      "Costs count what's in your bags. Prices move with each Auction House scan. * needs a pattern or trainer." }
  end
  list[#list + 1] = { left = "Current route", cols = { "", money(mineAll), "" }, tip = sumsTip("Current route", rc.mine, mineLearn, mineAll),
    button = { text = "Keep current", onClick = function()
      saved.dismissed = bestSig
      PW.routeCompare = nil; PW:PaintProfessions()
    end, tip = { "Keep your route", "The proposed route won't be offered again (a different one would be)." } } }
  list[#list + 1] = { left = "Proposed route   " .. GREEN .. "saves " .. money(mineAll - bestAll) .. "|r",
    cols = { "", money(bestAll), "" }, tip = sumsTip("Proposed route", rc.best, bestLearn, bestAll),
    button = { text = "Choose proposed", onClick = function()
      local cd = PW:CharData()
      cd.routes[PW.RouteKey(p.name)] = PW.RouteSave(rc.best, saved)
      cd.routes[PW.RouteKey(p.name)].dismissed = nil
      PW.routeCache, PW.routeCompare = nil, nil
      PW:PaintProfessions()
    end, tip = { "Switch to the proposed route", "It becomes your route. Anything already on your shopping list for the old one stays there: take off what you no longer need." } } }
  return list
end

-- how to get the rank you train at a cap (75 Journeyman, 150 Expert, 225 Artisan; 1: Apprentice, learning the
-- profession): a trainer, a book or a quest, with where, the cost and the level it needs. The row's rankCost is what
-- it costs, for a route's totals (a preview of a profession you haven't learned counts every rank).
local function rankRow(p, cap)
  local r = RANKS[cap]
  if not r then return nil end
  local lvl = call(UnitLevel, "player") or 0
  local ready = lvl >= r[2]
  -- a rank you don't train (Cooking, First Aid, Fishing): Expert from a book, Artisan from a quest, with your faction's
  -- vendor or quest giver as players saw them in Forever (ForeverDB; user 2026-12-06: Cooking only said "Train Artisan")
  local other = PW.RANK_OTHER and PW.RANK_OTHER[p.name] and PW.RANK_OTHER[p.name][cap]
  local mine = call(UnitFactionGroup, "player") == "Horde" and "H" or "A"
  local row
  for _, o in ipairs(other or {}) do if o[1] == "B" or o[1] == mine then row = row or o end end
  if row then
    usedFDB = true
    local book = other.book
    local need = math.max(r[2], book and 0 or (row[10] or 0))
    ready = lvl >= need
    local levelTip = { "Needs level", ready and tostring(need) or (RED .. need .. "  (you're " .. lvl .. ")|r") }
    local capLine = "Your " .. p.name .. " can't go past " .. cap .. " until you do."
    if book then
      local bookName = PW.itemName(book)
      if PW.IsStandInName(bookName) then
        waitingNames = true
        call(C_Item and C_Item.RequestLoadItemDataByID, book)
      end
      local src = { kind = "vendor", npc = row[2], name = row[3], title = row[4] ~= "" and row[4] or nil, map = row[5], x = row[6],
        y = row[7], zone = row[8], price = row[9], fdb = true }
      local where = row[3] .. (src.title and (" <" .. src.title .. ">") or "") .. ", " .. row[8]
      -- (the row: what, its price and a button; the book, vendor and level in the tooltip: user 2026-12-07)
      return { icon = itemIcon(book), dim = not ready or nil,
        left = (ready and WARN or GREY) .. "Learn " .. r[1] .. "|r",
        right = (ready and "" or GREY) .. money(row[9]) .. (ready and "" or "|r"),
        rankCost = row[9],
        button = waypointButton("rankbook:" .. p.name, src, bookName, itemIcon(book), book, { bookName, where, "the vendor" }, "Add Vendor Waypoint"),
        tip = { "Learn " .. r[1], "Buy " .. bookName .. " from " .. where .. ", and read it.", levelTip,
          capLine, GREY .. FDB_CREDIT .. "|r" } }
    end
    local src = { kind = "quest", quest = row[2], name = row[3], giver = row[4], map = row[5], x = row[6], y = row[7],
      zone = row[8], level = row[9], req = row[10], fdb = true }
    -- the quest needs your skill at the cap to start (user 2026-12-09: Nat Pagle wants Fishing 225; neither Wowhead
    -- Forever nor ForeverDB lists a skill). Cooking's and First Aid's are taken to be the same: late, never early
    local skillOK = p.rank >= cap
    local skillTip = { "Needs " .. p.name, skillOK and tostring(cap) or (RED .. cap .. "  (you're " .. p.rank .. ")|r") }
    ready = ready and skillOK
    return { icon = p.icon, dim = not ready or nil,
      left = (ready and WARN or GREY) .. "Learn " .. r[1] .. "|r",
      right = "",
      button = waypointButton("rankquest:" .. p.name, src, row[3], p.icon, nil, { row[3], row[4] .. ", " .. row[8], "the quest giver" }, "Add Quest Waypoint"),
      tip = { "Learn " .. r[1], "The quest " .. row[3] .. " (level " .. row[9] .. ", from level " .. row[10] .. ") teaches it.",
        "From " .. row[4] .. ", " .. row[8] .. ".", levelTip, skillTip, capLine, GREY .. FDB_CREDIT .. "|r" } }
  end
  local how = RANK_HOW[p.name] and RANK_HOW[p.name][cap]
  if how then
    return { icon = p.icon, dim = not ready or nil,
      left = (ready and WARN or GREY) .. how[1] .. "|r",
      tip = { how[1], how[2], { "Needs level", ready and tostring(r[2]) or (RED .. r[2] .. "  (you're " .. lvl .. ")|r") },
        "Your " .. p.name .. " can't go past " .. cap .. " until you do." } }
  end
  local cost = PW.World and PW.World.RankCost and PW.World.RankCost(p.name, cap)
  if cost then usedFDB = true end
  local tr = PW.World and PW.World.Trainer and PW.World.Trainer(p.name, cap)
  if tr and tr.fdb then usedFDB = true end   -- the page then carries the credit line
  local pinKey = "trainer:" .. p.name .. (p.unlearned and (":" .. cap) or "")
  local what = cap == 1 and ("Learn " .. p.name) or ("Train " .. r[1])
  local btn = tr and tr.map and waypointButton(pinKey, tr, what, p.icon, nil,
    { tr.name or "Trainer", (tr.title and ("<" .. tr.title .. ">, ") or "") .. (tr.zone or "?"), "this trainer" }, "Add Trainer Waypoint",
    { prof = p.name, cap = cap }) or nil
  local tip = { what,
    { "Needs level", ready and tostring(r[2]) or (RED .. r[2] .. "  (you're " .. lvl .. ")|r") },
    (not cost) and { "Cost", "not known yet (shown at the trainer)" } or nil,
    cap == 1 and ("A " .. p.name .. " trainer teaches it (Apprentice, up to 75).")
      or ("Trainable from skill " .. (cap - 25) .. ". Your " .. p.name .. " can't go past " .. cap .. " until you do, and the next recipes need it."),
    (not tr) and ("At any " .. p.name .. " trainer.") or nil,
    tr and ("Trainer: " .. (tr.name or "a trainer") .. (tr.title and (" <" .. tr.title .. ">") or "") .. ", " .. (tr.zone or "?")
      .. (tr.taught and (tr.seen and ": players saw them teach it in WoW Forever." or ".")
        or (". QuestieDB doesn't say which trainers teach " .. r[1] .. ": one titled Artisan or Master, or in your zone, is picked."))) or nil,
    (cost or (tr and tr.fdb)) and (GREY .. FDB_CREDIT .. "|r") or nil,
    tr and tr.classic and PW.CLASSIC_NOTE or nil }
  return { icon = p.icon, dim = not ready or nil,
    -- (the trainer, where and the level: in the tooltip; user 2026-12-07)
    left = (ready and WARN or GREY) .. what .. "|r", rankCost = cost,
    right = cost and ((ready and "" or GREY) .. money(cost) .. (ready and "" or "|r")) or "",
    button = btn, tip = tip }
end

-- at your rank's cap: how to get the next rank
-- (from 25 below the cap for a rank a trainer teaches: Wowhead Forever, Artisan Leatherworking "Requires
-- Leatherworking (200)", Expert 125, Journeyman 50; user 2026-12-06: a player at 217 never saw where to get Artisan.
-- Book and quest ranks too (user 2026-12-09: Fishing 223 and no Artisan shown): Wowhead Forever's Expert Fishing,
-- Cooking and First Aid books "Requires <profession> (125)"; a quest rank shows early too, greyed until your skill is
-- at the cap, which the quest needs to start)
local function nextRankRow(p)
  if not RANKS[p.max] or p.max == 1 then return nil end
  if p.rank < p.max - 25 then return nil end
  return rankRow(p, p.max)
end

-- an item's name now; one the game hasn't loaded is asked for, and the page painted again when it comes
local function nameOf(id)
  local n = PW.itemName(id)
  if PW.IsStandInName(n) then
    waitingNames = true
    call(C_Item and C_Item.RequestLoadItemDataByID, id)
  end
  return n
end

---------------------------------------------------------------------------
-- the look of the game's own profession page (user 2026-12-04: "theme the professions sections like the actual
-- professions window"). Its art is copied from the page the window shows (still there under ours, only invisible),
-- so it matches Forever's own window and follows the profession: the recipe list's background behind Your
-- professions, the recipe page's profession picture behind the right side (our boxes see-through over it), the
-- recipe list's border on our boxes. /pw profart saves what was found.
---------------------------------------------------------------------------
-- a texture's art: { atlas } or { file, coords }
local function artOf(t)
  if not (t and t.GetTexture) then return nil end
  local atlas = t.GetAtlas and t:GetAtlas()
  if atlas and atlas ~= "" then return { atlas = atlas } end
  local file = t:GetTexture()
  if file then return { file = file, coords = { t:GetTexCoord() } } end
end
-- a frame's biggest shown texture (its background), when it has no named one
local function biggest(f)
  if not (f and f.GetRegions) then return nil end
  local best, bw = nil, 0
  local ok, regions = pcall(function() return { f:GetRegions() } end)
  for _, r in ipairs(ok and regions or {}) do
    if r.GetObjectType and r:GetObjectType() == "Texture" then
      local w = (r.GetWidth and r:GetWidth() or 0) * (r.GetHeight and r:GetHeight() or 0)
      if w > bw then best, bw = r, w end
    end
  end
  return best
end
local function setArt(t, art)
  if not art then t:Hide() return false end
  if art.atlas and t.SetAtlas then
    local ok = pcall(t.SetAtlas, t, art.atlas)
    if not ok then t:Hide() return false end
  else
    t:SetTexture(art.file)
    if art.coords and #art.coords > 0 then t:SetTexCoord(unpack(art.coords)) end
  end
  t:Show()
  return true
end
-- the borders: the recipe list's NineSlice layout on ours (Blizzard's NineSliceUtil), when both are there
local function applyBorder(box, layout)
  local util = rawget(_G, "NineSliceUtil")
  local ns = tbl(box.NineSlice)
  if layout and ns and util and type(util.ApplyLayoutByName) == "function" then pcall(util.ApplyLayoutByName, ns, layout) end
end

function PW.ThemeProfessions()
  local pf = G("ProfessionsFrame")
  if not (page and pf) then return end
  local cp = tbl(pf.CraftingPage)
  local list = cp and tbl(cp.RecipeList)
  local form = cp and tbl(cp.SchematicForm)
  local listArt = list and (artOf(tbl(list.Background)) or artOf(biggest(list)))
  local formArt = form and (artOf(tbl(form.Background)) or artOf(biggest(form)))
  local listNS = list and tbl(list.BackgroundNineSlice)
  local layout = listNS and listNS.layoutType or (list and list.layoutType)
  local found = { list = listArt, form = formArt, layout = layout, at = time() }
  PW.profArt = found
  setArt(profBox.art, listArt)
  if setArt(page.art, formArt) then
    page.art:SetAlpha(0.9)
  end
  page.wash:SetColorTexture(0.04, 0.035, 0.03, 1)   -- (solid: nothing of the window's own page shows through)
  -- our boxes over the picture: their own dark fill turned down so it shows through
  for _, bx in ipairs(boxes) do
    local fill = tbl(bx.Bg) or tbl(bx.Background)
    if fill and fill.SetAlpha then fill:SetAlpha(formArt and 0.35 or 1) end
    applyBorder(bx, layout)
  end
  applyBorder(profBox, layout)
end

-- a recipe's name in the game's skill-up colours at that skill: orange (always a point), yellow, green, grey (none)
local DIFFICULTY = { "|cffff8040", "|cffffff00", "|cff40c040", "|cff808080" }
function difficulty(r, skill)   -- (declared above, for PW.CompareRoutes)
  local c = r and r.colors
  if not (c and skill) then return "|cffffffff" end
  if skill < (c[2] or 0) then return DIFFICULTY[1] end
  if skill < (c[3] or 0) then return DIFFICULTY[2] end
  if skill < (c[4] or 0) then return DIFFICULTY[3] end
  return DIFFICULTY[4]
end

local function paintGold()
  if goldFs then goldFs:SetText(GREY .. "Your gold|r   " .. money(call(GetMoney) or 0)) end
end
PW:On("PLAYER_MONEY", paintGold)
-- Within my gold: the route follows your gold (once the money settles: a sale or a buy can fire this several times)
local moneyRepaint
PW:On("PLAYER_MONEY", function()
  if not PW.ProfAfford() or moneyRepaint then return end
  moneyRepaint = true
  C_Timer.After(0.5, function()
    moneyRepaint = nil
    if page and page:IsVisible() then PW:PaintProfessions() end
  end)
end)

-- a profession you haven't learned (user 2026-12-06): a preview from skill 1. Its first lines: what it is, the two
-- main professions limit when you're at it, and where to learn it (Apprentice: a trainer, with a waypoint)
local function previewHead(p, mains)
  local out = {}
  local what = p.secondary and ("You haven't learned " .. p.name .. ". It's a secondary profession: you can learn it on top of your two main ones.")
    or ("You haven't learned " .. p.name .. ". This is what it takes from skill 1.")
  out[#out + 1] = { note = what }
  if not p.secondary and (mains or 0) >= 2 then
    out[#out + 1] = { note = WARN .. "You have two main professions: learning " .. p.name .. " means dropping one of them.|r" }
  end
  out[#out + 1] = rankRow(p, 1)
  return out
end

local function paintProfessions()
  paintGold()
  addRouteBtn:Hide()   -- shown again by the route view when it has something to buy
  usedFDB = false
  creditFs:Hide()   -- (shown again at the end if a ForeverDB price was used)
  setFit(profHead, "")   -- the boxes say it all (user 2026-12-05: repeated text); only "no professions" uses it
  -- yours and the secondary ones you haven't learned on top; the main ones you don't have under Not learned
  local profs, inactive, mains = PW:ProfessionList()
  local all = {}
  for _, p in ipairs(profs) do all[#all + 1] = p end
  for _, p in ipairs(inactive) do all[#all + 1] = p end
  local found = false
  for _, p in ipairs(all) do if p.name == PW.profName then found = true end end
  if not found then
    PW.profName = nil
    for _, p in ipairs(profs) do if p.data and not p.unlearned then PW.profName = p.name break end end
    for _, p in ipairs(profs) do if not PW.profName and not p.unlearned then PW.profName = p.name end end
    PW.profName = PW.profName or (profs[1] and profs[1].name)
  end
  local y = -HEAD_H - 2
  goalBox:Hide(); goalBox.label:Hide()
  for i, b in ipairs(profBtns) do
    local p = profs[i]
    -- the Goal box beside the picked profession's skill (a crafting one with a route: Level up)
    if p and p.name == PW.profName and not p.unlearned and p.data and PW.RECIPES and PW.RECIPES[p.name]
        and (PW.profView or 1) == 1 then
      local tgt, usual = PW.RouteTarget(p)
      goalBox.prof, goalBox.isDefault = p.name, usual
      if not (goalBox.HasFocus and goalBox:HasFocus()) then goalBox:SetText(tostring(tgt)) end
      if goalBox.SetTextColor then
        if usual then goalBox:SetTextColor(.6, .6, .6) else goalBox:SetTextColor(1, 1, 1) end
      end
      goalBox:ClearAllPoints(); goalBox:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -6, 4)
      if goalBox.SetFrameLevel then goalBox:SetFrameLevel((b.GetFrameLevel and b:GetFrameLevel() or 0) + 3) end
      goalBox:Show(); goalBox.label:Show()
    end
    if p then
      b.prof = p.name
      b.icon:SetTexture(p.icon or 134400)
      if b.icon.SetDesaturated then b.icon:SetDesaturated(p.unlearned and true or false) end
      setFit(b.name, p.unlearned and (GREY .. p.name .. "|r") or p.name)
      b.rank:SetText(p.unlearned and (GREY .. "not learned|r") or (p.rank .. " / " .. p.max))
      b.sel:SetShown(p.name == PW.profName)
      b:ClearAllPoints(); b:SetPoint("TOPLEFT", 8, y)
      y = y - 46
      b:Show()
    else b:Hide() end
  end
  -- Not learned: folded to one line unless opened, or one of them is picked
  local picked = false
  for _, p in ipairs(inactive) do if p.name == PW.profName then picked = true end end
  local open = PathwayDB.showNotLearned or picked
  inactiveHead:SetShown(#inactive > 0)
  inactiveHead:ClearAllPoints(); inactiveHead:SetPoint("TOPLEFT", 8, y - 4)
  inactiveHead.text:SetText(("Not learned (%d)  %s"):format(#inactive, open and "-" or "+"))
  y = y - 26
  -- the credit goes under the last row (user 2026-12-06: pinned to the bottom, it lay over Mining and Skinning); rows
  -- squeeze up to 20 high when the box is short, so both fit
  local step = 25
  local boxH = profBox.GetHeight and profBox:GetHeight() or 0
  if open and boxH > 0 then
    local room = boxH + y - 52   -- what's left below the header, keeping ~3 lines for the credit
    step = math.max(20, math.min(25, math.floor(room / math.max(1, #inactive))))
  end
  for i, b in ipairs(inactiveBtns) do
    local p = open and inactive[i]
    if p then
      b.prof = p.name
      b.icon:SetTexture(p.icon or 134400)
      setFit(b.name, p.name)
      b.sel:SetShown(p.name == PW.profName)
      b:ClearAllPoints(); b:SetPoint("TOPLEFT", 8, y)
      b:SetHeight(step - 1)
      y = y - step
      b:Show()
    else b:Hide() end
  end
  creditFs:ClearAllPoints()
  creditFs:SetPoint("TOPLEFT", 10, y - 6); creditFs:SetPoint("TOPRIGHT", -10, y - 6)
  PW.profView = PW.profView or 1
  for i, b in ipairs(viewBtns) do Widgets.selectTab(b, i == PW.profView) end
  local p
  for _, x in ipairs(all) do if x.name == PW.profName then p = x end end
  Widgets.setTabText(viewBtns[1], p and not p.data and p.gather and "Where to go" or "Level up", 130)
  Widgets.setTabText(viewBtns[2], "Make profit", 130)
  if not p then
    setFit(profHead, "You have no professions yet. Visit a trainer in any capital city.")
    unavailBox:Hide(); modeBtn:Hide()
    setLines({}); return
  end
  -- Show unavailable only when something is held back: at the cap, the next rank out of reach (crafting professions)
  local rk, locked = rankLock(p)
  unavailBox:SetShown((p.data and locked) and true or false)
  -- the route options: on a profession's Level up view (crafting: one with recipes to plan)
  local routed = (PW.profView or 1) == 1 and PW.RECIPES and PW.RECIPES[p.name] ~= nil
  modeBtn:SetShown(routed)

  unavailBox:SetChecked(PathwayDB.showUnavailable and true or false)
  local market = PW:PriceData()
  local prices = market and market.prices
  if not p.data then
    local g, cur, nxt = PW.GatherBands(p.name, p.rank)
    if not g then
      setLines({ { left = p.gather and ("Pathway has no " .. p.name .. " route yet.") or ("Pathway has no " .. p.name .. " recipe data yet."),
        sub = p.gather and "Gathering: your skill rises as you gather. Herbalism, Mining, Skinning and Fishing have routes so far." or "Ask for it to be added." } })
      return
    end
    local list = {}
    if PW.profView == 1 then
      list[#list + 1] = { header = p.unlearned and ("Where to gather, from skill 1") or "Where to gather for your skill" }
      if p.unlearned then for _, r in ipairs(previewHead(p, mains)) do list[#list + 1] = r end end
      -- (the gathering tip: in each band's tooltip, not a note on the page; user 2026-12-07)
      list[#list + 1] = nextRankRow(p)
      -- your band and the next: click one to see what grows there (user 2026-12-04)
      local ci = 1
      for i, b in ipairs(g.bands) do if b == cur then ci = i end end
      local pick = PW.gatherPick and PW.gatherPick.prof == p.name and PW.gatherPick.i or ci
      if pick ~= ci and pick ~= ci + 1 then pick = ci end
      for i = ci, math.min(ci + 1, #g.bands) do
        local b = g.bands[i]
        local clickable = b[4] ~= nil and (i ~= ci or nxt ~= nil)
        if b.fdb then usedFDB = true end
        -- the first zone, and how many more (user 2026-12-07: the full list ran off; it's in the tooltip)
        local zones = {}
        for z in ((b[3] or ""):gsub("%s*%b()", "")):gmatch("[^,;]+") do
          z = z:gsub("^%s+", ""):gsub("%s+$", "")
          if z ~= "" then zones[#zones + 1] = z end
        end
        local short = (zones[1] or b[3] or "") .. (#zones > 1 and (GREY .. "  +" .. (#zones - 1) .. "|r") or "")
        list[#list + 1] = { icon = b[4] and itemIcon(b[4][1]) or p.icon, left = ("%d-%d   %s"):format(b[1], b[2], short),
          -- your band's bar is filled to your skill; the next band's is empty (user 2026-12-05: no "you are here" text)
          bar = { b[1], b[2], i == ci and p.rank or nil }, chevron = clickable or nil,
          tip = { ("%d-%d"):format(b[1], b[2]), b[3],
            PW.ZonesTooHigh(b[3]) and (RED .. "Above your level: " .. PW.ZonesTooHigh(b[3]) .. ".|r") or nil,
            i == ci and ("Your skill: " .. p.rank .. ".") or "The next band.",
            clickable and ("Click to see what " .. (g.see or "grows") .. " there.") or nil,
            g.tip and (GREY .. g.tip .. "|r") or nil, g.source and (GREY .. "Source: " .. g.source .. ".|r") or nil,
            b.fdb and (GREY .. "Zones: the most to gather in this range (ForeverDB, from Classic's spawns until players see them in Forever). " .. FDB_CREDIT .. "|r") or nil },
          picked = clickable and i == pick or nil,
          onClick = clickable and function() PW.gatherPick = { prof = p.name, i = i }; PW:PaintProfessions() end or nil }
      end
      local shown = g.bands[pick]
      if shown and shown[4] then
        list[#list + 1] = { header = ("What %s at %d-%d"):format(g.see or "grows", shown[1], shown[2]) }
        for _, id in ipairs(shown[4]) do
          local sk, zone = PW.GatherSkill(p.name, id)
          local later = sk and sk > p.rank
          list[#list + 1] = { icon = itemIcon(id), left = later and (GREY .. nameOf(id) .. "|r") or nameOf(id), dim = later or nil,
            right = prices and prices[id] and money(prices[id]) or "",
            tip = sk and { nameOf(id), later and (RED .. "Needs " .. p.name .. " " .. sk .. ".|r") or { "Needs", p.name .. " " .. sk },
              zone and { "Grows most in", zone } or nil,
              PW.ZonesTooHigh(zone) and (RED .. "Above your level: " .. PW.ZonesTooHigh(zone) .. ".|r") or nil,
              GREY .. "Skill and zone: Wowhead Forever.|r" } or nil }
        end
      end
    else
      local sells = PW.GatherPrices(p.name, p.rank, market)
      list[#list + 1] = { header = "Best sellers you can gather now" }
      if #sells == 0 then list[#list + 1] = { left = GREY .. (prices and "Nothing priced yet for this profession." or "Scan the Auction House to see prices.") .. "|r" } end
      for _, e in ipairs(sells) do
        -- the band and its zones, without the notes in brackets: one short line under each, the same for every
        -- gathering profession (user 2026-12-05)
        if e.band.fdb then usedFDB = true end
        -- (where it grows: in its tooltip; user 2026-12-07)
        -- (a herb: its own skill and the zone most of it grows in, not the band's zones, which are where the most
        -- herbs of the range grow; user 2026-12-08: Gromsblood read as growing in Stranglethorn Vale)
        local tip
        if e.skill then
          tip = { nameOf(e.id), e.later and (RED .. "Needs " .. p.name .. " " .. e.skill .. ".|r") or { "Needs", p.name .. " " .. e.skill },
            e.zone and { "Grows most in", e.zone } or nil,
            PW.ZonesTooHigh(e.zone) and (RED .. "Above your level: " .. PW.ZonesTooHigh(e.zone) .. ".|r") or nil,
            GREY .. "Skill and zone: Wowhead Forever.|r" }
        else
          tip = { nameOf(e.id), { "Skill", ("%d-%d"):format(e.band[1], e.band[2]) }, (e.band[3]:gsub("%s*%b()", "")),
            PW.ZonesTooHigh(e.band[3]) and (RED .. "Above your level: " .. PW.ZonesTooHigh(e.band[3]) .. ".|r") or nil }
        end
        tip[#tip + 1] = GREY .. "The price is the cheapest listing on your Auction House; selling a stack may take a while.|r"
        list[#list + 1] = { icon = itemIcon(e.id), left = e.later and (GREY .. nameOf(e.id) .. "|r") or nameOf(e.id), dim = e.later or nil,
          right = money(e.price), tip = tip }
      end
    end
    -- the credit line here too (rank trainers and zones past 225 come from ForeverDB)
    creditFs:SetText("Trainers and zones: " .. FDB_CREDIT .. ".")
    creditFs:SetShown(usedFDB == true)
    setLines(list)
    return
  end
  if not prices then
    -- how to learn the next rank needs no prices: shown before any scan too (a new player's first look)
    local nl = { { left = "No Auction House prices yet.", sub = "Scan the Auction House (or with Auctionator) so routes and profits can be priced." } }
    local rk = nextRankRow(p)
    if rk then table.insert(nl, 1, rk) end
    if p.unlearned then for i, r in ipairs(previewHead(p, mains)) do table.insert(nl, i, r) end end
    creditFs:SetText("Trainers: " .. FDB_CREDIT .. ".")
    creditFs:SetShown(usedFDB == true)
    setLines(nl)
    return
  end
  local list = {}
  if PW.profView == 1 then
    -- Sell price (was Make back), three ways in the Shopping list's columns (user 2026-12-08, was a mode under Sell price
    -- options): to a vendor (sure), half on the AH and the rest to a vendor, all on the AH
    local SELLS = { { "|cffffd100Sell Vendor|r", "|cffffd100Vendor|r" }, { "|cffffd100Sell Vendor + AH|r", "|cffffd100Vendor + AH|r" },
      { "|cffffd100Sell AH|r", "|cffffd100AH|r" } }
    -- the rank's cap, the next 25 at the cap, the whole way for a preview; or the Goal box's skill (user 2026-12-08)
    local target = PW.RouteTarget(p)
    -- the route only changes with your skill, the prices or your bags: worked out once per change
    -- (any change to your bags: what you made or bought counts at once, user 2026-12-05; was the free slots, which a
    -- craft or a buy onto a stack you already have doesn't change)
    local key = table.concat({ p.name, p.rank, target, tostring(market and market.at), PW.bagGen or 0,
      PW.ProfBudget() and "budget" or "", PW.ProfSimple() and "simple" or "", p.unlearned and "preview" or "" }, "|")
    -- the route you're on stays (user 2026-12-05: "earlier she was told to make Barbaric Leggings, now she is told to
    -- buy a new pattern"): it's saved, re-priced from your skill and today's prices, and a cheaper one found since is
    -- offered beside it, to compare, rather than replacing it
    local cd = PW:CharData()
    cd.routes = cd.routes or {}
    if p.unlearned and (not PW.routeCache or PW.routeCache.key ~= key) then
      -- a preview isn't saved as your route (browsing doesn't change anything)
      local best = PW.Route(p.name, p.rank, target, market)
      PW.routeCache = { key = key, route = best, best = best }
    elseif not PW.routeCache or PW.routeCache.key ~= key then
      local saved = cd.routes[PW.RouteKey(p.name)]
      local best = PW.Route(p.name, p.rank, target, market)
      local mine = saved and PW.Route(p.name, p.rank, target, market, PW.FollowOf(saved)) or nil
      cd.routes[PW.RouteKey(p.name)] = PW.RouteSave(mine or best, saved)
      PW.routeCache = { key = key, route = mine or best, best = best, mine = mine }
    end
    local rc = PW.routeCache
    local route = rc.route
    -- Within my gold: only the steps your gold covers now (see PW.AffordCut)
    local afford
    if PW.ProfAfford() and not p.unlearned then
      local gold = call(GetMoney) or 0
      local segs, reach, whole, spent = PW.AffordCut(route, p.name, market, gold)
      afford = { reach = reach, whole = whole, spent = spent, gold = gold, cut = #segs < #route.segments or (segs[#segs] and segs[#segs].partOf) }
      local copy = {}
      for k, v in pairs(route) do copy[k] = v end
      copy.segments = segs
      route = copy
    end
    -- a cheaper route than yours: saves at least 5% and 50s, patterns and training counted
    local saving, bestSig = 0, nil
    if rc.mine then
      bestSig = PW.RouteSig(rc.best)
      if bestSig ~= PW.RouteSig(rc.mine) then
        local mineAll = rc.mine.total + PW.RouteLearnCost(rc.mine)
        local bestAll = rc.best.total + PW.RouteLearnCost(rc.best)
        if mineAll - bestAll >= math.max(5000, mineAll * 0.05) then saving = mineAll - bestAll end
      end
    end
    local saved = cd.routes[PW.RouteKey(p.name)]
    if PW.routeCompare == p.name and saving > 0 and not p.unlearned then
      setLines(PW.CompareRoutes(p, rc, saved, bestSig))
      return
    end
    PW.routeCompare = nil
    local anyAH = false
    for _, it in ipairs(route.shopping) do if forList(it) then anyAH = true end end
    -- past the cap while the next rank is out of reach (your level): hidden unless Show unavailable (user 2026-12-05)
    local showAll = PathwayDB.showUnavailable
    local function future(sg) return locked and sg.from >= p.max end
    local hiddenN = 0
    if not showAll then for _, sg in ipairs(route.segments) do if future(sg) then hiddenN = hiddenN + 1 end end end
    -- Next step only (user 2026-12-06: a long route was overwhelming): the Route and Shopping list show just the step
    -- you're on, its totals too; the rest of the route is kept, one click away. On by default (user 2026-12-06):
    -- nil = next step only, false = all steps
    local nextOnly = PathwayDB.nextStepOnly ~= false and not p.unlearned   -- a preview shows the whole way
    local nextSg, laterN = nil, 0
    for _, sg in ipairs(route.segments) do
      if not (future(sg) and not showAll) then
        if not nextSg then nextSg = sg else laterN = laterN + 1 end
      end
    end
    local function hide(sg) return (future(sg) and not showAll) or (nextOnly and sg ~= nextSg) end
    local _, usualTarget = PW.RouteTarget(p)
    local routeHead = { header = (p.unlearned and "Route from skill 1" or "Route") .. (usualTarget and "" or (" to " .. target)) }
    list[#list + 1] = routeHead
    -- a preview: where to learn it first, then every rank's training at its cap, between the steps
    local rankDone, rankSum = {}, 0
    local function rankAt(cap)
      if rankDone[cap] then return end
      rankDone[cap] = true
      local row = rankRow(p, cap)
      if row then
        rankSum = rankSum + (row.rankCost or 0)
        list[#list + 1] = row
      end
    end
    if p.unlearned then
      for _, r in ipairs(previewHead(p, mains)) do
        if r.rankCost then rankSum = rankSum + r.rankCost end
        list[#list + 1] = r
      end
      rankDone[1] = true
    end
    if nextSg and (laterN > 0 or nextOnly) and not p.unlearned then
      -- on the Route box's banner (user 2026-12-06: no note in the route, the button back under its heading)
      routeHead.button = { text = nextOnly and "Show all steps" or "Next step only", on = nil,
        onClick = function() if nextOnly then PathwayDB.nextStepOnly = false else PathwayDB.nextStepOnly = nil end; PW:PaintProfessions() end,
        tip = nextOnly and { "Next step only", ("The Route and Shopping list show only the step you're on (%d more after it), "
            .. "and the totals are for that step. Click to show the whole route again."):format(laterN) }
          or { "All steps", ("All %d steps, with what each needs. Click to show only the step you're on in the Route and Shopping "
            .. "list, with the totals for that step: less to read. The rest of the route is kept."):format(laterN + 1) } }
    end
    if saving > 0 and saved.dismissed ~= bestSig then
      list[#list + 1] = { note = ("A cheaper route turned up since you started this one: about %s less. Your route is shown below.")
          :format(money(saving)),
        button = { text = "Compare", onClick = function() PW.routeCompare = p.name; PW:PaintProfessions() end,
          tip = { "Compare routes", "Yours and the cheaper one side by side, to keep yours or switch." } } }
    end
    if afford and afford.cut then
      list[#list + 1] = { note = afford.reach
          and ("Your gold (%s) takes you to about %d. The rest of the route, about %s more, shows as your gold grows."):format(
            money(afford.gold), afford.reach, money(math.max(0, afford.whole - afford.spent)))
          or ("Your gold (%s) doesn't cover the next step yet (about %s). Make profit lists crafts that earn some."):format(
            money(afford.gold), money(afford.whole)),
        tip = { "Within my gold", "Only the steps you can pay for now: the materials to buy and the recipes or patterns to learn. "
          .. "Untick Within my gold to see the whole route." } }
    end
    -- (the front clean, the detail in tooltips: user 2026-12-07) why steps are hidden: Show unavailable's tooltip
    unavailBox.extra = hiddenN > 0 and (WARN .. ("Hidden now: the steps past %d, until you can train %s (level %d).")
      :format(p.max, rk[1], rk[2]) .. "|r") or nil
    list[#list + 1] = nextRankRow(p)
    for _, sg in ipairs(route.segments) do
      if p.unlearned then
        for _, cap in ipairs({ 75, 150, 225 }) do if sg.from >= cap then rankAt(cap) end end
      end
      if hide(sg) then
        -- hidden (past what you can train, or Next step only: see the notes above)
      elseif sg.r then
        -- a pattern to buy first: its own line, with where and (once seen at a vendor) what it costs, and a waypoint
        -- to the vendor (user 2026-12-04)
        if not sg.known and sg.r.src == "V" then
          list[#list + 1] = patternRow(p.name, sg.r.name, sg.r.product, nil, sg.r.spell)
        end
        local needsPattern = not sg.known and sg.r.src == "V"
        -- a recipe to learn: what the trainer asks, from ForeverDB (user 2026-12-05)
        local teach = not (sg.known or needsPattern) and PW.TrainerCost(sg.r.spell) or nil
        if teach then usedFDB = true end
        -- (to learn: in its tooltip, not on the row; user 2026-12-07)
        -- a step needing the pattern hangs under it: indented, with a line from the pattern (user 2026-12-04)
        local later = future(sg)
        -- what the step costs and what you make back selling what it makes to a vendor, both plainly on its line
        -- (user 2026-12-05: "Costs X", "Make back X"); what's kept for later steps (a bolt) says so instead
        -- (what it costs and makes back is on the step's Shopping list line, beside its button: user 2026-12-05)
        local back, each = PW.SellBack(sg, p.name, market)
        local half = PW.SellBack(sg, p.name, market, 0.5)
        local allAH = PW.SellBack(sg, p.name, market, 1)
        local cost, kept = PW.StepCost(sg, p.name, market)
        -- taught by only a few trainers: which one, with a waypoint (user 2026-12-06: Guardian Gloves)
        local only = not (sg.known or needsPattern) and PW.RecipeTrainer(sg.r.spell) or nil
        if only then usedFDB = true end
        -- any trainer of the rank teaches it: which one (the rank line's), so "train" never leaves you guessing
        local atTr = not (sg.known or needsPattern or only) and recipeTrainer(p.name, sg.r.learn, sg.r.spell) or nil
        -- (who, when there's a waypoint: in its button's tooltip, not a grey line cut off beside it; user 2026-12-06)
        local onlyBtn = only and only.map and not later
        local tip = { sg.r.name, ("Skill %d to %d: about %d crafts."):format(sg.from, sg.to, sg.crafts) }
        if later then tip[#tip + 1] = RED .. "Needs " .. rk[1] .. " (level " .. rk[2] .. ") first.|r" end
        if not (sg.known or needsPattern) then
          tip[#tip + 1] = WARN .. "Not learned yet: " .. (teach and ("a trainer teaches it for " .. money(teach) .. ".") or "a trainer teaches it.") .. "|r"
        end
        -- (its cost is in the row's column: not again here, user 2026-12-07)
        if back or allAH then
          -- what it sells for three ways, and what it really costs each way (user 2026-12-08)
          local n = sg.crafts * PW.CraftCount(sg.r)
          tip[#tip + 1] = ("Selling the %d you make%s:"):format(n, each and each > 0 and (" (a vendor pays " .. money(each) .. " each)") or "")
          for _, w in ipairs({ { "Sell Vendor", back or 0 }, { "Sell Vendor + AH", half or back or 0 }, { "Sell AH", allAH or back or 0 } }) do
            tip[#tip + 1] = { w[1], money(w[2]) .. (cost and (GREY .. "   really costs " .. money(math.max(0, cost - w[2])) .. "|r") or "") }
          end
        elseif kept then
          tip[#tip + 1] = "What it makes is used by later steps, so it isn't sold."
        elseif PW.NoVendorPrice(sg.r.product) then
          tip[#tip + 1] = "Vendors don't buy it and too few are on the Auction House to count on, so nothing is made back. It's still on the route because it's the cheapest way to level here."
        end
        -- an AH price left out: too few listed to count on (user 2026-12-06: one Minor Mana Potion at 25g)
        do
          local _, listed, thin = PW.AHSellPrice(sg.r.product, market)
          if listed then
            tip[#tip + 1] = ("Only %d listed on the Auction House (at %s): too few to count on, so a vendor's price is used for the AH figures."):format(listed, money(thin))
          end
        end
        if needsPattern then tip[#tip + 1] = "Needs its pattern first (the line above)." end
        if atTr then
          tip[#tip + 1] = "From " .. atTr.name .. (atTr.title and (" <" .. atTr.title .. ">") or "") .. ", " .. (atTr.zone or "?")
            .. ", or any " .. p.name .. " trainer who teaches this rank."
          if atTr.classic then tip[#tip + 1] = PW.CLASSIC_NOTE end
        end
        if only then
          tip[#tip + 1] = "Only some trainers teach it. For you: " .. only.name .. (only.title and (" <" .. only.title .. ">") or "") .. ", " .. only.zone .. "."
          for _, t in ipairs(PW.FDB.FEW_TRAINERS[sg.r.spell]) do
            if t[3] ~= only.name and t[1] == (call(UnitFactionGroup, "player") == "Horde" and "H" or "A") then
              tip[#tip + 1] = GREY .. "Also: " .. t[3] .. (t[4] ~= "" and (" <" .. t[4] .. ">") or "") .. ", " .. t[8] .. "|r"
            end
          end
          tip[#tip + 1] = only.classic and PW.CLASSIC_NOTE or (GREY .. "Seen teaching it in WoW Forever.|r")
          tip[#tip + 1] = GREY .. FDB_CREDIT .. "|r"
        end
        list[#list + 1] = { icon = sg.r.product and itemIcon(sg.r.product), indent = needsPattern and 22 or nil, tree = needsPattern or nil,
          dim = later or nil,
          left = later and (GREY .. ("%d-%d   %s"):format(sg.from, sg.to, sg.r.name) .. "|r")
            or ("%d-%d   %s"):format(sg.from, sg.to, difficulty(sg.r, sg.from) .. sg.r.name .. "|r"),
          right = cost and money(cost) or "",   -- (the crafts are on the Shopping list's Qty: user 2026-12-06)
          button = onlyBtn and waypointButton("recipetrainer:" .. sg.r.spell, only, sg.r.name, itemIcon(sg.r.product), nil,
            { only.name, (only.title and ("<" .. only.title .. ">, ") or "") .. only.zone, "this trainer",
              head = "Only some trainers teach it",
              more = (only.count > 1 and (GREY .. "or " .. (only.count - 1) .. " more: the step's tooltip lists them|r") or nil) }, "Add Trainer Waypoint") or nil,
          tip = tip }
      else
        -- nothing in reach here: say why, and from which level (route audit 2026-12-06)
        local at = PW.ReachLevel(p.name, sg.from)
        list[#list + 1] = at and { left = ("%d-%d   " .. GREY .. "nothing to learn yet: come back at level %d|r"):format(sg.from, sg.to, at),
            tip = { "Nothing in reach here yet", ("The recipes for these skill points are learned in places or from quests well above your level. One comes within reach at level %d."):format(at) } }
          or (function()
            local rr = PW.ReachRep(p.name, sg.from, sg.to - 1)
            if not rr then return { left = ("%d-%d   " .. GREY .. "no priced recipe here|r"):format(sg.from, sg.to) } end
            return { left = ("%d-%d   " .. GREY .. "needs %s with %s|r"):format(sg.from, sg.to, rr[3], rr[1]),
              tip = { "Reputation needed here", ("The patterns for these skill points are sold only to those %s or better with %s (%s, for one)."):format(rr[3], rr[1], rr[4]) } }
          end)()
      end
    end
    -- a preview: every rank on the way, even past steps with no prices yet
    if p.unlearned then for _, cap in ipairs({ 75, 150, 225 }) do if cap < target then rankAt(cap) end end end
    -- the shopping, step by step, each with its own button (user 2026-12-04); your bags count once, for the first steps
    local shopHead = { header = "Shopping list" }
    list[#list + 1] = shopHead
    -- the note first, always (user 2026-12-04)
    -- (the note went into the headings' tooltip, the button onto the banner: user 2026-12-07, the front clean)
    local averages = "Crafts are averages: buy a few extra. Prices cover the whole amount, deeper into the listings."
    -- the whole route at once, inside its box (user 2026-12-04: the button sat above the boxes): every step not yet on
    -- the list, or all of them off again once they all are
    -- (user 2026-12-05: no Whole route line; its Add all button sits on the column headings instead)
    local steps = {}
    local allRow = { colhead = true, shop = true, left = "|cffffd100Step|r",   -- all the headings gold (user 2026-12-05)
      cols = { "|cffffd100Qty|r", "|cffffd100Costs|r", SELLS[1], SELLS[2], SELLS[3] } }   -- which prices, said plainly (user 2026-12-06)
    list[#list + 1] = allRow
    local firstStep = true
    local used = {}
    local shownTotal, shownSteps, shownBack, shownHalf, shownAH = 0, 0, 0, 0, 0
    -- what earlier steps make: a later step needing it says so, so it isn't all bought up front (user 2026-12-05: Thick
    -- Leather made at 175, then 87 bought for the helmets; the later step counts your bags when you get there)
    local madeAt = {}
    for _, sg in ipairs(route.segments) do
      if hide(sg) then
        -- hidden: nothing to buy for it yet (or Next step only)
      elseif sg.r then
        local items, total = PW.RouteShopping({ sg }, p.name, market, used)
        -- its pattern, when it comes from the Auction House: bought with the materials (user 2026-12-06)
        if not sg.known and sg.r.src == "V" then
          local pv, how, price = PW.PatternBuy(sg.r.spell)
          if how == "ah" and price and (call(GetItemCount, pv.item, true) or 0) == 0 then
            table.insert(items, 1, { id = pv.item, name = PW.itemName(pv.item), qty = 1, unit = price, cost = price, how = "AH" })
            total = (total or 0) + price
          end
        end
        shownTotal, shownSteps = shownTotal + (total or 0), shownSteps + 1
        local back = PW.SellBack(sg, p.name, market)
        local half = PW.SellBack(sg, p.name, market, 0.5)
        local allAH = PW.SellBack(sg, p.name, market, 1)
        local kept = PW.CREATES and PW.CREATES[p.name] and PW.CREATES[p.name][sg.r.spell]
        shownBack = shownBack + (back or 0)
        shownHalf = shownHalf + (half or back or 0)
        shownAH = shownAH + (allAH or back or 0)
        -- each Sell column: its money, coloured against what the step costs; a bolt kept for later says so
        local function sellCol(v)
          if v and v > 0 then return backColour(v, total) .. money(v) .. "|r" end
          return kept and (GREY .. "kept|r") or (PW.NoVendorPrice(sg.r.product) and not v and (GREY .. "no vendor|r")) or (GREY .. "-|r")
        end        local ah = false
        for _, it in ipairs(items) do if forList(it) then ah = true end end
        local what = ("%d-%d %s"):format(sg.from, sg.to, sg.r.name)
        local added = ah and PW.RouteStepAdded(p.name, what)
        if ah then steps[#steps + 1] = { items = items, what = what, added = added } end
        list[#list + 1] = { icon = sg.r.product and itemIcon(sg.r.product), picked = true, divider = not firstStep or nil, shop = true,
          -- what the step costs to buy and what you make back selling what it makes to a vendor, in their columns
          -- beside its button (user 2026-12-05)
          left = ("%d-%d   %s"):format(sg.from, sg.to, sg.r.name),
          cols = { "x" .. sg.crafts, money(total), sellCol(back), sellCol(half), sellCol(allAH) },
          button = ah and { text = added and "Added to AH List" or "Add to AH List", on = added,
            onClick = function() PW.ToggleRouteStep(items, p.name, what) end,
            tip = added and { "On your shopping list", "Click to take this step's materials back off." }
              or { "Add to shopping list", "This step's Auction House materials, into the " .. p.name .. " folder." } } or nil }
        firstStep = false
        for _, it in ipairs(items) do
          -- Qty is what's still to buy, what you have taken off; what you have is in the tooltip (user 2026-12-06: "it's a
          -- shopping list, so it should only show what is needed to buy")
          local nm = nameOf(it.id)
          local toBuy = math.ceil(it.qty)
          list[#list + 1] = { icon = itemIcon(it.id), indent = 14, left = nm, shop = true,
            cols = toBuy > 0 and { "x" .. toBuy, it.cost and money(it.cost) or (GREY .. "none listed|r"), "", "", "" }
              or { GREY .. "-|r", GREEN .. "covered|r", "", "", "" },
            tip = (function()
              local t = { nm, { "Needed", tostring(toBuy + (it.have or 0)) }, { "You have", tostring(it.have or 0) },
                { "How", it.how == "AH" and "Auction House"
                  or it.how == "not on the AH" and "Auction House: none listed at your last scan (scan again)" or it.how },
                { "Each", it.unit and money(it.unit) or "-" } }
              t[#t + 1] = "You have counts your bags and bank (and what's waiting in your mailbox)."
              if madeAt[it.id] and it.qty > 0 then
                t[#t + 1] = "The step at " .. madeAt[it.id] .. " makes some. Buy the rest when you get here: what you've made is in your bags by then, and this counts them."
              end
              return t
            end)() }
        end
        if sg.r.product and not madeAt[sg.r.product] then madeAt[sg.r.product] = ("%d-%d"):format(sg.from, sg.to) end
      end
    end
    -- the whole route's sums: in the headings' tooltip and Add all's (the Whole route line is gone)
    local spend = (hiddenN > 0 or nextOnly or afford) and shownTotal or route.total
    local function real(b) return money(math.max(0, spend - b)) end
    local sums = { { "Costs", money(spend) },
      { "Really costs: vendor", real(shownBack) }, { "vendor + AH", real(shownHalf) }, { "AH", real(shownAH) } }
    allRow.tip = { nextOnly and "Next step" or "Whole route", sums[1], sums[2], sums[3], sums[4],
      "Costs: the materials to buy. Sell price: what a vendor pays for what the route makes that isn't used again later. "
        .. "Vendor + AH: half of each sold on the Auction House, the rest to a vendor. AH: every one on the Auction House "
        .. "(the cheapest listing now, less its 5% cut, only with a few listed).", averages }
    if hiddenN > 0 and shownSteps == 0 then
      list[#list] = nil   -- no headings over nothing
      list[#list + 1] = { left = GREY .. "Nothing to buy yet|r", sub = GREY .. "until you can train " .. rk[1] .. " (level " .. rk[2] .. ")|r" }
    end
    if anyAH and #steps > 0 then
      local all = true
      for _, st in ipairs(steps) do if not st.added then all = false end end
      allRow.button = { text = all and "Added to AH List" or "Add all to AH List", on = all,
        onClick = function()
          for _, st in ipairs(steps) do if st.added == all then PW.ToggleRouteStep(st.items, p.name, st.what, true) end end
          PW:Print(all and ("took the whole %s route off your shopping list."):format(p.name)
            or ("added the whole %s route to the %s folder of your shopping list; it opens beside the Auction House."):format(p.name, p.name))
        end,
        tip = all and { "On your shopping list", "Every step is on the list. Click to take them all back off." }
          or { "Add all to shopping list", "Every step below not on the list yet, its Auction House materials in the amounts still needed, "
            .. "into the " .. p.name .. " folder. The list opens beside the Auction House.", sums[1], sums[2], sums[3], sums[4] } }
    end
    -- the route's total at the foot, with your gold beside it (user 2026-12-06: a 150g route she couldn't afford looked
    -- like any other): Costs in red when it's more than you have
    if shownSteps > 0 then
      local gold = call(GetMoney) or 0
      local function tot(b) return b > 0 and (backColour(b, spend) .. money(b) .. "|r") or (GREY .. "-|r") end
      list[#list + 1] = { colhead = true, divider = true, shop = true,
        left = nextOnly and "|cffffd100Total for this step|r" or "|cffffd100Total|r",   -- (your gold is at the top of the page)
        cols = { "", (spend > gold and RED or "") .. money(spend) .. (spend > gold and "|r" or ""), tot(shownBack), tot(shownHalf), tot(shownAH) },
        tip = { nextOnly and "Next step" or "Whole route", sums[2], sums[3], sums[4], { "You have", money(gold) },
          spend > gold and (RED .. "Costs more than you have: buy step by step as you go, or level another way first.|r") or nil } }
    end
    if p.unlearned then
      do
        -- from scratch: the materials, plus every rank's training and the recipes and patterns to learn on the way
        local learn = rankSum + PW.RouteLearnCost(route)
        local whole = spend + learn
        list[#list + 1] = { colhead = true, shop = true, left = "|cffffd100Training, recipes and patterns|r", cols = { "", money(learn), "", "", "" },
          tip = { "Learning it", { "Ranks", money(rankSum) }, { "Recipes and patterns", money(PW.RouteLearnCost(route)) },
            "Where a price isn't known yet, it isn't counted." } }
        local function wtot(b) return b > 0 and (backColour(b, whole) .. money(b) .. "|r") or (GREY .. "-|r") end
        local function wreal(b) return money(math.max(0, whole - b)) end
        list[#list + 1] = { colhead = true, divider = true, shop = true, left = "|cffffd100From scratch to 300|r",
          cols = { "", money(whole), wtot(shownBack), wtot(shownHalf), wtot(shownAH) },
          tip = { p.name .. " from skill 1 to 300", { "Costs", money(whole) },
            { "Really costs: vendor", wreal(shownBack) }, { "vendor + AH", wreal(shownHalf) }, { "AH", wreal(shownAH) },
            "Today's prices: they change, and so does the route." } }
      end
    end
  elseif p.unlearned then
    -- Make profit is about the recipes you know: not for a preview (first version, user 2026-12-06)
    list[#list + 1] = { header = "Make profit" }
    list[#list + 1] = { note = "You haven't learned " .. p.name .. ": Make profit shows what sells well from the recipes you know. Level up shows what it costs from scratch." }
  else
    local cds = PW.CooldownCrafts(p.name, p.rank, market)
    if locked and not PathwayDB.showUnavailable then
      local keep = {}
      for _, e in ipairs(cds) do if e.cc.skill <= p.max then keep[#keep + 1] = e end end
      cds = keep
    end
    -- What makes money (user 2026-12-07): the cooldown crafts and the best crafts to sell in one box, most profit first,
    -- in columns (Sells, Materials, Profit). A button only where there's something to learn: the pattern on the Auction
    -- House (Add Pattern to AH List), or where to go for it (Add Vendor / Quest / Trainer Waypoint). Not the materials:
    -- these are to sell, not to buy (user 2026-12-07). What a craft needs first is in its tooltip, not on lines above it.
    -- how to learn a recipe: { how, cost, where, button }
    local function learnInfo(r, fallback)
      local o = {}
      if r.src ~= "V" and not r.cooldown then
        o.how, o.cost = "Train it", PW.TrainerCost(r.spell)
        if o.cost then usedFDB = true end
        local only = PW.RecipeTrainer(r.spell)
        if only then
          usedFDB = true
          o.where = "Only some trainers teach it: " .. only.name .. (only.title and (" <" .. only.title .. ">") or "") .. ", " .. only.zone .. "."
          if only.map then
            o.button = waypointButton("recipetrainer:" .. r.spell, only, r.name, itemIcon(r.product), nil,
              { only.name, (only.title and ("<" .. only.title .. ">, ") or "") .. only.zone, "this trainer" }, "Add Trainer Waypoint")
          end
        else
          local t = recipeTrainer(p.name, r.learn or 0, r.spell)
          o.where = t and ("Any " .. p.name .. " trainer who teaches this rank, as " .. t.name .. ", " .. (t.zone or "?") .. ".")
            or ("Any " .. p.name .. " trainer teaches it.")
        end
        return o
      end
      local pat, how, price = PW.PatternBuy(r.spell)
      if pat then usedFDB = true end
      if how == "ah" then
        o.how, o.cost = "Pattern on AH", price
        o.where = "The pattern is on the Auction House" .. (pat.drop and (" (it drops from " .. pat.drop .. ")") or "") .. "."
        o.button = patternShopButton(pat.item, p.name, price)
      elseif how == "vendor" then
        local src = pat.src
        o.how, o.cost = "Buy pattern", pat.price
        o.where = "The pattern: " .. (src.name or "a vendor") .. (src.title and (" <" .. src.title .. ">") or "") .. ", " .. (src.zone or "?") .. "."
        if src.map then
          o.button = waypointButton("pattern:" .. (pat.item or r.spell), src, r.name, itemIcon(pat.item or r.product), pat.item,
            { r.name, (src.name or "Vendor") .. ", " .. (src.zone or "?"), "the vendor" }, "Add Vendor Waypoint")
        end
      elseif how == "quest" then
        local q = pat.quest
        o.how = "Pattern from a quest"
        o.where = "The pattern: quest " .. q.name .. (q.giver and (", from " .. q.giver .. ", " .. (q.zone or "?")) or "") .. "."
        if q.map then
          o.button = waypointButton("quest:" .. q.id, { kind = "quest", map = q.map, x = q.x, y = q.y, name = q.name, giver = q.giver, zone = q.zone, fdb = true },
            q.name, itemIcon(pat.item or r.product), pat.item, { q.name, (q.giver or "?") .. ", " .. (q.zone or "?"), "the quest giver" }, "Add Quest Waypoint")
        end
      elseif pat and pat.drop then
        o.how, o.where = "Pattern drops", "The pattern drops from " .. pat.drop .. "."
      else
        -- not in ForeverDB: QuestieDB's vendor, else what Pathway knows
        local wp = PW.World and PW.World.Pattern(p.name, r.name)
        if wp and wp.src then
          o.how = "Buy pattern"
          o.where = "The pattern: " .. (wp.src.name or "a vendor") .. ", " .. (wp.src.zone or "?") .. "."
          if wp.src.map then
            o.button = waypointButton("pattern:" .. (wp.id or r.spell), wp.src, r.name, itemIcon(wp.id or r.product), wp.id,
              { r.name, (wp.src.name or "Vendor") .. ", " .. (wp.src.zone or "?"), "the vendor" }, "Add Vendor Waypoint")
          end
        else
          o.how, o.where = "No vendor", fallback or "No vendor sells the pattern to you."
        end
      end
      return o
    end
    -- Materials: what they cost to buy now, less what you have; all of them in your bags: "you have them" (user 2026-12-07)
    local function mats(buy, have)
      if not buy then return GREY .. "no price|r" end
      if buy <= 0 and (have or 0) > 0 then return GREEN .. "you have them|r" end
      return money(buy)
    end
    local function haveLine(have)
      return (have or 0) > 0 and { "", "You have some of the materials (worth " .. money(have) .. "): not counted in Materials." } or nil
    end
    local NOTE = GREY .. "Profit is after the 5% Auction House cut, less what the materials cost to buy now. The cheapest listing "
      .. "isn't a promise it sells: check how many are listed before making a stack.|r"
    local entries = {}
    -- Known only (user 2026-12-07: a toggle on the box's banner, as the route's Next step only): only recipes you know
    local knownOnly = PathwayDB.profitKnownOnly == true
    local hiddenN, unknownN = 0, 0
    -- the cooldown crafts, with what their material makes that's worth more, hanging under them
    for _, e in ipairs(cds) do
      local cc = e.cc
      if e.needPattern then unknownN = unknownN + 1 end
      if knownOnly and e.needPattern then hiddenN = hiddenN + 1 else
      local rows, need = {}, {}
      local lrn = e.needPattern and learnInfo({ spell = cc.spell, src = "V", cooldown = true, name = cc.name, product = cc.product, learn = cc.skill }, cc.unlock .. ".")
      if e.needSkill then
        need[#need + 1] = RED .. ("Needs %s %d. You have %d."):format(p.name, cc.skill, p.rank) .. "|r"
        if RANKS[p.max] and p.rank >= p.max then need[#need + 1] = { "", "Train " .. RANKS[p.max][1] .. " first." } end
      end
      if lrn then
        need[#need + 1] = { WARN .. lrn.how .. "|r", lrn.cost and money(lrn.cost) or "" }
        need[#need + 1] = { "", lrn.where }
      end
      if e.needItem then
        local price = prices and prices[cc.item]
        need[#need + 1] = WARN .. "Needs " .. nameOf(cc.item) .. " in your bags.|r"
        need[#need + 1] = { "", (cc.itemWhere or "Auction House") .. (price and (": " .. money(price) .. " now") or "") .. "." }
      end
      local can = #need == 0
      local tip = { cc.name, { "A cooldown craft", "every " .. cc.every } }
      for _, l in ipairs(need) do tip[#tip + 1] = l end
      if can then tip[#tip + 1] = (e.ready and GREEN or WARN) .. e.status .. "|r" end
      tip[#tip + 1] = haveLine(e.have)
      tip[#tip + 1] = NOTE
      rows[1] = { icon = itemIcon(cc.product), wide = true, dim = not can or nil, divider = true,
        left = can and cc.name or (GREY .. cc.name .. "|r"),
        sub = can and ((e.ready and GREEN or WARN) .. e.status .. "|r")
          -- (what it needs: greyed, the tooltip and the button say it, not a line too; user 2026-12-07)
          or nil,
        cols = { e.sell and money(e.sell) or (GREY .. "none listed|r"), mats(e.mats, e.have),
          e.value and ((e.value > 0 and GREEN or RED) .. (e.value > 0 and "+" or "") .. "|r" .. money(e.value)) or (GREY .. "-|r") },
        button = lrn and lrn.button or nil, tip = tip }
      local prodName = nameOf(cc.product)
      for _, u in ipairs(PW.CooldownUses(cc, market, 3)) do
        if not u.known then unknownN = unknownN + 1 end
        if knownOnly and not u.known then hiddenN = hiddenN + 1 else
        local ok = u.skillOK and u.known
        local ul = not u.known and learnInfo(u.r) or nil
        rows[#rows + 1] = { icon = itemIcon(u.r.product), indent = 22, tree = true, wide = true, dim = not ok or nil,
          left = ok and u.r.name or (GREY .. u.r.name .. "|r"),
          -- (how many it uses: in the tooltip; "uses 12" on its own didn't say of what, user 2026-12-07)
          -- (the cooldown material it uses counts in Materials at what it would sell for, and Profit is what making
          -- it brings over selling that: user 2026-12-08, a bag at +939g that was +324g over selling 12 Mooncloth)
          cols = { money(u.sell * (u.count or 1)), u.raw and money(u.other + u.rawValue) or mats(u.other, u.have),
            (u.extra > 0 and GREEN or RED) .. (u.extra > 0 and "+" or "") .. "|r" .. money(u.extra) },
          button = ul and ul.button or nil,
          tip = { u.r.name,
            (not u.skillOK) and (RED .. "Needs " .. u.prof .. " " .. u.r.learn .. ".|r") or nil,
            ul and { WARN .. ul.how .. "|r", ul.cost and money(ul.cost) or "" } or nil,
            ul and { "", ul.where } or nil,
            ("Uses %d %s: in Materials at what they'd sell for, after the AH cut."):format(u.n, prodName),
            { "Selling the " .. u.n .. " instead", u.raw and money(u.rawValue) or "no price" },
            { "So making it brings", u.raw and (money(u.extra) .. " more") or "" },
            haveLine(u.have), NOTE } }
        end
      end
      entries[#entries + 1] = { profit = e.value or -math.huge, rows = rows }
      end
    end
    -- the best crafts to sell (a cooldown craft is above already)
    local isCd = {}
    for _, cc in ipairs(PW.COOLDOWN_CRAFTS) do if cc.spell then isCd[cc.spell] = true end end
    for _, m in ipairs(PW.MoneyMakers(p.name, p.rank, market)) do
      if not isCd[m.r.spell] and not m.known then unknownN = unknownN + 1 end
      if not isCd[m.r.spell] and knownOnly and not m.known then hiddenN = hiddenN + 1
      elseif not isCd[m.r.spell] then
        local lrn = not m.known and learnInfo(m.r) or nil
        -- not learned yet: greyed, as the crafts under a cooldown craft (user 2026-12-07)
        entries[#entries + 1] = { profit = m.profit, rows = { { icon = itemIcon(m.r.product), wide = true, divider = true,
          dim = not m.known or nil, left = m.known and m.r.name or (GREY .. m.r.name .. "|r"),
          sub = (m.count or 1) > 1 and (GREY .. "makes " .. m.count .. "|r") or nil,
          cols = { money(m.sell * (m.count or 1)), mats(m.cost, m.have), GREEN .. "+|r" .. money(m.profit) },
          button = lrn and lrn.button or nil,
          tip = { m.r.name,
            lrn and { WARN .. lrn.how .. "|r", lrn.cost and money(lrn.cost) or "" } or nil,
            lrn and { "", lrn.where } or nil,
            (m.count or 1) > 1 and ("Makes " .. m.count .. ", " .. money(m.sell) .. " each: Sells is for all of them.") or nil,
            haveLine(m.have), NOTE } } } }
      end
    end
    table.sort(entries, function(a, b) return a.profit > b.profit end)
    list[#list + 1] = { header = "What makes money", button = (knownOnly or unknownN > 0) and {
      text = knownOnly and "Show all crafts" or "Known only",
      onClick = function() PathwayDB.profitKnownOnly = (not knownOnly) or nil; PW:PaintProfessions() end,
      tip = knownOnly and { "Known only", ("Only recipes you know. %d you'd have to learn first %s hidden. Click to show them too.")
          :format(hiddenN, hiddenN == 1 and "is" or "are") }
        or { "All crafts", ("Recipes you know and %d you'd have to learn first (greyed). Click to show only the ones you know."):format(unknownN) } } or nil }
    if #entries == 0 then
      list[#list + 1] = { left = GREY .. ((knownOnly and hiddenN > 0) and "Nothing you know sells for more than its materials right now: Show all crafts lists what you could learn."
        or "Nothing you can make sells for more than its materials right now.") .. "|r" }
    else
      list[#list + 1] = { colhead = true, wide = true, left = "|cffffd100Craft|r",
        cols = { "|cffffd100Sells|r", "|cffffd100Materials|r", "|cffffd100Profit|r" },
        tip = { "What makes money", "Sells: the cheapest Auction House listing now, for all a craft makes.", "Materials: at today's prices.",
          "Profit: what it sells for after the 5% Auction House cut, less the materials.",
          "Cooldown crafts can be made every few days; what their material makes that's worth more hangs under them." } }
      local first = true
      for _, en in ipairs(entries) do
        for k, row in ipairs(en.rows) do
          if k == 1 then row.divider = not first or nil; first = false end
          list[#list + 1] = row
        end
      end
    end
  end
  -- ForeverDB's prices are credited, with its link, wherever they show (its terms; user 2026-12-05)
  creditFs:SetText("Pattern and trainer prices: " .. FDB_CREDIT .. ".")
  creditFs:SetShown(usedFDB == true)
  setLines(list)
end


function PW:PaintProfessions()
  if not (page and page:IsShown()) then return end
  waitingNames = false
  paintProfessions()
end
local namesQueued = false
PW:On("GET_ITEM_INFO_RECEIVED", function()
  if not (waitingNames and page and page:IsShown()) or namesQueued then return end
  namesQueued = true
  C_Timer.After(0.3, function() namesQueued = false; PW:PaintProfessions() end)
end)
PW:OnChange(function() PW:PaintProfessions() end)
PW:On("SKILL_LINES_CHANGED", function() PW:PaintProfessions() end)
PW:On("BAG_UPDATE_DELAYED", function() PW.bagGen = (PW.bagGen or 0) + 1; PW:PaintProfessions() end)

---------------------------------------------------------------------------
-- the tab (ForeverCore) or the title-bar button (without it)
---------------------------------------------------------------------------
local function onSelect()
  -- reopened on our page (K pressed while it showed): the profession picked in it stays; otherwise the one the game's
  -- window is on
  if PW._profKeep then PW._profKeep = nil else pickOpen() end
  pcall(PW.ThemeProfessions)
  PW:PaintProfessions()
end

local function ensure()
  local pf = G("ProfessionsFrame")
  if built or not pf then return built end
  built = true
  local api = tabsAPI()
  usingCore = api ~= nil
  buildPage(pf)
  page:HookScript("OnShow", function() C_Timer.After(0, onSelect) end)
  if api then
    local ok, err = pcall(api.Register, TAB_KEY, { page = page, icon = TAB_ICON, onSelect = onSelect,
      tooltip = "Pathway: levelling routes, shopping lists and money makers" })
    if ok then return built end
    usingCore = false
    PW:Print("couldn't add the Pathway tab to the profession window (" .. tostring(err) .. "); using a button instead.")
  end
  -- no ForeverCore (user 2026-12-06: "I dont feel comfortable making it a dependancy"): our own side tab under the
  -- game's profession tabs, drawn like them; picked, the window is retitled Pathway and widened as ForeverCore does
  -- (850; the game's pages are 673); a game tab gives it all back. A title-bar button only where there are no side tabs.
  local CORE_W, nativeW, resizing, oldTitle = 850, nil, false, nil
  local function busy() return InCombatLockdown and InCombatLockdown() end
  -- the game's window manager is told the new width, so a window opened beside it (the Character window) goes past
  -- its edge instead of over it (user 2026-12-11: the Character window overlapped the wide page); put back on narrow
  local LAYOUT_W, layoutWas, layoutSet = "UIPanelLayout-width", nil, false
  local function tellLayout(w)
    if not (pf.GetAttribute and pf.SetAttribute) then return end
    if w then
      if not layoutSet then layoutWas = pf:GetAttribute(LAYOUT_W); layoutSet = true end
      pcall(pf.SetAttribute, pf, LAYOUT_W, w)
    elseif layoutSet then
      pcall(pf.SetAttribute, pf, LAYOUT_W, layoutWas)
      layoutSet, layoutWas = false, nil
    end
    if UpdateUIPanelPositions then pcall(UpdateUIPanelPositions, pf) end
  end
  local function widen()
    if usingCore or not page:IsShown() or resizing or busy() then return end
    local w = pf:GetWidth()
    if type(w) == "number" and math.abs(w - CORE_W) > 0.5 then
      nativeW = w
      resizing = true; pf:SetWidth(CORE_W); resizing = false
      tellLayout(CORE_W)
      if PW.PaintProfessions then PW:PaintProfessions() end
    end
  end
  -- the game's own width is kept (not forgotten once used): the window came back at 850 with the game's page in it when
  -- it was already that wide as ours showed (user 2026-12-11: K, then K again, the game's tabs were "expanded")
  local function narrow()
    if usingCore or not nativeW or busy() then return end
    local w = pf:GetWidth()
    if type(w) == "number" and math.abs(w - nativeW) > 0.5 then
      resizing = true; pf:SetWidth(nativeW); resizing = false
    end
    tellLayout(nil)
  end
  PW._profWiden = widen   -- (for tests)
  -- the window's title: "Pathway" while ours shows, its own back after
  local function titleFs()
    local tc = tbl(pf.TitleContainer)
    return tbl(tc and tc.TitleText) or tbl(pf.TitleText)
  end
  local function retitle(on)
    local fs = titleFs()
    if not (fs and fs.SetText) then return end
    if on then
      if oldTitle == nil then oldTitle = fs:GetText() or "" end
      fs:SetText("Pathway")
    elseif oldTitle ~= nil then
      fs:SetText(oldTitle); oldTitle = nil
    end
  end
  PW._profTitle = titleFs   -- (for tests)
  page:HookScript("OnShow", function() widen(); retitle(true) end)
  page:HookScript("OnHide", function() narrow(); retitle(false) end)
  if pf.HookScript then
    pf:HookScript("OnSizeChanged", function() if page:IsShown() then widen() end end)
    -- closed with our page up (K, Escape): it comes back on our page next time, on the same profession
    -- (user 2026-12-11: it reopened on another profession's tab)
    pf:HookScript("OnHide", function() PW._profReopen = page:IsShown() or nil; page:Hide() end)
  end

  -- the game's side tabs (the overview, then one per profession), by the names other addons find them by
  -- (ItemTree_Professions: ProfessionsOverviewTab, Professions1Tab..7Tab, the rightProfessionTabs list)
  local function nativeTabs()
    local out, seen = {}, {}
    local function add(t) if tbl(t) and not seen[t] and t.IsShown then seen[t] = true; out[#out + 1] = t end end
    add(rawget(pf, "ProfessionsOverviewTab"))
    for n = 1, 7 do add(rawget(pf, "Professions" .. n .. "Tab")) end
    local list = rawget(pf, "rightProfessionTabs")
    for _, t in ipairs(type(list) == "table" and list or {}) do add(t) end
    return out
  end
  local natives = nativeTabs()
  if #natives == 0 then
    -- no side tabs to sit under: a button on the title bar
    fallbackBtn = CreateFrame("Button", "PathwayProfessionsButton", pf, "UIPanelButtonTemplate")
    fallbackBtn:SetSize(90, 20)
    if fallbackBtn.SetFrameStrata and page.GetFrameStrata then fallbackBtn:SetFrameStrata(page:GetFrameStrata()) end
    fallbackBtn:SetFrameLevel((pf.GetFrameLevel and pf:GetFrameLevel() or 1) + 30)
    local nextTo = tbl(pf.MaximizeMinimize) or tbl(pf.MaxMinButtonFrame) or tbl(pf.CloseButton)
    if nextTo then fallbackBtn:SetPoint("RIGHT", nextTo, "LEFT", -4, 0) else fallbackBtn:SetPoint("TOPRIGHT", pf, "TOPRIGHT", -60, -1) end
    local function paintBtn() fallbackBtn:SetText(page:IsShown() and "Back" or "Pathway") end
    fallbackBtn:SetScript("OnClick", function() page:SetShown(not page:IsShown()); paintBtn() end)
    page:HookScript("OnHide", paintBtn)
    page:HookScript("OnShow", paintBtn)
    paintBtn()
    return built
  end

  -- our tab: a copy of a game tab's art (every texture: its layer, atlas or file, coords, colour, size and anchors),
  -- its icon swapped for ours; the highlight, pushed and checked looks as the button's own. Simple art if that fails.
  -- (copied from a tab that isn't picked: the picked one's yellow "selected" art was copied with the rest, so ours
  -- looked picked all the time; user 2026-12-11)
  local ref = natives[1]
  for _, t in ipairs(natives) do if t.GetChecked and not t:GetChecked() then ref = t break end end
  local parent = (ref.GetParent and ref:GetParent()) or pf
  -- first the game's own side tab, the one the Upgrades tab on the Character window is (user 2026-12-11: the two
  -- looked different, this one with another picture and a yellow edge when not picked); a copy of a game tab's art
  -- below only if the game has no such template
  local tab
  local okT, made = pcall(CreateFrame, "Button", "PathwayProfessionsTab", parent, "LargeSideTabButtonTemplate")
  local blizz = okT and made and tbl(made.Icon) ~= nil and made.SetChecked ~= nil
  if blizz then
    tab = made
  else
    if okT and made then made:Hide() end
    tab = CreateFrame("CheckButton", "PathwayProfessionsTab", parent)
    local rw, rh = ref:GetWidth(), ref:GetHeight()
    tab:SetSize((type(rw) == "number" and rw > 0) and rw or 44, (type(rh) == "number" and rh > 0) and rh or 44)
  end
  tab:SetFrameStrata(ref.GetFrameStrata and ref:GetFrameStrata() or "MEDIUM")
  tab:SetFrameLevel(ref.GetFrameLevel and ref:GetFrameLevel() or 1)
  local function copyArt()
    local special = {}
    for _, k in ipairs({ "Normal", "Pushed", "Highlight", "Checked", "Disabled", "DisabledChecked" }) do
      local get = ref["Get" .. k .. "Texture"]
      local t = get and get(ref)
      if t then special[t] = k end
    end
    local iconRef = tbl(ref.Icon) or tbl(ref.icon)
    -- art shown on only some of the game's tabs (a picked tab's glow, when the game doesn't mark it as checked) isn't
    -- copied; the icons (plain pictures on the ARTWORK layer) differ from tab to tab and are left to the icon rule
    local function sig(r)
      local layer = r.GetDrawLayer and r:GetDrawLayer()
      return tostring(r.GetAtlas and r:GetAtlas() or r:GetTexture()) .. "|" .. tostring(layer)
    end
    local function shownSigs(t)
      local out = {}
      for _, r in ipairs({ t:GetRegions() }) do
        if r.GetObjectType and r:GetObjectType() == "Texture" and r:IsShown() then out[sig(r)] = true end
      end
      return out
    end
    local others = {}
    for _, t in ipairs(natives) do if t ~= ref and t.GetRegions then others[#others + 1] = shownSigs(t) end end
    -- a tab's frame and background (BACKGROUND and BORDER) always; the art drawn over it (a glow) only if another tab
    -- shows it too, so a glow on one tab alone isn't ours for good (review 2026-12-11: the picked tab may swap its
    -- background, so that can't be what decides)
    local function onEvery(r)
      local layer = r.GetDrawLayer and r:GetDrawLayer()
      local atlas = r.GetAtlas and r:GetAtlas()
      if layer == "ARTWORK" and not atlas then return true end
      if layer == "BACKGROUND" or layer == "BORDER" then return true end
      if #others == 0 then return true end
      local k = sig(r)
      for _, o in ipairs(others) do if o[k] then return true end end
      return false
    end
    local copies, made = {}, 0
    local function copy(src)
      local layer, sub = src:GetDrawLayer()
      local t = tab:CreateTexture(nil, layer or "ARTWORK", nil, sub)
      local atlas = src.GetAtlas and src:GetAtlas()
      if atlas then t:SetAtlas(atlas) else t:SetTexture(src:GetTexture()) end
      if not atlas and src.GetTexCoord then t:SetTexCoord(src:GetTexCoord()) end
      if src.GetVertexColor then t:SetVertexColor(src:GetVertexColor()) end
      if src.GetBlendMode then t:SetBlendMode(src:GetBlendMode()) end
      t:SetAlpha(src:GetAlpha() or 1)
      local w, h = src:GetWidth(), src:GetHeight()
      if type(w) == "number" and w > 0 then t:SetSize(w, h) end
      copies[src] = t
      return t, atlas, layer
    end
    -- the icon: the tab's own Icon, else its one plain (non-atlas) picture on the ARTWORK layer
    local guess, guesses = nil, 0
    for _, r in ipairs({ ref:GetRegions() }) do
      if r.GetObjectType and r:GetObjectType() == "Texture" and r:IsShown() and (special[r] or onEvery(r)) then
        local _, atlas, layer = copy(r)
        made = made + 1
        if not special[r] and not atlas and layer == "ARTWORK" then guess, guesses = r, guesses + 1 end
      end
    end
    if made == 0 then error("no art") end
    -- picked: lit, as the game's own (its checked look if it has one, else the game's square glow)
    if not (tab.GetCheckedTexture and tab:GetCheckedTexture()) then
      tab:SetCheckedTexture("Interface\\Buttons\\CheckButtonHilight")
      local ct = tab.GetCheckedTexture and tab:GetCheckedTexture()
      if ct and ct.SetBlendMode then ct:SetBlendMode("ADD") end
    end
    if not iconRef and guesses == 1 then iconRef = guess end
    local hasIcon = false
    for src, t in pairs(copies) do
      local anchored = false
      for n = 1, (src.GetNumPoints and src:GetNumPoints() or 0) do
        local pt, rel, rp, x, y = src:GetPoint(n)
        local to = (rel == nil or rel == ref) and tab or copies[rel]
        if to then t:SetPoint(pt, to, rp, x, y); anchored = true end
      end
      if not anchored then t:SetAllPoints(tab) end
      if src == iconRef then t:SetTexture(TAB_ICON); t:SetTexCoord(0, 1, 0, 1); hasIcon = true end
      local k = special[src]
      if k then tab["Set" .. k .. "Texture"](tab, t) end
    end
    return hasIcon
  end
  local ok, hasIcon
  if blizz then
    tab.Icon:SetTexture(TAB_ICON)
    if tab.SetFillToInterior then pcall(tab.SetFillToInterior, tab, true) end
    ok, hasIcon = true, true
  else
    ok, hasIcon = pcall(copyArt)
  end
  if not ok or not hasIcon then
    -- our icon in a frame like an action button's, lit on hover and when picked
    local icon = tab:CreateTexture(nil, "ARTWORK"); icon:SetPoint("TOPLEFT", 4, -4); icon:SetPoint("BOTTOMRIGHT", -4, 4)
    icon:SetTexture(TAB_ICON)
    if not ok then
      local border = tab:CreateTexture(nil, "OVERLAY"); border:SetAllPoints(); border:SetTexture("Interface\\Buttons\\UI-Quickslot2")
      border:SetTexCoord(0.2, 0.8, 0.2, 0.8)
      tab:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
      tab:SetCheckedTexture("Interface\\Buttons\\CheckButtonHilight")
    end
  end
  tab:SetScript("OnEnter", function(self)
    showTip(self, { "Pathway", "Levelling routes, shopping lists and money makers." })
  end)
  tab:SetScript("OnLeave", hideTip)
  PW._profSideTab = tab   -- (for tests)

  -- under the lowest shown game tab, spaced as they are
  local function place()
    local shown = {}
    for _, t in ipairs(nativeTabs()) do if t:IsShown() then shown[#shown + 1] = t end end
    local last = shown[#shown]
    if not last then tab:Hide() return end
    local gap = 4
    if #shown >= 2 then
      local b, t = shown[#shown - 1]:GetBottom(), last:GetTop()
      if type(b) == "number" and type(t) == "number" and b - t >= 0 and b - t < 40 then gap = b - t end
    end
    tab:ClearAllPoints(); tab:SetPoint("TOP", last, "BOTTOM", 0, -gap)
    tab:Show()
  end
  -- the game tab that was picked, lit again when we hand the window back
  local wasChecked
  local function pick()
    wasChecked = nil
    for _, t in ipairs(nativeTabs()) do
      if t.GetChecked and t:GetChecked() then wasChecked = t end
      if t.SetChecked then t:SetChecked(false) end
    end
    page:Show()
  end
  tab.pwPick = pick
  if blizz and tab.SetCustomOnMouseUpHandler then
    -- (as the Upgrades tab: the template's click comes through its mouse-up handler)
    tab:SetCustomOnMouseUpHandler(function(_, mouseButton, upInside)
      if mouseButton == "LeftButton" and upInside then pick() end
      tab:SetChecked(page:IsShown())
    end)
  else
    tab:SetScript("OnClick", function() pick() end)
  end
  if blizz then tab:HookScript("OnClick", function() tab:SetChecked(page:IsShown()) end) end
  page:HookScript("OnShow", function() tab:SetChecked(true) end)
  page:HookScript("OnHide", function()
    tab:SetChecked(false)
    if wasChecked and wasChecked.SetChecked then wasChecked:SetChecked(true) end
    wasChecked = nil
  end)
  -- a game tab clicked: the window is theirs again (OnMouseUp, as ForeverCore: the tab's own click runs first)
  local hooked = {}
  local function hookNatives()
    for _, t in ipairs(nativeTabs()) do
      if not hooked[t] and t.HookScript then
        hooked[t] = true
        t:HookScript("OnMouseUp", function() wasChecked = nil; page:Hide() end)
        t:HookScript("OnShow", place); t:HookScript("OnHide", place)
      end
    end
  end
  hookNatives()
  if pf.HookScript then
    pf:HookScript("OnShow", function()
      hookNatives(); place()
      if PW._profReopen then
        PW._profReopen = nil
        -- after the game has picked its own tab for the window
        C_Timer.After(0, function()
          if pf:IsShown() and not page:IsShown() then PW._profKeep = true; pick() end
        end)
      else
        narrow()   -- (the game's page at the game's width)
      end
    end)
  end
  place()
  return built
end
PW.EnsureProfessionsTab = ensure

-- the profession window is Blizzard's load-on-demand Blizzard_Professions
PW:On("ADDON_LOADED", function(name) if name == "Blizzard_Professions" or name == "Pathway" then ensure() end end)
PW:On("PLAYER_LOGIN", ensure)
PW:On("TRADE_SKILL_SHOW", ensure)

-- /pw prof: our page in the profession window. Closed (user 2026-12-06: it only printed how to get there): the window
-- is opened on the profession last looked at (else your first crafting one) with C_TradeSkillUI.OpenTradeSkill(skill
-- line), as ForeverFishing does for Cooking, then our page shown once it's up
local function showPage()
  local pf = G("ProfessionsFrame")
  if not (pf and pf:IsShown() and page) then return false end
  local api = usingCore and tabsAPI()
  if api and api.Select then api.Select(TAB_KEY)
  elseif PW._profSideTab and PW._profSideTab.pwPick then PW._profSideTab.pwPick()
  else page:Show() end
  return true
end
local function professionLine()
  local first, firstCraft, want
  local a, b, c, d, e = call(GetProfessions)
  for _, idx in ipairs({ a, b, c, d, e }) do
    local name, _, _, _, _, _, line = call(GetProfessionInfo, idx)
    if name and line then
      first = first or line
      if PW.RECIPES and PW.RECIPES[name] then firstCraft = firstCraft or line end
      if name == PW.profName then want = line end
    end
  end
  return want or firstCraft or first
end
function PW:ShowProfessions()
  ensure()
  if showPage() then return end
  local line = professionLine()
  local open = C_TradeSkillUI and C_TradeSkillUI.OpenTradeSkill
  if line and open and pcall(open, line) then
    -- the window builds over a frame or two: show our page as soon as it's up
    local tries = 0
    local function try()
      ensure()
      tries = tries + 1
      if not showPage() and tries < 10 then C_Timer.After(0.1, try) end
    end
    C_Timer.After(0, try)
    return
  end
  PW:Print("open a profession window (e.g. from your spellbook), then the Pathway tab under its profession tabs.")
end

-- /pw layers (user 2026-12-06: the game's profession page still seen through Pathway's): the page's own layer, level and
-- alpha, the window's, and every shown frame over the page's area at the same layer or above, in drawing order (the
-- last drawn on top). Saved in PathwayDB.profLayers for the PC.
function PW.ProfLayersReport()
  local pf = G("ProfessionsFrame")
  if not (pf and page and page:IsVisible()) then return nil, "open the Pathway page in a profession window first" end
  local RANK = { BACKGROUND = 1, LOW = 2, MEDIUM = 3, HIGH = 4, DIALOG = 5, FULLSCREEN = 6, FULLSCREEN_DIALOG = 7, TOOLTIP = 8 }
  local function desc(f)
    local n = f.GetName and f:GetName()
    if n then return n end
    local par = f.GetParent and f:GetParent()
    if par and not (par.IsForbidden and par:IsForbidden()) then
      for k, v in pairs(par) do if v == f and type(k) == "string" then return (desc(par) or "?") .. "." .. k end end
    end
    return (f.GetObjectType and f:GetObjectType() or "?") .. "@" .. ((par and par.GetName and par:GetName()) or "?")
  end
  local function info(f)
    local a = f.GetEffectiveAlpha and f:GetEffectiveAlpha() or (f.GetAlpha and f:GetAlpha()) or 1
    return { name = desc(f), strata = f:GetFrameStrata(), level = f:GetFrameLevel(), alpha = math.floor(a * 100 + 0.5) / 100 }
  end
  local function inside(f, root) local o = f while o do if o == root then return true end o = o.GetParent and o:GetParent() end return false end
  local out = { page = info(page), window = info(pf), over = {} }
  out.wash = page.wash and page.wash.GetAlpha and page.wash:GetAlpha() or nil
  out.washColor = page.wash and page.wash.GetVertexColor and { page.wash:GetVertexColor() } or nil
  local l, r, t, b = page:GetLeft(), page:GetRight(), page:GetTop(), page:GetBottom()
  local pr, pl = RANK[page:GetFrameStrata()] or 3, page:GetFrameLevel()
  local f = EnumerateFrames and EnumerateFrames()
  local n = 0
  -- (Blizzard's protected frames refuse to be read: skipped; any other frame that errors is counted, not fatal)
  out.skipped = 0
  while f and n < 20000 do
    n = n + 1
    local forbidden = f.IsForbidden and f:IsForbidden()
    if not forbidden and f ~= page then
      local ok = pcall(function()
        if f:IsVisible() and not inside(f, page) then
          local fl, fr, ft, fb = f:GetLeft(), f:GetRight(), f:GetTop(), f:GetBottom()
          if fl and fr and ft and fb and fr > l and fl < r and ft > b and fb < t then
            local rk = RANK[f:GetFrameStrata()] or 3
            if rk > pr or (rk == pr and f:GetFrameLevel() >= pl) then out.over[#out.over + 1] = info(f) end
          end
        end
      end)
      if not ok then out.skipped = out.skipped + 1 end
    end
    f = EnumerateFrames(f)
  end
  out.frames = n
  table.sort(out.over, function(x, y)
    local a, c = RANK[x.strata] or 3, RANK[y.strata] or 3
    if a ~= c then return a < c end
    return x.level < y.level
  end)
  while #out.over > 150 do table.remove(out.over, 1) end
  out.at = time()
  return out
end

-- /pw proffont (user 2026-12-05: match the game's profession pages: font, letter spacing, colour): what the game's
-- own recipe page draws its text with, and what Pathway's page does, grouped by look, saved in PathwayDB.profFont for
-- the PC. Open a profession window on its recipe page first.
function PW.ProfFontReport()
  local pf = G("ProfessionsFrame")
  if not pf then return nil, "open a profession window first" end
  local function look(fs)
    local obj = fs.GetFontObject and fs:GetFontObject()
    local file, size, flags = fs:GetFont()
    local r, g, b, a = fs:GetTextColor()
    local sx, sy = 0, 0
    if fs.GetShadowOffset then sx, sy = fs:GetShadowOffset() end
    local sp = fs.GetSpacing and fs:GetSpacing() or 0
    local scale = fs.GetEffectiveScale and fs:GetEffectiveScale() or 1
    return ("%s | %s %.1f %s | colour %.2f,%.2f,%.2f,%.2f | shadow %d,%d | spacing %.1f | scale %.2f"):format(
      obj and obj.GetName and obj:GetName() or "?", tostring(file):match("[^\/]+$") or tostring(file), size or 0,
      flags ~= "" and flags or "-", r or 0, g or 0, b or 0, a or 0, sx or 0, sy or 0, sp, scale)
  end
  local function walk(root, label)
    local groups, order, seen, n = {}, {}, {}, 0
    local function visit(f, depth)
      if type(f) ~= "table" or seen[f] or depth > 14 or n > 4000 or type(f.GetRegions) ~= "function" then return end
      seen[f] = true
      n = n + 1
      if f.IsVisible and not f:IsVisible() then return end
      for _, r in ipairs({ f:GetRegions() }) do
        if r.GetObjectType and r:GetObjectType() == "FontString" and r:IsVisible() and (r:GetText() or "") ~= "" then
          local k = look(r)
          if not groups[k] then groups[k] = { count = 0, samples = {} }; order[#order + 1] = k end
          local gr = groups[k]
          gr.count = gr.count + 1
          if #gr.samples < 3 then gr.samples[#gr.samples + 1] = (r:GetText() or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):sub(1, 40) end
        end
      end
      if type(f.GetChildren) == "function" then for _, c in ipairs({ f:GetChildren() }) do visit(c, depth + 1) end end
    end
    visit(root, 0)
    local out = {}
    for _, k in ipairs(order) do out[#out + 1] = ("%dx %s | e.g. %s"):format(groups[k].count, k, table.concat(groups[k].samples, " / ")) end
    return out
  end
  local cp = tbl(pf.CraftingPage)
  local r = { at = time(),
    gameRecipeList = cp and cp.RecipeList and walk(cp.RecipeList) or { "no recipe list (open the Recipes page)" },
    gameSchematic = cp and cp.SchematicForm and walk(cp.SchematicForm) or { "no recipe details" },
    pathway = page and page:IsVisible() and walk(page) or { "Pathway's tab isn't open (run it once on each page)" } }
  return r
end
