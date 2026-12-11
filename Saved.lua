-- Saved for later (user 2026-12-09: a friend saw an upgrade on the Auction House, didn't buy it, and when he came back
-- it had sold and he had no idea what it was). A star on an upgrade keeps it here, per character, with what it was
-- when saved: the item, the slot and build it was for, how much better, where from and its price. Shown with how
-- things stand now: still an upgrade (by how much), on the AH now (at what), not on the AH right now (last seen at
-- what, when), or no longer an upgrade (you have better). After an AH scan, a chat line for a saved item that's back.
-- The player's own list, kept with their character: nothing here comes from anyone else's play.
local _, NS = ...
local PW = NS.PW

local S = {}
PW.Saved = S

local function list()
  local cd = PW:CharData()
  if type(cd.saved) ~= "table" then cd.saved = {} end
  return cd.saved
end

function S.Has(key) return key ~= nil and list()[key] ~= nil end

-- save an upgrade (u: an upgrade from the lists; slot: the slot it was for; set: the build's set), or forget it
function S.Toggle(u, slot, set)
  if not (u and u.key and u.d) then return end
  local l = list()
  if l[u.key] then l[u.key] = nil; PW:Changed() return false end
  local src = u.src
  l[u.key] = {
    key = u.key, name = u.d.name, q = u.d.q, slot = slot, group = u.d.group,
    pct = u.pct, set = set and set.title or nil,
    kind = src and src.kind or "ah",
    where = src and PW.World and PW.World.Short and PW.World.Short(src) or "Auction House",
    price = u.price, seen = (not src) and time() or nil,
    at = time(),
  }
  PW:Changed()
  return true
end
function S.Forget(key) if key and list()[key] then list()[key] = nil; PW:Changed() end end

-- newest first
function S.List()
  local out = {}
  for _, e in pairs(list()) do out[#out + 1] = e end
  table.sort(out, function(a, b) return (a.at or 0) > (b.at or 0) end)
  return out
end

-- the item as an upgrade now: in the build it was saved for if it's there, else its best in any build
function S.Current(key)
  local res = PW.result or PW.lastDone
  local best, bestRow, bestSet
  for _, st in ipairs(res and res.sets or {}) do
    for _, row in ipairs(st.rows or {}) do
      local function look(u)
        if u and u.key == key and (not best or (u.pct or 0) > (best.pct or 0)) then best, bestRow, bestSet = u, row, st end
      end
      for _, u in ipairs(row.ups or {}) do look(u) end
      for _, l in pairs(row.sourceLists or {}) do for _, u in ipairs(l) do look(u) end end
    end
  end
  return best, bestRow, bestSet
end

-- how a saved item stands now: { state = "upgrade" | "gone" | "worse", u, row, set, price, text }
--   upgrade: still an upgrade (u, and price if it's on the AH); gone: an AH item not listed right now; worse: no
--   longer an upgrade for you
function S.Status(e)
  local u, row, set = S.Current(e.key)
  local scan = PW:Scan()
  local onAH = scan and scan.gear and scan.gear[e.key]
  if u then return { state = "upgrade", u = u, row = row, set = set, price = onAH } end
  if e.kind == "ah" and not onAH then return { state = "gone" } end
  return { state = "worse", price = onAH }
end

-- the line that says so (for tooltips and the panel)
function S.StatusText(e, st)
  st = st or S.Status(e)
  local W = PW.W
  if st.state == "upgrade" then
    return W.pctText(st.u, st.u.now) .. " now" .. (st.price and ("  ·  on the AH at " .. W.money(st.price)) or "")
  elseif st.state == "gone" then
    local ago = e.seen and math.max(0, math.floor((time() - e.seen) / 86400)) or nil
    return "|cffff8040Not on the AH right now.|r" .. (e.price and (" Last seen at " .. W.money(e.price)) or "")
      .. (ago and (ago == 0 and ", today" or (", " .. ago .. (ago == 1 and " day" or " days") .. " ago")) or "") .. "."
  end
  return "|cff808080No longer an upgrade: you have better now.|r"
end

-- after an AH scan: each saved AH item's last-seen price, and a line for one that's back
function S.AfterScan(gear)
  if type(gear) ~= "table" then return end
  for _, e in pairs(list()) do
    if e.kind == "ah" then
      local p = gear[e.key]
      if p then
        if e.missing then
          PW:Print(("%s is back on the Auction House at %s (saved for later)."):format(e.name or "A saved item", PW.W.money(p)))
        end
        e.missing, e.price, e.seen = nil, p, time()
      else
        e.missing = true
      end
    end
  end
end

-- what a saved item's button acts on (user 2026-12-10: an AH, vendor or quest button by each saved item): the upgrade
-- while it still is one (its waypoint, or the AH list); an AH item that sold, so it's on your list when it's back; none
-- once you have better
function S.Target(e, st)
  if st.state == "upgrade" then return st.u end
  if st.state == "gone" then
    return { key = e.key, d = { name = e.name, q = e.q, link = PW.linkOf and PW.linkOf(e.key) or nil }, price = e.price }
  end
end

---------------------------------------------------------------------------
-- the star, the remove button and the list (shared by the panel and the expanded view)
---------------------------------------------------------------------------
-- a star on an item's icon: a bright gold edge, hollow until saved, then filled darker gold; hover lightens the edge. get() gives the upgrade, the
-- slot and the build's set; hovers: the frames whose hover shows it
function S.Star(parent, anchor, point, x, y, get, hovers)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(16, 16); b:SetPoint(point, anchor, point, x, y)
  if b.SetFrameLevel and anchor.GetFrameLevel then b:SetFrameLevel((anchor:GetFrameLevel() or 1) + 3) end
  -- a bright gold outline round it, hollow until saved, then filled darker gold (user 2026-12-09): two stars, the
  -- whole one in bright gold under a smaller one in the middle (the game has no outlined star)
  b.edge = b:CreateTexture(nil, "ARTWORK"); b.edge:SetAllPoints(); b.edge:SetTexture(PW.W.STAR)
  b.tex = b:CreateTexture(nil, "OVERLAY"); b.tex:SetSize(10, 10); b.tex:SetPoint("CENTER", 0, -0.5); b.tex:SetTexture(PW.W.STAR)
  for _, t in ipairs({ b.edge, b.tex }) do if t.SetDesaturated then t:SetDesaturated(true) end end
  b.edge:SetVertexColor(1, 0.88, 0.3)
  b:Hide()
  -- always there on an item (user 2026-12-09: a star shown only on hover wasn't seen, and vanished as you moved onto
  -- it): faint, brighter while you hover the item or the star, gold once saved
  function b.Refresh(hover)
    local u = get()
    local saved = u and S.Has(u.key)
    b:SetShown(u ~= nil and not b.off)   -- (off: the Saved view, where the remove button stands in for it)
    -- (kept above the icon: the game can raise an item button after it's made)
    if b.SetFrameLevel and anchor.GetFrameLevel then b:SetFrameLevel((anchor:GetFrameLevel() or 1) + 3) end
    -- full strength always (user 2026-12-09: faint until hovered was hard to see at a glance); hover lightens the edge
    b:SetAlpha(1)
    if hover then b.edge:SetVertexColor(1, 1, 0.65) else b.edge:SetVertexColor(1, 0.88, 0.3) end
    if saved then b.tex:SetVertexColor(0.78, 0.5, 0.05) else b.tex:SetVertexColor(0.08, 0.06, 0.03) end
    b.saved = saved and true or false
  end
  local function tipOn(self)
    local u = get()
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    local saved = u and S.Has(u.key)
    GameTooltip:SetText(saved and "Saved for later" or "Save for later")
    GameTooltip:AddLine(saved and "On your Saved tab. Click to take it off."
      or "Keep it on your Saved tab, with its price and where it's from, even if it sells on the Auction House.", .9, .9, .9, true)
    GameTooltip:Show()
  end
  b:SetScript("OnClick", function(self)
    local u, slot, set = get()
    if not u then return end
    S.Toggle(u, slot, set)
    b.Refresh(true)
    tipOn(self)
  end)
  b:SetScript("OnEnter", function(self) b.Refresh(true); tipOn(self) end)
  b:SetScript("OnLeave", function() b.Refresh(false); GameTooltip:Hide() end)
  for _, f in ipairs(hovers or {}) do
    if f.HookScript then
      f:HookScript("OnEnter", function() b.Refresh(true) end)
      f:HookScript("OnLeave", function() b.Refresh(false) end)
    end
  end
  return b
end

-- a "-" to take a saved item off the list (user 2026-12-10: no quick way to; as the Preview list's), key() gives it
function S.Minus(parent, key)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(14, 14)
  b:SetNormalTexture("Interface\\Buttons\\UI-MinusButton-Up")
  b:SetPushedTexture("Interface\\Buttons\\UI-MinusButton-Down")
  b:SetHighlightTexture("Interface\\Buttons\\UI-PlusButton-Hilight", "ADD")
  b:SetScript("OnClick", function()
    local k = key()
    if not k then return end
    S.Forget(k)
    GameTooltip:Hide()
    PW:PaintCharacterTab()
  end)
  b:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); GameTooltip:SetText("Remove from Saved"); GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  return b
end

-- the slot a saved upgrade tries on in, and whether it's on now
local function triedSlot(e, st)
  if not (st and st.state == "upgrade" and st.row) then return nil end
  local slot = st.row.slot or e.slot
  local p = slot and PW.preview[slot]
  return slot, (p and p.key == e.key) and true or false
end

-- a saved item's tooltip: the item, Pathway's block while it's still an upgrade, then how it stands now, when and for
-- what it was saved. As every item in the collapsed panel (user 2026-12-11): beside the panel, compared with what you
-- wear, on a solid background (PW.CT.itemEnter)
local function lineTip(self)
  local e, st = self.e, self.st
  if not e then return end
  local W = PW.W
  self.link = PW.linkOf and PW.linkOf(e.key) or nil
  self.label = e.name or "?"
  self.tierLines, self.extra, self.cmpLink, self.cmpWhere, self.wornLink = nil, nil, nil, nil, nil
  local row = st and st.state == "upgrade" and st.row
  if row then
    local res = PW.result or PW.lastDone
    local ok, info = pcall(PW.UpgradeInfo, st.u, res or { money = 0 }, st.set, row)
    if ok and info then self.tierLines = info.lines end
    PW.W.setCompare(self, row)
  end
  PW.CT.itemEnter(self)
  GameTooltip:AddLine(S.StatusText(e, st), 1, 1, 1, true)
  local ago = math.max(0, math.floor((time() - (e.at or time())) / 86400))
  GameTooltip:AddLine(("Saved %s for %s: %s, %s%s."):format(ago == 0 and "today" or (ago .. (ago == 1 and " day" or " days") .. " ago"),
    e.set or "this build", W.pctText({ pct = e.pct }, true), e.where or "?", e.price and e.price > 0 and (" at " .. W.money(e.price)) or ""),
    .7, .7, .7, true)
  local slot, on = triedSlot(e, st)
  GameTooltip:AddLine(slot and (on and "Trying this on. Click to take it off." or "Click to try it on.")
    or "It can't be tried on: it isn't an upgrade now.", .7, .7, .7, true)
  GameTooltip:Show()
  W.solidTip(GameTooltip)
end

local LINE_H = 32
-- the Saved tab's list: one line per item (icon, name, how it stands now); scrolls with the mouse wheel
function S.ListFrame(parent)
  local f = CreateFrame("ScrollFrame", nil, parent)
  f.child = CreateFrame("Frame", nil, f); f.child:SetSize(300, 10)
  if f.SetScrollChild then f:SetScrollChild(f.child) end
  f.lines, f.scroll, f.max = {}, 0, 0
  f.empty = f:CreateFontString(nil, "OVERLAY", "GameFontDisable")
  f.empty:SetPoint("TOPLEFT", 20, -30); f.empty:SetPoint("RIGHT", -20, 0)
  if f.empty.SetWordWrap then f.empty:SetWordWrap(true) end
  f.empty:SetText("Nothing saved yet. Hover an upgrade and click the star on its icon to keep it here, with its price and where it's from, even if it sells.")
  if f.EnableMouseWheel then f:EnableMouseWheel(true) end
  local function scrollTo(y)
    f.scroll = math.max(0, math.min(f.max, math.floor(y + 0.5)))
    if f.SetVerticalScroll then f:SetVerticalScroll(f.scroll) end
  end
  f:SetScript("OnMouseWheel", function(_, delta) scrollTo(f.scroll - delta * LINE_H * 2) end)
  local function line(i)
    local l = f.lines[i]
    if l then return l end
    l = CreateFrame("Button", nil, f.child)
    l:SetHeight(LINE_H)
    l.bg = l:CreateTexture(nil, "BACKGROUND"); l.bg:SetAllPoints(); l.bg:SetColorTexture(1, 1, 1, (i % 2 == 0) and 0.03 or 0.06)
    l.hl = l:CreateTexture(nil, "HIGHLIGHT"); l.hl:SetAllPoints(); l.hl:SetColorTexture(1, 1, 1, 0.08)
    -- trying it on: a green wash, as the panel's rows
    l.tried = l:CreateTexture(nil, "BORDER"); l.tried:SetAllPoints(); l.tried:SetColorTexture(0.2, 1, 0.2, 0.15); l.tried:Hide()
    -- "-" first, then the icon (as the Preview list)
    l.minus = S.Minus(l, function() return l.e and l.e.key end); l.minus:SetPoint("LEFT", 3, 0)
    l.icon = l:CreateTexture(nil, "ARTWORK"); l.icon:SetSize(LINE_H - 4, LINE_H - 4); l.icon:SetPoint("LEFT", 20, 0)
    l.num = l:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"); l.num:SetPoint("TOPRIGHT", -8, -4); l.num:SetJustifyH("RIGHT")
    -- its one button, as the panel's rows: Add to AH list, or a vendor, quest or drop waypoint
    l.act = PW.CT.actButton(l, 16); l.act:SetPoint("BOTTOMRIGHT", -6, 1)
    l.act:SetScript("OnClick", function() PW.CT.actDo(l.u); PW:PaintCharacterTab() end)
    l.act:SetScript("OnEnter", function(self) PW.CT.actTip(self, l.u) end)
    l.act:SetScript("OnLeave", function() GameTooltip:Hide() end)
    local left = LINE_H + 21
    l.name = l:CreateFontString(nil, "OVERLAY", "GameFontHighlight"); l.name:SetPoint("TOPLEFT", left, -3)
    l.name:SetPoint("RIGHT", l.num, "LEFT", -8, 0); l.name:SetJustifyH("LEFT")
    l.sub = l:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall"); l.sub:SetPoint("BOTTOMLEFT", left, 4)
    l.sub:SetPoint("RIGHT", l.act, "LEFT", -6, 0); l.sub:SetJustifyH("LEFT")
    if l.RegisterForClicks then l:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
    l:SetScript("OnClick", function(self, button)
      local e, st = self.e, self.st
      if not e then return end
      if button == "RightButton" then S.Forget(e.key); PW.CT.itemLeave(self); GameTooltip:Hide(); PW:PaintCharacterTab() return end
      -- tries it on; again takes it off (as the panel's rows)
      local slot, on = triedSlot(e, st)
      if not slot then return end
      PW:TryOn(slot, not on and st.u or nil)
      if GameTooltip:IsOwned(self) then lineTip(self) end
    end)
    l:SetScript("OnEnter", lineTip)
    l:SetScript("OnLeave", function(self) PW.CT.itemLeave(self) end)
    f.lines[i] = l
    return l
  end
  function f.Paint()
    local W = PW.W
    local items = S.List()
    local w = (f.GetWidth and f:GetWidth() or 0) > 0 and f:GetWidth() or 600
    f.child:SetWidth(w)
    f.empty:SetShown(#items == 0)
    for i, e in ipairs(items) do
      local l = line(i)
      local st = S.Status(e)
      l.e, l.st = e, st
      l.u = S.Target(e, st)
      PW.CT.actPaint(l.act, l.u)
      local _, on = triedSlot(e, st)
      l.tried:SetShown(on == true)
      local _, _, _, _, icon = PW.call(C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant, tonumber(tostring(e.key):match("^%d+")))
      l.icon:SetTexture(icon or 134400)
      if l.icon.SetDesaturated then l.icon:SetDesaturated(st.state == "worse") end
      l.name:SetText(W.qualityHex(e.q) .. (e.name or "?") .. "|r")
      l.sub:SetText((e.where or "") .. (e.set and ("  ·  for " .. e.set) or ""))
      l.num:SetText(st.state == "upgrade" and (W.pctText(st.u, st.u.now) .. (st.price and ("  " .. W.money(st.price)) or ""))
        or st.state == "gone" and ("|cffff8040Gone|r" .. (e.price and ("  |cff999999last " .. W.money(e.price) .. "|r") or ""))
        or "|cff808080You have better|r")
      l:ClearAllPoints(); l:SetPoint("TOPLEFT", f.child, "TOPLEFT", 0, -(i - 1) * (LINE_H + 2)); l:SetPoint("RIGHT", f.child, "RIGHT", 0, 0)
      l:Show()
    end
    for i = #items + 1, #f.lines do f.lines[i]:Hide(); f.lines[i].e = nil end
    local total = #items * (LINE_H + 2)
    f.child:SetHeight(math.max(total, 1))
    local room = (f.GetHeight and f:GetHeight() or 0) > 0 and f:GetHeight() or 200
    f.max = math.max(0, total - room)
    scrollTo(f.scroll)
  end
  return f
end
