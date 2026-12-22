-- The shopping list (2026-12-04): things to buy on the Auction House, added from the Upgrades panel (an option, or
-- everything being tried on) and from a profession's levelling route. Kept per character in PathwayDB.
-- At the Auction House a "Shopping list" window opens beside it (right of CraftProfit's own shopping list when that
-- is showing) in the game's look: Have / Need / Cost per item, a click searches that item, Search all looks for
-- everything still to buy at once (results fill the AH's own Browse list, cheapest first) and buying happens on the
-- game's own Buy page. On a stackable item's Buy page the quantity still needed is filled in.
-- Folders (user, 2026-12-04): gear from the Upgrades panel goes in "Armor & weapons", a route's materials in a folder
-- for its profession. Each folder has a tick (unticked: left out of the total and of Search all) and opens or closes.
local _, NS = ...
local PW = NS.PW
local call = PW.call
local Widgets = PW.W
local text, setFit, money, qualityHex = Widgets.text, Widgets.setFit, Widgets.money, Widgets.qualityHex
local GREEN, GREY = Widgets.GREEN, Widgets.GREY

local Shop = {}
PW.Shop = Shop

---------------------------------------------------------------------------
-- the list
---------------------------------------------------------------------------
-- entries: { key = "6268" or "6268:12743", id, name, link, need, kind = "gear" | "mat", price (when added), folder }
local function list()
  local cd = PW:CharData()
  cd.shopping = cd.shopping or {}
  return cd.shopping
end
function Shop.List() return list() end

-- folders: gear in one, materials in their profession's (older entries without one: Materials)
local GEAR = "Gear"
Shop.GEAR = GEAR
local function folderOf(e) return e.folder or (e.kind == "mat" and "Materials" or GEAR) end
Shop.FolderOf = folderOf
function Shop.FolderName(name) return name == GEAR and "Armor & weapons" or name end
local function folderState()
  local cd = PW:CharData()
  cd.shopFolders = cd.shopFolders or {}
  return cd.shopFolders
end
function Shop.FolderOn(name) local st = folderState()[name]; return not (st and st.off) end
function Shop.FolderOpen(name) local st = folderState()[name]; return not (st and st.closed) end
local function setState(name, field, v)
  local fs = folderState()
  fs[name] = fs[name] or {}
  fs[name][field] = v or nil
end
function Shop.SetFolderOn(name, on) setState(name, "off", not on); PW:Changed() end
function Shop.ToggleFolderOpen(name) setState(name, "closed", Shop.FolderOpen(name)); Shop.Refresh() end

local function find(key, folder)
  for i, e in ipairs(list()) do if e.key == key and (folder == nil or folderOf(e) == folder) then return e, i end end
end
function Shop.Has(key, folder) return find(tostring(key), folder) ~= nil end

-- add an item; materials add up (two routes needing cloth), gear is one each
function Shop.Add(e)
  if not (e and e.key and e.id) then return end
  e.key = tostring(e.key)
  local folder = e.folder or (e.kind == "mat" and "Materials" or GEAR)
  local have = find(e.key, folder)
  if have then
    if e.kind == "mat" then have.need = (have.need or 0) + (e.need or 1) end
    have.price = e.price or have.price
  else
    local l = list()
    l[#l + 1] = { key = e.key, id = e.id, name = (not PW.IsStandInName(e.name)) and e.name or nil, link = e.link, need = e.need or 1, kind = e.kind or "gear", price = e.price, folder = folder }
  end
  PW:Changed()
end
function Shop.Remove(key, folder)
  local _, i = find(tostring(key), folder)
  if i then table.remove(list(), i) end
  PW:Changed()
end
-- fewer of a material (a route step taken back off); gone at none
function Shop.Reduce(key, folder, qty)
  local e, i = find(tostring(key), folder)
  if not e then return end
  e.need = (e.need or 1) - (qty or 0)
  if e.need <= 0 then table.remove(list(), i) end
  PW:Changed()
end
function Shop.RemoveFolder(name)
  local l = list()
  for i = #l, 1, -1 do if folderOf(l[i]) == name then table.remove(l, i) end end
  folderState()[name] = nil
  PW:Changed()
end
function Shop.Clear()
  PW:CharData().shopping = {}
  PW:CharData().shopFolders = {}
  PW:Changed()
end

-- an upgrade option (from the advice) as a list entry
function Shop.FromUpgrade(u)
  local id = tonumber(tostring(u.key):match("^(%d+)"))
  return { key = u.key, id = id, name = u.d and u.d.name, link = u.d and u.d.link, need = 1, kind = "gear", price = u.price }
end

-- bought on the Auction House but still in the mail (user, 2026-12-04: Have didn't change after buying, as purchases
-- go to the mailbox). Per item: { qty, base = what was in your bags then }; it counts until your bags have grown by
-- that much (mail collected).
local function bagCount(id) return call(C_Item and C_Item.GetItemCount or GetItemCount, id, true) or 0 end
local function mailBook()
  local cd = PW:CharData()
  cd.shopMail = cd.shopMail or {}
  return cd.shopMail
end
local function inMail(id)
  local m = mailBook()[id]
  if not m then return 0 end
  local left = m.qty - math.max(0, bagCount(id) - m.base)
  if left <= 0 then mailBook()[id] = nil return 0 end
  return left
end
Shop.InMail = inMail
function Shop.Bought(id, qty)
  if not (id and qty and qty > 0) then return end
  -- bought all that was still needed: off the list (user 2026-12-06: a player's Silken Thread said "in mailbox" on a
  -- later list, long after she'd used it); less than that: kept, with what's on its way
  local l = list()
  for i = #l, 1, -1 do
    local e = l[i]
    if e.id == id and qty >= math.max(0, (e.need or 1) - bagCount(id) - inMail(id)) then table.remove(l, i) end
  end
  local book = mailBook()
  local m = book[id]
  if m then m.qty = inMail(id) + qty; m.base = bagCount(id) else book[id] = { qty = qty, base = bagCount(id) } end
  PW:Changed()
end

-- what's really in the mailbox, read when it's open: a purchase taken out (and maybe used up) stops counting as
-- "in mailbox" (it was only cleared when the bags were seen to grow by it)
local function syncMail()
  local n = call(GetInboxNumItems)
  if not n then return end
  local inbox = {}
  for i = 1, n do
    for j = 1, (rawget(_G, "ATTACHMENTS_MAX_RECEIVE") or 16) do
      local _, itemId, _, count = call(GetInboxItem, i, j)
      if itemId then inbox[itemId] = (inbox[itemId] or 0) + (count or 1) end
    end
  end
  local book = mailBook()
  for id in pairs(book) do
    if (inbox[id] or 0) > 0 then book[id] = { qty = inbox[id], base = bagCount(id) } else book[id] = nil end
  end
  PW:Changed()
end
Shop.SyncMail = syncMail

-- how many you have: bags and bank, plus bought and still in the mail; gear also counts when worn
local function haveCount(e)
  -- a random-bonus piece ("of the Eagle"): only that very version counts, in the bags, the bank as last seen or worn
  -- (user 2026-12-18 screenshot: Bloodwoven Pads of the Eagle read Got, from another version of the pads; the game's
  -- count is by item, whatever its bonus)
  if e.kind == "gear" and type(e.key) == "string" and e.key:find(":", 1, true) and PW.keyOf and PW.OwnedGear then
    local n = 0
    for _, o in ipairs(PW.OwnedGear()) do if PW.keyOf(o.link) == e.key then n = n + 1 end end
    for slot = 1, 19 do
      local link = call(GetInventoryItemLink, "player", slot)
      if link and PW.keyOf(link) == e.key then n = n + 1 end
    end
    return n + inMail(e.id)
  end
  local n = bagCount(e.id) + inMail(e.id)
  if n == 0 and e.kind == "gear" then
    for slot = 1, 19 do
      local link = call(GetInventoryItemLink, "player", slot)
      local id = link and tonumber(link:match("item:(%d+)"))
      if id == e.id then n = 1 break end
    end
  end
  return n
end

-- the list with what you have, what's missing and what it costs at the last scan's prices
function Shop.Items()
  local scan = PW:PriceData()
  local out, total = {}, 0
  for _, e in ipairs(list()) do
    local have = haveCount(e)
    local missing = math.max(0, (e.need or 1) - have)
    local unit = scan and ((e.kind == "gear" and scan.gear and scan.gear[e.key]) or (scan.prices and scan.prices[e.id])) or e.price
    local cost = unit and unit * missing or nil
    -- a vendor sells it too (user 2026-12-06): its price beside the AH's, and the cheaper one in the total
    local vend = e.kind == "mat" and PW.VendorPrice and PW.VendorPrice(e.id) or nil
    local vcost = vend and vend * missing or nil
    local pay = (cost and vcost) and math.min(cost, vcost) or cost or vcost
    -- a name saved as "item 1234" (the game didn't have the item yet) is looked up again, and kept once known
    if PW.IsStandInName(e.name) then e.name = nil end
    local name = e.name or PW.itemName(e.id)
    if PW.IsStandInName(name) then Shop.waitingNames = true elseif not e.name and e.kind == "mat" then e.name = name end
    local folder = folderOf(e)
    local on = Shop.FolderOn(folder)
    if on then total = total + (pay or 0) end
    out[#out + 1] = { e = e, have = have, missing = missing, unit = unit, cost = cost, name = name, folder = folder, on = on,
      vendor = vend, vcost = vcost, pay = pay }
  end
  return out, total
end
-- what's still to buy, in ticked folders only
function Shop.ToBuy()
  local out = {}
  for _, it in ipairs((Shop.Items())) do if it.missing > 0 and it.on then out[#out + 1] = it end end
  return out
end
-- the folders in order (gear first, then by name), each with its items and what's left to buy
function Shop.Folders()
  local byName, out = {}, {}
  for _, it in ipairs((Shop.Items())) do
    local fo = byName[it.folder]
    if not fo then
      fo = { name = it.folder, label = Shop.FolderName(it.folder), items = {}, cost = 0, toBuy = 0, on = it.on, open = Shop.FolderOpen(it.folder) }
      byName[it.folder] = fo
      out[#out + 1] = fo
    end
    fo.items[#fo.items + 1] = it
    if it.missing > 0 then fo.toBuy = fo.toBuy + 1; fo.cost = fo.cost + (it.pay or 0) end   -- (the cheaper of AH and vendor)
  end
  table.sort(out, function(a, b)
    if (a.name == GEAR) ~= (b.name == GEAR) then return a.name == GEAR end
    return a.label < b.label
  end)
  return out
end

---------------------------------------------------------------------------
-- Auction House searches (the game's own search, so results and buying work as when you type a name)
---------------------------------------------------------------------------
local function showBuyTab(ah)
  local modes = rawget(_G, "AuctionHouseFrameDisplayMode")
  if modes and modes.Buy and ah.displayMode ~= modes.Buy and type(ah.SetDisplayMode) == "function" then
    pcall(ah.SetDisplayMode, ah, modes.Buy)
  end
end

-- suffix gear ("Twilight Cowl of the Sorcerer") is listed under its own item key, which a plain item id doesn't find
-- (Search all showed "None available", 2026-12-04). A search by the full name finds it, and the key it comes back
-- under is remembered (the key's name includes the suffix, as Auctionator also relies on) for Search all.
local function isSuffixGear(e) return e.kind == "gear" and tostring(e.key):find(":") ~= nil end
local function searchName(e)
  if e.kind == "gear" and e.name then return e.name end
  return call(C_Item and C_Item.GetItemInfo or GetItemInfo, e.id) or e.name
end

local function textSearch(name)
  local ah = rawget(_G, "AuctionHouseFrame")
  local bar = ah and ah.SearchBar
  local box = bar and bar.SearchBox
  if not (name and box and type(box.SetText) == "function" and type(bar.StartSearch) == "function") then return false end
  showBuyTab(ah)
  box:SetText(name)
  return (pcall(bar.StartSearch, bar))
end

-- browse results: remember the key each listed entry came back under
local lookup   -- Search all, part way: { queue = entries still to look up, current = entry, t = when asked }
local function learnKeys()
  local AH = rawget(_G, "C_AuctionHouse")
  if not (AH and AH.GetBrowseResults and AH.GetItemKeyInfo) then return end
  local ok, results = pcall(AH.GetBrowseResults)
  if not (ok and type(results) == "table") then return end
  local learned = false
  for _, r in ipairs(results) do
    local k = r.itemKey
    if k then
      local okI, info = pcall(AH.GetItemKeyInfo, k)
      local name = okI and info and info.itemName
      if name then
        for _, e in ipairs(list()) do
          if e.id == k.itemID and isSuffixGear(e) and e.name == name then
            e.itemKey = { itemID = k.itemID, itemLevel = k.itemLevel or 0, itemSuffix = k.itemSuffix or 0, battlePetSpeciesID = k.battlePetSpeciesID or 0 }
            learned = true
          end
        end
      end
    end
  end
  if learned and lookup and lookup.current and lookup.current.itemKey then Shop.ContinueSearchAll() end
end
for _, ev in ipairs({ "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", "AUCTION_HOUSE_BROWSE_RESULTS_ADDED", "ITEM_KEY_ITEM_INFO_RECEIVED" }) do
  PW:On(ev, function() if #list() > 0 then pcall(learnKeys) end end)
end

-- by item key: exactly those items (gear by the key it was found under), never every item whose name contains
-- the word; nil when the client can't, so the caller types the name instead
local function keySearch(todo)
  local ah = rawget(_G, "AuctionHouseFrame")
  local AH = rawget(_G, "C_AuctionHouse")
  if not (AH and AH.SearchForItemKeys and AH.MakeItemKey) then return nil end
  local keys, seen = {}, {}
  for _, it in ipairs(todo) do
    local e, k = it.e, nil
    if e.itemKey then k = e.itemKey
    elseif not isSuffixGear(e) then local ok, made = pcall(AH.MakeItemKey, e.id); k = ok and made or nil end
    local id = k and (k.itemID .. ":" .. (k.itemSuffix or 0) .. ":" .. (k.itemLevel or 0))
    if k and not seen[id] then seen[id] = true; keys[#keys + 1] = k end
  end
  if #keys == 0 then return nil end
  showBuyTab(ah)
  local results = ah.BrowseResultsFrame
  if results and type(results.Reset) == "function" then pcall(results.Reset, results) end
  local sorts = {}
  local E = rawget(_G, "Enum")
  if E and E.AuctionHouseSortOrder then sorts = { { sortOrder = E.AuctionHouseSortOrder.Price, reverseSort = false } } end
  if not pcall(AH.SearchForItemKeys, keys, sorts) then return nil end
  Shop.lastSearched = nil
  return #keys
end

-- one item: by its item key, so "Runecloth" finds Runecloth and not every Runecloth Belt, Bag and Bolt (user
-- 2026-12-19); typed by name only for suffix gear not yet found once (its key comes back from that search)
function Shop.Search(it)
  local ah = rawget(_G, "AuctionHouseFrame")
  if not (ah and ah:IsShown()) then return false end
  lookup = nil
  if it.e.itemKey or not isSuffixGear(it.e) then
    if keySearch({ it }) then Shop.lastSearched = it.e.key return true end
  end
  local ok = textSearch(searchName(it.e))
  Shop.lastSearched = it.e.key
  return ok
end

-- suffix gear not yet found once is looked up by name first, one at a time (a few seconds each at most), then the
-- one search for everything
function Shop.ContinueSearchAll()
  local ah = rawget(_G, "AuctionHouseFrame")
  if not (lookup and ah and ah:IsShown()) then lookup = nil return end
  local nextE = table.remove(lookup.queue, 1)
  if nextE then
    lookup.current, lookup.t = nextE, GetTime()
    Shop.status = "Finding " .. (nextE.name or "item") .. "..."
    textSearch(nextE.name)
    local mine = lookup
    C_Timer.After(4, function()   -- not listed (or the name didn't come back): go on without it
      if lookup == mine and mine.current == nextE then Shop.ContinueSearchAll() end
    end)
  else
    lookup, Shop.status = nil, nil
    local todo = Shop.ToBuy()
    if not keySearch(todo) and todo[1] then Shop.Search(todo[1]) end
  end
  Shop.Refresh()
end

function Shop.SearchAll()
  local ah = rawget(_G, "AuctionHouseFrame")
  if not (ah and ah:IsShown()) then return nil end
  local todo = Shop.ToBuy()
  if #todo == 0 then return nil end
  local queue = {}
  for _, it in ipairs(todo) do if isSuffixGear(it.e) and not it.e.itemKey and it.e.name then queue[#queue + 1] = it.e end end
  if #queue == 0 then lookup = nil return keySearch(todo) or (Shop.Search(todo[1]) and 1 or nil) end
  lookup = { queue = queue }
  C_Timer.After(0, function() Shop.ContinueSearchAll() end)
  return #todo
end

-- a stackable item's Buy page: fill in how many are still needed (applied again on each results update for a few
-- seconds, as the game sets the quantity itself when its results arrive)
local applying
local function applyQuantity()
  local ah = rawget(_G, "AuctionHouseFrame")
  local frame = ah and ah.CommoditiesBuyFrame
  local display = frame and frame.BuyDisplay
  if not (display and ah:IsShown()) then return end
  local okID, itemID = pcall(function() return display:GetItemID() end)
  if not (okID and itemID) then return end
  local now = GetTime()
  if not applying or applying.id ~= itemID then
    applying = nil
    for _, it in ipairs(Shop.ToBuy()) do   -- the same material in two folders: both amounts
      if it.e.id == itemID and it.e.kind == "mat" then
        applying = applying or { id = itemID, qty = 0, t = now }
        applying.qty = applying.qty + it.missing
      end
    end
    if not applying then return end
  elseif now - applying.t > 10 then
    return
  end
  local qty = applying.qty
  C_Timer.After(0, function()
    local mixin = rawget(_G, "AuctionHouseFrameMixin")
    local ev = mixin and mixin.Event and mixin.Event.CommoditiesQuantitySelectionChanged
    if ev and type(ah.TriggerEvent) == "function" then pcall(ah.TriggerEvent, ah, ev, qty)
    elseif type(display.SetQuantitySelected) == "function" then pcall(display.SetQuantitySelected, display, qty) end
  end)
end
for _, ev in ipairs({ "COMMODITY_SEARCH_RESULTS_RECEIVED", "COMMODITY_SEARCH_RESULTS_UPDATED" }) do
  PW:On(ev, function() if #list() > 0 then pcall(applyQuantity) end end)
end
-- what you buy: a stack (commodities) by the item and amount asked for; gear by the listing bought.
-- 2026-12-05 (user: bought gear with Buyout, the list didn't change): three ways in, whichever the Forever client
-- gives: the bid hook + AUCTION_HOUSE_PURCHASE_COMPLETED, the commodity hooks + COMMODITY_PURCHASE_SUCCEEDED, and the
-- game's own "You won an auction for X" chat line (matched to the list by name). A purchase counts once: a second
-- way in for the same item within a few seconds is the same purchase. What happens is logged (PathwayDB.ahLog, last
-- 40; /pw ahlog) so a way that never fires can be seen.
local buying, bids, lastBought = nil, {}, {}
local function ahLog(...)
  if not PathwayDB then return end
  PathwayDB.ahLog = PathwayDB.ahLog or {}
  local parts = {}
  for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
  table.insert(PathwayDB.ahLog, date("%H:%M:%S") .. " " .. table.concat(parts, " "))
  while #PathwayDB.ahLog > 40 do table.remove(PathwayDB.ahLog, 1) end
end
Shop.Log = ahLog
local function bought(id, qty, via)
  local t = GetTime()
  if lastBought[id] and t - lastBought[id] < 5 then ahLog("same purchase again via", via, id) return end
  lastBought[id] = t
  ahLog("bought", id, "x" .. qty, "via", via)
  Shop.Bought(id, qty)
end
-- the item on the buy page, however this client exposes it
local function buyPageItem()
  local ah = rawget(_G, "AuctionHouseFrame")
  local bf = ah and ah.ItemBuyFrame
  if not bf then return nil end
  local tries = {
    function() return bf:GetItemKey() end,
    function() return bf.itemKey end,
    function() return bf.ItemDisplay and bf.ItemDisplay:GetItemKey() end,
    function() return bf.ItemDisplay and bf.ItemDisplay.itemKey end,
  }
  for _, f in ipairs(tries) do
    local ok, key = pcall(f)
    if ok and type(key) == "table" and key.itemID then return key.itemID end
  end
end
local AHapi = rawget(_G, "C_AuctionHouse")
if AHapi and hooksecurefunc then
  for _, fn in ipairs({ "StartCommoditiesPurchase", "ConfirmCommoditiesPurchase" }) do
    if type(AHapi[fn]) == "function" then
      hooksecurefunc(AHapi, fn, function(itemID, quantity) buying = { id = itemID, qty = quantity }; ahLog(fn, itemID, quantity) end)
    end
  end
  if type(AHapi.PlaceBid) == "function" then
    hooksecurefunc(AHapi, "PlaceBid", function(auctionID, amount)
      local id = buyPageItem()
      if id then bids[auctionID] = id end
      ahLog("PlaceBid", auctionID, amount, "item", id)
    end)
  end
end
PW:On("COMMODITY_PURCHASE_SUCCEEDED", function()
  applying = nil
  ahLog("COMMODITY_PURCHASE_SUCCEEDED", buying and buying.id)
  if buying then bought(buying.id, buying.qty, "commodity"); buying = nil end
  PW:Changed()
end)
PW:On("COMMODITY_PURCHASE_FAILED", function() ahLog("COMMODITY_PURCHASE_FAILED"); buying = nil end)
PW:On("AUCTION_HOUSE_PURCHASE_COMPLETED", function(auctionID)   -- PW:On passes the event's values, no name first
  local id = bids[auctionID]
  ahLog("AUCTION_HOUSE_PURCHASE_COMPLETED", auctionID, "item", id)
  if id then bids[auctionID] = nil; bought(id, 1, "bid") end
end)
-- the game's message when an auction is yours ("You won an auction for %s"), matched to the list by name
local wonPattern
do
  local fmt = rawget(_G, "ERR_AUCTION_WON_S")
  if type(fmt) == "string" and fmt:find("%s", 1, true) then
    wonPattern = "^" .. fmt:gsub("([%^%$%(%)%.%[%]%*%+%-%?])", "%%%1"):gsub("%%s", "(.+)") .. "$"
  end
end
PW:On("CHAT_MSG_SYSTEM", function(msg)
  if not (wonPattern and type(msg) == "string") then return end
  local name = msg:match(wonPattern)
  if not name then return end
  name = name:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h%[?(.-)%]?|h", "%1")
  ahLog("won message", name)
  local lname = name:lower()
  for _, e in ipairs(list()) do
    local en = (e.name or (PW.itemName and PW.itemName(e.id)) or ""):lower()
    if en == lname then
      -- a stack: the amount from the commodity hook if it was this item; otherwise gear, one
      local qty = (buying and buying.id == e.id and buying.qty) or (e.kind ~= "mat" and 1) or nil
      if qty then bought(e.id, qty, "message") else ahLog("won message for a material without its amount", e.id) end
      return
    end
  end
end)

---------------------------------------------------------------------------
-- the window at the Auction House
---------------------------------------------------------------------------
local ROWS, ROW_H = 12, 24
local f, rows, totalText, searchAllBtn, clearBtn, emptyText
local scroll = 0   -- rows scrolled past (mouse wheel)

local function place()
  local ah = rawget(_G, "AuctionHouseFrame")
  if not (f and ah) then return end
  f:ClearAllPoints()
  -- right of CraftProfit's shopping list when that is open (both would otherwise sit right of the AH; the user
  -- preferred side by side to stacked, 2026-12-04)
  local cp = rawget(_G, "CraftProfitShoppingFrame")
  if type(cp) == "table" and cp.IsShown and cp:IsShown() then
    f:SetPoint("TOPLEFT", cp, "TOPRIGHT", 4, 0)
  else
    f:SetPoint("TOPLEFT", ah, "TOPRIGHT", 4, 0)
  end
end

local function build()
  local ah = rawget(_G, "AuctionHouseFrame")
  if f or not ah then return f end
  local tmpl
  f, tmpl = Widgets.tryCreate("Frame", "PathwayShopFrame", ah, { "PortraitFrameTemplate", "ButtonFrameTemplate", "BasicFrameTemplateWithInset" })
  f:SetSize(424, 126 + ROWS * ROW_H)   -- (424: the Vendor column)
  f:SetClampedToScreen(true)
  f:EnableMouse(true)
  if Widgets.tbl(f.Inset) then f.Inset:Hide() end
  if ButtonFrameTemplate_HideButtonBar then pcall(ButtonFrameTemplate_HideButtonBar, f) end
  if f.SetTitle then pcall(f.SetTitle, f, "Pathway shopping list")
  else local t = text(f, "GameFontNormal", "CENTER"); t:SetPoint("TOP", 0, -6); t:SetText("Pathway shopping list") end
  if not tmpl then local bg = f:CreateTexture(nil, "BACKGROUND"); bg:SetAllPoints(); bg:SetColorTexture(0.06, 0.05, 0.04, 0.96) end
  local portrait = (Widgets.tbl(f.PortraitContainer) and f.PortraitContainer.portrait) or f.portrait
  local icon = Widgets.ICON_PATH .. "INV_Misc_Note_01"
  if not (f.SetPortraitToAsset and pcall(f.SetPortraitToAsset, f, icon)) and portrait and portrait.SetTexture then portrait:SetTexture(icon) end
  -- the list in an inset box, with column headings
  local box = Widgets.tryCreate("Frame", nil, f, { "InsetFrameTemplate" })
  box:SetPoint("TOPLEFT", 10, -76); box:SetPoint("BOTTOMRIGHT", -10, 58)
  local function head(label, x, w, justify)
    local h = text(f, "GameFontNormalSmall", justify or "LEFT"); h:SetPoint("BOTTOMLEFT", box, "TOPLEFT", x, 3); h:SetWidth(w); h:SetText(label)
  end
  head("Item", 8, 150); head("Have", 176, 34, "RIGHT"); head("Buy", 214, 34, "RIGHT"); head("AH cost", 250, 64, "RIGHT"); head("Vendor", 316, 60, "RIGHT")
  rows = {}
  for i = 1, ROWS do
    local r = CreateFrame("Button", nil, box)
    r:SetHeight(ROW_H - 2)
    r:SetPoint("TOPLEFT", 4, -4 - (i - 1) * ROW_H); r:SetPoint("RIGHT", box, "RIGHT", -4, 0)
    r.hl = r:CreateTexture(nil, "HIGHLIGHT"); r.hl:SetAllPoints(); r.hl:SetColorTexture(1, 1, 1, 0.08)
    r.sel = r:CreateTexture(nil, "BACKGROUND"); r.sel:SetAllPoints(); r.sel:SetColorTexture(1, 0.82, 0, 0.12)
    r.icon = r:CreateTexture(nil, "ARTWORK"); r.icon:SetSize(18, 18); r.icon:SetPoint("LEFT", 2, 0)
    r.name = text(r, "GameFontHighlightSmall"); r.name:SetPoint("LEFT", r.icon, "RIGHT", 5, 0); r.name:SetWidth(142)
    r.have = text(r, "GameFontHighlightSmall", "RIGHT"); r.have:SetPoint("LEFT", 168, 0); r.have:SetWidth(34)
    r.need = text(r, "GameFontHighlightSmall", "RIGHT"); r.need:SetPoint("LEFT", 206, 0); r.need:SetWidth(34)
    r.cost = text(r, "GameFontHighlightSmall", "RIGHT"); r.cost:SetPoint("LEFT", 242, 0); r.cost:SetWidth(64)
    r.vend = text(r, "GameFontHighlightSmall", "RIGHT"); r.vend:SetPoint("LEFT", 308, 0); r.vend:SetWidth(60)
    r.del = CreateFrame("Button", nil, r, "UIPanelCloseButton")
    r.del:SetSize(20, 20); r.del:SetPoint("RIGHT", 2, 0)
    r.del:SetScript("OnClick", function(self)
      local p = self:GetParent()
      if p.folder then Shop.RemoveFolder(p.folder.name)
      elseif p.it then Shop.Remove(p.it.e.key, p.it.folder) end
    end)
    -- a folder's row: its tick, then its name (click: open or close it)
    r.check = Widgets.tryCreate("CheckButton", nil, r, { "UICheckButtonTemplate" })
    r.check:SetSize(22, 22); r.check:SetPoint("LEFT", -1, 0)
    r.check:SetScript("OnClick", function(self)
      local p = self:GetParent()
      if p.folder then Shop.SetFolderOn(p.folder.name, self:GetChecked() and true or false) end
    end)
    r.check:SetScript("OnEnter", function(self)
      PW.TipOwner(self, f)
      GameTooltip:SetText("Buy this folder")
      GameTooltip:AddLine("Unticked: kept, but left out of the total and Search all.", .9, .9, .9, true)
      GameTooltip:Show()
    end)
    r.check:SetScript("OnLeave", function() GameTooltip:Hide() end)
    r.fold = text(r, "GameFontNormalSmall"); r.fold:SetPoint("LEFT", 24, 0); r.fold:SetWidth(200)
    r:SetScript("OnClick", function(self)
      if self.folder then Shop.ToggleFolderOpen(self.folder.name)
      elseif self.it then Shop.Search(self.it); Shop.Refresh() end
    end)
    r:SetScript("OnEnter", function(self)
      if self.folder then
        PW.TipOwner(self, f)
        GameTooltip:SetText(self.folder.label)
        GameTooltip:Show()   -- (what a click does is plain: user 2026-12-18)
        return
      end
      if not self.it then return end
      PW.TipOwner(self, f)
      if self.it.e.link then pcall(GameTooltip.SetHyperlink, GameTooltip, self.it.e.link) else GameTooltip:SetText(self.it.name) end
      -- (Have and Need are its columns: only what the list asks for in all; user 2026-12-07)
      GameTooltip:AddLine(("Needed: %d"):format(self.it.e.need or 1), 1, 1, 1)
      if self.mail then GameTooltip:AddLine(self.mail .. " in your mailbox (counted)", .4, 1, .4, true) end
      local it = self.it
      if it.vendor and it.missing > 0 then
        local cheaper = not it.cost or it.vcost < it.cost
        GameTooltip:AddLine(("Vendor: %s each%s"):format(money(it.vendor),
          cheaper and (it.cost and ", cheaper than the AH" or "") or ", the AH is cheaper"),
          cheaper and .4 or .9, cheaper and 1 or .9, cheaper and .4 or .9, true)
      end
      GameTooltip:AddLine(self.it.missing > 0 and "Click to search the AH" or "You have enough", .7, .7, .7, true)
      GameTooltip:Show()
      PW.CompareAway(GameTooltip, f)
    end)
    r:SetScript("OnUpdate", function(self) if GameTooltip:IsOwned(self) then PW.CompareAway(GameTooltip, f) end end)
    r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    rows[i] = r
  end
  if box.EnableMouseWheel then box:EnableMouseWheel(true) end
  box:SetScript("OnMouseWheel", function(_, delta) scroll = math.max(0, scroll - delta * 3); Shop.Refresh() end)
  emptyText = text(box, "GameFontDisable", "CENTER"); emptyText:SetPoint("CENTER")
  emptyText:SetText("Nothing on the list. Add items from the Upgrades panel or a profession route.")
  emptyText:SetWidth(300); emptyText:SetWordWrap(true)
  totalText = text(f, "GameFontNormal"); totalText:SetPoint("BOTTOMLEFT", 16, 38); totalText:SetPoint("RIGHT", f, "RIGHT", -16, 0)
  searchAllBtn = Widgets.button(f, 140, 22, "Search all"); searchAllBtn:SetPoint("BOTTOMLEFT", 12, 10)
  searchAllBtn:SetScript("OnClick", function() Shop.SearchAll(); Shop.Refresh() end)
  clearBtn = Widgets.button(f, 110, 22, "Clear list"); clearBtn:SetPoint("BOTTOMRIGHT", -12, 10)
  clearBtn:SetScript("OnClick", function() Shop.Clear() end)
  f:Hide()
  return f
end

function Shop.Refresh()
  if not (f and f:IsShown()) then return end
  local items, total = Shop.Items()
  -- the rows: each folder, then its items while it's open
  local view = {}
  for _, fo in ipairs(Shop.Folders()) do
    view[#view + 1] = { folder = fo }
    if fo.open then for _, it in ipairs(fo.items) do view[#view + 1] = { it = it } end end
  end
  scroll = math.max(0, math.min(scroll, #view - ROWS))
  local more = math.max(0, #view - ROWS - scroll)
  local toBuy = #Shop.ToBuy()
  for i, r in ipairs(rows) do
    local v = view[i + scroll]
    r.it, r.folder = v and v.it, v and v.folder
    if v and v.folder then
      local fo = v.folder
      r.icon:Hide(); r.name:Hide(); r.have:SetText(""); r.need:SetText(""); r.vend:SetText("")
      r.check:Show(); r.check:SetChecked(fo.on)
      r.fold:Show()
      setFit(r.fold, (fo.open and "- " or "+ ") .. (fo.on and "" or GREY) .. fo.label .. (fo.on and "" or "|r") .. GREY .. "  (" .. #fo.items .. ")|r")
      setFit(r.cost, fo.toBuy == 0 and (GREEN .. "Got all|r") or (fo.on and money(fo.cost) or (GREY .. money(fo.cost) .. "|r")))
      r.sel:SetShown(false)
      r:Show()
    elseif v then
      local it = v.it
      local done = it.missing == 0
      r.check:Hide(); r.fold:Hide(); r.name:Show(); r.icon:Show()
      r.icon:ClearAllPoints(); r.icon:SetPoint("LEFT", 14, 0)
      r.name:SetWidth(130)
      r.icon:SetTexture(call(C_Item and C_Item.GetItemIconByID or GetItemIcon, it.e.id) or 134400)
      r.icon:SetDesaturated(done or not it.on)
      local q = it.e.link and select(3, call(C_Item and C_Item.GetItemInfo or GetItemInfo, it.e.link))
      -- a long name: smaller first, then without "Pattern: " (the icon says what it is; user 2026-12-07)
      local function nm(n) return (done or not it.on) and (GREY .. n .. "|r") or (qualityHex(q) .. n .. "|r") end
      local bare = it.name:gsub("^%a+: ", "")
      if not setFit(r.name, nm(it.name), bare ~= it.name) and bare ~= it.name then setFit(r.name, nm(bare)) end
      local mail = inMail(it.e.id)
      r.have:SetText((done and GREEN or "") .. it.have .. (done and "|r" or "")); r.need:SetText(done and (GREY .. "-|r") or it.missing)   -- still to buy (user 2026-12-06: "Need 20" read as buy 20 with 26 in her bags)
      r.mail = mail > 0 and mail or nil
      setFit(r.cost, done and (GREEN .. (mail > 0 and "Got (mail)" or "Got") .. "|r") or (it.cost and ((it.on and "" or GREY) .. money(it.cost) .. (it.on and "" or "|r")) or GREY .. "?|r"))
      -- the vendor's, green where it's cheaper than the AH (or the AH has none)
      local vCheaper = it.vcost and (not it.cost or it.vcost < it.cost)
      setFit(r.vend, (done or not it.vcost) and (GREY .. "-|r") or (((vCheaper and it.on) and GREEN or GREY) .. money(it.vcost) .. "|r"))
      r.sel:SetShown(Shop.lastSearched == it.e.key)
      r:Show()
    else
      r:Hide()
    end
  end
  emptyText:SetShown(#items == 0)
  totalText:SetText((#items == 0 and "") or Shop.status or ("Still to buy (ticked folders): " .. money(total)
    .. (more > 0 and ("   " .. GREY .. "(scroll: " .. more .. " more)|r") or "")))
  searchAllBtn:SetEnabled(toBuy > 0)
  clearBtn:SetEnabled(#items > 0)
end

function Shop.Show()
  if not build() then return end
  place()
  f:Show()
  Shop.Refresh()
end
function Shop.Hide() if f then f:Hide() end end
function Shop.Toggle() if f and f:IsShown() then Shop.Hide() else Shop.Show() end end
function Shop.IsShown() return f ~= nil and f:IsShown() end

-- opens with the Auction House whenever the list has something in a ticked folder, "Got all" included (user
-- 2026-12-06: a player added Guardian Gloves' materials, then had them all, and the list just didn't show; it opened only
-- when something was still to buy); re-placed a moment later, as CraftProfit opens its own list on the same event
PW:On("AUCTION_HOUSE_SHOW", function()
  local any = false
  for _, it in ipairs((Shop.Items())) do if it.on then any = true break end end
  if any then
    Shop.Show()
    C_Timer.After(0.2, function() place() end)
  end
end)
PW:On("AUCTION_HOUSE_CLOSED", function() lookup, Shop.status = nil, nil; Shop.Hide() end)
PW:On("BAG_UPDATE_DELAYED", function() Shop.Refresh() end)
PW:On("MAIL_INBOX_UPDATE", function() syncMail() end)
PW:On("MAIL_CLOSED", function() syncMail() end)
PW:OnChange(function() Shop.Refresh() end)

-- names arriving after the list was drawn: drawn again (once per burst)
local namesQueued = false
PW:On("GET_ITEM_INFO_RECEIVED", function()
  if not Shop.waitingNames or namesQueued then return end
  namesQueued = true
  C_Timer.After(0.3, function() namesQueued = false; Shop.waitingNames = false; pcall(Shop.Refresh) end)
end)
