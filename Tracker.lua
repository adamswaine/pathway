-- The waypoint tracker (user 2026-12-18: "if you have many waypoints added it's hard to keep track of them... a small
-- zero opacity menu, similar to how Questie does things... users should be able to enable the Blizzard waypoint system
-- for one of these"; and "when a quest is tracked ... clearly show the quest chains below it that you need to do
-- first"). A see-through list of your map pins (PW.Pins), by kind: each pin a line, a quest pin with the quests still to
-- do before it under it (PW.World.QuestChain), the next one's objectives under that. Click a line: the game's waypoint
-- and its arrow point there (one at a time, marked with an arrow here). Right-click a pin: take it off.
-- On by default; shown while you have pins. Turned off under Upgrades on the Pathway settings page, or /pw tracker.
local _, NS = ...
local PW = NS.PW
local call = PW.call

local T = {}
PW.Tracker = T
T.WIDTH = 310
local KIND_ORDER = { quest = 1, vendor = 2, drop = 3, trainer = 4 }
local KIND_NAME = { quest = "Quest", vendor = "Vendor", drop = "Drop", trainer = "Trainer" }

function T.On() return PathwayDB and PathwayDB.tracker ~= false end
function T.SetOn(v)
  if v then PathwayDB.tracker = nil else PathwayDB.tracker = false end
  T.Paint()
end

---------------------------------------------------------------------------
-- what it lists: one entry per pin, a quest's chain steps under it
---------------------------------------------------------------------------
-- a quest pin's quest id (pins from before 2026-12-18 have only the quest's name)
local function questOf(p)
  if p.qid then return p.qid end
  local QG = PW.FDB and PW.FDB.QUEST_GEAR or {}
  local list = p.id and PW.FDB and PW.FDB.QREWARD and PW.FDB.QREWARD[p.id]
  if list then for i = 3, #list do local q = QG[list[i]]; if q and q.n == p.quest then return list[i] end end end
  for id, q in pairs(QG) do if q.n == p.quest then return id end end
end
T.QuestOf = questOf
-- a dungeon's entrance (F.DUNGEONS: { name, kind, low, high, map, x, y }), by id or name
local function entrance(idOrName)
  local D = PW.FDB and PW.FDB.DUNGEONS or {}
  local d = D[idOrName]
  if not d then for _, v in pairs(D) do if v[1] == idOrName then d = v break end end end
  if d and d[5] then return d[1], d[5], d[6], d[7] end
  return d and d[1]
end
-- where an item drops (PW.World.ItemDrop: ForeverDB's dungeon loot, else QuestieDB's droppers, marked Classic)
local function dropOf(item)
  local d = item and PW.World and PW.World.ItemDrop and PW.World.ItemDrop(item)
  if not d then return nil end
  return d.text .. (d.classic and (" " .. PW.CLASSIC_ICON) or ""), d.map, d.x, d.y, d.to, d
