-- Pathway. Copyright (C) 2026 the Pathway authors. Free software under the GNU GPL, version 3 or (at your option)
-- any later version; no warranty. See LICENSE.
-- Pathway: gear upgrades, bag hints, profession routes and money cooldowns, worked out in game
-- (spec/PW-capability-map.md). Core: saved data, small helpers, slash commands. Every game call is guarded.
local _, NS = ...
local PW = {}
NS.PW = PW
_G.Pathway = PW

-- data from Classic (QuestieDB, or ForeverDB's Classic fallback) rather than seen in WoW Forever: a small "i" beside it,
-- and this line in its tooltip (user 2026-12-06: NPCs rarely move, so a place from Classic beats none, said briefly)
-- where a tooltip opens (user 2026-12-18: the stat priorities' tooltip opened at the far right of the settings, as its
-- hover area spans the row): beside a small owner (a button, an icon), at the mouse over a wide one (a row, a line).
-- Every Pathway tooltip sets its owner through this (tests/run_tests.py checks no file anchors "ANCHOR_RIGHT" itself).
PW.TIP_WIDE = 180
-- edge (optional): a list's frame; the tooltip then sits beside that frame's edge, level with the row, and stays put
-- (user 2026-12-18: the shopping list's tooltips followed the mouse); on the left when there's no room on the right
function PW.TipOwner(owner, edge)
  if edge and edge.GetRight and edge:GetRight() and owner and owner.GetRight and owner:GetRight() then
    GameTooltip:SetOwner(owner, "ANCHOR_NONE")
    GameTooltip:ClearAllPoints()
    local sw = UIParent and UIParent.GetWidth and UIParent:GetWidth() or 0
    if sw > 0 and edge:GetRight() + 320 > sw and edge.GetLeft and edge:GetLeft() then
      GameTooltip:SetPoint("TOPRIGHT", owner, "TOPLEFT", edge:GetLeft() - (owner:GetLeft() or edge:GetLeft()) - 8, 0)
    else
      GameTooltip:SetPoint("TOPLEFT", owner, "TOPRIGHT", edge:GetRight() - owner:GetRight() + 8, 0)
    end
    return
  end
  local w = owner and owner.GetWidth and owner:GetWidth() or 0
  GameTooltip:SetOwner(owner, (w > PW.TIP_WIDE) and "ANCHOR_CURSOR" or "ANCHOR_RIGHT")
end
-- the game's "Equipped" comparison beside a tooltip placed by TipOwner(owner, edge): on the far side of it, away from
-- the list (user 2026-12-18 screenshot: the comparison sat over the shopping list). Call after Show and while hovered
-- (the game places it a moment later).
function PW.CompareAway(tt, edge)
  if not (tt and edge and tt.GetLeft and tt:GetLeft() and edge.GetRight and edge:GetRight()) then return end
  local right = tt:GetLeft() >= edge:GetRight() - 1
  local prev = tt
  for _, n in ipairs({ "ShoppingTooltip1", "ShoppingTooltip2" }) do
    local c = rawget(_G, n)
    if c and c.IsShown and c:IsShown() then
      c:ClearAllPoints()
      if right then c:SetPoint("TOPLEFT", prev, "TOPRIGHT", 0, -10) else c:SetPoint("TOPRIGHT", prev, "TOPLEFT", 0, -10) end
      prev = c
    end
  end
end
PW.CLASSIC_ICON = "|TInterface\\COMMON\\help-i:14:14|t"
PW.CLASSIC_NOTE = "|cff9d9d9d" .. PW.CLASSIC_ICON .. " Classic data, may differ in Forever|r"

function PW:Print(msg) DEFAULT_CHAT_FRAME:AddMessage("|cff6fbf73Pathway:|r " .. tostring(msg)) end

function PW.call(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, a, b, c, d, e, f, g, h, i, j, k, l, m = pcall(fn, ...)
  if ok then return a, b, c, d, e, f, g, h, i, j, k, l, m end
end

-- money as "1g 23s 45c" (plain text, so it also works in tests and tooltips)
function PW.coins(c)
  c = math.floor((c or 0) + 0.5)
  local g, s, cp = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
  if g > 0 then return ("%dg %02ds"):format(g, s) end
  if s > 0 then return ("%ds %02dc"):format(s, cp) end
  return cp .. "c"
end

function PW.ago(t)
  if not t then return "never" end
  local d = time() - t
  if d < 90 then return "just now" end
  if d < 5400 then return math.floor(d / 60 + 0.5) .. " min ago" end
  if d < 129600 then return math.floor(d / 3600 + 0.5) .. " h ago" end
  return math.floor(d / 86400 + 0.5) .. " days ago"
end

-- which Auction House the prices belong to: your realm and faction
function PW.houseKey()
  local realm = PW.call(GetRealmName) or "?"
  local faction = PW.call(UnitFactionGroup, "player") or "?"
  return realm .. "-" .. faction
end

-- the latest scan for this character's Auction House, or nil
function PW:Scan()
  local db = PathwayDB
  return db and db.scans and db.scans[PW.houseKey()]
end

-- listeners: modules ask to hear about events through one frame
local frame = CreateFrame("Frame")
local handlers = {}
function PW:On(event, fn)
  handlers[event] = handlers[event] or {}
  table.insert(handlers[event], fn)
  pcall(frame.RegisterEvent, frame, event)
end
frame:SetScript("OnEvent", function(_, event, ...)
  for _, fn in ipairs(handlers[event] or {}) do
    local ok, err = pcall(fn, ...)
    if not ok then PW:Print("error (" .. event .. "): " .. tostring(err)) end
  end
end)

PW:On("ADDON_LOADED", function(name)
  if name ~= "Pathway" then return end
  PathwayDB = PathwayDB or {}
  PathwayDB.scans = PathwayDB.scans or {}
  -- 0.27.2: vendor prices were recorded when you opened a vendor; dropped (built for any player, user 2026-12-05)
  PathwayDB.vendorPrices = nil
  -- reports made for Claude on the PC (/pw slotframes, /pw room, the last scan's recording, ...) go after a week: no
  -- player needs them, and they made the saved file bigger for good (2026-12-09)
  local now = time and time() or 0
  for _, k in ipairs(PW.REPORT_KEYS) do
    local r = PathwayDB[k]
    if type(r) == "table" and now - (tonumber(r.at) or 0) > PW.REPORT_DAYS * 86400 then PathwayDB[k] = nil end
  end
end)
PW.REPORT_KEYS = { "slotFrames", "roomReport", "profLayers", "profFont", "probe", "frameReport", "tabReport", "browseProbe",
  "tabError", "scanRec" }
PW.REPORT_DAYS = 7

-- a time budget for background jobs: call the returned function often; it pauses the job until the next frame
-- once this frame has used BUDGET_MS, so the game never stutters however much work there is
local BUDGET_MS = 5
function PW.Budget()
  local clock = debugprofilestop or function() return GetTime() * 1000 end
  local start, n = clock(), 0
  return function()
    -- the clock is read on every call (cheap): with a check only every 25 items, 25 slow ones (vendor and quest
    -- sources read QuestieDB) ran far past the budget and the game stuttered (2026-12-04)
    n = n + 1
    if clock() - start > BUDGET_MS then
      coroutine.yield()
      start = clock()
    end
  end
end

-- a coroutine stepped a little each frame, so long jobs (reading 400,000 auctions, scoring thousands of items)
-- never freeze the game. onFail runs if the job hits an error, so its owner can reset (it would otherwise stay
-- "working" until a /reload)
function PW.Background(fn, onDone, onFail)
  local co = coroutine.create(fn)
  local runner = CreateFrame("Frame")
  runner:SetScript("OnUpdate", function(self)
    PW.frames = (PW.frames or 0) + 1
    local ok, err = coroutine.resume(co)
    if not ok then
      self:SetScript("OnUpdate", nil)
      PW:Print("error: " .. tostring(err))
      if onFail then pcall(onFail, err) end
    elseif coroutine.status(co) == "dead" then
      self:SetScript("OnUpdate", nil)
      if onDone then onDone() end
    end
  end)
  return runner
end

-- the two halves (user 2026-12-18: one player may want only upgrades, another only professions, some both). For every
-- character; one always stays on; the AH scan runs while either is on. PW:OnHalves(fn) is told of a change.
function PW.UpgradesOn() return not (PathwayDB and PathwayDB.upgradesOff) end
function PW.ProfsOn() return not (PathwayDB and PathwayDB.profsOff) end
local halvesFns = {}
function PW:OnHalves(fn) halvesFns[#halvesFns + 1] = fn end
-- key "upgrades" or "profs"; false if it would turn both off
function PW.SetHalf(key, on)
  PathwayDB = PathwayDB or {}
  local up, pr = PW.UpgradesOn(), PW.ProfsOn()
  if key == "upgrades" then up = on else pr = on end
  if not (up or pr) then return false end
  PathwayDB.upgradesOff = (not up) or nil
  PathwayDB.profsOff = (not pr) or nil
  for _, fn in ipairs(halvesFns) do pcall(fn) end
  return true
end

SLASH_PATHWAY1 = "/pw"
SLASH_PATHWAY2 = "/pathway"
SlashCmdList.PATHWAY = function(msg)
  msg = (msg or ""):lower():match("^%s*(.-)%s*$")
  if msg == "scan" then
    PW:StartScan()
  elseif msg == "tips why" then
    -- why the last item tooltip did or didn't get Pathway's lines
    PW:Print(("item tooltips: %s, hook %s, called %d times; last: %s"):format(PathwayDB.itemTips == false and "off" or "on",
      tostring(PW.tipHook or "not set"), PW.tipCalls or 0, tostring(PW.lastTipWhy or "nothing hovered yet")))
  elseif msg == "tips" then
    -- Pathway's lines on every item's tooltip (user 2026-12-13), on by default
    PathwayDB.itemTips = PathwayDB.itemTips == false
    PW:Print("Pathway on item tooltips: " .. (PathwayDB.itemTips and "on" or "off") .. ". /pw tips again to switch.")
  elseif msg == "tracker" then
    -- the waypoint tracker (2026-12-18), on by default; shows while you have map pins
    PW.Tracker.SetOn(not PW.Tracker.On())
    PW:Print("waypoint tracker: " .. (PW.Tracker.On() and "on (it shows while you have map pins)" or "off") .. ". /pw tracker again to switch.")
  elseif msg == "talents" then
    local _, class = PW.call(UnitClass, "player")
    for _, t in ipairs(PW.Talents()) do PW:Print(("talents: %s %d points%s"):format(t.name, t.points, t.spec and " (specialisation)" or "")) end
    local b, why = PW:SuggestBuild(class)
    -- (Careful Aim only for hunters: the one talent Pathway's scoring checks, and only in hunter builds)
    PW:Print("suggested build: " .. (b and b.name or "none") .. " (" .. tostring(why) .. ")"
      .. (class == "HUNTER" and ("; Careful Aim: " .. (PW.HasTalent("Careful Aim") and "yes" or "no")) or ""))
    PathwayDB.talentReport = { at = time(), lines = PW.TalentReport() }
    PW:Print("talent details saved (dual spec and settings checks too); /reload so Claude can read them.")
  elseif msg == "focustest" or msg == "focustest top" or msg == "focustest off" then
    -- the talent banner's test (user 2026-12-18): pretend points in another tree
    PW.FocusTest(msg:match("focustest (%a+)") or "on")
  elseif msg == "builds" or msg == "settings" or msg == "window" or msg == "list" or msg == "options" then
    PW:Toggle(1)   -- (Pathway's settings window; first setup until this character is set up)
  elseif msg == "setup" then
    PW:Setup()
  elseif msg == "debug" then
    -- the Advanced tab (reports, the Debug menu) in Pathway's settings window: tools for us, not players (user 2026-12-18)
    local on = PathwayDB.debug ~= true
    if PW.Options and PW.Options.SetDebug then PW.Options.SetDebug(on) else PathwayDB.debug = on or nil end
    PW:Print("debug tools " .. (on and "on: an Advanced tab in Pathway's settings (/pw settings)." or "off.") .. " /pw debug again to switch.")
  elseif msg == "refresh" then
    PW:Print("looking for upgrades again (vendor and quest items may take about 20 seconds to load).")
    PW.RetryItems()
    PW:Recompute(true)
  elseif msg == "browse" then
    PW.BrowseProbe()   -- the search-style scan, timed and compared with the full scan (Scan.lua)
  elseif msg == "ahlog" then
    -- what the Auction House did on your last purchases (shopping list: which way a purchase came in)
    local log = PathwayDB.ahLog or {}
    if #log == 0 then PW:Print("nothing logged at the Auction House yet.") end
    for k = math.max(1, #log - 14), #log do PW:Print(log[k]) end
  elseif msg == "mem" then
    -- Pathway's memory after a full clean-up (a short pause), and how many items it keeps details for
    collectgarbage("collect")
    PW.call((C_AddOns and C_AddOns.UpdateAddOnMemoryUsage) or UpdateAddOnMemoryUsage)
    local kb = PW.call((C_AddOns and C_AddOns.GetAddOnMemoryUsage) or GetAddOnMemoryUsage, "Pathway") or 0
    local n = 0
    for _ in pairs(PathwayDB.itemCache and PathwayDB.itemCache.items or {}) do n = n + 1 end
    local tab = (PW.tabFrames or 0) > 0 and {
      frames = PW.tabFrames, avgMs = (PW.tabMs or 0) / PW.tabFrames, worstMs = PW.tabWorstMs or 0,
      statRuns = PW.tabStatsRuns or 0, statAvgMs = (PW.tabStatsRuns or 0) > 0 and (PW.tabStatsMs / PW.tabStatsRuns) or 0 } or nil
    local edge = (PW.edgeRuns or 0) > 0 and { runs = PW.edgeRuns, avgMs = PW.edgeMs / PW.edgeRuns, worstMs = PW.edgeWorstMs or 0,
      frames = PW.edgeFrames or 0 } or nil
    PathwayDB.memReport = { at = time(), kb = math.floor(kb), items = n, tab = tab, edge = edge }
    PW:Print(("memory: %.1f MB, details of %d items. /reload to save this."):format(kb / 1024, n))
    if tab then
      PW:Print(("Upgrades tab while open: %d frames, %.3f ms a frame on average (worst %.2f ms); stat display %d times, %.2f ms each"):format(
        tab.frames, tab.avgMs, tab.worstMs, tab.statRuns, tab.statAvgMs))
    end
    if edge then
      PW:Print(("Character window tab placement: %d searches of %d frames, %.1f ms each (worst %.1f ms)"):format(
        edge.runs, edge.frames, edge.avgMs, edge.worstMs))
    end
  elseif msg == "bench" then
    -- reads the same items several ways (a short pause in game is expected)
    local b = PW.Bench(200)
    PW:Print(("bench: %d items, each way 3 times (ms; kB of garbage):"):format(b.n))
    for _, w in ipairs(b.ways) do
      PW:Print(("  %s: %s ms; %s kB"):format(w.name, table.concat(w.ms, " / "), table.concat(w.kb, " / ")))
    end
    PW:Print(("  same text both tooltip ways: %d, different: %d. Pathway uses %d kB. /reload to save this."):format(
      b.same, b.differ, b.memKB or 0))
  elseif msg == "world" then
    -- vendor and quest upgrades: what QuestieDB gave and how many got through each step (last time worked out)
    local w = PW.result and PW.result.world or (PathwayDB.lastRecompute or {}).world
    local I = rawget(_G, "ItemDB")
    PW:Print(("QuestieDB: %s (ItemDB %s, NpcDB %s, QuestDB %s)"):format(PW.World.Available() and "found" or "not found",
      type(I), type(rawget(_G, "NpcDB")), type(rawget(_G, "QuestDB"))))
    if I and type(I.Get) == "function" then
      local ok, v = pcall(I.Get, 2589, "name")
      PW:Print("ItemDB test (2589 Linen Cloth): " .. tostring(ok) .. " " .. tostring(v))
    end
    if w then
      PW:Print(("vendor/quest gear: %d known, %d near your level, %d you can wear, %d with a vendor or quest you can use, %d not loaded yet, %d never loaded, %d fit your build, %d offered"):format(
        w.index or 0, w.level or 0, w.usable or 0, w.source or 0, w.notLoaded or 0, w.gaveUp or 0, w.wearable or 0, w.offered or 0))
      PW:Print("race mask " .. tostring(w.race) .. ", faction " .. tostring(w.faction)
        .. ((w.gaveUp or 0) > 0 and (", of the never loaded the server said " .. (w.unknown or 0) .. " don't exist, "
          .. (w.silent or 0) .. " got no answer" .. (w.silentIds and (" (e.g. " .. table.concat(w.silentIds, ", ") .. ")") or "")) or ""))
      PW:Print(("upgrade searches this session: %d"):format(PW.recomputes or 0))
      -- how long the last searches took, part by part (2026-12-04: measuring the lag of a search)
      for i, p in ipairs(PathwayDB.perfLog or {}) do
        local parts = {}
        for _, ph in ipairs(p.phases or {}) do
          parts[#parts + 1] = ("%s %dms/%dfr/%dkB"):format(ph.name, ph.ms, ph.frames, ph.kb)
        end
        PW:Print(("search %d (%s): %s; %d AH + %d vendor/quest items still loading, %d items read"):format(i,
          p.first and "first this session" or "again", table.concat(parts, ", "), p.ahWaiting or 0, p.worldWaiting or 0, p.reads or 0))
      end
      local ld = PW.itemLoader
      if ld and ld.asked > 0 then
        PW:Print(("item loading: %d asked, %d loaded, %d not loadable, %s"):format(ld.asked, ld.loaded,
          (function() local n = 0 for _ in pairs(ld.failed) do n = n + 1 end return n end)(),
          ld.running and ("still going (round " .. (ld.rounds + 1) .. ")") or ("done after " .. ld.rounds .. " rounds")))
      end
      local best = PW.result and PW.result.worldBest
      if best and #best > 0 then
        PW:Print("best vendor/quest upgrade per slot:")
        for _, b in ipairs(best) do
          PW:Print(("  %s, %s: %s +%s (%s)%s"):format(b.set or "?", PW.SLOT_NAMES[b.group] or b.group, b.name, tostring(b.gain), b.where,
            (b.req or 0) > (PW.result.level or 0) and (" lvl " .. b.req) or ""))
        end
      elseif best then
        PW:Print("no vendor or quest item beats what you wear.")
      end
    else
      PW:Print("not worked out yet: open the Upgrades tab first.")
    end
  elseif msg == "shop" or msg == "shopping" then
    if PW:AtAH() then PW.Shop.Toggle() else PW:Print(("your shopping list has %d item%s; it opens beside the Auction House."):format(#PW.Shop.List(), #PW.Shop.List() == 1 and "" or "s")) end
  elseif msg == "frames" then
    PW:DescribeFrames()
  elseif msg == "prof" or msg == "professions" then
    PW:ShowProfessions()
  elseif msg == "banner" then
    -- how the last section banner was drawn (for fixing its look)
    local r = PW.W.bannerReport or {}
    PathwayDB.bannerReport = r
    PW:Print(("banner: art %s, file %s, coords %s %s %s %s, end %s, height %s, box %s. /reload to save it for Claude."):format(
      tostring(r.art), tostring(r.file), tostring(r.L), tostring(r.R), tostring(r.T), tostring(r.B), tostring(r.cap),
      tostring(r.height), tostring(r.room)))
  elseif msg == "profart" then
    -- what the professions page copied from the game's own profession page (for fixing its look)
    if PW.EnsureProfessionsTab then PW.EnsureProfessionsTab() end
    pcall(PW.ThemeProfessions)
    PathwayDB.profArt = PW.profArt or { none = "open a profession window first" }
    local a = PW.profArt or {}
    PW:Print(("profession art: list %s, page %s, border %s. /reload to save it for Claude."):format(
      a.list and (a.list.atlas or tostring(a.list.file)) or "none", a.form and (a.form.atlas or tostring(a.form.file)) or "none",
      tostring(a.layout or "none")))
  elseif msg == "scanrec" then
    -- the next scan records the whole details step (no early end), for tools/scan_replay.py (2026-12-06)
    PathwayDB.scanFull = not PathwayDB.scanFull or nil
    PW:Print(PathwayDB.scanFull and "The next scan runs the full 2 minutes of loading details and records them. /pw scanrec again to cancel."
      or "Full recording cancelled: the next scan ends as usual.")
  elseif msg == "layers" then
    -- what draws over the professions page (ProfessionsTab.lua), for Claude on the PC
    PW:Print("layers: looking...")
    local ok, r, why = pcall(PW.ProfLayersReport)
    if not ok then PW:Print("layers: error: " .. tostring(r)); PathwayDB.profLayers = { error = tostring(r), at = time() }
    elseif not r then PW:Print("layers: " .. why) else
      PathwayDB.profLayers = r
      PW:Print(("layers: page %s %d (alpha %s); %d frames over it, %d of %d frames unreadable. Saved: /reload to save for Claude."):format(
        r.page.strata, r.page.level, tostring(r.page.alpha), #r.over, r.skipped or 0, r.frames or 0))
    end
  elseif msg == "room" then
    -- the expanded view's check for windows in its way (UpgradeTable.lua), for Claude on the PC
    local r = PW.UpgradeTable and PW.UpgradeTable.RoomReport and PW.UpgradeTable.RoomReport()
    if type(r) ~= "table" then PW:Print("room: " .. tostring(r or "no expanded view in this version")) else
      PathwayDB.roomReport = r
      PW:Print(("room: %d windows showing, in the way: %s. Saved: /reload to save for Claude."):format(#r.shown, tostring(r.blocker or "none")))
    end
  elseif msg == "slotframes" then
    -- what's drawn on the Head slot, anywhere in the UI, and what fades with it (CharacterTab.lua), for Claude on the PC
    local ok, r = pcall(PW.SlotFramesReport)
    if not ok or type(r) ~= "table" then
      PW:Print("slotframes: " .. tostring(r) .. " (saved: /reload to save for Claude)")
      PathwayDB.slotFrames = { at = time(), error = tostring(r) }
    else
      PathwayDB.slotFrames = r
      PW:Print(("slotframes: %d things on the Head slot, %d of them fade in the expanded view. Saved: /reload to save for Claude."):format(#r.on, r.fading))
    end
  elseif msg == "proffont" then
    -- the fonts, colours and letter spacing of the game's recipe page and Pathway's page (ProfessionsTab.lua)
    local r, why = PW.ProfFontReport()
    if not r then PW:Print("proffont: " .. why) else
      PathwayDB.profFont = PathwayDB.profFont or {}
      local key = (r.pathway[1] or ""):find("isn't open", 1, true) and "game" or "pathway"
      PathwayDB.profFont[key] = r
      PW:Print(("proffont: %d looks on the recipe list, %d on its details, %d on Pathway's page saved (%s). /reload to save for Claude."):format(
        #r.gameRecipeList, #r.gameSchematic, #r.pathway, key))
    end
  elseif msg == "cutoff" or msg == "cutoff clear" then
    -- text still cut with "..." while you played (user 2026-12-07: find the rest from real cases): saved by Widgets.setFit
    if msg == "cutoff clear" then PathwayDB.cutoffs = nil; PW:Print("cutoff: cleared.") return end
    local list = {}
    for t, e in pairs(PathwayDB.cutoffs or {}) do list[#list + 1] = { t = t, n = e.n } end
    table.sort(list, function(a, b) return a.n > b.n end)
    if #list == 0 then PW:Print("cutoff: no text has been cut off yet.") return end
    PW:Print(("cutoff: %d piece%s of text cut off (saved; /reload to save for Claude). The first few:"):format(#list, #list == 1 and "" or "s"))
    for i = 1, math.min(5, #list) do PW:Print("  " .. list[i].t) end
  elseif msg == "help" then
    PW:Print("/pw: upgrades on your Character window. /pw settings: Pathway's settings (also in Esc > Options > AddOns > Pathway). /pw setup: first setup again. /pw prof: professions (the Pathway tab in the profession window). /pw scan: scan the Auction House (stand at it). /pw shop: the shopping list (at the AH). /pw tracker: the waypoint list on or off. /pw refresh: look for upgrades again now. /pw world: vendor and quest item report. /pw talents, /pw frames: what it reads. /pw cutoff: text cut off with ... (cutoff clear to start again).")
  else
    PW:OpenCharacterTab()
  end
end


-- "Interface action failed because of an AddOn": the game names the addon and the function it blocked in these two
-- events. Every one is kept (any addon, the last 30) for Claude on the PC, saved at the next /reload; one blamed on
-- Pathway is said once in chat (user 2026-12-11: how to tell if it's ours)
local function blocked(kind, addon, fn)
  PathwayDB = PathwayDB or {}
  local list = PathwayDB.blocked or {}
  PathwayDB.blocked = list
  local inCombat = InCombatLockdown and InCombatLockdown() or false
  list[#list + 1] = { at = time(), kind = kind, addon = tostring(addon), fn = tostring(fn), combat = inCombat,
    stack = debugstack and debugstack(3, 12, 0) or nil }
  while #list > 30 do table.remove(list, 1) end
  if addon == "Pathway" and not PW.blockedSaid then
    PW.blockedSaid = true
    PW:Print("the game blocked an action of Pathway's (" .. tostring(fn) .. "); kept in Pathway's saved data after a /reload.")
  end
end
PW:On("ADDON_ACTION_BLOCKED", function(addon, fn) blocked("blocked", addon, fn) end)
PW:On("ADDON_ACTION_FORBIDDEN", function(addon, fn) blocked("forbidden", addon, fn) end)
