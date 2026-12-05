-- The Auction House scan (spec/SPEC-pw-scan.md): a full ReplicateItems scan, read a few thousand rows per frame.
-- Saved per realm and faction: the cheapest unit price of every item, and for gear the cheapest price of each exact
-- version (random suffix = bonus ID). About 40% of rows arrive before the game has the item's details, and only the
-- details carry the bonus ID, so those gear rows are read again once the game has loaded them.
local _, NS = ...
local PW = NS.PW
local call = PW.call

local ROWS_PER_FRAME = 12000
local WAIT_LIST = 60       -- seconds to wait for the scan list
local SETTLE = 4           -- seconds without new item info: one more read, then done if nothing came in
local RETRY = 6            -- while details keep arriving, re-read the waiting rows this often
local MAX_SETTLE = 120     -- give up waiting for item info after this long (2026-12-05: was 25, which left ~52,000
                           -- gear listings of ~370,000 without details)

local atAH, job = false, nil
PW:On("AUCTION_HOUSE_SHOW", function() atAH = true; if PW.AddAHButton then PW:AddAHButton() end; PW:Changed() end)
function PW:AtAH() return atAH end
function PW:ScanState() return job and job.state or nil end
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
  end
  local gear = out.gearCache[itemID]
  if gear == nil then gear = isGear(itemID) and true or false; out.gearCache[itemID] = gear end
  if not gear then return false end
  if not hasAll then return true end
  local link = call(AH.GetReplicateItemLink, i)
  if not link then return true end
  keep(out.gear, (keyOf(link, itemID)), unit)
  return false
end

local function finishScan(out)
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
  db.scans[PW.houseKey()] = { at = time(), prices = out.prices, gear = out.gear, depth = depth, rows = out.rows, missed = out.missed }
  job = nil
  PW:Print(("Scan done: %d auctions, %d items priced, %d gear versions%s."):format(out.rows, n, g,
    out.missed > 0 and (" (" .. out.missed .. " listings still had no details)") or ""))
  PW:Changed()
  if PW.Recompute then PW:Recompute() end
end

-- second pass: re-read the gear rows that had no details yet
-- a scan step that hit an error: drop the job so a new scan can start
local function failed()
  job = nil
  PW:Changed()
end

-- ask the game for the details of the items still waiting
local function requestDetails(out)
  local ids = {}
  for _, i in ipairs(out.waiting) do
    local ok, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, itemID = pcall(C_AuctionHouse.GetReplicateItemInfo, i)
    if ok and itemID and not ids[itemID] then
      ids[itemID] = true
      call(C_Item and C_Item.RequestLoadItemDataByID, itemID)
    end
  end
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
    if not (quiet or t - lastPass >= RETRY or t - started >= MAX_SETTLE) then return end
    busy = true
    local before = #out.waiting
    PW.Background(function()
      local still = {}
      for n, i in ipairs(out.waiting) do
        if readRow(i, out) then still[#still + 1] = i end
        if n % ROWS_PER_FRAME == 0 then
          coroutine.yield()
          if job ~= me then return end
        end
      end
      out.waiting = still
    end, function()
      busy, lastPass = false, GetTime()
      if job ~= me then self:SetScript("OnUpdate", nil) return end
      progress()
      PW:Changed()
      local stalled = quiet and #out.waiting == before
      if #out.waiting == 0 or stalled or GetTime() - started >= MAX_SETTLE then
        self:SetScript("OnUpdate", nil)
        me.onInfo = nil
        out.missed = #out.waiting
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
PW:On("GET_ITEM_INFO_RECEIVED", function() if job and job.onInfo then job.onInfo() end end)

local function firstPass()
  local AH = C_AuctionHouse
  local total = call(AH.GetNumReplicateItems) or 0
  local out = { prices = {}, gear = {}, depth = {}, counted = {}, gearCache = {}, waiting = {}, rows = total, missed = 0 }
  local me = job
  me.state, me.phase, me.progress = "Reading 0%", "read", 0
  PW:Changed()
  PW.Background(function()
    for i = 0, total - 1 do
      if readRow(i, out) then out.waiting[#out.waiting + 1] = i end
      if i % ROWS_PER_FRAME == 0 and i > 0 then
        me.state = ("Reading %d%%"):format(math.floor(i / total * 100))
        me.progress = 0.6 * i / total
        PW:Changed()
        coroutine.yield()
        if job ~= me then return end   -- left the Auction House
      end
    end
  end, function()
    if job ~= me then return end
    if #out.waiting > 0 then settle(out) else finishScan(out) end
  end, failed)
end

-- any full scan that answered (ours or another addon's) starts the game's ~15 minute wait
local THROTTLE = 15 * 60
PW:On("REPLICATE_ITEM_LIST_UPDATE", function()
  if PathwayDB then PathwayDB.lastFullScan = time() end
  if job and job.state == "Waiting for the Auction House..." then firstPass() end
end)
local function nextAllowed()
  local last = PathwayDB and PathwayDB.lastFullScan
  if last and time() - last < THROTTLE then return last + THROTTLE, math.floor((time() - last) / 60) end
end

function PW:StartScan()
  if job then PW:Print("A scan is already running.") return end
  if not atAH then PW:Print("Open the Auction House first, then scan.") return end
  local AH = C_AuctionHouse
  if not (AH and type(AH.ReplicateItems) == "function") then PW:Print("This client has no full Auction House scan.") return end
  job = { state = "Waiting for the Auction House...", phase = "wait", progress = 0, started = GetTime() }
  local ok, err = pcall(AH.ReplicateItems)
  if not ok then job = nil; PW:Print("Scan failed: " .. tostring(err)) return end
  local at, mins = nextAllowed()
  if at then
    PW:Print(("Trying, but your last full scan was %d min ago and the game allows one about every 15 minutes: if nothing comes, try again at %s."):format(mins, date("%H:%M", at)))
  else
    PW:Print("Scanning the Auction House: about half a minute, then up to two minutes loading gear details. Stay at the Auction House until it says Scan done.")
  end
  PW:Changed()
  local me = job
  C_Timer.After(WAIT_LIST, function()
    if job == me and job.state == "Waiting for the Auction House..." then
      job = nil
      local at = nextAllowed()
      PW:Print("The Auction House didn't answer: full scans are allowed about every 15 minutes, and other addons' scans (CraftProfit, Auctionator) count too. "
        .. (at and ("Try again at " .. date("%H:%M", at) .. ".") or "Try again in a few minutes."))
      PW:Changed()
    end
  end)
end