end
-- where a step starts: the short words on its Start line, the place its diamond points to (map, x, y), what that place
-- is (the diamond's tooltip), and why there's none. (user 2026-12-18: "too many places for each quest": one short line
-- each; the rest only in the diamond's tooltip)
local function where(st)
  if st.fromItem then
    local d = PW.World and PW.World.ItemDrop and PW.World.ItemDrop(st.fromItem)
    local item = st.fromItemName or "an item"
    if d then return item .. ", from " .. (d.place or "?") .. (d.classic and (" " .. PW.CLASSIC_ICON) or ""), d.map, d.x, d.y, d.text, nil, d end
    return "from " .. item .. ", where it drops isn't known", nil, nil, nil, nil, true
  end
  if st.inst then
    local name, map, x, y = entrance(st.inst)
    return "inside " .. st.inst, map, x, y, (name or st.inst) .. " entrance"
  end
  if st.giver then
    return st.giver .. (st.zone and (", " .. st.zone) or "") .. (st.classic and (" " .. PW.CLASSIC_ICON) or ""), st.map, st.x, st.y,
      st.giver .. (st.zone and (", " .. st.zone) or "")
  end
  return "not known yet", nil, nil, nil, nil, true
end
-- where an NPC stands, by name, from the quests they give (F.QCHAIN's givers; for a step's hand-in)
local npcAt
local function npcPlace(name)
  if not name then return nil end
  if not npcAt then
    npcAt = {}
    for _, e in pairs(PW.FDB and PW.FDB.QCHAIN or {}) do
      if e.g and e.m and not npcAt[e.g] then npcAt[e.g] = { map = e.m, x = e.x, y = e.y, zone = e.z, classic = e.cp } end
      for _, a in ipairs(e.alt or {}) do   -- (the other side's giver of a quest both sides do)
        if a[2] and not npcAt[a[2]] then npcAt[a[2]] = { map = a[3], x = a[4], y = a[5], zone = a[6], classic = a[7] } end
      end
    end
  end
  return npcAt[name]
end
T.NpcPlace = npcPlace
local function objLine(o)
  local kind, id, name, count = o[1], o[2], o[3], o[4] or 1
  if kind == "item" and id and id > 0 then
    local have = call(C_Item and C_Item.GetItemCount or GetItemCount, id, true) or 0
    return ("%s  %d/%d"):format(name, math.min(have, count), count), have >= count
  end
  return count > 1 and (name .. "  x" .. count) or name, false
end
-- the lines to draw. Kinds: "pin" (a map pin: its item, a quest's progress "2/6" on the right), "step" (one quest of a
-- chain: done ticked, the next one lit, the rest grey, its level on the right), "detail" (under the open step: where it
-- starts, what it asks, who takes it), "more" (folded lines: done quests, the rest of a long chain).
-- (user 2026-12-18, after a quest-chain addon they liked: the whole chain with what's done, levels, the next step
-- clear, a step's details on a click; our own look, not theirs)
T.STEPS = 8        -- quests still to do listed before "and N more"
T.DONE_SHOWN = 2   -- done quests listed before they fold into "N done"
T.open = {}        -- [pin key] = the step open under it (nil: the next step; false: none)
T.unfold = {}      -- [pin key .. ":done" / ":rest"] = true: unfolded
local function pinLine(key, p)
  local whatFor = p.kind == "quest" and (p.quest and ("Reward from " .. p.quest) or "Quest reward")
    or p.kind == "vendor" and ("Sold by " .. (p.who or "a vendor"))
    or p.kind == "drop" and ((p.dungeon and (p.dungeon .. ": ") or "") .. (p.who or "a drop"))
    or p.kind == "trainer" and ("Trainer: " .. (p.who or "?")) or (p.who or "")
  local goWhat = ({ vendor = "vendor location", drop = p.dungeon and "dungeon entrance" or "drop location", trainer = "trainer location",
    quest = "quest giver location" })[p.kind] or "location"
  return { type = "pin", text = p.item or p.who or "Waypoint", sub = whatFor .. ((p.zone and not p.dungeon) and (", " .. p.zone) or ""),
    kind = p.kind, key = key, map = p.map, x = p.x, y = p.y, wpKey = key, pin = true, id = p.id, goWhat = goWhat,
    place = (p.who or "") .. (p.dungeon and (", " .. p.dungeon) or (p.zone and (", " .. p.zone)) or "") }
end
local function details(out, key, st)
  local text, map, x, y, place, _, drop = where(st)
  out[#out + 1] = { type = "detail", label = "Start", text = text, map = map, x = x, y = y, place = place, drop = drop,
    goWhat = "starting location", step = st, wpKey = key .. ":q" .. st.id }
  if not st.done then
    for n, o in ipairs(st.obj or {}) do
      local t, okd = objLine(o)
      local d = o[1] == "item" and PW.World.ItemDrop and PW.World.ItemDrop(o[2]) or nil
      out[#out + 1] = { type = "detail", text = t .. ((d and d.classic) and (" " .. PW.CLASSIC_ICON) or ""), grey = okd, obj = true,
        map = d and d.map, x = d and d.x, y = d and d.y, place = d and d.text, drop = d, goWhat = "objective location",
        wpKey = key .. ":q" .. st.id .. ":o" .. n }
    end
  end
  if st.ender then
    local at = npcPlace(st.ender)
    out[#out + 1] = { type = "detail", label = "Hand in", text = st.ender .. ((at and at.zone) and (", " .. at.zone) or ""),
      map = at and at.map, x = at and at.x, y = at and at.y, place = st.ender .. ((at and at.zone) and (", " .. at.zone) or ""),
      goWhat = "hand in location", wpKey = key .. ":q" .. st.id .. ":end" }
  end
end
function T.Lines()
  local out = {}
  local pins = PW.Pins and PW.Pins.List() or {}
  local keys = {}
  for key in pairs(pins) do keys[#keys + 1] = key end
  table.sort(keys, function(a, b)
    local pa, pb = pins[a], pins[b]
    local ka, kb = KIND_ORDER[pa.kind] or 9, KIND_ORDER[pb.kind] or 9
    if ka ~= kb then return ka < kb end
    return tostring(pa.item or pa.who or a) < tostring(pb.item or pb.who or b)
  end)
  for _, key in ipairs(keys) do
    local p = pins[key]
    local line = pinLine(key, p)
    out[#out + 1] = line
    local qid = p.kind == "quest" and questOf(p)
    local chain = qid and PW.World and PW.World.QuestChain and PW.World.QuestChain(qid, nil, nil, { all = true }) or {}
    if #chain > 1 then
      -- the whole chain: the pin says how far you are; its places are on the steps
      local done, nextStep = 0, nil
      for _, st in ipairs(chain) do
        if st.done then done = done + 1 elseif not nextStep and st.ready then nextStep = st end
      end
      line.right, line.sub, line.chain, line.map = done .. "/" .. #chain, nil, chain, nil   -- (its places: on the steps)
      -- folded (user 2026-12-18: a - / + beside each quest, as on the title): only its line
      local folded = PathwayDB.trackerFold and PathwayDB.trackerFold[key]
      line.folded = folded and true or false
      if not folded then
      local open = T.open[key]
      if open == nil then open = nextStep and nextStep.id end
      -- done quests: the last few, the rest folded
      local doneShown = T.unfold[key .. ":done"] and done or math.min(done, T.DONE_SHOWN)
      if done > doneShown then
        out[#out + 1] = { type = "more", text = ("%d earlier %s done"):format(done - doneShown, done - doneShown == 1 and "quest" or "quests"),
          fold = key .. ":done", check = true }
      end
      local doneSeen, todoSeen, todo = 0, 0, #chain - done
      for idx, st in ipairs(chain) do
        local show
        if st.done then doneSeen = doneSeen + 1; show = doneSeen > done - doneShown
        else todoSeen = todoSeen + 1; show = todoSeen <= T.STEPS or T.unfold[key .. ":rest"] end
        if show then
          -- numbered through the whole chain, done ones too (user 2026-12-18: "the step numbers were helpful: 1), 2)")
          out[#out + 1] = { type = "step", text = idx .. ") " .. st.label, num = idx, level = st.level, step = st, key = key, done = st.done,
            next = st == nextStep, grey = not st.done and not st.ready, open = open == st.id }
          if open == st.id then details(out, key, st) end
        end
      end
      if todo > T.STEPS and not T.unfold[key .. ":rest"] then
        out[#out + 1] = { type = "more", text = ("and %d more"):format(todo - T.STEPS), fold = key .. ":rest" }
      end
      end
    end
  end
  -- ForeverDB's credit, visible wherever its data shows (its terms), once under the chains
  for _, l in ipairs(out) do
    if l.chain and not l.folded then out[#out + 1] = { type = "credit", text = PW.W.FDB_CREDIT, small = true } break end
  end
  return out
end

---------------------------------------------------------------------------
-- the frame: no background (a faint one while the mouse is over it, to drag by), the game's quest-tracker fonts
---------------------------------------------------------------------------
local f, rows = nil, {}
local tracked   -- the line whose place the game's waypoint points to (its wpKey)
-- the frame anchored by its top-left corner where it is now (and saved)
T.START = { "TOPLEFT", 40, -260 }   -- where it first shows, from the screen's top-left (see below)
function T.Pin()
  if not f then return end
  local left, top = f:GetLeft(), f:GetTop()
  if not (left and top) then return end
  f:ClearAllPoints()
  f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
  PathwayDB.trackerPos = { left = left, top = top }
end
local MINUS, PLUS = "Interface\\Buttons\\UI-MinusButton-Up", "Interface\\Buttons\\UI-PlusButton-Up"
T.MINUS, T.PLUS = MINUS, PLUS
local function build()
  f = CreateFrame("Frame", "PathwayTracker", UIParent)
  f:SetSize(T.WIDTH, 40)
  f:SetFrameStrata("LOW")
  f:SetClampedToScreen(true)
  f:SetMovable(true); f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", function(self) self:StartMoving() end)
  -- kept by its top-left corner (user 2026-12-18: folding moved the title down; the game saves a dragged frame by the
  -- nearest point, often its centre, so a shorter list moved its top), saved as { left, top } from the screen's
  -- bottom-left
  f:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    T.Pin()
  end)
  local pos = PathwayDB.trackerPos
  if type(pos) == "table" and pos.left then f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", pos.left, pos.top)
  elseif type(pos) == "table" and pos[1] then f:SetPoint(pos[1], UIParent, pos[2] or pos[1], pos[3] or 0, pos[4] or 0); T.Pin()
  -- first time: the left of the screen, under the player and target frames (user 2026-12-18: on the right it sat over
  -- Questie's tracker)
  else f:SetPoint(T.START[1], UIParent, T.START[1], T.START[2], T.START[3]); T.Pin() end
  f.bg = f:CreateTexture(nil, "BACKGROUND"); f.bg:SetAllPoints(); f.bg:SetColorTexture(0, 0, 0, 0)
  f.head = CreateFrame("Button", nil, f)
  f.head:SetPoint("TOPLEFT", 0, 0); f.head:SetPoint("TOPRIGHT", 0, 0); f.head:SetHeight(18)
  -- - / + : open or folded (user 2026-12-18), the game's own buttons
  f.head.fold = f.head:CreateTexture(nil, "ARTWORK"); f.head.fold:SetSize(14, 14); f.head.fold:SetPoint("LEFT", 2, 0)
  f.head.text = f.head:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  f.head.text:SetPoint("LEFT", 20, 0); f.head.text:SetJustifyH("LEFT")
  f.head:RegisterForClicks("LeftButtonUp")
  f.head:RegisterForDrag("LeftButton")
  f.head:SetScript("OnDragStart", function() f:StartMoving() end)
  f.head:SetScript("OnDragStop", function() f:GetScript("OnDragStop")(f) end)
  f.head:SetScript("OnClick", function() T.Pin(); PathwayDB.trackerShut = not PathwayDB.trackerShut or nil; T.Paint() end)
  f.head:SetScript("OnEnter", function() f.bg:SetColorTexture(0, 0, 0, 0.35) end)   -- (no tooltip: user 2026-12-18)
  f.head:SetScript("OnLeave", function() if not f:IsMouseOver() then f.bg:SetColorTexture(0, 0, 0, 0) end end)
  f:SetScript("OnEnter", function() f.bg:SetColorTexture(0, 0, 0, 0.35) end)
  f:SetScript("OnLeave", function() f.bg:SetColorTexture(0, 0, 0, 0) end)
end

local CHECK = "Interface\\RaidFrame\\ReadyCheck-Ready"
local IN_LOG = "Interface\\GossipFrame\\ActiveQuestIcon"      -- the game's own marks: in your log
local TO_GET = "Interface\\GossipFrame\\AvailableQuestIcon"   -- ready to pick up
local function rowFrame(i)
  local r = rows[i]
  if r then return r end
  r = CreateFrame("Button", nil, f)
  r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  r.band = r:CreateTexture(nil, "BACKGROUND"); r.band:SetAllPoints(); r.band:SetColorTexture(1, 0.82, 0, 0.12)
  r.icon = r:CreateTexture(nil, "ARTWORK"); r.icon:SetSize(12, 12); r.icon:SetPoint("TOPLEFT", 2, -2)
  r.fold = r:CreateTexture(nil, "ARTWORK"); r.fold:SetSize(14, 14); r.fold:SetPoint("TOPLEFT", 0, -1)
  r.arrow = r:CreateTexture(nil, "OVERLAY"); r.arrow:SetSize(14, 14); r.arrow:SetPoint("RIGHT", r, "LEFT", -2, 0)
  r.arrow:SetTexture("Interface\\Minimap\\MiniMap-QuestArrow")
  -- the waypoint diamond: its own button, lit on its own (as the Upgrades panel's), the only tooltip here
  -- (user 2026-12-18: "the diamonds should be the only place where a tooltip shows")
  r.go = CreateFrame("Button", nil, r)
  r.go:SetSize(14, 14); r.go:SetPoint("TOPRIGHT", -2, 0)
  r.go.icon = r.go:CreateTexture(nil, "ARTWORK"); r.go.icon:SetAllPoints()
  r.go.hl = r.go:CreateTexture(nil, "HIGHLIGHT"); r.go.hl:SetAllPoints(); r.go.hl:SetTexture("Interface\\Buttons\\ButtonHilight-Square")
  r.go.hl:SetBlendMode("ADD")
  r.go:SetScript("OnClick", function(self) T.Go(self:GetParent().line) end)
  r.go:SetScript("OnEnter", function(self)
    local l = self:GetParent().line
    if not l then return end
    PW.TipOwner(self)
    GameTooltip:SetText("Add waypoint for " .. (l.goWhat or "this location"), 1, .82, 0)
    if l.place and l.place ~= "" then GameTooltip:AddLine(l.place, 1, 1, 1, true) end
    if l.drop and l.drop.classic then GameTooltip:AddLine(PW.CLASSIC_NOTE) end
    if l.type == "pin" then GameTooltip:AddLine("Right-click the name to remove", .6, .6, .6, true) end
    GameTooltip:Show()
  end)
  r.go:SetScript("OnLeave", function() GameTooltip:Hide() end)
  r.right = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  r.right:SetJustifyH("RIGHT")
  if r.right.SetWordWrap then r.right:SetWordWrap(false) end
  r.text = r:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  r.text:SetJustifyH("LEFT")
  -- one line each, cut with ... (user 2026-12-18 screenshot: a wrapped reward line ran over the line under it)
  if r.text.SetWordWrap then r.text:SetWordWrap(false) end
  r.sub = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  r.sub:SetPoint("TOPLEFT", r.text, "BOTTOMLEFT", 0, -1); r.sub:SetPoint("RIGHT", r, "RIGHT", -20, 0); r.sub:SetJustifyH("LEFT")
  if r.sub.SetWordWrap then r.sub:SetWordWrap(false) end
  r:SetScript("OnClick", function(self, button) T.Click(self.line, button) end)
  -- no tooltip on the lines (user 2026-12-18: "too many tooltips when the UI gives clear indication")
  r:SetScript("OnEnter", function() f.bg:SetColorTexture(0, 0, 0, 0.35) end)
  r:SetScript("OnLeave", function() if not f:IsMouseOver() then f.bg:SetColorTexture(0, 0, 0, 0) end end)
  rows[i] = r
  return r
end

local function setWaypoint(l)
  if not (l.map and l.x) then
    -- (user 2026-12-18: a click on a step without a place did nothing at all; say why)
    PW:Print("no map point for " .. ((l.step and l.step.label) or l.text or "that") .. ": " .. (l.none or "where it is isn't known yet") .. ".")
    return
  end
  if PW.Pins and PW.Pins.Waypoint({ map = l.map, x = l.x, y = l.y }) then
    tracked = l.wpKey
    PW:Print("the arrow on screen now points to " .. (l.to or l.text or "it") .. ".")
    if PW.Pins.Draw then PW.Pins.Draw() end
    T.Paint()
  else
    PW:Print("the game won't put a waypoint there (" .. (l.to or "that map") .. ").")
  end
end
-- a click: a pin's place (right: the pin off), a step opens or closes, a detail's place, folded lines unfold
function T.Click(l, button)
  if not l then return end
  if l.type == "pin" then
    if button == "RightButton" then if PW.Pins then PW.Pins.Remove(l.key) end return end
    if l.chain then
      -- a quest pin with a chain: folds or opens (user 2026-12-18); its steps' Start lines set the waypoint
      T.Pin()
      PathwayDB.trackerFold = PathwayDB.trackerFold or {}
      PathwayDB.trackerFold[l.key] = (not l.folded) or nil
      return T.Paint()
    end
    return
  elseif l.type == "step" then
    T.open[l.key] = (not l.open) and l.step.id or false
    T.Paint()
  elseif l.type == "more" then
    T.unfold[l.fold] = true
    T.Paint()
  end
end
-- a diamond: the game's waypoint there
function T.Go(l)
  if l and l.map and l.x then setWaypoint({ map = l.map, x = l.x, y = l.y, to = l.place, wpKey = l.wpKey, text = l.text }) end
end
function T.Tracked() return tracked end

local function levelColor(level)
  local fn = rawget(_G, "GetQuestDifficultyColor")
  local c = fn and level and call(fn, level)
  if type(c) == "table" and c.r then return c.r, c.g, c.b end
  return 0.75, 0.75, 0.75
end
function T.Paint()
  if not PathwayDB then return end
  local pins = PW.Pins and PW.Pins.List() or {}
  local n = 0
  for _ in pairs(pins) do n = n + 1 end
  local show = T.On() and n > 0 and PW.UpgradesOn and (PW.UpgradesOn() or (PW.ProfsOn and PW.ProfsOn()))
  if not show then if f then f:Hide() end return end
  if not f then build() end
  f.head.text:SetText(("Pathway waypoints (%d)"):format(n))
  f.head.fold:SetTexture(PathwayDB.trackerShut and PLUS or MINUS)
  local lines = PathwayDB.trackerShut and {} or T.Lines()
  T.shown = lines
  local y = -20
  for i, l in ipairs(lines) do
    local r = rowFrame(i)
    r.line = l
    local indent = (l.type == "pin") and 0 or (l.type == "detail" and 34 or 16)
    r:ClearAllPoints(); r:SetPoint("TOPLEFT", 2 + indent, y); r:SetPoint("RIGHT", f, "RIGHT", 0, 0)
    -- the mark on the left: a pin's diamond, a step's state
    local tex
    if l.type == "pin" then tex = (l.id and call(C_Item and C_Item.GetItemIconByID or GetItemIcon, l.id)) or "Interface\\Icons\\INV_Misc_QuestionMark"
    elseif l.type == "step" then tex = l.done and CHECK or (l.step.inLog and IN_LOG) or (l.next and TO_GET) or nil
    elseif l.type == "more" and l.check then tex = CHECK end
    local foldable = l.type == "pin" and l.chain ~= nil
    r.fold:SetShown(foldable)
    if foldable then r.fold:SetTexture(l.folded and PLUS or MINUS) end
    r.icon:ClearAllPoints(); r.icon:SetPoint("TOPLEFT", foldable and 18 or 2, -2)
    r.icon:SetShown(tex ~= nil)
    if tex then
      r.icon:SetTexture(tex)
      if r.icon.SetDesaturated then r.icon:SetDesaturated(false) end
      r.icon:SetVertexColor(1, 1, 1)
    end
    r.text:ClearAllPoints()
    r.text:SetPoint("TOPLEFT", (l.type == "detail") and 0 or (foldable and 34 or 18), 0)
    r.text:SetPoint("RIGHT", r, "RIGHT", (l.type == "detail") and -20 or -44, 0)
    r.text:SetFontObject((l.type == "pin") and "GameFontNormal" or "GameFontHighlightSmall")
    r.text:SetText((l.label and ("|cffffd100" .. l.label .. ":|r ") or "") .. (l.text or ""))
    if l.type == "pin" then r.text:SetTextColor(1, 0.82, 0)
    elseif l.type == "more" or l.type == "credit" then r.text:SetTextColor(0.6, 0.6, 0.6)
    elseif l.done then r.text:SetTextColor(0.45, 0.75, 0.45)
    elseif l.grey then r.text:SetTextColor(0.55, 0.55, 0.55)
    else r.text:SetTextColor(1, 1, 1) end
    -- on the right: a chain's progress, a quest's level (the game's difficulty colours), a place to click
    local right = l.right or (l.type == "step" and l.level and ("[" .. l.level .. "]")) or nil
    r.right:SetText(right or "")
    r.right:SetShown(right ~= nil)
    if l.type == "step" and l.level then
      if l.done then r.right:SetTextColor(0.5, 0.5, 0.5) else r.right:SetTextColor(levelColor(l.level)) end
    else r.right:SetTextColor(1, 0.82, 0) end
    local go = (l.type == "detail" or l.type == "pin") and l.map ~= nil
    r.go:SetShown(go)
    if go then PW.W.tintIcon(r.go.icon, PW.W.DIAMOND, l.type == "pin" and l.kind or "quest") end
    r.right:ClearAllPoints(); r.right:SetPoint("TOPRIGHT", go and -20 or -2, -1)
    r.band:SetShown(l.next == true)
    r.sub:SetText(l.sub or "")
    r.sub:SetShown(l.sub ~= nil and l.sub ~= "")
    r.sub:SetTextColor(0.7, 0.7, 0.7)
    r.arrow:SetShown((tracked ~= nil and l.wpKey == tracked) or (l.type == "pin" and PW.Pins.WaypointPin and PW.Pins.WaypointPin() == l.key) or false)
    local h = (l.sub and l.sub ~= "") and 27 or (l.type == "pin" and 17 or 15)
    r:SetHeight(h)
    r:Show()
    y = y - h - 1
    if lines[i + 1] and lines[i + 1].type == "pin" then y = y - 7 end   -- room before the next pin
  end
  for i = #lines + 1, #rows do rows[i]:Hide() end
  f:SetHeight(-y + 4)
  f:Show()
end

-- the game's waypoint cleared or moved elsewhere: no line marked as followed
PW:On("USER_WAYPOINT_UPDATED", function()
  local api = rawget(_G, "C_Map")
  local okH, has = pcall(api and api.HasUserWaypoint or function() return false end)
  if not (okH and has) then tracked = nil end
  if f and f:IsShown() then T.Paint() end
end)
-- painted again when pins, quests or bags change (a quest done moves the chain on; an item picked up ticks its line)
local queued = false
local function soon()
  if queued then return end
  queued = true
  local function run() queued = false; local ok, err = pcall(T.Paint); if not ok and rawget(_G, "STUB") then error(err, 0) end end
  if C_Timer and C_Timer.After then C_Timer.After(0.3, run) else run() end
end
T.Soon = soon
PW:OnChange(soon)
for _, ev in ipairs({ "PLAYER_ENTERING_WORLD", "QUEST_TURNED_IN", "QUEST_ACCEPTED", "QUEST_REMOVED", "BAG_UPDATE_DELAYED" }) do
  PW:On(ev, soon)
end
