-- The Auction House scan (spec/SPEC-pw-scan.md): a full ReplicateItems scan, read a few thousand rows per frame.
-- Saved per realm and faction: the cheapest unit price of every item, and for gear the cheapest price of each exact
-- version (random suffix = bonus ID). About 40% of rows arrive before the game has the item's details, and only the
-- details carry the bonus ID, so those gear rows are read again once the game has loaded them.
local _, NS = ...
local PW = NS.PW
local call = PW.call

-- rows are read in slices of Pathway's own time per frame, not a row count (2026-12-05, spec/PERF-pw.md: 12,000 rows a
-- frame ran 87 ms a frame on average, worst 149 ms: the lag the user felt); the clock is checked every CHECK_ROWS rows
local FRAME_MS, CHECK_ROWS = 8, 250
local WAIT_LIST = 180      -- seconds to wait for the scan list (a busy Auction House took over a minute: user 2026-12-05)
local SETTLE = 4           -- seconds without new item info: one more read, then done if nothing came in
local RETRY = 3            -- while details keep arriving, re-read the waiting rows this often
local MAX_SETTLE = 120     -- give up waiting for item info after this long (2026-12-05: was 25, which left ~52,000
                           -- gear listings of ~370,000 without details)
-- crawling (the slow tail): after SLOW_AFTER seconds, done when the last 10 seconds loaded fewer than
-- max(SLOW_MIN, SLOW_FRAC of the gear listings that were waiting). Named so tools/scan_replay.py can try others.
local SLOW_AFTER, SLOW_MIN, SLOW_FRAC = 20, 50, 0.01

local atAH, job = false, nil
local asking = false   -- true while Pathway itself asks for the full list (the hook below then knows it is ours)
local follow           -- (defined further down)
-- Pathway's own time, to the microsecond, for the scan's step timings (spec/PERF-pw.md)
local clock = debugprofilestop or function() return GetTime() * 1000 end
-- a step's timings: wall seconds, frames, Pathway's own ms in all and in its worst frame
local function newPerf() return { wall0 = GetTime(), frames = 0, ownMs = 0, worstMs = 0 } end
local function perfChunk(p, t0)
  local ms = clock() - t0
  p.frames, p.ownMs = p.frames + 1, p.ownMs + ms
  if ms > p.worstMs then p.worstMs = ms end
end
local function perfDone(p)
  return { wallS = math.floor((GetTime() - p.wall0) * 10 + .5) / 10, frames = p.frames,
    ownMs = math.floor(p.ownMs + .5), worstMs = math.floor(p.worstMs * 10 + .5) / 10, passes = p.passes, rows = p.rows,
    changedMs = p.changedMs and math.floor(p.changedMs + .5) or nil }
end
PW:On("AUCTION_HOUSE_SHOW", function() atAH = true; if PW.AddAHButton then PW:AddAHButton() end; PW:Changed() end)
function PW:AtAH() return atAH end
function PW:ScanState() return job and job.state or nil end
function PW:ScanWaited() return job and job.phase == "wait" and job.waited or nil end
function PW._scanJobOut() return job and job.out end   -- (tests)
function PW:ScanReceived() return job and job.phase == "wait" and job.received or nil end
-- how far the scan is (0-1) and its step: "wait" (for the game's list), "read" (every listing), "details" (gear
-- listings whose details the game is still loading); nil when no scan runs. Read is the first 60%.
function PW:ScanProgress()
  if not job then return nil end
  return job.progress or 0, job.phase or "wait", job.left
end

