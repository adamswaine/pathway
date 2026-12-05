-- Where prices come from (spec/SPEC-pw-scan.md): Pathway's own scan, or Auctionator's price database when
-- Auctionator has scanned more recently. Auctionator's public API only prices one item at a time, so its database
-- table (Auctionator.Database.db) is read directly: keys are "itemID" or, for random-suffix gear on Forever,
-- "gr:itemID:suffixIndex" (its Data_Forever table maps bonus IDs to those indexes); each entry has m = the last
-- minimum price and l = lowest price per scan day. Only items seen on the day of Auctionator's last scan count, so
-- things that sold days ago don't show up. If Auctionator changes its layout this simply finds nothing.
local _, NS = ...
local PW = NS.PW

-- Auctionator's last scan time and its price table, or nil
function PW:AuctionatorInfo()
  local A = rawget(_G, "Auctionator")
  if type(A) ~= "table" or type(A.Database) ~= "table" or type(A.Database.db) ~= "table" then return nil end
  local st = type(A.SavedState) == "table" and A.SavedState or {}
  local at = math.max(tonumber(st.TimeOfLastReplicateScan) or 0, tonumber(st.TimeOfLastBrowseScan) or 0)
  if at <= 0 then return nil end
  return at, A.Database.db, A
end

local built   -- { at = Auctionator's scan time, scan = the converted table }

-- Auctionator's database in Pathway's scan shape { at, prices, gear, source }; yield() is called now and
-- then so a long table doesn't freeze the game (pass nil outside a background job)
function PW:AuctionatorScan(yield)
  local at, db, A = PW:AuctionatorInfo()
  if not at then return nil end
  if built and built.at == at then return built.scan end
  local day0 = type(A.Constants) == "table" and tonumber(A.Constants.SCAN_DAY_0)
  if not day0 then return nil end
  local scanDay = tostring(math.floor((at - day0) / 86400))
  local bonusOf = {}
  local suffixes = type(A.Utilities) == "table" and A.Utilities.SuffixBonusIDs
  for bonus, index in pairs(type(suffixes) == "table" and suffixes or {}) do
    if not bonusOf[index] or bonus < bonusOf[index] then bonusOf[index] = bonus end
  end
  local scan = { at = at, prices = {}, gear = {}, source = "Auctionator" }
  -- pause for the next frame only once this frame's time is used (was: after every 1,000 entries, which made a big
  -- Auctionator database take many frames however quick each was; 2026-12-04)
  local step = yield and PW.Budget()
  for key, data in pairs(db) do
    if step then step() end
    if type(key) == "string" and type(data) == "table" and type(data.m) == "number" and data.m > 0
        and type(data.l) == "table" and data.l[scanDay] ~= nil then
      local id, index = key:match("^gr:(%d+):(%d+)$")
      if id then
        local bonus = bonusOf[tonumber(index)]
        if bonus then scan.gear[id .. ":" .. bonus] = data.m end
      elseif key:match("^%d+$") then
        local itemID = tonumber(key)
        scan.prices[itemID] = data.m
        if PW.isGear(itemID) then scan.gear[key] = data.m end
      end
    end
  end
  built = { at = at, scan = scan }
  return scan
end

-- the newest prices: Pathway's own scan or Auctionator's, whichever is more recent
function PW:PriceData(yield)
  local own = PW:Scan()
  local atrAt = PW:AuctionatorInfo()
  if atrAt and (not own or atrAt > own.at) then
    local atr = PW:AuctionatorScan(yield)
    if atr and next(atr.gear) then return atr end
  end
  if own then own.source = own.source or "Pathway" end
  return own
end

-- is there anything to work with, and how old is it (cheap: no table walk)
function PW:PriceAge()
  local own = PW:Scan()
  local atrAt = PW:AuctionatorInfo()
  if atrAt and (not own or atrAt > own.at) then return atrAt, "Auctionator" end
  if own then return own.at, "Pathway" end
end
