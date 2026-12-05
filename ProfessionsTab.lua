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
local money = Widgets.money
local GREEN, WARN, GREY, RED = Widgets.GREEN, Widgets.WARN, Widgets.GREY, Widgets.RED

local function showTip(owner, lines)
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
  for i, l in ipairs(lines or {}) do
    if type(l) == "table" then GameTooltip:AddDoubleLine(l[1], l[2], 1, 1, 1, 1, 1, 1)
    elseif i == 1 then GameTooltip:SetText(l, 1, .82, 0)
    else GameTooltip:AddLine(l, .9, .9, .9, true) end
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
local built, page, fallbackBtn, usingCore = false, nil, nil, false
local profBtns, viewBtns, allLines, boxes = {}, {}, {}, {}
-- a box with more rows than room scrolls with the mouse wheel (user 2026-12-04: was "+N more"); where each box is,
-- by its title, for the profession shown
local scrollAt, scrollProf, lastList = {}, nil, nil
local setLines
local addRouteBtn, profHead, profBox, measurer
local waitingNames = false   -- an item name the game hadn't loaded yet: paint again when it arrives
local TAB_KEY = "Pathway"
local TAB_ICON = "Interface\\Icons\\INV_Misc_Map_01"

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
  profHead = text(page, "GameFontHighlight"); profHead:SetPoint("LEFT", title, "RIGHT", 14, -1); profHead:SetPoint("RIGHT", page, "RIGHT", -PAD, 0)

  -- left: your professions
  profBox = Widgets.section(page, "Your professions")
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
    l.left = text(l, "GameFontHighlight"); l.left:SetPoint("TOPLEFT", 28, -1); l.left:SetPoint("RIGHT", l, "RIGHT", -150, 0)
    l.sub = text(l, "GameFontDisableSmall"); l.sub:SetPoint("TOPLEFT", 28, -14); l.sub:SetPoint("RIGHT", l, "RIGHT", -150, 0)
    l.right = text(l, "GameFontHighlight", "RIGHT"); l.right:SetPoint("RIGHT", -4, 0); l.right:SetWidth(146)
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
  measurer = text(page, "GameFontHighlight"); measurer:Hide()
end

-- a route's Auction House materials onto the shopping list, in the profession's folder; returns what went on
function PW.AddRouteItems(items, prof, what, quiet)
  local n, rec = 0, {}
  for _, it in ipairs(items or {}) do
    if it.qty > 0 and tostring(it.how):find("^AH") then
      local need = math.ceil(it.qty) + (it.have or 0)
      PW.Shop.Add({ key = tostring(it.id), id = it.id, name = PW.itemName(it.id), need = need, kind = "mat",
        price = it.unit, folder = prof })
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

