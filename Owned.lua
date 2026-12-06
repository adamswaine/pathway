-- Gear you own but aren't wearing: your bags now, and your bank as it was when you last opened it.
-- 2026-12-05 (user): wearing the AoE set, Pathway compared the Dungeon set's upgrades with the AoE legs and offered a
-- pair worse than the Dungeon legs in the bags. Gear.lua now compares each set with the best item you own for it.
local _, NS = ...
local PW = NS.PW
local call = PW.call

local function numSlots(bag)
  return call(C_Container and C_Container.GetContainerNumSlots or GetContainerNumSlots, bag) or 0
end
local function linkAt(bag, slot)
  return call(C_Container and C_Container.GetContainerItemLink or GetContainerItemLink, bag, slot)
end
-- weapons and armour only (the rest of Gear.lua's checks happen when scoring)
local function isGearLink(link)
  local id = tonumber(tostring(link):match("item:(%d+)"))
  if not id then return false end
  local _, _, _, equipLoc, _, classID = call(C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant, id)
  return (classID == 2 or classID == 4) and equipLoc ~= nil and equipLoc ~= ""
end
local function readBags(list, out, where)
  for _, bag in ipairs(list) do
    for slot = 1, numSlots(bag) do
      local link = linkAt(bag, slot)
      if link and isGearLink(link) then out[#out + 1] = { link = link, where = where } end
    end
  end
end

local function carriedBags()
  local l = {}
  for b = 0, (NUM_BAG_SLOTS or 4) do l[#l + 1] = b end
  return l
end
-- the bank: the classic layout (-1, then the bank bag slots after the carried bags) and any Enum.BagIndex entry
-- named for the bank (newer clients' bank tabs); not the account bank
local function bankBags()
  local l, seen = {}, {}
  local function add(b) if type(b) == "number" and not seen[b] then seen[b] = true; l[#l + 1] = b end end
  add(BANK_CONTAINER or -1)
  local last = NUM_BAG_SLOTS or 4
  for b = last + 1, last + (NUM_BANKBAGSLOTS or 7) do add(b) end
  if Enum and type(Enum.BagIndex) == "table" then
    for name, v in pairs(Enum.BagIndex) do
      if type(name) == "string" and name:find("Bank") and not name:find("Account") then add(v) end
    end
  end
  return l
end

-- every piece of gear in your bags, and in your bank as last seen: { link, where = "bags" | "bank" }
function PW.OwnedGear()
  local out = {}
  readBags(carriedBags(), out, "bags")
  for _, link in ipairs(PW:CharData().bankGear or {}) do out[#out + 1] = { link = link, where = "bank" } end
  return out
end

-- the bank, read while it's open; kept per character for when it isn't
local function readBank(quiet)
  local found = {}
  readBags(bankBags(), found, "bank")
  local links = {}
  for _, o in ipairs(found) do links[#links + 1] = o.link end
  -- nothing readable (the bank's contents not sent yet): keep the last copy rather than forgetting it all
  if #links == 0 and numSlots(BANK_CONTAINER or -1) == 0 then return end
  PW:CharData().bankGear = links
  PW:CharData().bankAt = time()   -- for the "Bank seen ..." label on the Upgrades tab (user 2026-12-05)
  if not quiet and PW.UpgradesOnScreen and PW.UpgradesOnScreen() then PW:Recompute() end
end
-- the bank's own slots say when they change; its bags only fire BAG_UPDATE, so while it's open those are read too
-- (review 2026-12-05: gear taken out of a bank bag counted twice, in the bags and the saved bank list)
local bankOpen = false
PW:On("BANKFRAME_OPENED", function() bankOpen = true; readBank() end)
PW:On("BANKFRAME_CLOSED", function() bankOpen = false end)
PW:On("PLAYERBANKSLOTS_CHANGED", function() readBank() end)
-- bags changed: work the upgrades out again only if the gear in them did (looting cloth needn't)
local lastSig
function PW.OwnedSignature()
  local parts = {}
  for _, o in ipairs(PW.OwnedGear()) do parts[#parts + 1] = o.where:sub(1, 2) .. o.link end
  table.sort(parts)
  return table.concat(parts, ",")
end
PW:On("BAG_UPDATE_DELAYED", function()
  if bankOpen then readBank(true) end   -- (the check below works the upgrades out if anything moved)
  local sig = PW.OwnedSignature()
  if sig == lastSig then return end
  lastSig = sig
  if PW.UpgradesOnScreen and PW.UpgradesOnScreen() then PW:Recompute() end
end)
