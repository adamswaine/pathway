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
local addRouteBtn, profHead, profBox, measurer, unavailBox, creditFs, goldFs, modeBtn
local waitingNames = false   -- an item name the game hadn't loaded yet: paint again when it arrives
local TAB_KEY = "Pathway"
-- Pathway's own icon, as on the Character window's tab (user 2026-12-05: the official logo; was a recipe book)
local TAB_ICON = "Interface\\AddOns\\Pathway\\Media\\Pathway"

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
  page:EnableMouse(true)
  page:Hide()
  page.wash = page:CreateTexture(nil, "BACKGROUND", nil, -8); page.wash:SetAllPoints()
  page.wash:SetColorTexture(0.04, 0.035, 0.03, usingCore and 0.85 or 0.97)
  -- the profession's own picture behind the right side, as the game's recipe page shows it (copied from that page
  -- when the tab opens: see theme())
  page.art = page:CreateTexture(nil, "BACKGROUND", nil, -6)
  page.art:SetPoint("TOPLEFT", page, "TOPLEFT", LIST_X, TOP_Y); page.art:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -PAD, FOOT_H)
  page.art:Hide()
  local title = text(page, "GameFontNormalLarge"); title:SetPoint("TOPLEFT", TITLE_X, -10); title:SetText("Pathway")
  -- your gold, top right, always in view (user 2026-12-06: the shopping list scrolls, so its Total row can be out of
  -- sight); kept up to date by PLAYER_MONEY
  goldFs = text(page, ROW_FONT, "RIGHT"); goldFs:SetPoint("TOPRIGHT", page, "TOPRIGHT", -PAD - 4, -14)
  profHead = text(page, "GameFontHighlight"); profHead:SetPoint("LEFT", title, "RIGHT", 14, -1); profHead:SetPoint("RIGHT", goldFs, "LEFT", -12, 0)
  -- how the route is picked: one Route mode button and its menu, each mode explained in its tooltip (user 2026-12-06:
  -- was three checkboxes, Simple route / On a budget / Within my gold). Changing it re-plans the route you're on; each
  -- mode keeps its own saved route (PW.RouteKey).
  modeBtn = Widgets.button(page, 90, 22, "Settings")
  modeBtn:SetPoint("LEFT", title, "RIGHT", 14, -1)
  -- each mode with what it costs for the route on the page (user 2026-12-06: pick knowing the numbers): worked out when
  -- the menu opens (two routes: On a budget and Within my gold pick the same crafts)
  local function gold(c) return BreakUpLargeNumbers and BreakUpLargeNumbers(math.floor(c / 10000 + 0.5)) .. "g"
    or (math.floor(c / 10000 + 0.5) .. "g") end
  local function modeCosts()
    local ctx = PW._routeCtx
    if not ctx then return {} end
    local was = PathwayDB.routeMode
    local out = {}
    for _, k in ipairs({ "budget", "big" }) do
      PW.SetRouteMode(k)
      local ok, rt = pcall(PW.Route, ctx.prof, ctx.rank, ctx.target, ctx.market)
      if ok and rt then
        local back = 0
        for _, sg in ipairs(rt.segments) do back = back + (PW.SellBack(sg, ctx.prof, ctx.market) or 0) end
        out[k] = { route = rt, up = rt.total + PW.RouteLearnCost(rt), back = back }
      end
    end
    PathwayDB.routeMode = was
    local b = out.budget
    if b then
      local cash = call(GetMoney) or 0
      local _, reach = PW.AffordCut(b.route, ctx.prof, ctx.market, cash)
      out.afford = { reach = reach, cash = cash }
    end
    return out
  end
  local function modeItems()
    local out, cur = {}, PW.RouteMode().key
    local costs = modeCosts()
    for _, m in ipairs(PW.ROUTE_MODES) do
      local c, note = costs[m.key], ""
      if m.key == "budget" and c then note = gold(c.up)
      elseif m.key == "big" and c then note = gold(c.up) .. " up front, " .. gold(c.back) .. " back if it all sells"
      elseif m.key == "afford" and c then note = "your " .. gold(c.cash) .. (c.reach and (", to skill " .. c.reach) or "") end
      out[#out + 1] = { text = m.label .. (note ~= "" and ("  " .. GREY .. note .. "|r") or ""), checked = m.key == cur, tip = m.tip,
        onClick = function() PW.SetRouteMode(m.key); PW.routeCache = nil; PW:PaintProfessions() end }
    end
    return out
  end
  -- Settings (user 2026-12-06: one button, its menu the Route part, then Simplify): was Route mode + a Simplify tick box
  local function settingsItems()
    local out = { { header = "Route" } }
    for _, it in ipairs(modeItems()) do out[#out + 1] = it end
    out[#out + 1] = { header = "Options" }
    out[#out + 1] = { text = "Simplify", checked = PW.ProfSimple(),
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
      .. "Hidden so you don't buy materials for them by mistake; shown greyed when ticked." })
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
  measurer:SetWidth(width)
  return Widgets.setFit(measurer, s)
end
local function wrapText(fs, s, font, on)
  if fs.SetWordWrap then fs:SetWordWrap(on) end
  if fs.SetMaxLines then fs:SetMaxLines(on and 2 or 1) end
  if on then fs:SetFontObject(font); fs:SetText(s or "") else setFit(fs, s or "") end
end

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
  local COLS_W = CW[1] + CW[2] + CW[3]
  -- each row's height in lines: two when its text won't fit on one
  for _, g in ipairs(groups) do
    for _, e in ipairs(g.rows) do
      if e.note then
        e.span = fitsOne(e.note, listW - 20 - 32 - (e.button and BW or 0), "GameFontHighlightSmall") and 1 or 2
      else
        local tw = listW - 20 - 28 - (e.indent or 0) - (e.cols and COLS_W or ((e.costCol or (e.right and e.right ~= "")) and RW or 6))
          - ((e.button or e.cols or e.costCol) and BW or 0)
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
          local rightW = (e.cols and COLS_W or ((e.costCol or (e.right and e.right ~= "")) and RW or 6))
            + ((e.button or e.cols or e.costCol) and BW or 0)
          l.right:SetWidth(RW - 4)
          l.left:ClearAllPoints(); l.sub:ClearAllPoints()
          if e.note then
            l.left:SetPoint("TOPLEFT", 30, two and -4 or -6)
            l.left:SetPoint("BOTTOMRIGHT", l, "BOTTOMRIGHT", -6 - (e.button and BW or 0), two and 4 or 6)   -- (a button: beside it)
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
          if e.button then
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
            if l.btn.SetNormalFontObject then l.btn:SetNormalFontObject(bigBtn and "GameFontNormal" or "GameFontNormalSmall") end
            if l.btn.SetHighlightFontObject then l.btn:SetHighlightFontObject(bigBtn and "GameFontHighlight" or "GameFontHighlightSmall") end
            -- done (Added to list, On map): lit, its text white, as on the Upgrades tab
            if e.button.on then l.btn:LockHighlight() else l.btn:UnlockHighlight() end
            if l.btn.SetFrameLevel then l.btn:SetFrameLevel((l.GetFrameLevel and l:GetFrameLevel() or 0) + 2) end
            l.btn:Show()
          end
          -- the right column: one line, or two (right over right2)
          local rAnchor, rPoint, rX = l, "RIGHT", e.costCol and -(BW + 6) or -4
          if not e.button and l.btn then l.btn:Hide() end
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
          local x = -(BW + 2)
          colLine(4, x)   -- between Make back and the buttons
          for k = 3, 1, -1 do
            local fs = l.colFs[k]
            if not fs then fs = text(l, ROW_FONT, "RIGHT"); l.colFs[k] = fs end
            if e.cols then
              fs:ClearAllPoints(); fs:SetPoint("RIGHT", l, "RIGHT", x - 4, 0); fs:SetWidth(CW[k] - 8)
              if fs.SetFontObject then fs:SetFontObject(e.colhead and "GameFontNormalSmall" or ROW_FONT) end
              setFit(fs, e.cols[k] or "")
              fs:Show()
            else
              fs:Hide()
            end
            x = x - CW[k]
            colLine(k, x)   -- the column's left edge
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

-- "Add waypoint" / "On map" for a place to go (a pattern's vendor, a trainer): marks it on your map, or takes it off
local function waypointButton(pinKey, src, name, icon, id, what)
  local onMap = PW.Pins.Has(pinKey)
  return { text = onMap and "On map" or "Add waypoint",
    onClick = function()
      if PW.Pins.Has(pinKey) then PW.Pins.Remove(pinKey)
      else PW.Pins.Mark({ key = pinKey, id = id, src = src, d = { name = name, icon = icon } }) end
      PW:PaintProfessions()
    end,
    tip = (function()
      local t = { what.head or what[1], what.head and (what[1] .. (what[2] and (", " .. what[2]) or "")) or what[2] }
      if what.more then t[#t + 1] = what.more end
      t[#t + 1] = onMap and "On your map (a green diamond). Click to take it off." or ("Click to mark " .. what[3] .. " on your map.")
      return t
    end)() }
end

-- "Buy the pattern:" with the vendor, a waypoint and the price where known: a pattern to buy before a craft (a route
-- step, a cooldown craft), the craft hanging under it (user 2026-12-04 / 2026-12-05)
-- The vendor and price come from ForeverDB (bundled, seen in WoW Forever; user 2026-12-05), else QuestieDB's vendor.
local FDB_CREDIT = "Data from ForeverDB.net (https://foreverdb.net)"
local usedFDB   -- set while painting when a ForeverDB price is shown: the page then carries the credit line
local function patternRow(profName, recipeName, product, fallback, spell)
  local fdb, how, ahPrice = PW.PatternBuy(spell)
  -- no vendor or quest for you, but it's on the Auction House (user 2026-12-06: drop patterns, Tailoring 280-300)
  if how == "ah" then
    usedFDB = true
    local nm = PW.itemName(fdb.item)
    local on = PW.Shop.Has(tostring(fdb.item), profName)
    return { icon = itemIcon(fdb.item), picked = true, left = WARN .. "Buy the pattern:|r " .. recipeName,
      sub = GREY .. "Auction House" .. (fdb.drop and ("   ·   drops from " .. fdb.drop) or "") .. "|r",
      right = money(ahPrice),
      button = { text = on and "Added to AH List" or "Add to AH List", on = on,
        onClick = function()
          if PW.Shop.Has(tostring(fdb.item), profName) then PW.Shop.Remove(tostring(fdb.item), profName)
          else PW.Shop.Add({ key = tostring(fdb.item), id = fdb.item, name = nm, need = 1, kind = "mat", price = ahPrice, folder = profName }) end
          PW:PaintProfessions()
        end,
        tip = on and { "On your shopping list", "Click to take the pattern back off." }
          or { "Add to shopping list", nm .. ", into the " .. profName .. " folder." } },
      tip = { nm, "No vendor sells it to you"
          .. ((fdb.none and fdb.drop) and (" (it drops from " .. fdb.drop .. ")") or "") .. ", but it was on the Auction House at your last scan.",
        { "Lowest price", money(ahPrice) }, GREY .. "It may sell before you get there: scan again to check.|r" } }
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
    if q.rep then asks[#asks + 1] = "Needs reputation with " .. q.rep .. "." end
    if q.prev then
      local done = call(C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted, q.prev[1])
      asks[#asks + 1] = (done and "Done first: " or "Complete first: ") .. q.prev[2] .. " " .. PW.CLASSIC_ICON
    end
    return { icon = itemIcon(fdb.item), picked = true, left = WARN .. "Get the pattern:|r " .. recipeName,
      sub = "quest " .. q.name .. (q.giver and (GREY .. "   ·   " .. q.giver .. ", " .. (q.zone or "?") .. "|r" .. (q.classic and (" " .. PW.CLASSIC_ICON) or ""))
        or (GREY .. "   ·   where its giver stands isn't known yet|r"))
        .. (#hand > 0 and (GREY .. "   ·   hand in " .. table.concat(hand, ", ") .. "|r") or ""),
      -- the level you can take it from where known (user 2026-12-06: Wild Leather Helmet said "level 45", taken from 30)
      right = (q.req and (GREY .. "from level " .. q.req .. "|r")) or (q.level and (GREY .. "level " .. q.level .. "|r")) or "",
      button = src and waypointButton("quest:" .. q.id, src, q.name, itemIcon(fdb.item), fdb.item,
        { q.name, (q.giver or "?") .. ", " .. (q.zone or "?"), "the quest giver" }) or nil,
      tip = { nm, "A quest gives it: " .. q.name .. (q.level and (" (level " .. q.level .. (q.req and (", from level " .. q.req) or "") .. ")") or "") .. ".",
        q.giver and ("From " .. q.giver .. ", " .. (q.zone or "?") .. ".")
          or "Where its giver stands isn't known yet.",
        asks[1] and { "", asks[1] } or nil, asks[2] and { "", asks[2] } or nil, asks[3] and { "", asks[3] } or nil,
        q.items and (GREY .. "What it asks: Wowhead Forever.|r") or nil,
        GREY .. FDB_CREDIT .. "|r", (q.classic or q.prev) and PW.CLASSIC_NOTE or nil } }
  end
  if fdb and fdb.none then
    usedFDB = true
    local nm = PW.itemName(fdb.item)
    return { icon = itemIcon(fdb.item), picked = true, left = WARN .. "Get the pattern:|r " .. recipeName,
      sub = GREY .. ((fdb.drop and ("drops from " .. fdb.drop)) or "no vendor sells it to you") .. "|r",
      right = "",
      tip = { nm, "No vendor has been seen selling it to your faction in WoW Forever.",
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
    { patName, (src.name or "Vendor") .. (src.title and (" <" .. src.title .. ">") or "") .. ", " .. (src.zone or "?"), "the vendor" }) or nil
  return { icon = patId and itemIcon(patId) or product and itemIcon(product), picked = true,
    left = WARN .. "Buy the pattern:|r " .. recipeName,
    sub = src and ((src.name or "a vendor") .. ", " .. (src.zone or "?") .. (src.classic and (" " .. PW.CLASSIC_ICON) or "")) or (fallback or (pat and "no vendor for you found in QuestieDB" or "vendor not found (needs QuestieDB)")),
    right = price and money(price) or (GREY .. "price at the vendor|r"),
    button = btn,
    tip = { patName, price and ("Costs " .. money(price) .. " at the vendor, before any reputation discount.")
      or "Pathway doesn't have this pattern's price; the vendor shows it.", price and (GREY .. FDB_CREDIT .. "|r") or nil,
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
    local gate = ready and "" or ("   ·   " .. RED .. "level " .. need .. "|r")
    if book then
      local bookName = PW.itemName(book)
      if PW.IsStandInName(bookName) then
        waitingNames = true
        call(C_Item and C_Item.RequestLoadItemDataByID, book)
      end
      local src = { kind = "vendor", npc = row[2], name = row[3], title = row[4] ~= "" and row[4] or nil, map = row[5], x = row[6],
        y = row[7], zone = row[8], price = row[9], fdb = true }
      local where = row[3] .. (src.title and (" <" .. src.title .. ">") or "") .. ", " .. row[8]
      return { icon = itemIcon(book), dim = not ready or nil,
        left = (ready and WARN or GREY) .. "Learn " .. r[1] .. ": buy the book|r",
        sub = GREY .. bookName .. "   ·   " .. row[3] .. ", " .. row[8] .. "|r" .. gate,
        right = (ready and "" or GREY) .. money(row[9]) .. (ready and "" or "|r"),
        rankCost = row[9],
        button = waypointButton("rankbook:" .. p.name, src, bookName, itemIcon(book), book, { bookName, where, "the vendor" }),
        tip = { "Learn " .. r[1], "Buy " .. bookName .. " from " .. where .. ", and read it.", levelTip,
          { "Costs", money(row[9]) }, capLine, GREY .. FDB_CREDIT .. "|r" } }
    end
    local src = { kind = "quest", quest = row[2], name = row[3], giver = row[4], map = row[5], x = row[6], y = row[7],
      zone = row[8], level = row[9], req = row[10], fdb = true }
    return { icon = p.icon, dim = not ready or nil,
      left = (ready and WARN or GREY) .. "Learn " .. r[1] .. ": a quest|r",
      sub = GREY .. row[3] .. "   ·   " .. row[4] .. ", " .. row[8] .. "|r" .. gate,
      right = "",
      button = waypointButton("rankquest:" .. p.name, src, row[3], p.icon, nil, { row[3], row[4] .. ", " .. row[8], "the quest giver" }),
      tip = { "Learn " .. r[1], "The quest " .. row[3] .. " (level " .. row[9] .. ", from level " .. row[10] .. ") teaches it.",
        "From " .. row[4] .. ", " .. row[8] .. ".", levelTip, capLine, GREY .. FDB_CREDIT .. "|r" } }
  end
  local how = RANK_HOW[p.name] and RANK_HOW[p.name][cap]
  if how then
    return { icon = p.icon, dim = not ready or nil,
      left = (ready and WARN or GREY) .. how[1] .. "|r",
      sub = GREY .. how[2] .. "|r" .. (ready and "" or ("   ·   " .. RED .. "level " .. r[2] .. "|r")),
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
    { tr.name or "Trainer", (tr.title and ("<" .. tr.title .. ">, ") or "") .. (tr.zone or "?"), "this trainer" }) or nil
  local tip = { what,
    { "Needs level", ready and tostring(r[2]) or (RED .. r[2] .. "  (you're " .. lvl .. ")|r") },
    { "Cost", cost and money(cost) or "not known yet (shown at the trainer)" },
    cap == 1 and ("A " .. p.name .. " trainer teaches it (Apprentice, up to 75).")
      or ("Trainable from skill " .. (cap - 25) .. ". Your " .. p.name .. " can't go past " .. cap .. " until you do, and the next recipes need it."),
    tr and ("Trainer: " .. (tr.name or "a trainer") .. (tr.title and (" <" .. tr.title .. ">") or "") .. ", " .. (tr.zone or "?")
      .. (tr.taught and (tr.seen and ": players saw them teach it in WoW Forever." or ".")
        or (". QuestieDB doesn't say which trainers teach " .. r[1] .. ": one titled Artisan or Master, or in your zone, is picked."))) or nil,
    (cost or (tr and tr.fdb)) and (GREY .. FDB_CREDIT .. "|r") or nil,
    tr and tr.classic and PW.CLASSIC_NOTE or nil }
  return { icon = p.icon, dim = not ready or nil,
    left = (ready and WARN or GREY) .. what .. "|r", rankCost = cost,
    sub = GREY .. (tr and ((tr.name or "a trainer") .. ", " .. (tr.zone or "?")) or ("at a " .. p.name .. " trainer")) .. "|r"
      .. (tr and tr.classic and (" " .. PW.CLASSIC_ICON) or "") .. (ready and "" or ("   ·   " .. RED .. "level " .. r[2] .. "|r")),
    right = cost and ((ready and "" or GREY) .. money(cost) .. (ready and "" or "|r")) or "",
    button = btn, tip = tip }
end

-- at your rank's cap: how to get the next rank
-- (from 25 below the cap for a rank a trainer teaches: Wowhead Forever, Artisan Leatherworking "Requires
-- Leatherworking (200)", Expert 125, Journeyman 50; user 2026-12-06: a player at 217 never saw where to get Artisan. A book
-- or quest rank, Cooking, First Aid, Fishing: at the cap, their skill needed not confirmed)
local function nextRankRow(p)
  if not RANKS[p.max] or p.max == 1 then return nil end
  local byOther = (PW.RANK_OTHER and PW.RANK_OTHER[p.name] and PW.RANK_OTHER[p.name][p.max])
    or (RANK_HOW[p.name] and RANK_HOW[p.name][p.max])
  if p.rank < p.max - (byOther and 0 or 25) then return nil end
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
    page.wash:SetColorTexture(0.04, 0.035, 0.03, 0.55)
  else
    page.wash:SetColorTexture(0.04, 0.035, 0.03, usingCore and 0.85 or 0.97)
  end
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
  for i, b in ipairs(profBtns) do
    local p = profs[i]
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
      list[#list + 1] = { note = g.tip, tip = { p.name, "Source: " .. g.source .. "." } }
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
        list[#list + 1] = { icon = b[4] and itemIcon(b[4][1]) or p.icon, left = ("%d-%d   %s"):format(b[1], b[2], b[3]),
          -- your band's bar is filled to your skill; the next band's is empty (user 2026-12-05: no "you are here" text)
          bar = { b[1], b[2], i == ci and p.rank or nil }, chevron = clickable or nil,
          tip = { ("%d-%d"):format(b[1], b[2]), b[3], i == ci and ("Your skill: " .. p.rank .. ".") or "The next band.",
            clickable and ("Click to see what " .. (g.see or "grows") .. " there.") or nil,
            b.fdb and (GREY .. "Zones: the most to gather in this range (ForeverDB, from Classic's spawns until players see them in Forever). " .. FDB_CREDIT .. "|r") or nil },
          picked = clickable and i == pick or nil,
          onClick = clickable and function() PW.gatherPick = { prof = p.name, i = i }; PW:PaintProfessions() end or nil }
      end
      local shown = g.bands[pick]
      if shown and shown[4] then
        list[#list + 1] = { header = ("What %s at %d-%d"):format(g.see or "grows", shown[1], shown[2]) }
        for _, id in ipairs(shown[4]) do
          list[#list + 1] = { icon = itemIcon(id), left = nameOf(id), right = prices and prices[id] and money(prices[id]) or "" }
        end
      end
    else
      local sells = PW.GatherPrices(p.name, p.rank, market)
      list[#list + 1] = { header = "Best sellers you can gather now" }
      list[#list + 1] = { note = "Prices are the cheapest listing on your Auction House; selling a stack may take a while." }
      if #sells == 0 then list[#list + 1] = { left = GREY .. (prices and "Nothing priced yet for this profession." or "Scan the Auction House to see prices.") .. "|r" } end
      for _, e in ipairs(sells) do
        -- the band and its zones, without the notes in brackets: one short line under each, the same for every
        -- gathering profession (user 2026-12-05)
        if e.band.fdb then usedFDB = true end
        list[#list + 1] = { icon = itemIcon(e.id), left = nameOf(e.id),
          sub = ("%d-%d   %s"):format(e.band[1], e.band[2], (e.band[3]:gsub("%s*%b()", ""))), right = money(e.price) }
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
    -- Sell price (was Make back): what the crafts fetch, by the mode under Sell price options (user 2026-12-06)
    local mode = PW.SellMode()
    local MB = "Sell price (" .. mode.short .. ")"
    local target = p.max
    if p.rank >= p.max then target = math.min(300, p.rank + 25) end
    if p.unlearned then target = 300 end   -- a preview: the whole way, every rank's training on the way
    -- the route only changes with your skill, the prices or your bags: worked out once per change
    -- (any change to your bags: what you made or bought counts at once, user 2026-12-05; was the free slots, which a
    -- craft or a buy onto a stack you already have doesn't change)
    local key = table.concat({ p.name, p.rank, target, tostring(market and market.at), PW.bagGen or 0,
      mode.key, PW.ProfBudget() and "budget" or "", PW.ProfSimple() and "simple" or "", p.unlearned and "preview" or "" }, "|")
    -- the route you're on stays (user 2026-12-05: "earlier she was told to make Barbaric Leggings, now she is told to
    -- buy a new pattern"): it's saved, re-priced from your skill and today's prices, and a cheaper one found since is
    -- offered beside it, to compare, rather than replacing it
    PW._routeCtx = { prof = p.name, rank = p.rank, target = target, market = market }   -- (the mode menu's costs)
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
    local routeHead = { header = p.unlearned and "Route from skill 1" or "Route" }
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
    if hiddenN > 0 then
      list[#list + 1] = { note = ("The steps past %d are hidden until you can train %s (level %d), so nothing gets bought for crafts you can't make yet. Tick Show unavailable to see them.")
        :format(p.max, rk[1], rk[2]) }
    end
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
        local learn = (sg.known or needsPattern) and ""
          or ("  " .. WARN .. "(train" .. (teach and (": |r" .. money(teach) .. WARN .. ")|r") or " it)|r"))
        -- a step needing the pattern hangs under it: indented, with a line from the pattern (user 2026-12-04)
        local later = future(sg)
        -- what the step costs and what you make back selling what it makes to a vendor, both plainly on its line
        -- (user 2026-12-05: "Costs X", "Make back X"); what's kept for later steps (a bolt) says so instead
        -- (what it costs and makes back is on the step's Shopping list line, beside its button: user 2026-12-05)
        local back, each, soldAH = PW.SellBack(sg, p.name, market)
        local cost, kept = PW.StepCost(sg, p.name, market)
        -- taught by only a few trainers: which one, with a waypoint (user 2026-12-06: Guardian Gloves)
        local only = not (sg.known or needsPattern) and PW.RecipeTrainer(sg.r.spell) or nil
        if only then usedFDB = true end
        -- any trainer of the rank teaches it: which one (the rank line's), so "train" never leaves you guessing
        local atTr = not (sg.known or needsPattern or only) and recipeTrainer(p.name, sg.r.learn, sg.r.spell) or nil
        -- (who, when there's a waypoint: in its button's tooltip, not a grey line cut off beside it; user 2026-12-06)
        local onlyBtn = only and only.map and not later
        local sub = later and (RED .. "needs " .. rk[1] .. " (level " .. rk[2] .. ")|r")
          or (needsPattern and (GREY .. "once you have the pattern above|r") or nil)
          or (only and not onlyBtn and (GREY .. "only some trainers teach it: " .. only.name .. ", " .. only.zone
            .. (only.count > 1 and (" (or " .. (only.count - 1) .. " more)") or "") .. "|r"
            .. (only.classic and (" " .. PW.CLASSIC_ICON) or "")) or nil)
          or (atTr and (GREY .. "from " .. atTr.name .. ", " .. (atTr.zone or "?") .. "|r" .. (atTr.classic and (" " .. PW.CLASSIC_ICON) or ""))) or nil
        local tip = { sg.r.name, ("Skill %d to %d: about %d crafts."):format(sg.from, sg.to, sg.crafts) }
        if cost then tip[#tip + 1] = { "Costs", money(cost) } end
        if back then
          tip[#tip + 1] = { MB, money(back) }
          tip[#tip + 1] = { "", ("a vendor pays %s each for the %d you make"):format(money(each or 0), sg.crafts * PW.CraftCount(sg.r)) }
          if (soldAH or 0) > 0 then tip[#tip + 1] = { "", ("%d of them at the Auction House price (%s)"):format(soldAH, mode.label) } end
          if cost then tip[#tip + 1] = { "So it really costs", money(math.max(0, cost - back)) } end
        elseif kept then
          tip[#tip + 1] = "What it makes is used by later steps, so it isn't sold."
        elseif PW.NoVendorPrice(sg.r.product) then
          tip[#tip + 1] = "Vendors don't buy it, so with Vendor only nothing is made back. It's still on the route because it's the cheapest way to level here. To count selling it, pick an Auction House option under Sell price options."
        end
        -- an AH price left out: too few listed to count on (user 2026-12-06: one Minor Mana Potion at 25g)
        do
          local _, listed, thin = PW.AHSellPrice(sg.r.product, market)
          if listed and mode.n > 0 then
            tip[#tip + 1] = ("Only %d listed on the Auction House (at %s): too few to count on, so a vendor's price is used."):format(listed, money(thin))
          end
        end
        if needsPattern then tip[#tip + 1] = "Needs its pattern first (the line above)." end
        if teach then tip[#tip + 1] = { "A trainer teaches it for", money(teach) } end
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
            or ("%d-%d   %s%s"):format(sg.from, sg.to, difficulty(sg.r, sg.from) .. sg.r.name .. "|r", learn),
          sub = sub,
          right = cost and money(cost) or "",   -- (the crafts are on the Shopping list's Qty: user 2026-12-06)
          button = onlyBtn and waypointButton("recipetrainer:" .. sg.r.spell, only, sg.r.name, itemIcon(sg.r.product), nil,
            { only.name, (only.title and ("<" .. only.title .. ">, ") or "") .. only.zone, "this trainer",
              head = "Only some trainers teach it",
              more = (only.count > 1 and (GREY .. "or " .. (only.count - 1) .. " more: the step's tooltip lists them|r") or nil) }) or nil,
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
    list[#list + 1] = { header = "Shopping list" }
    -- the note first, always (user 2026-12-04)
    -- Sell price options (user 2026-12-06: a list of modes rather than a toggle, so the difference is plain): the
    -- route is picked with the one chosen
    local function sellItems()
      local out = {}
      for _, m in ipairs(PW.SELL_MODES) do
        out[#out + 1] = { text = m.label, checked = m.key == mode.key, tip = m.tip .. " The route is picked with it.",
          onClick = function() PW.SetSellMode(m.key); PW.routeCache = nil; PW:PaintProfessions() end }
      end
      return out
    end
    list[#list + 1] = { note = "Crafts are averages: buy a few extra. Prices cover the whole amount, deeper into the listings.",
      tip = { "Shopping list", "What you make that isn't used again is credited its sell price: " .. mode.label .. "."
        .. (PW.ProfBudget() and (" " .. PW.RouteMode().label .. ": the route is the cheapest to buy.") or "") },
      button = { text = "Sell price options", onClick = function(btn) Widgets.menu(btn, sellItems()) end,
        tip = { "Sell price: " .. mode.label, mode.tip, "Click to choose how what you make is priced: a vendor's price, or "
          .. "some or all of it on the Auction House (less its 5% cut; an estimate). The route is picked with it." } } }
    -- the whole route at once, inside its box (user 2026-12-04: the button sat above the boxes): every step not yet on
    -- the list, or all of them off again once they all are
    -- (user 2026-12-05: no Whole route line; its Add all button sits on the column headings instead)
    local steps = {}
    local allRow = { colhead = true, left = "|cffffd100Step|r",   -- all the headings gold (user 2026-12-05)
      cols = { "|cffffd100Qty|r", "|cffffd100Costs|r", "|cffffd100" .. MB .. "|r" } }   -- which prices, said plainly (user 2026-12-06)
    list[#list + 1] = allRow
    local firstStep = true
    local used = {}
    local shownTotal, shownSteps, shownBack = 0, 0, 0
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
        local kept = PW.CREATES and PW.CREATES[p.name] and PW.CREATES[p.name][sg.r.spell]
        shownBack = shownBack + (back or 0)
        local ah = false
        for _, it in ipairs(items) do if forList(it) then ah = true end end
        local what = ("%d-%d %s"):format(sg.from, sg.to, sg.r.name)
        local added = ah and PW.RouteStepAdded(p.name, what)
        if ah then steps[#steps + 1] = { items = items, what = what, added = added } end
        list[#list + 1] = { icon = sg.r.product and itemIcon(sg.r.product), picked = true, divider = not firstStep or nil,
          -- what the step costs to buy and what you make back selling what it makes to a vendor, in their columns
          -- beside its button (user 2026-12-05)
          left = ("%d-%d   %s"):format(sg.from, sg.to, sg.r.name),
          cols = { "x" .. sg.crafts, money(total), back and (backColour(back, total) .. money(back) .. "|r") or (kept and (GREY .. "kept|r"))
            or (PW.NoVendorPrice(sg.r.product) and (GREY .. "no vendor|r")) or (GREY .. "-|r") },
          button = ah and { text = added and "Added to AH List" or "Add to AH List", on = added,
            onClick = function() PW.ToggleRouteStep(items, p.name, what) end,
            tip = added and { "On your shopping list", "Click to take this step's materials back off." }
              or { "Add to shopping list", "This step's Auction House materials, into the " .. p.name .. " folder." } } or nil }
        firstStep = false
        for _, it in ipairs(items) do
          -- Qty is what's still to buy, what you have taken off; what you have is in the tooltip (user 2026-12-06: "it's a
          -- shopping list, so it should only show what is needed to buy")
          local haveText = ""
          if madeAt[it.id] and it.qty > 0 then haveText = "   " .. GREY .. "you make some at " .. madeAt[it.id] .. "|r" end
          local nm = nameOf(it.id)
          local toBuy = math.ceil(it.qty)
          list[#list + 1] = { icon = itemIcon(it.id), indent = 14, left = nm .. haveText,
            cols = toBuy > 0 and { "x" .. toBuy, it.cost and money(it.cost) or (GREY .. "none listed|r"), "" }
              or { GREY .. "-|r", GREEN .. "covered|r", "" },
            tip = (function()
              local t = { nm, { "Needed", tostring(toBuy + (it.have or 0)) }, { "You have", tostring(it.have or 0) },
                { "To buy", tostring(toBuy) }, { "How", it.how == "AH" and "Auction House"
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
    local sums = { { "Costs", money(spend) }, { MB, money(shownBack) },
      { "So it really costs", money(math.max(0, spend - shownBack)) } }
    allRow.tip = { nextOnly and "Next step" or "Whole route", sums[1], sums[2], sums[3],
      "Costs: the materials to buy. Sell price: what the route makes that isn't used again later, " .. mode.label .. "." }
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
            .. "into the " .. p.name .. " folder. The list opens beside the Auction House.", sums[1], sums[2], sums[3] } }
    end
    -- the route's total at the foot, with your gold beside it (user 2026-12-06: a 150g route she couldn't afford looked
    -- like any other): Costs in red when it's more than you have
    if shownSteps > 0 then
      local gold = call(GetMoney) or 0
      list[#list + 1] = { colhead = true, divider = true,
        left = nextOnly and "|cffffd100Total for this step|r" or "|cffffd100Total|r",   -- (your gold is at the top of the page)
        cols = { "", (spend > gold and RED or "") .. money(spend) .. (spend > gold and "|r" or ""),
          shownBack > 0 and (backColour(shownBack, spend) .. money(shownBack) .. "|r") or (GREY .. "-|r") },
        tip = { nextOnly and "Next step" or "Whole route", sums[1], sums[2], sums[3], { "You have", money(gold) },
          spend > gold and (RED .. "Costs more than you have: buy step by step as you go, or level another way first.|r") or nil } }
    end
    if p.unlearned then
      do
        -- from scratch: the materials, plus every rank's training and the recipes and patterns to learn on the way
        local learn = rankSum + PW.RouteLearnCost(route)
        local whole = spend + learn
        list[#list + 1] = { colhead = true, left = "|cffffd100Training, recipes and patterns|r", cols = { "", money(learn), "" },
          tip = { "Learning it", { "Ranks", money(rankSum) }, { "Recipes and patterns", money(PW.RouteLearnCost(route)) },
            "Where a price isn't known yet, it isn't counted." } }
        list[#list + 1] = { colhead = true, divider = true, left = "|cffffd100From scratch to 300|r",
          cols = { "", money(whole), shownBack > 0 and (backColour(shownBack, whole) .. money(shownBack) .. "|r") or (GREY .. "-|r") },
          tip = { p.name .. " from skill 1 to 300", { "Costs", money(whole) }, { MB, money(shownBack) },
            { "So it really costs", money(math.max(0, whole - shownBack)) }, "Today's prices: they change, and so does the route." } }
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
    if #cds > 0 then
      list[#list + 1] = { header = "Cooldown crafts (big value every few days)" }
      for _, e in ipairs(cds) do
        local cc, pre = e.cc, false
        -- what's needed first, one line each, like a route's pattern (user 2026-12-05: one long line was cut off)
        if e.needSkill then
          pre = true
          list[#list + 1] = { icon = p.icon, dim = true, left = GREY .. ("Reach %s %d"):format(p.name, cc.skill) .. "|r",
            sub = RED .. ("you have %d"):format(p.rank) .. "|r" .. ((RANKS[p.max] and p.rank >= p.max)
              and (GREY .. "   ·   train " .. RANKS[p.max][1] .. " first|r") or ""),
            tip = { cc.name, ("Needs %s %d. You have %d."):format(p.name, cc.skill, p.rank) } }
        end
        if e.needPattern then
          pre = true
          list[#list + 1] = patternRow(p.name, cc.name, cc.product, cc.unlockWhere, cc.spell)
        end
        if e.needItem then
          pre = true
          local price = prices and prices[cc.item]
          list[#list + 1] = { icon = itemIcon(cc.item), picked = true, left = WARN .. "Get:|r " .. nameOf(cc.item),
            sub = cc.itemWhere or "Auction House", right = price and money(price) or (GREY .. "not on the AH now|r"),
            tip = { nameOf(cc.item), "Needed to make " .. cc.name .. ". Keep it in your bags." } }
        end
        local status = (e.needSkill or e.needPattern or e.needItem) and (GREY .. "once you have the above|r")
          or ((e.ready and GREEN or WARN) .. e.status .. "|r")
        list[#list + 1] = { icon = itemIcon(cc.product), indent = pre and 22 or nil, tree = pre or nil,
          left = cc.name .. "   " .. GREY .. "every " .. cc.every .. "|r", sub = status,
          right = e.value and (money(e.value) .. " each") or "no price yet",
          tip = { cc.name, { "Sells for", money(e.sell) }, { "Materials", money(e.mats) }, "After the 5% Auction House cut." } }
        -- or craft with it: what your professions make from it that's worth more than selling it as it is (user
        -- 2026-12-06), best per cooldown material first
        local prodName = nameOf(cc.product)
        for _, u in ipairs(PW.CooldownUses(cc, market, 3)) do
          local need = not u.skillOK and (RED .. "needs " .. u.prof .. " " .. u.r.learn .. "|r")
            or (not u.known and (WARN .. "learn it first|r")) or nil
          list[#list + 1] = { icon = itemIcon(u.r.product), indent = 22, tree = true,
            left = "Make " .. u.r.name .. GREY .. "   with " .. u.n .. " " .. prodName .. "|r",
            sub = (GREEN .. "+" .. money(u.extra) .. "|r" .. GREY .. " more than selling the " .. prodName .. "|r")
              .. (need and ("   ·   " .. need) or ""),
            right = money(u.value),
            tip = { u.r.name, ("Uses %d %s."):format(u.n, prodName),
              { "Sells for", money(u.sell) .. (u.count > 1 and (" x" .. u.count) or "") },
              { "Its other materials", money(u.other) },
              { "So it brings", money(u.value) },
              { "Selling the " .. u.n .. " " .. prodName .. " instead", u.raw and money(u.rawValue) or "no price on the AH now" },
              "After the 5% Auction House cut, at today's prices. Check how many are listed before making several.",
              (not u.skillOK and ("Needs " .. u.prof .. " " .. u.r.learn .. ".")) or (not u.known and "You don't know this recipe yet.") or nil,
              (not u.known) and (function()
                -- where to learn it (route audit 2026-12-06)
                local t = u.r.src ~= "V" and PW.RecipeTrainer(u.r.spell)
                if t then return "Only some trainers teach it: " .. t.name .. ", " .. t.zone .. "." end
                if u.r.src ~= "V" then return "Any " .. u.prof .. " trainer teaches it." end
                local pv = PW.PatternVendor(u.r.spell)
                if pv and pv.src then return "The pattern: " .. (pv.src.name or "a vendor") .. ", " .. (pv.src.zone or "?") .. "." end
                if pv and pv.quest then return "The pattern: quest " .. pv.quest.name .. "." end
                if pv and pv.drop then return "The pattern drops from " .. pv.drop .. "." end
              end)() or nil } }
        end
      end
    end
    list[#list + 1] = { header = "Best crafts to sell now" }
    list[#list + 1] = { note = "Profit = cheapest Auction House listing, minus the 5% cut, minus materials at today's prices." }
    local mm = PW.MoneyMakers(p.name, p.rank, market)
    if #mm == 0 then list[#list + 1] = { left = GREY .. "Nothing you can make sells for more than its materials right now.|r" } end
    for _, m in ipairs(mm) do
      local teach = not m.known and m.r.src ~= "V" and PW.TrainerCost(m.r.spell) or nil
      local pat, patHow, patPrice
      if not m.known and m.r.src == "V" then pat, patHow, patPrice = PW.PatternBuy(m.r.spell) end
      if teach or pat then usedFDB = true end
      local learnCost = teach or patPrice or (pat and pat.price)
      -- (a pattern on the Auction House at your last scan: its price, user 2026-12-06)
      local how = (patHow == "ah" and "pattern on the AH")
        or ((pat and pat.none) and (pat.drop and "pattern drops, no vendor" or "no vendor sells the pattern"))
        or (m.r.src == "V" and "buy the pattern" or "train")
      -- where: the pattern's vendor or quest, or the trainer when only a few teach it (route audit 2026-12-06)
      local only = not m.known and m.r.src ~= "V" and PW.RecipeTrainer(m.r.spell) or nil
      local whereLine = (only and ("Only some trainers teach it: " .. only.name .. (only.title and (" <" .. only.title .. ">") or "") .. ", " .. only.zone .. "."))
        or (patHow == "ah" and ("The pattern is on the Auction House" .. (pat.drop and (" (it drops from " .. pat.drop .. ")") or "") .. "."))
        or (pat and pat.src and ("The pattern: " .. (pat.src.name or "a vendor") .. ", " .. (pat.src.zone or "?") .. "."))
        or (pat and pat.quest and ("The pattern: quest " .. pat.quest.name .. (pat.quest.giver and (", from " .. pat.quest.giver .. ", " .. (pat.quest.zone or "?")) or "") .. "."))
        or (pat and pat.none and pat.drop and ("The pattern drops from " .. pat.drop .. "."))
        or nil
      if not whereLine and not m.known and m.r.src ~= "V" then
        local t = recipeTrainer(p.name, m.r.learn, m.r.spell)
        whereLine = t and ("Train it at " .. t.name .. ", " .. (t.zone or "?") .. ", or any " .. p.name .. " trainer who teaches this rank.") or nil
      end
      if only then usedFDB = true end
      list[#list + 1] = { icon = itemIcon(m.r.product), left = m.r.name .. (m.known and "" or ("  " .. WARN .. "("
        .. how .. (learnCost and (": |r" .. money(learnCost) .. WARN) or "") .. ")|r")),
        sub = ((m.count or 1) > 1 and ("makes %d, sells %s each   ·   materials %s"):format(m.count, money(m.sell), money(m.cost))
          or ("sells %s   ·   materials %s"):format(money(m.sell), money(m.cost))),
        right = GREEN .. "+|r" .. money(m.profit),
        button = only and only.map and waypointButton("recipetrainer:" .. m.r.spell, only, m.r.name, itemIcon(m.r.product), nil,
          { only.name, (only.title and ("<" .. only.title .. ">, ") or "") .. only.zone, "this trainer" })
          or (not m.known and pat and pat.src and pat.src.map and waypointButton("pattern:" .. (pat.item or m.r.spell), pat.src, m.r.name,
            itemIcon(pat.item or m.r.product), pat.item, { m.r.name, (pat.src.name or "Vendor") .. ", " .. (pat.src.zone or "?"), "the vendor" })) or nil,
        tip = { m.r.name, { "Cheapest listing", money(m.sell) }, { "Materials", money(m.cost) }, { "Profit after the 5% cut", money(m.profit) },
          "The cheapest listing isn't a promise it sells: check how many are listed before crafting a stack.",
          (not m.known) and whereLine or nil } }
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
  pickOpen()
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
  -- no ForeverCore: a button on the title bar shows the page over the profession page
  fallbackBtn = CreateFrame("Button", "PathwayProfessionsButton", pf, "UIPanelButtonTemplate")
  fallbackBtn:SetSize(90, 20)
  fallbackBtn:SetFrameLevel((pf.GetFrameLevel and pf:GetFrameLevel() or 1) + 30)
  local nextTo = tbl(pf.MaximizeMinimize) or tbl(pf.MaxMinButtonFrame) or tbl(pf.CloseButton)
  if nextTo then fallbackBtn:SetPoint("RIGHT", nextTo, "LEFT", -4, 0) else fallbackBtn:SetPoint("TOPRIGHT", pf, "TOPRIGHT", -60, -1) end
  local function paintBtn() fallbackBtn:SetText(page:IsShown() and "Back" or "Pathway") end
  fallbackBtn:SetScript("OnClick", function() page:SetShown(not page:IsShown()); paintBtn() end)
  page:HookScript("OnHide", paintBtn)
  if pf.HookScript then pf:HookScript("OnHide", function() page:Hide() end) end
  paintBtn()
  return built
end
PW.EnsureProfessionsTab = ensure

-- the profession window is Blizzard's load-on-demand Blizzard_Professions
PW:On("ADDON_LOADED", function(name) if name == "Blizzard_Professions" or name == "Pathway" then ensure() end end)
PW:On("PLAYER_LOGIN", ensure)
PW:On("TRADE_SKILL_SHOW", ensure)

-- /pw prof: our page in the profession window when it is open; otherwise how to get there
function PW:ShowProfessions()
  ensure()
  local pf = G("ProfessionsFrame")
  if pf and pf:IsShown() and page then
    local api = usingCore and tabsAPI()
    if api and api.Select then api.Select(TAB_KEY) else page:Show() end
    return
  end
  PW:Print("open a profession window (e.g. from your spellbook), then the Pathway tab under its profession tabs.")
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