function setLines(list)
  lastList = list
  if scrollProf ~= PW.profName then scrollAt, scrollProf = {}, PW.profName end
  local groups = {}
  for _, e in ipairs(list) do
    if e.header or #groups == 0 then groups[#groups + 1] = { title = e.header or (PW.profName or ""), rows = {} } end
    if not e.header then table.insert(groups[#groups].rows, e) end
  end
  while #groups > MAX_BOXES do table.remove(groups) end
  local w, h = page:GetWidth() or 0, page:GetHeight() or 0
  if w < 300 then w = 840 end
  if h < 200 then h = 560 end
  local listW = w - LIST_X - PAD
  -- the price column and row buttons narrower when the window is (673 wide: the game's own profession page width,
  -- tried 2026-12-04 with ForeverCore's add-on width lowered from 850)
  local narrow = listW < 520
  local RW, BW = narrow and 112 or 150, narrow and 98 or 118
  -- each row's height in lines: two when its text won't fit on one
  for _, g in ipairs(groups) do
    for _, e in ipairs(g.rows) do
      if e.note then
        e.span = fitsOne(e.note, listW - 20 - 32, "GameFontHighlightSmall") and 1 or 2
      else
        local tw = listW - 20 - 28 - (e.indent or 0) - ((e.right and e.right ~= "") and RW or 6) - (e.button and BW or 0)
        e.span = (fitsOne(e.left, tw, "GameFontHighlight") and fitsOne(e.sub, tw, "GameFontDisableSmall")) and 1 or 2
      end
    end
  end
  local function units(rows, n) local u = 0 for k = 1, n do u = u + (rows[k].span or 1) end return u end
  local bottom = -(h - FOOT_H)   -- the boxes end here (y from the page's top)
  local left = math.floor(((TOP_Y - bottom) - #groups * (HEAD_H + 14)) / LINE_H)   -- lines still free
  local y, used = TOP_Y, 0
  for i, bx in ipairs(boxes) do
    local g = groups[i]
    if not g then bx:Hide()
    else
      local reserve = 0
      for k = i + 1, #groups do reserve = reserve + math.min(3, math.max(1, units(groups[k].rows, #groups[k].rows))) end
      local room = math.max(1, left - reserve)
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
          local rightW = ((e.right and e.right ~= "") and RW or 6) + (e.button and BW or 0)
          l.right:SetWidth(RW - 4)
          l.left:ClearAllPoints(); l.sub:ClearAllPoints()
          if e.note then
            l.left:SetPoint("TOPLEFT", 30, two and -4 or -6); l.left:SetPoint("BOTTOMRIGHT", l, "BOTTOMRIGHT", -6, two and 4 or 6)
            wrapText(l.left, "|cffffe7a0" .. e.note .. "|r", "GameFontHighlightSmall", true)
            wrapText(l.sub, "", "GameFontDisableSmall", false)
          elseif two then
            -- the name over two lines, then its detail
            l.left:SetPoint("TOPLEFT", 28 + ind, -2); l.left:SetPoint("RIGHT", l, "RIGHT", -rightW, 0)
            l.left:SetHeight(e.sub and 28 or (2 * LINE_H - 8))
            wrapText(l.left, e.left, "GameFontHighlightSmall", true)
            l.sub:SetPoint("BOTTOMLEFT", 28 + ind, 3); l.sub:SetPoint("RIGHT", l, "RIGHT", -rightW, 0)
            wrapText(l.sub, e.sub, "GameFontDisableSmall", false)
          else
            if e.sub then l.left:SetPoint("TOPLEFT", 28 + ind, -1) else l.left:SetPoint("LEFT", 28 + ind, 0) end
            l.left:SetPoint("RIGHT", l, "RIGHT", -rightW, 0)
            if l.left.SetHeight then l.left:SetHeight(0) end
            l.sub:SetPoint("TOPLEFT", 28 + ind, -14); l.sub:SetPoint("RIGHT", l, "RIGHT", -rightW, 0)
            wrapText(l.left, e.left, "GameFontHighlight", false)
            wrapText(l.sub, e.sub, "GameFontDisableSmall", false)
          end
          -- a button at the row's end (Add waypoint, Add to list)
          if e.button then
            if not l.btn then
              l.btn = button(l, 112, e.button.text)
              l.btn:SetScript("OnClick", function(self) if self.act then self.act() end end)
              l.btn:SetScript("OnEnter", function(self) if self.tipLines then showTip(self, self.tipLines) end end)
              l.btn:SetScript("OnLeave", hideTip)
            end
            l.btn:ClearAllPoints(); l.btn:SetPoint("RIGHT", l, "RIGHT", -2, 0)
            l.btn:SetWidth(BW - 6)
            l.btn:SetText(e.button.text); l.btn.act = e.button.onClick; l.btn.tipLines = e.button.tip
            -- done (Added to list, On map): lit, its text white, as on the Upgrades tab
            if e.button.on then l.btn:LockHighlight() else l.btn:UnlockHighlight() end
            if l.btn.SetFrameLevel then l.btn:SetFrameLevel((l.GetFrameLevel and l:GetFrameLevel() or 0) + 2) end
            l.btn:Show()
            l.right:ClearAllPoints(); l.right:SetPoint("RIGHT", l.btn, "LEFT", -6, 0)
          else
            if l.btn then l.btn:Hide() end
            l.right:ClearAllPoints(); l.right:SetPoint("RIGHT", -4, 0)
          end
          setFit(l.right, e.right or "")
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

-- the next rank to train at a rank's cap (Forever: Journeyman skill 50 + level 10, Expert 125 + 20, Artisan 200 + 35;
-- wow-forever-notes.md). Cost only where seen in game: Tailoring Artisan 5g (user, 2026-12-03).
local RANKS = { [75] = { "Journeyman", 10 }, [150] = { "Expert", 20 }, [225] = { "Artisan", 35 } }
local RANK_COST = { Tailoring = { [225] = 50000 } }
-- shown like the pattern line (user 2026-12-04: less text; the cost in white on the right, a waypoint to a trainer;
-- greyed while your level is too low, as gear you can't wear yet; the details in the tooltip)
local function nextRankRow(p)
  local r = RANKS[p.max]
  if not (r and p.rank >= p.max) then return nil end
  local lvl = call(UnitLevel, "player") or 0
  local cost = RANK_COST[p.name] and RANK_COST[p.name][p.max]
  local ready = lvl >= r[2]
  local tr = PW.World and PW.World.Trainer and PW.World.Trainer(p.name)
  local pinKey = "trainer:" .. p.name
  local btn
  if tr and tr.map then
    local onMap = PW.Pins.Has(pinKey)
    btn = { text = onMap and "On map" or "Add waypoint",
      onClick = function()
        if PW.Pins.Has(pinKey) then PW.Pins.Remove(pinKey)
        else PW.Pins.Mark({ key = pinKey, src = tr, d = { name = "Train " .. r[1], icon = p.icon } }) end
        PW:PaintProfessions()
      end,
      tip = { tr.name or "Trainer", (tr.title and ("<" .. tr.title .. ">, ") or "") .. (tr.zone or "?"),
        onMap and "On your map (a green diamond). Click to take it off." or "Click to mark this trainer on your map." } }
  end
  local tip = { "Train " .. r[1],
    { "Needs level", ready and tostring(r[2]) or (RED .. r[2] .. "  (you're " .. lvl .. ")|r") },
    { "Cost", cost and money(cost) or "not known yet" },
    "Your " .. p.name .. " can't go past " .. p.max .. " until you do, and the next recipes need it.",
    tr and ("Trainer: " .. (tr.name or "?") .. (tr.title and (" <" .. tr.title .. ">") or "") .. ", " .. (tr.zone or "?")
      .. ". QuestieDB doesn't say which trainers teach " .. r[1] .. ": one titled Artisan or Master, or in your zone, is picked.") or nil }
  return { icon = p.icon, dim = not ready or nil,
    left = (ready and WARN or GREY) .. "Train " .. r[1] .. "|r",
    sub = GREY .. (tr and ((tr.name or "a trainer") .. ", " .. (tr.zone or "?")) or ("at a " .. p.name .. " trainer")) .. "|r" .. (ready and "" or ("   ·   " .. RED .. "level " .. r[2] .. "|r")),
    right = cost and ((ready and "" or GREY) .. money(cost) .. (ready and "" or "|r")) or "",
    button = btn, tip = tip }
end

-- an item's name now; one the game hasn't loaded is asked for, and the page painted again when it comes
local function nameOf(id)
  local n = PW.itemName(id)
  if n:find("^item %d") then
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
local function difficulty(r, skill)
  local c = r and r.colors
  if not (c and skill) then return "|cffffffff" end
  if skill < (c[2] or 0) then return DIFFICULTY[1] end
  if skill < (c[3] or 0) then return DIFFICULTY[2] end
  if skill < (c[4] or 0) then return DIFFICULTY[3] end
  return DIFFICULTY[4]
end

local function paintProfessions()
  addRouteBtn:Hide()   -- shown again by the route view when it has something to buy
  local profs = PW:MyProfessions()
  local found = false
  for _, p in ipairs(profs) do if p.name == PW.profName then found = true end end
  if not found then
    PW.profName = nil
    for _, p in ipairs(profs) do if p.data then PW.profName = p.name break end end
    PW.profName = PW.profName or (profs[1] and profs[1].name)
  end
  for i, b in ipairs(profBtns) do
    local p = profs[i]
    if p then
      b.prof = p.name
      b.icon:SetTexture(p.icon or 134400)
      setFit(b.name, p.name)
      b.rank:SetText(p.rank .. " / " .. p.max)
      b.sel:SetShown(p.name == PW.profName)
      b:Show()
    else b:Hide() end
  end
  PW.profView = PW.profView or 1
  for i, b in ipairs(viewBtns) do Widgets.selectTab(b, i == PW.profView) end
  local cur
  for _, x in ipairs(profs) do if x.name == PW.profName then cur = x end end
  Widgets.setTabText(viewBtns[1], cur and not cur.data and cur.gather and "Where to go" or "Level up", 130)
  Widgets.setTabText(viewBtns[2], "Make profit", 130)
  local p
  for _, x in ipairs(profs) do if x.name == PW.profName then p = x end end
  if not p then
    setFit(profHead, "You have no professions yet. Visit a trainer in any capital city.")
    setLines({}); return
  end
  local market = PW:PriceData()
  local prices = market and market.prices
  if not p.data then
    local g, cur, nxt = PW.GatherBands(p.name, p.rank)
    if not g then
      setFit(profHead, p.name .. " " .. p.rank .. " / " .. p.max)
      setLines({ { left = p.gather and ("Pathway has no " .. p.name .. " route yet.") or ("Pathway has no " .. p.name .. " recipe data yet."),
        sub = p.gather and "Gathering: your skill rises as you gather. Herbalism, Mining, Skinning and Fishing have routes so far." or "Ask for it to be added." } })
      return
    end
    local list = {}
    if PW.profView == 1 then
      setFit(profHead, ("%s %d / %d   ·   where to gather"):format(p.name, p.rank, p.max))
      list[#list + 1] = { header = "Where to gather for your skill" }
      list[#list + 1] = { note = g.tip, tip = { p.name, "Source: " .. g.source .. "." } }
      if p.name ~= "Fishing" then list[#list + 1] = nextRankRow(p) end   -- Fishing's next rank is in its bands
      -- your band and the next: click one to see what grows there (user 2026-12-04)
      local ci = 1
      for i, b in ipairs(g.bands) do if b == cur then ci = i end end
      local pick = PW.gatherPick and PW.gatherPick.prof == p.name and PW.gatherPick.i or ci
      if pick ~= ci and pick ~= ci + 1 then pick = ci end
      for i = ci, math.min(ci + 1, #g.bands) do
        local b = g.bands[i]
        local clickable = b[4] ~= nil and (i ~= ci or nxt ~= nil)
        list[#list + 1] = { icon = b[4] and itemIcon(b[4][1]) or p.icon, left = ("%d-%d   %s"):format(b[1], b[2], b[3]),
          sub = (i == ci and (GREEN .. "you are here|r") or (GREY .. "next|r")) .. (clickable and (GREY .. "   ·   click to see what " .. (g.see or "grows") .. " there|r") or ""),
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
      setFit(profHead, ("%s %d / %d   ·   make profit"):format(p.name, p.rank, p.max))
      local sells = PW.GatherPrices(p.name, p.rank, market)
      list[#list + 1] = { header = "Best sellers you can gather now" }
      list[#list + 1] = { note = "Prices are the cheapest listing on your Auction House; selling a stack may take a while." }
      if #sells == 0 then list[#list + 1] = { left = GREY .. (prices and "Nothing priced yet for this profession." or "Scan the Auction House to see prices.") .. "|r" } end
      for _, e in ipairs(sells) do
        list[#list + 1] = { icon = itemIcon(e.id), left = nameOf(e.id), sub = ("%d-%d   %s"):format(e.band[1], e.band[2], e.band[3]), right = money(e.price) }
      end
    end
    setLines(list)
    return
  end
  if not prices then
    setFit(profHead, p.name .. " " .. p.rank .. " / " .. p.max)
    setLines({ { left = "No Auction House prices yet.", sub = "Scan the Auction House (or with Auctionator) so routes and profits can be priced." } })
    return
  end
  local list = {}
  if PW.profView == 1 then
    local target = p.max
    if p.rank >= p.max then target = math.min(300, p.rank + 25) end
    -- the route only changes with your skill, the prices or your bags: worked out once per change
    local bagKey = 0
    for i = 0, 4 do bagKey = bagKey + (call(C_Container and C_Container.GetContainerNumFreeSlots or GetContainerNumFreeSlots, i) or 0) * (i + 1) end
    local key = table.concat({ p.name, p.rank, target, tostring(market and market.at), bagKey }, "|")
    if not PW.routeCache or PW.routeCache.key ~= key then
      PW.routeCache = { key = key, route = PW.Route(p.name, p.rank, target, market) }
    end
    local route = PW.routeCache.route
    local anyAH = false
    for _, it in ipairs(route.shopping) do if it.qty > 0 and tostring(it.how):find("^AH") then anyAH = true end end
    setFit(profHead, ("%s %d / %d   ·   cheapest route to %d   ·   about %s to buy"):format(p.name, p.rank, p.max, target, money(route.total)))
    list[#list + 1] = { header = "Route" }
    list[#list + 1] = nextRankRow(p)
    for _, sg in ipairs(route.segments) do
      if sg.r then
        -- a pattern to buy first: its own line, with where and (once seen at a vendor) what it costs, and a waypoint
        -- to the vendor (user 2026-12-04)
        if not sg.known and sg.r.src == "V" then
          local pat = PW.World and PW.World.Pattern(p.name, sg.r.name)
          local price = pat and PW.VendorPrice(pat.id)
          local src = pat and pat.src
          local pinKey = pat and ("pattern:" .. pat.id)
          local btn
          if src and src.map then
            local onMap = PW.Pins.Has(pinKey)
            btn = { text = onMap and "On map" or "Add waypoint",
              onClick = function()
                if PW.Pins.Has(pinKey) then PW.Pins.Remove(pinKey)
                else PW.Pins.Mark({ key = pinKey, id = pat.id, src = src, d = { name = pat.name, icon = itemIcon(pat.id) } }) end
                PW:PaintProfessions()
              end,
              tip = { pat.name, (src.name or "Vendor") .. (src.title and (" <" .. src.title .. ">") or "") .. ", " .. (src.zone or "?"),
                onMap and "On your map (a green diamond). Click to take it off." or "Click to mark the vendor on your map." } }
          end
          list[#list + 1] = { icon = pat and itemIcon(pat.id) or sg.r.product and itemIcon(sg.r.product), picked = true,
            left = WARN .. "Buy the pattern:|r " .. sg.r.name,
            sub = src and ((src.name or "a vendor") .. ", " .. (src.zone or "?")) or (pat and "no vendor for you found in QuestieDB" or "vendor not found (needs QuestieDB)"),
            right = price and money(price) or (GREY .. "price: seen at the vendor|r"),
            button = btn,
            tip = { pat and pat.name or sg.r.name, price and ("Costs " .. money(price) .. " (seen at a vendor).")
              or "Pathway learns vendor prices when you open a vendor's window; QuestieDB has none." } }
        end
        local needsPattern = not sg.known and sg.r.src == "V"
        local learn = (sg.known or needsPattern) and "" or ("  " .. WARN .. "(learn from a trainer)|r")
        -- a step needing the pattern hangs under it: indented, with a line from the pattern (user 2026-12-04)
        list[#list + 1] = { icon = sg.r.product and itemIcon(sg.r.product), indent = needsPattern and 22 or nil, tree = needsPattern or nil,
          left = ("%d-%d   %s%s"):format(sg.from, sg.to, difficulty(sg.r, sg.from) .. sg.r.name .. "|r", learn),
          sub = needsPattern and (GREY .. "once you have the pattern above|r") or nil,
          right = "x" .. sg.crafts .. "   " .. money(sg.cost),
          tip = { sg.r.name, ("Skill %d to %d: about %d crafts, %s."):format(sg.from, sg.to, sg.crafts, money(sg.cost)),
            needsPattern and "Needs its pattern first (the line above)." or nil } }
      else
        list[#list + 1] = { left = ("%d-%d   " .. GREY .. "no priced recipe here|r"):format(sg.from, sg.to) }
      end
    end
    -- the shopping, step by step, each with its own button (user 2026-12-04); your bags count once, for the first steps
    list[#list + 1] = { header = "Shopping list" }
    -- the note first, always (user 2026-12-04)
    list[#list + 1] = { note = "Crafts are averages: buy a few extra. Prices cover the whole amount, deeper into the listings.",
      tip = { "Shopping list", "Crafts you don't keep are credited what a vendor pays for them." } }
    -- the whole route at once, inside its box (user 2026-12-04: the button sat above the boxes): every step not yet on
    -- the list, or all of them off again once they all are
    local steps = {}
    local allRow = { icon = p.icon, left = "Whole route", sub = GREY .. "every step below|r", right = money(route.total) }
    list[#list + 1] = allRow
    local used = {}
    for _, sg in ipairs(route.segments) do
      if sg.r then
        local items, total = PW.RouteShopping({ sg }, p.name, market, used)
        local ah = false
        for _, it in ipairs(items) do if it.qty > 0 and tostring(it.how):find("^AH") then ah = true end end
        local what = ("%d-%d %s"):format(sg.from, sg.to, sg.r.name)
        local added = ah and PW.RouteStepAdded(p.name, what)
        if ah then steps[#steps + 1] = { items = items, what = what, added = added } end
        list[#list + 1] = { icon = sg.r.product and itemIcon(sg.r.product), picked = true,
          left = ("%d-%d   %s"):format(sg.from, sg.to, sg.r.name), right = money(total),
          button = ah and { text = added and "Added to list" or "Add to list", on = added,
            onClick = function() PW.ToggleRouteStep(items, p.name, what) end,
            tip = added and { "On your shopping list", "Click to take this step's materials back off." }
              or { "Add to shopping list", "This step's Auction House materials, into the " .. p.name .. " folder." } } or nil }
        for _, it in ipairs(items) do
          local haveText = it.have and ("   " .. GREEN .. "you have " .. it.have .. "|r") or ""
          local nm = nameOf(it.id)
          list[#list + 1] = { icon = itemIcon(it.id), indent = 14, left = nm .. haveText,
            right = it.qty > 0 and ("x%d   %s"):format(math.ceil(it.qty), money(it.cost)) or (GREEN .. "covered|r"),
            tip = { nm, { "How", it.how == "AH" and "Auction House" or it.how }, { "Each", it.unit and money(it.unit) or "-" },
              it.have and ("Already in your bags or bank: " .. it.have) or nil } }
        end
      end
    end
    if anyAH and #steps > 0 then
      local all = true
      for _, st in ipairs(steps) do if not st.added then all = false end end
      allRow.button = { text = all and "Added to list" or "Add all", on = all,
        onClick = function()
          for _, st in ipairs(steps) do if st.added == all then PW.ToggleRouteStep(st.items, p.name, st.what, true) end end
          PW:Print(all and ("took the whole %s route off your shopping list."):format(p.name)
            or ("added the whole %s route to the %s folder of your shopping list; it opens beside the Auction House."):format(p.name, p.name))
        end,
        tip = all and { "On your shopping list", "Every step is on the list. Click to take them all back off." }
          or { "Add all to shopping list", "Every step below not on the list yet, its Auction House materials in the amounts still needed, "
            .. "into the " .. p.name .. " folder. The list opens beside the Auction House." } }
    end
  else
    setFit(profHead, ("%s %d / %d   ·   make profit"):format(p.name, p.rank, p.max))
    local cds = PW.CooldownCrafts(p.name, p.rank, market)
    if #cds > 0 then
      list[#list + 1] = { header = "Cooldown crafts (big value every few days)" }
      for _, e in ipairs(cds) do
        list[#list + 1] = { icon = itemIcon(e.cc.product), left = e.cc.name .. "   " .. GREY .. "every " .. e.cc.every .. "|r",
          sub = (e.ready and GREEN or WARN) .. e.status .. "|r",
          right = e.value and (money(e.value) .. " each") or "no price yet",
          tip = { e.cc.name, { "Sells for", money(e.sell) }, { "Materials", money(e.mats) }, "After the 5% Auction House cut." } }
      end
    end
    list[#list + 1] = { header = "Best crafts to sell now" }
    list[#list + 1] = { note = "Profit = cheapest Auction House listing, minus the 5% cut, minus materials at today's prices." }
    local mm = PW.MoneyMakers(p.name, p.rank, market)
    if #mm == 0 then list[#list + 1] = { left = GREY .. "Nothing you can make sells for more than its materials right now.|r" } end
    for _, m in ipairs(mm) do
      list[#list + 1] = { icon = itemIcon(m.r.product), left = m.r.name .. (m.known and "" or ("  " .. WARN .. (m.r.src == "V" and "(buy the pattern)" or "(learn from a trainer)") .. "|r")),
        sub = ("sells %s   ·   materials %s"):format(money(m.sell), money(m.cost)),
        right = GREEN .. "+|r" .. money(m.profit),
        tip = { m.r.name, { "Cheapest listing", money(m.sell) }, { "Materials", money(m.cost) }, { "Profit after the 5% cut", money(m.profit) },
          "The cheapest listing isn't a promise it sells: check how many are listed before crafting a stack." } }
    end
  end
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
PW:On("BAG_UPDATE_DELAYED", function() PW:PaintProfessions() end)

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