-- the window and anything else showing the scan listens here
local listeners = {}
function PW:OnChange(fn) listeners[#listeners + 1] = fn end
function PW:Changed() for _, fn in ipairs(listeners) do pcall(fn) end end

-- "6268" or "6268:12743" (item id plus its bonus IDs) from a link, and whether it has bonuses
local function keyOf(link, itemID)
  local body = type(link) == "string" and link:match("item:([^|]+)")
  if not body then return tostring(itemID), false end
  local f, i = {}, 0
  for v in (body .. ":"):gmatch("([^:]*):") do i = i + 1; f[i] = v end
  local n = tonumber(f[13]) or 0
  if n == 0 then return f[1], false end
  local parts = { f[1] }
  for b = 14, 13 + n do parts[#parts + 1] = f[b] end
  return table.concat(parts, ":"), true
end
PW.keyOf = keyOf

-- a link the game understands, built back from a key (only item id and bonus IDs matter for stats)
function PW.linkOf(key)
  local id, rest = tostring(key):match("^(%d+):?(.*)$")
  if not id then return nil end
  -- a plain item: the full link with your level, as Char Ledger's lookup uses (2026-12-04: a bare "item:ID" never
  -- loaded items the game hadn't seen yet, e.g. vendor and quest rewards)
  if rest == "" then return ("|cffffffff|Hitem:%s::::::::%d|h[item]|h|r"):format(id, call(UnitLevel, "player") or 1) end
  local bonus = {}
  for b in rest:gmatch("%d+") do bonus[#bonus + 1] = b end
  return "item:" .. id .. (":"):rep(12) .. #bonus .. ":" .. table.concat(bonus, ":")
end

local function isGear(itemID)
  local _, _, _, equipLoc, _, classID = call(C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant, itemID)
  return (classID == 2 or classID == 4) and equipLoc and equipLoc ~= "" and equipLoc ~= "INVTYPE_BAG"
    and equipLoc ~= "INVTYPE_NON_EQUIP_IGNORE" and equipLoc ~= "INVTYPE_TABARD" and equipLoc ~= "INVTYPE_BODY"
end

PW.isGear = isGear

local function keep(tbl, key, price)
  local old = tbl[key]
  if not old or price < old then tbl[key] = price end
end

-- one row: prices by item id for everything, by exact version for gear; returns true when the row must wait
-- the scan recorder (2026-12-06: one live scan per 15 minutes made tuning the details step slow): a timeline of the
-- whole scan, saved as PathwayDB.scanRec (the last scan only) for tools/scan_replay.py to replay on the PC against any
-- rule. curve: each second { s, listings come, gear listings waiting, items answered }; items: per gear item asked
-- about, "id,asked,answered,first listing caught up,last,listings waiting,listings caught up" (seconds from the
-- scan's start). /pw scanrec makes the next scan a full recording: no early end, the whole MAX_SETTLE.
local function recNow(out) return out.rec and math.floor((GetTime() - out.rec.t0) * 10 + .5) / 10 or 0 end
local function recSample(out, received)
  local r = out.rec
  if not r then return end
  local s = math.floor(GetTime() - r.t0)
  if s == r.lastS or #r.curve >= 400 then return end
  r.lastS = s
  r.curve[#r.curve + 1] = { s, received or r.received or 0, #out.waiting, out.nAnswered or 0 }
end

local function readRow(i, out)
  local AH = C_AuctionHouse
  local ok, _, _, count, _, _, _, _, _, _, buyout, _, _, _, _, _, _, itemID, hasAll = pcall(AH.GetReplicateItemInfo, i)
  if not ok or not itemID or not buyout or buyout <= 0 then return false end
  local unit = math.floor(buyout / math.max(1, count or 1))
  keep(out.prices, itemID, unit)
  if PW.REAGENT_IDS and PW.REAGENT_IDS[itemID] and not out.counted[i] then   -- how many at each price, for big buys
    out.counted[i] = true
    local l = out.depth[itemID]
    if not l then l = {}; out.depth[itemID] = l end
    l[unit] = (l[unit] or 0) + (count or 1)
  elseif PW.PRODUCT_IDS and PW.PRODUCT_IDS[itemID] and not out.counted[i] then   -- a craft's product: how many listed
    out.counted[i] = true
    out.listed[itemID] = (out.listed[itemID] or 0) + (count or 1)
  end
  local gear = out.gearCache[itemID]
  if gear == nil then gear = isGear(itemID) and true or false; out.gearCache[itemID] = gear end
  if not gear then return false end
  out.lastID = itemID
  if not hasAll then
    -- the item's details are asked for the moment its first listing is read (2026-12-05: was after the whole list
    -- was read; now the server sends them while the rest of the list is still coming)
    if not out.waitItems[itemID] then
      out.waitItems[itemID] = true
      out.nAsked = (out.nAsked or 0) + 1
      if out.rec then out.rec.items[itemID] = { recNow(out), false, false, false, 0, 0 } end
      call(C_Item and C_Item.RequestLoadItemDataByID, itemID)
    end
    return true
  end
  -- (probed 2026-12-05: a listing has no link until its item's details are in, so the version can't be read sooner)
  local link = call(AH.GetReplicateItemLink, i)
  if not link then return true end
  local key = keyOf(link, itemID)
  keep(out.gear, key, unit)
  return false
end

local function finishScan(out)
  local t0 = clock()
  local db = PathwayDB
  local n, g = 0, 0
  for _ in pairs(out.prices) do n = n + 1 end
  for _ in pairs(out.gear) do g = g + 1 end
  -- price ladders: cheapest first, at most 40 price points per material
  local depth = {}
  for id, byPrice in pairs(out.depth) do
    local l = {}
    for p, q in pairs(byPrice) do l[#l + 1] = { p, q } end
    table.sort(l, function(a, b) return a[1] < b[1] end)
    for k = #l, 41, -1 do l[k] = nil end
    depth[id] = l
  end
  -- a scan far smaller than the last one is a list that wasn't complete: the last scan stays (2026-12-05: 1,024 rows
  -- replaced ~407,000)
  -- the recorder's timeline (above), packed small
  -- saved only when asked for (/pw scanrec, or PathwayDB.recordScans): 133 KB a scan that no player needs (2026-12-09)
  if out.rec and (out.full or db.recordScans) then
    local parts = {}
    for id, ri in pairs(out.rec.items) do
      parts[#parts + 1] = table.concat({ id, ri[1], ri[2] or "", ri[3] or "", ri[4] or "", ri[5], ri[6] }, ",")
    end
    db.scanRec = { at = time(), rows = out.rows, full = out.full or nil, curve = out.rec.curve, items = table.concat(parts, ";"),
      perf = out.perf }
  end
  local prev = db.scans[PW.houseKey()]
  if prev and (prev.rows or 0) > 20000 and out.rows < prev.rows * 0.5 then
    job = nil
    PW.ScanLog("kept the last scan", { rows = out.rows, lastRows = prev.rows })
    PW:Print(("The Auction House sent only %d listings (last time %d): kept your last scan's prices. Try again after the game's 15 minutes."):format(out.rows, prev.rows))
    PW:Changed()
    return
  end
  db.scans[PW.houseKey()] = { at = time(), prices = out.prices, gear = out.gear, depth = depth, listed = out.listed, rows = out.rows, missed = out.missed }
  job = nil
  local perf = out.perf or {}
  perf.finishMs = math.floor(clock() - t0 + .5)
  PW.ScanLog("saved", { rows = out.rows, priced = n, perf = perf })
  PW:Print(("Scan done: %d auctions, %d items priced, %d gear versions%s."):format(out.rows, n, g,
    out.missed > 0 and (" (" .. out.missed .. " listings still had no details)") or ""))
  if PW.Saved then PW.Saved.AfterScan(out.gear) end   -- (saved items: last seen, and a line for one that's back)
  PW:Changed()
  if PW.Recompute then PW:Recompute() end
end

-- second pass: re-read the gear rows that had no details yet
-- a scan step that hit an error: drop the job so a new scan can start
-- what the Auction House did with each scan (user 2026-12-05: stuck on Waiting; this was guesswork without it):
-- the last 12 entries in PathwayDB.scanLog, read on the PC after a /reload
local function scanLog(what, extra)
  if not PathwayDB then return end
  local log = PathwayDB.scanLog or {}
  PathwayDB.scanLog = log
  -- t: seconds to the millisecond, to time the wait between asking and the list coming
  local e = { at = time(), t = GetTime and GetTime() or nil, what = what, atAH = atAH, job = job and job.state or nil }
  -- item details Pathway is still waiting on from the server (the Upgrades loader), in case they hold the list up
  local L = PW.itemLoader
  if L then
    local n = 0
    for _, st in pairs(L.want) do if st == "wait" then n = n + 1 end end
    e.itemsWaiting, e.itemsAsked = n, L.asked
  end
  for k, v in pairs(extra or {}) do e[k] = v end
  log[#log + 1] = e
  while #log > 30 do table.remove(log, 1) end
end
PW.ScanLog = scanLog

local function failed(err)
  job = nil
  scanLog("error", { err = tostring(err) })
  PW:Print("The scan stopped on an error: " .. tostring(err))
  PW:Changed()
end

-- ask the game for the details of the items still waiting
local function requestDetails(out)
  for itemID in pairs(out.waitItems) do call(C_Item and C_Item.RequestLoadItemDataByID, itemID) end
end

-- the gear rows that came before their details: re-read them while the game sends details, keeping only those still
-- waiting each time, until none are left, the details stop coming, or MAX_SETTLE (2026-12-05: was one re-read after
-- a fixed wait). The button's bar runs from 60% to 100% as they come in.
local function settle(out)
  local me = job
  me.phase, me.out = "details", out
  local first = math.max(1, #out.waiting)
  local function progress()
    me.left = #out.waiting
    me.progress = 0.6 + 0.4 * (1 - #out.waiting / first)
    me.state = ("Loading item details: %d gear listings left"):format(#out.waiting)
  end
  me.detailsPerf = newPerf()
  me.detailsPerf.passes, me.detailsPerf.rows = 0, 0
  out.perf.waitingAfterRead = #out.waiting
  me.answeredAtStart = out.nAnswered
  requestDetails(out)
  progress()
  PW:Changed()
  local started, lastInfo, lastPass, busy = GetTime(), GetTime(), GetTime(), false
  me.onInfo = function() lastInfo = GetTime() end
  local ticker = CreateFrame("Frame")
  ticker:SetScript("OnUpdate", function(self)
    if job ~= me then self:SetScript("OnUpdate", nil) return end
    if busy then return end
    local t = GetTime()
    local quiet = t - lastInfo >= SETTLE
    recSample(out)
    -- every item asked about has answered: one last read and done (no quiet wait)
    local allIn = (out.nAsked or 0) > 0 and out.nAnswered >= out.nAsked
    if allIn and not me.allInAt then me.allInAt = t end
    -- the answers so far, every 5 seconds, for the log
    if not me.nextSample or t >= me.nextSample then
      me.nextSample = t + 5
      me.answerRows = me.answerRows or {}
      if #me.answerRows < 60 then
        me.answerRows[#me.answerRows + 1] = { math.floor(t - started), out.nAnswered, #out.waiting }
      end
    end
    -- crawling: under 1% of the gear listings that were waiting loaded in the last 10 seconds (2026-12-06: 67,000 down
    -- to 6,800 in 51 s, then 70 s for most of the last 5,000, and 1,579 still waiting at the 120 s limit)
    local slow = false
    local rows = me.answerRows
    if rows and #rows >= 3 and t - started >= SLOW_AFTER and not me.full then
      local now, back = rows[#rows], rows[#rows - 2]
      slow = (back[3] - now[3]) < math.max(SLOW_MIN, first * SLOW_FRAC)
    end
    if slow and not me.slowAt then me.slowAt = t end
    if not (quiet or slow or t - lastPass >= RETRY or t - started >= MAX_SETTLE) then return end
    busy = true
    local before = #out.waiting
    local dp = me.detailsPerf
    dp.passes, dp.rows = dp.passes + 1, dp.rows + #out.waiting
    PW.Background(function()
      local still = {}
      local t0 = clock()
      for n, i in ipairs(out.waiting) do
        if readRow(i, out) then still[#still + 1] = i
        else   -- caught up: when, for its item (the recorder)
          local ri = out.rec and out.lastID and out.rec.items[out.lastID]
          if ri then local at = recNow(out); if not ri[3] then ri[3] = at end; ri[4] = at; ri[6] = ri[6] + 1 end
        end
        if n % CHECK_ROWS == 0 and clock() - t0 >= FRAME_MS then
          perfChunk(dp, t0)
          coroutine.yield()
          if job ~= me then return end
          t0 = clock()
        end
      end
      perfChunk(dp, t0)
      out.waiting = still
    end, function()
      busy, lastPass = false, GetTime()
      if job ~= me then self:SetScript("OnUpdate", nil) return end
      progress()
      PW:Changed()
      local stalled = quiet and #out.waiting == before and not me.full   -- (a full recording runs the whole MAX_SETTLE)
      -- (not on every item having answered: 2026-12-06 all 4,371 had during the download, yet 15,524 listings still had no
      -- details when that ended it; a listing catches up after its item. Logged only, as allInS.)
      if #out.waiting == 0 or stalled or me.slowAt or GetTime() - started >= MAX_SETTLE then
        me.endedBy = (#out.waiting == 0 and "all loaded") or (stalled and "went quiet")
          or (me.slowAt and "slow tail") or "time limit"
        self:SetScript("OnUpdate", nil)
        me.onInfo = nil
        out.missed = #out.waiting
        out.perf.details = perfDone(me.detailsPerf)
        local d = out.perf.details
        d.asked, d.answered, d.failed = out.nAsked, out.nAnswered, out.nFailed
        d.answeredBeforeDetails = me.answeredAtStart
        d.allInS = me.allInAt and math.floor((me.allInAt - started) * 10 + .5) / 10 or nil
        d.lastAnswerS = out.lastAnswerAt and math.floor((out.lastAnswerAt - started) * 10 + .5) / 10 or nil
        d.answers = me.answerRows
        d.endedBy = me.endedBy
        d.byEvent = out.byEvent
        finishScan(out)
      elseif quiet then
        requestDetails(out)   -- some came in, then it went quiet: ask again for the rest
        lastInfo = GetTime()
      end
    end, failed)
  end)
end

-- leaving the Auction House mid-scan (user 2026-12-05: what does leaving early do?). While reading listings: stopped,
-- the last scan's prices kept (a part-read scan would lose prices). While loading details: saved as it stands, every
-- price in, the gear listings still waiting without their exact version.
PW:On("AUCTION_HOUSE_CLOSED", function()
  atAH = false
  if job then
    if job.phase == "details" and job.out then
      local out = job.out
      job.onInfo = nil
      out.missed = #out.waiting
      PW:Print(("You left the Auction House while it was loading item details: saved with every price; %d gear listings without their exact version."):format(#out.waiting))
      finishScan(out)
    else
      job = nil
      PW:Print("Scan stopped: you left the Auction House before it had read every listing. Your previous prices are kept. "
        .. "The game allows a full scan about every 15 minutes.")
    end
  end
  PW:Changed()
end)
-- the server's answer for each gear item the scan asked about (ok false: it won't load), from the moment it's asked
-- (during the download): the details step is done once every item has answered (2026-12-06: it waited on 4 quiet
-- seconds and 6-second re-reads, and on items that never load)
-- (2026-12-06 in game: 0 of 4,646 answers counted from GET_ITEM_INFO_RECEIVED; the load requests answer with
-- ITEM_DATA_LOAD_RESULT on modern clients. Both are listened to and counted apart, in the log.)
local function answer(which, id, ok)
  local out = job and job.out
  if out and id and out.waitItems[id] then
    out.byEvent[which] = (out.byEvent[which] or 0) + 1
    if out.answered[id] == nil then
      out.answered[id] = ok and true or false
      out.nAnswered = out.nAnswered + 1
      if not ok then out.nFailed = out.nFailed + 1 end
      out.lastAnswerAt = GetTime()
      local ri = out.rec and out.rec.items[id]
      if ri then ri[2] = recNow(out) end
    end
  end
  if job and job.onInfo then job.onInfo() end
end
PW:On("GET_ITEM_INFO_RECEIVED", function(id, ok) answer("info", id, ok) end)
PW:On("ITEM_DATA_LOAD_RESULT", function(id, ok) answer("load", id, ok) end)

local listReadAt   -- when Pathway last started reading a full list (this session; the list is gone after a /reload)
-- what a scan collects
local function newOut()
  return { prices = {}, gear = {}, depth = {}, listed = {}, counted = {}, gearCache = {}, waiting = {}, waitItems = {}, answered = {}, byEvent = {}, nAsked = 0, nAnswered = 0, nFailed = 0, rows = 0,
    missed = 0, perf = {} }
end

-- the list as it streams in (2026-12-05 probe: 54,000 listings after 5 s, 372,000 after 45 s, the "list ready" event
-- at 50 s): read while it comes, in the same 8 ms slices, so little is left when it's complete. Only when the list
-- started empty (a list left from an earlier scan this session would be read as new). A sample of rows read early is
-- read again at the end to check they didn't change (perf.streamCheck).
local function streamList(me)
  local AH = C_AuctionHouse
  local out = me.out
  local sp = newPerf()
  me.streamSample = {}
  PW.Background(function()
    while job == me and me.phase == "wait" do
      local n = call(AH.GetNumReplicateItems) or 0
      local t0, did = clock(), false
      while me.readUpTo < n and job == me and me.phase == "wait" do
        local i = me.readUpTo
        if readRow(i, out) then out.waiting[#out.waiting + 1] = i; local ri = out.rec and out.rec.items[out.lastID]; if ri then ri[5] = ri[5] + 1 end end
        if i % 2000 == 0 and #me.streamSample < 200 then
          local ok, _, _, _, _, _, _, _, _, _, buyout, _, _, _, _, _, _, itemID = pcall(AH.GetReplicateItemInfo, i)
          if ok then me.streamSample[#me.streamSample + 1] = { i, itemID, buyout } end
        end
        me.readUpTo = i + 1
        did = true
        if i % CHECK_ROWS == 0 and clock() - t0 >= FRAME_MS then
          perfChunk(sp, t0)
          coroutine.yield()
          t0 = clock()
        end
      end
      if did then perfChunk(sp, t0) end
      me.streamPerf = sp
      coroutine.yield()
    end
  end, nil, failed)
end

local function firstPass()
  local AH = C_AuctionHouse
  listReadAt = time()
  local total = call(AH.GetNumReplicateItems) or 0
  local me = job
  local out = me.out or newOut()
  local from = me.readUpTo or 0
  out.rows = total
  out.perf.waitS = me.started and math.floor((GetTime() - me.started) * 10 + .5) / 10 or nil
  out.perf.waitRows = me.waitRows
  out.perf.readDuringWait = from
  if me.streamPerf then out.perf.stream = perfDone(me.streamPerf) end
  me.state, me.phase, me.progress = "Reading", "read", 0.6 * from / math.max(1, total)
  PW:Changed()
  local rp = newPerf()
  PW.Background(function()
    local t0, lastChanged = clock(), GetTime()
    for i = from, total - 1 do
      if readRow(i, out) then out.waiting[#out.waiting + 1] = i; local ri = out.rec and out.rec.items[out.lastID]; if ri then ri[5] = ri[5] + 1 end end
      if i % CHECK_ROWS == 0 and i > from and clock() - t0 >= FRAME_MS then
        me.state = ("Reading %d%%"):format(math.floor(i / total * 100))
        me.progress = 0.6 * i / total
        -- redraws at most four times a second (2026-12-05: every slice cost 773 ms over a scan)
        if GetTime() - lastChanged >= 0.25 then
          local c0 = clock()
          PW:Changed()
          rp.changedMs = (rp.changedMs or 0) + clock() - c0
          lastChanged = GetTime()
        end
        perfChunk(rp, t0)
        coroutine.yield()
        if job ~= me then return end   -- left the Auction House
        t0 = clock()
      end
    end
    perfChunk(rp, t0)
    -- rows read while the list was still coming: still the same now?
    local same, changed = 0, 0
    for _, smp in ipairs(me.streamSample or {}) do
      local ok, _, _, _, _, _, _, _, _, _, buyout, _, _, _, _, _, _, itemID = pcall(AH.GetReplicateItemInfo, smp[1])
      if ok and itemID == smp[2] and buyout == smp[3] then same = same + 1 else changed = changed + 1 end
    end
    out.perf.streamCheck = { same = same, changed = changed }
  end, function()
    if job ~= me then return end
    out.perf.read = perfDone(rp)
    if #out.waiting > 0 then settle(out) else finishScan(out) end
  end, failed)
end

-- any full scan that answered (ours or another addon's) starts the game's ~15 minute wait
local THROTTLE = 15 * 60
local function nextAllowed()
  local last = PathwayDB and PathwayDB.lastFullScan
  if last and time() - last < THROTTLE then return last + THROTTLE, math.floor((time() - last) / 60) end
end
-- a list that comes with no scan waiting (it came after Pathway gave up, or another addon asked for it unseen) is
-- read too: the game won't send another for 15 minutes (user 2026-12-05: "last full scan 2 min ago", prices 8 hours
-- old). Followed like our own scan, read as it streams and only finished once it stops growing (it used to be read at
-- its first event, ~1,000 of ~400,000 listings in).
-- `complete`: the list has been here a while (Scan pressed inside the 15 minutes): read it at once
local function readLateList(complete)
  job = { listLogged = true, listSaid = true, state = "Waiting for the Auction House...", phase = "wait", progress = 0, started = GetTime() }
  scanLog("reading a list no scan was waiting for", { rows = call(C_AuctionHouse.GetNumReplicateItems) })
  PW:Print("The Auction House sent its full list: reading it. Stay at the Auction House until it says Scan done.")
  if complete then firstPass() return end
  PW:Changed()
  follow(job, 0)
end
-- another addon's full scan (Auctionator, CraftProfit, Crafter's Journal...): the game sends one list for everyone
-- and won't send another for 15 minutes, so Pathway reads it too (user 2026-12-17), seen when it's asked for, as
-- Crafter's Journal does. Seen at the request, not the list's event: Crafter's Journal mutes that event for other
-- addons while its own scan comes in.
local function callerAddon()
  local stack = debugstack and debugstack(3) or ""
  for name in stack:gmatch("[Ii]nterface[/\\][Aa]dd[Oo]ns[/\\]([^/\\]+)[/\\]") do
    if name ~= "Pathway" and not name:find("^Blizzard_") then return name end
  end
end
local function otherAsked()
  if asking or job or not atAH then return end
  -- inside the 15 minutes the game won't answer it either
  if nextAllowed() then return end
  local by = callerAddon()
  if PathwayDB then PathwayDB.lastFullScan = time() end
  job = { foreign = by or "another addon", state = "Waiting for the Auction House...", phase = "wait", progress = 0, started = GetTime() }
  scanLog("another addon asked for the full list", { by = by })
  PW:Print((by or "Another addon") .. " asked the Auction House for its full list: Pathway reads it too. Stay at the Auction House until it says Scan done.")
  PW:Changed()
  follow(job, call(C_AuctionHouse.GetNumReplicateItems) or 0)
end
local hookedReplicate
local function hookReplicate()
  local AH = C_AuctionHouse
  if hookedReplicate or not (hooksecurefunc and AH and type(AH.ReplicateItems) == "function") then return end
  hookedReplicate = true
  hooksecurefunc(AH, "ReplicateItems", function() otherAsked() end)
end
hookReplicate()
PW:On("AUCTION_HOUSE_SHOW", hookReplicate)
PW:On("REPLICATE_ITEM_LIST_UPDATE", function()
  -- the event comes again and again while details load: logged once a scan (it pushed the rest out of the log)
  -- (once per scan; and not after it's saved: the repeats then pushed the whole scan out of the log, 2026-12-06)
  if job and not job.listLogged then
    scanLog("list came", { rows = call(C_AuctionHouse.GetNumReplicateItems) })
    job.listLogged = true
  end
  -- a list nobody here asked for (another addon's full scan) starts the 15 minutes too; the repeats while details
  -- load don't move it on
  if PathwayDB and not job and not (PathwayDB.lastFullScan and time() - PathwayDB.lastFullScan < THROTTLE) then
    PathwayDB.lastFullScan = time()
  end
  -- while Pathway reads the list as it streams in, this event also comes each time item details arrive (2026-12-05:
  -- 0.05 s in, at 1,024 of ~407,000 listings, and 0.34.0 saved that as the scan). Then the list counts as complete
  -- only once it stops growing (the 1-second tick in StartScan).
  if job and job.state == "Waiting for the Auction House..." and job.streaming then job.listSaid = true
  elseif job and job.state == "Waiting for the Auction House..." then firstPass()
  -- (not a list already read: the event keeps coming while item details load, and after the scan is saved)
  elseif not job and atAH and not (listReadAt and time() - listReadAt < THROTTLE) then readLateList() end
end)

-- the Auction House's request queue: logged while a scan waits for its list (a request queued or dropped behind
-- other addons' searches would show here)
for _, ev in ipairs({ "AUCTION_HOUSE_THROTTLED_MESSAGE_SENT", "AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED",
  "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED", "AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED",
  "AUCTION_HOUSE_THROTTLED_SYSTEM_READY" }) do
  PW:On(ev, function()
    if job and job.phase == "wait" then scanLog(ev:gsub("AUCTION_HOUSE_THROTTLED_", ""):lower()) end
  end)
end

-- when the next full scan is allowed, or nil if Scan can go now (also when a list the game sent is still unread)
function PW:ScanWait()
  local at = nextAllowed()
  if not at then return nil end
  local AH = C_AuctionHouse
  if AH and (call(AH.GetNumReplicateItems) or 0) > 0 and not (listReadAt and time() - listReadAt < THROTTLE) then return nil end
  return at
end

-- waits for the full list, reading it as it streams in, then reads it: our own scan and one another addon asked for.
-- `before`: listings already there when the scan was asked (a list left from an earlier scan isn't read as new)
follow = function(me, before)
  local AH = C_AuctionHouse
  me.out, me.readUpTo = newOut(), 0
  me.out.rec = { t0 = me.started, curve = {}, items = {} }
  if PathwayDB and PathwayDB.scanFull then   -- (one scan only)
    PathwayDB.scanFull = nil
    me.full, me.out.full = true, true
  end
  if before == 0 then me.streaming = true; streamList(me) end
  -- while it waits: the seconds count up on the button (user 2026-12-05: a minute or two of "Waiting..." looked
  -- stuck), and the listing count is sampled every 5 s, in case the list arrives in pieces (probe, spec/PERF-pw.md)
  me.waitRows = {}
  local function tick()
    if job ~= me or me.phase ~= "wait" then return end
    me.waited = math.floor(GetTime() - me.started)
    -- the bar fills as the list comes in, against the last scan's size
    local last = PW:Scan()
    local was = me.received
    me.received = call(AH.GetNumReplicateItems) or 0
    if me.out and me.out.rec then me.out.rec.received = me.received; recSample(me.out, me.received) end
    me.steady = (was == me.received) and (me.steady or 0) + 1 or 0
    if me.received > (was or 0) then me.grewAt = GetTime() end
    -- complete: the game said so and the count hasn't moved for 3 seconds
    if me.received > 0 and ((me.listSaid and me.steady >= 3) or me.steady >= 10) then
      scanLog("list complete", { rows = me.received })
      firstPass()
      return
    end
    me.progress = 0.6 * math.min(0.99, me.received / math.max(1, last and last.rows or 400000))
    if me.waited % 5 == 0 and #me.waitRows < 40 then
      me.waitRows[#me.waitRows + 1] = { me.waited, call(AH.GetNumReplicateItems) or 0 }
    end
    PW:Changed()
    C_Timer.After(1, tick)
  end
  C_Timer.After(1, tick)
  -- gives up after 3 minutes with nothing, but not while the list is still coming in
  local function giveUp()
    if job ~= me or job.state ~= "Waiting for the Auction House..." then return end
    if me.grewAt and GetTime() - me.grewAt < 10 then C_Timer.After(15, giveUp) return end
    scanLog("gave up waiting", { rows = me.received })
    job = nil
    if me.foreign then PW:Changed() return end   -- (its own addon says what happened)
    local at = nextAllowed()
    PW:Print("The Auction House hasn't answered yet. If its list still comes while you're here, Pathway reads it then. "
      .. (at and ("Otherwise try again at " .. date("%H:%M", at) .. " (the game allows a full scan about every 15 minutes).")
        or "Otherwise try again in a few minutes."))
    PW:Changed()
  end
  C_Timer.After(WAIT_LIST, giveUp)
end

function PW:StartScan()
  if job then PW:Print("A scan is already running.") return end
  if not atAH then PW:Print("Open the Auction House first, then scan.") return end
  local AH = C_AuctionHouse
  if not (AH and type(AH.ReplicateItems) == "function") then PW:Print("This client has no full Auction House scan.") return end
  -- inside the game's 15-minute wait (saved, so it holds after a /reload, as Auctionator does; user 2026-12-05): not
  -- asked, the game wouldn't answer; a list it sent that Pathway hasn't read yet is read instead
  local at = nextAllowed()
  if at then
    if (call(AH.GetNumReplicateItems) or 0) > 0 and not (listReadAt and time() - listReadAt < THROTTLE) then
      readLateList(true)
      return
    end
    local left = math.max(1, math.ceil((at - time()) / 60))
    scanLog("refused: inside the 15 minutes", { nextAt = at })
    PW:Print(("The game allows a full scan about every 15 minutes: the next one at %s (in %d min)."):format(date("%H:%M", at), left))
    return
  end
  job = { state = "Waiting for the Auction House...", phase = "wait", progress = 0, started = GetTime() }
  if PathwayDB then PathwayDB.lastFullScan = time() end   -- counted from asking, as Auctionator does
  asking = true
  local ok, err = pcall(AH.ReplicateItems)
  asking = false
  scanLog("asked", { ok = ok, err = (not ok) and tostring(err) or nil, rowsBefore = call(AH.GetNumReplicateItems) })
  if not ok then job = nil; PathwayDB.lastFullScan = nil; PW:Print("Scan failed: " .. tostring(err)) return end
  PW:Print("Scanning the Auction House: about half a minute, then up to two minutes loading gear details. Stay at the Auction House until it says Scan done.")
  PW:Changed()
  follow(job, call(AH.GetNumReplicateItems) or 0)
end
---------------------------------------------------------------------------
-- /pw browse: a probe of the search-style scan CraftProfit and Auctionator use by default (user 2026-12-05: the
-- full list took 90-110 s to come; theirs start at once). One empty search, paged to the end: one row per item (and
-- gear version), its cheapest price and how many are listed. Times it and compares it with the saved full scan:
-- prices, which items each has, and whether gear versions (itemSuffix) match the full scan's bonus IDs. Saved in
-- PathwayDB.browseProbe; /reload, then the PC reads it. Changes nothing else.
---------------------------------------------------------------------------
local probe
local STALL = 20   -- seconds without a page before stopping (as CraftProfit)

local function probeReport()
  local p = probe
  probe = nil
  local AH = C_AuctionHouse
  local ok, results = pcall(AH.GetBrowseResults)
  results = ok and results or {}
  local r = { at = time(), firstPageS = p.firstPageS, totalS = math.floor((GetTime() - p.t0) * 10 + .5) / 10,
    pages = p.pages, stalled = p.stalled, rows = #results, events = p.events, queued = p.queued, dropped = p.dropped }
  local scan = PW:Scan()
  local ids, suffixed, samples = {}, 0, {}
  local same, lower, higher, onlyBrowse = 0, 0, 0, 0
  local gearMatch, gearMiss, gearMissSamples = 0, 0, {}
  local stackCheck = {}
  for _, row in ipairs(results) do
    local k = row.itemKey or {}
    local id, price = k.itemID, row.minPrice
    if id then
      ids[id] = true
      local suf = tonumber(k.itemSuffix) or 0
      if suf ~= 0 then
        suffixed = suffixed + 1
        if #samples < 12 then
          local okI, info = pcall(AH.GetItemKeyInfo, k)
          samples[#samples + 1] = { id = id, suffix = suf, ilvl = k.itemLevel, price = price, qty = row.totalQuantity,
            name = okI and info and info.itemName or nil }
        end
        if scan and scan.gear then
          if scan.gear[id .. ":" .. suf] then gearMatch = gearMatch + 1
          else
            gearMiss = gearMiss + 1
            if #gearMissSamples < 8 then
              local near = {}
              for key in pairs(scan.gear) do
                if #near < 3 and key:match("^" .. id .. ":") then near[#near + 1] = key end
              end
              gearMissSamples[#gearMissSamples + 1] = { id = id, suffix = suf, fullScanKeys = near }
            end
          end
        end
      end
      local full = scan and scan.prices and scan.prices[id]
      if price and full then
        if price == full then same = same + 1 elseif price < full then lower = lower + 1 else higher = higher + 1 end
        if price ~= full and #stackCheck < 10 then stackCheck[#stackCheck + 1] = { id = id, browse = price, full = full, qty = row.totalQuantity } end
      elseif price then
        onlyBrowse = onlyBrowse + 1
      end
    end
  end
  local onlyFull, nIds = 0, 0
  for id in pairs(ids) do nIds = nIds + 1 end
  for id in pairs(scan and scan.prices or {}) do if not ids[id] then onlyFull = onlyFull + 1 end end
  r.items, r.suffixedRows, r.samples = nIds, suffixed, samples
  r.priceVsFull = { same = same, browseLower = lower, browseHigher = higher, onlyInBrowse = onlyBrowse, onlyInFull = onlyFull,
    fullScanAgeMin = scan and math.floor((time() - (scan.at or 0)) / 60) or nil, differences = stackCheck }
  r.gearVsFull = { match = gearMatch, miss = gearMiss, missSamples = gearMissSamples }
  PathwayDB.browseProbe = r
  PW:Print(("browse probe: first page after %s s, %d pages, %d rows (%d items, %d gear versions) in %.1f s%s."):format(
    tostring(r.firstPageS or "-"), r.pages, r.rows, nIds, suffixed, r.totalS, r.stalled and ", stopped (no page for 20 s)" or ""))
  PW:Print(("vs your full scan (%s min old): same price %d, lower %d, higher %d; only here %d, only in the full scan %d; gear versions matching the full scan %d of %d. /reload to save, then tell Claude."):format(
    tostring(r.priceVsFull.fullScanAgeMin), same, lower, higher, onlyBrowse, onlyFull, gearMatch, gearMatch + gearMiss))
end

local probeFrame = CreateFrame("Frame")
probeFrame:SetScript("OnEvent", function(_, ev)
  local p = probe
  if not p then return end
  if ev == "AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED" then p.queued = p.queued + 1 return end
  if ev == "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED" then p.dropped = p.dropped + 1 return end
  if ev == "AUCTION_HOUSE_CLOSED" then
    PW:Print("browse probe: stopped, you left the Auction House.")
    probe = nil
    return
  end
  p.events, p.last = p.events + 1, GetTime()
  if not p.firstPageS then p.firstPageS = math.floor((GetTime() - p.t0) * 100 + .5) / 100 end
  p.pages = p.pages + 1
  local AH = C_AuctionHouse
  if call(AH.HasFullBrowseResults) then
    probeReport()
  else
    pcall(AH.RequestMoreBrowseResults)
  end
end)
for _, ev in ipairs({ "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", "AUCTION_HOUSE_BROWSE_RESULTS_ADDED",
  "AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED", "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED", "AUCTION_HOUSE_CLOSED" }) do
  pcall(probeFrame.RegisterEvent, probeFrame, ev)
end

function PW.BrowseProbe()
  if not atAH then PW:Print("browse probe: open the Auction House first.") return end
  if probe then PW:Print("browse probe: already running.") return end
  if job then PW:Print("browse probe: wait for the scan to finish.") return end
  local AH = C_AuctionHouse
  if not (AH and AH.SendBrowseQuery) then PW:Print("browse probe: this client has no browse search.") return end
  if AH.IsThrottledMessageSystemReady and not call(AH.IsThrottledMessageSystemReady) then
    PW:Print("browse probe: the Auction House is busy, try again in a moment.") return
  end
  probe = { t0 = GetTime(), pages = 0, events = 0, queued = 0, dropped = 0 }
  probe.last = probe.t0
  local query = { searchString = "", minLevel = 0, maxLevel = 0, filters = {}, itemClassFilters = {}, sorts = {} }
  local ok, err = pcall(AH.SendBrowseQuery, query)
  if not ok then probe = nil; PW:Print("browse probe: the search failed: " .. tostring(err)) return end
  PW:Print("browse probe: searching every item, a page at a time. Stay at the Auction House.")
  local me = probe
  local function watch()
    if probe ~= me then return end
    if GetTime() - me.last >= STALL then me.stalled = true; probeReport() return end
    C_Timer.After(1, watch)
  end
  C_Timer.After(1, watch)
end
