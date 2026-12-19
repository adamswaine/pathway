-- Marking vendors and quest givers on the map (2026-12-04). Each marked place gets a Pathway pin on the world map, a
-- diamond in its source's colour, until you have the item or right-click it. The game's own waypoint (C_Map.SetUserWaypoint: its pin,
-- with the arrow and distance on screen) is set only when you click a diamond, and our diamond hides while the game's
-- waypoint sits on it (user, 2026-12-04: both at once, the game's pin and ours, was confusing). Kept per character.
local _, NS = ...
local PW = NS.PW
local call = PW.call

local P = {}
PW.Pins = P

local function pins()
  local cd = PW:CharData()
  cd.pins = cd.pins or {}
  return cd.pins
end
function P.List() return pins() end
function P.Has(key) return pins()[tostring(key)] ~= nil end

-- the game's waypoint and its arrow, where the map allows one
local function waypoint(p)
  local api = rawget(_G, "C_Map")
  local maker = rawget(_G, "UiMapPoint")
  if not (api and type(api.SetUserWaypoint) == "function" and p.map and maker and maker.CreateFromCoordinates) then return false end
  if type(api.CanSetUserWaypointOnMap) == "function" then
    local ok, can = pcall(api.CanSetUserWaypointOnMap, p.map)
    if ok and can == false then return false end
  end
  local okP, point = pcall(maker.CreateFromCoordinates, p.map, p.x / 100, p.y / 100)
  if not (okP and point) then return false end
  local ok, set = pcall(api.SetUserWaypoint, point)
  if not ok or set == false then return false end
  local track = rawget(_G, "C_SuperTrack")
  if track and type(track.SetSuperTrackedUserWaypoint) == "function" then pcall(track.SetSuperTrackedUserWaypoint, true) end
  return true
end
P.Waypoint = waypoint

-- u: an upgrade option with a source (u.src from PW.World)
function P.Mark(u)
  local s = u and u.src
  if not (s and s.map and s.x) then return false end
  local p = { map = s.map, x = s.x, y = s.y, kind = s.kind, item = u.d and u.d.name, icon = u.d and u.d.icon,
    id = u.id or tonumber(tostring(u.key):match("^(%d+)")), who = s.kind == "quest" and s.giver or s.name, quest = s.kind == "quest" and s.name or nil,
    qid = s.kind == "quest" and tonumber(s.quest) or nil,   -- (the tracker's chain under it, 2026-12-18)
    zone = s.zone, dungeon = s.dungeon, fdb = s.fdb or nil,
    -- a trainer: what it's for, so the pin goes once that's done (prof and cap: a rank; spell: a recipe)
    prof = u.prof, cap = u.cap, spell = u.spell }
  pins()[tostring(u.key)] = p
  local what = (p.kind == "trainer" and "Trainer") or (p.kind == "vendor" and "Vendor") or (p.kind == "drop" and (p.dungeon and (p.dungeon .. " entrance (" .. (p.who or "?") .. ")") or "Where it drops")) or "Quest giver"
  PW:Print(("%s marked on your map with a diamond: %s%s. Click the diamond for an arrow on screen."):format(what,
    p.dungeon and "" or (p.who or "?"), p.zone and ((p.dungeon and "" or ", ") .. p.zone) or ""))
  P.Draw()
  PW:Changed()
  return true
end
function P.Remove(key)
  pins()[tostring(key)] = nil
  P.Draw()
  PW:Changed()
end

-- pins for items you now have go
local function owned(p)
  if not p.id then return false end
  if (call(C_Item and C_Item.GetItemCount or GetItemCount, p.id, true) or 0) > 0 then return true end
  for slot = 1, 19 do
    local link = call(GetInventoryItemLink, "player", slot)
    if link and tonumber(link:match("item:(%d+)")) == p.id then return true end
  end
  return false
end
-- a trainer's pin goes once you've done what it was for (a friend, 2026-12-10: a Mining trainer's diamond came back at
-- every log in; once he'd learned Mining its row and button were gone, so nothing took it off): the profession learned
-- or its rank trained (your cap past the one it was marked at), or the recipe learned. Older pins say only in their key:
-- "trainer:<profession>[:<cap>]", "recipetrainer:<spell>".
local function maxSkill(name)
  for _, pr in ipairs(PW.MyProfessions and PW:MyProfessions() or {}) do if pr.name == name then return pr.max or 0 end end
end
local function trained(key, p)
  local prof, cap = p.prof, p.cap
  if not prof then
    local n, c = tostring(key):match("^trainer:([^:]+):?(%d*)$")
    prof, cap = n, tonumber(c)
  end
  if prof and cap then
    local max = maxSkill(prof)
    return max ~= nil and max > cap
  end
  local spell = p.spell or tonumber(tostring(key):match("^recipetrainer:(%d+)$"))
  if spell then return call(IsPlayerSpell, spell) and true or false end
  return false
end
local function tidy()
  local gone = false
  for key, p in pairs(pins()) do
    if owned(p) or (p.kind == "trainer" and trained(key, p)) then pins()[key] = nil; gone = true end
  end
  if gone then P.Draw(); PW:Changed() end
end
P.Tidy = tidy
PW:On("BAG_UPDATE_DELAYED", tidy)
PW:On("PLAYER_EQUIPMENT_CHANGED", tidy)
PW:On("SKILL_LINES_CHANGED", tidy)
PW:On("LEARNED_SPELL_IN_TAB", tidy)
PW:On("PLAYER_ENTERING_WORLD", tidy)

---------------------------------------------------------------------------
-- the pins on the world map
---------------------------------------------------------------------------
local frames = {}
-- the game's diamond raid marker, greyed and tinted: unlike any other map icon (user, 2026-12-04); its colour says
-- what it leads to, the same as in the Key (user 2026-12-13: PW.W.SRC_COLOR, a trainer green)
local DIAMOND = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_3"

-- whether the game's own waypoint sits on this pin (then the game's pin shows there and ours steps aside)
local function isWaypoint(p)
  local api = rawget(_G, "C_Map")
  if not (api and type(api.HasUserWaypoint) == "function" and type(api.GetUserWaypoint) == "function") then return false end
  local okH, has = pcall(api.HasUserWaypoint)
  if not (okH and has) then return false end
  local ok, wp = pcall(api.GetUserWaypoint)
  if not (ok and type(wp) == "table" and wp.uiMapID == p.map and wp.position) then return false end
  local x, y = wp.position.x, wp.position.y
  if type(wp.position.GetXY) == "function" then x, y = wp.position:GetXY() end
  return x and y and math.abs(x - p.x / 100) < 0.002 and math.abs(y - p.y / 100) < 0.002 or false
end
P.IsWaypoint = isWaypoint
local function canvas()
  local wm = rawget(_G, "WorldMapFrame")
  local sc = wm and wm.ScrollContainer
  return wm, sc, sc and sc.Child
end

-- where a pin sits on the map being shown (0-1), also on the continent and other maps that contain its zone
local function position(p, mapID)
  if p.map == mapID then return p.x / 100, p.y / 100 end
  local api = rawget(_G, "C_Map")
  local vec = rawget(_G, "CreateVector2D")
  if not (api and vec and api.GetWorldPosFromMapPos and api.GetMapPosFromWorldPos) then return nil end
  local ok, continent, world = pcall(api.GetWorldPosFromMapPos, p.map, vec(p.x / 100, p.y / 100))
  if not (ok and continent and world) then return nil end
  local ok2, onMap, pos = pcall(api.GetMapPosFromWorldPos, continent, world, mapID)
  if not (ok2 and onMap == mapID and pos) then return nil end
  local x, y = pos.x, pos.y
  if type(pos.GetXY) == "function" then x, y = pos:GetXY() end
  if x and y and x >= 0 and x <= 1 and y >= 0 and y <= 1 then return x, y end
end

-- a pin keeps the same size on screen at any zoom: its scale undoes the map canvas's own (its real, effective scale:
-- the zoom level the map reports can be out of step for a moment, 2026-12-04: a clicked pin drew ~10 times too big),
-- and its place is set in its own scale. Checked each frame while the map is open (a few pins: cheap); only moved
-- when the scale or canvas size changed.
local function placePin(f)
  local _, _, child = canvas()
  if not (child and f.px) then return end
  local ui = (UIParent and UIParent.GetEffectiveScale and UIParent:GetEffectiveScale()) or 1
  local ce = child:GetEffectiveScale() or 1
  local s = (ce > 0 and ui > 0) and (ui / ce) or 1
  local w, h = child:GetWidth() or 0, child:GetHeight() or 0
  -- compared as numbers: no text built each frame (garbage)
  if f.placedS == s and f.placedW == w and f.placedH == h then return end
  f.placedS, f.placedW, f.placedH = s, w, h
  f:SetScale(s)
  f:ClearAllPoints()
  f:SetPoint("CENTER", child, "TOPLEFT", f.px * w / s, -f.py * h / s)
end
P.placePin = placePin

local function pinFrame(i, parent)
  local f = frames[i]
  if f then f:SetParent(parent); return f end
  f = CreateFrame("Button", nil, parent)
  f:SetSize(20, 20)
  f:SetFrameStrata("HIGH")
  f.shadow = f:CreateTexture(nil, "BACKGROUND"); f.shadow:SetPoint("CENTER"); f.shadow:SetSize(26, 26)
  f.shadow:SetTexture(DIAMOND); f.shadow:SetVertexColor(0, 0, 0, 0.7)
  if f.shadow.SetDesaturated then f.shadow:SetDesaturated(true) end
  f.icon = f:CreateTexture(nil, "ARTWORK"); f.icon:SetAllPoints()
  f.icon:SetTexture(DIAMOND)
  if f.icon.SetDesaturated then f.icon:SetDesaturated(true) end
  f.hl = f:CreateTexture(nil, "HIGHLIGHT"); f.hl:SetAllPoints(); f.hl:SetTexture(DIAMOND); f.hl:SetBlendMode("ADD")
  f.hl:SetVertexColor(1, 1, 1, 0.4)
  f:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  f:SetScript("OnClick", function(self, button)
    if not self.key then return end
    if button == "RightButton" then P.Remove(self.key) else
      local p = pins()[self.key]
      if p and waypoint(p) then
        PW:Print("the arrow on screen now points to " .. (p.who or "it") .. ".")
        P.Draw()   -- the game's pin shows there now; ours steps aside
      end
    end
  end)
  f:SetScript("OnEnter", function(self)
    local p = self.key and pins()[self.key]
    if not p then return end
    PW.TipOwner(self)
    GameTooltip:SetText("Pathway: " .. (p.item or "waypoint"))
    if p.kind == "trainer" then GameTooltip:AddLine("Trainer: " .. (p.who or "a trainer") .. (p.zone and (", " .. p.zone) or ""), 1, 1, 1, true)
    elseif p.kind == "vendor" then GameTooltip:AddLine("Sold by " .. (p.who or "a vendor"), 1, 1, 1, true)
    elseif p.kind == "drop" then GameTooltip:AddLine("Dropped by " .. (p.who or "a creature") .. (p.dungeon and (" in " .. p.dungeon .. " (entrance)") or ""), 1, 1, 1, true)
    else GameTooltip:AddLine("Reward from " .. (p.quest or "a quest") .. (p.who and (", given by " .. p.who) or ""), 1, 1, 1, true) end
    if p.fdb then GameTooltip:AddLine(PW.W.FDB_CREDIT, .6, .6, .6, true) end   -- its terms
    GameTooltip:AddLine("Click: arrow. Right-click: remove.", .7, .7, .7, true)
    GameTooltip:Show()
  end)
  f:SetScript("OnLeave", function() GameTooltip:Hide() end)
  f:SetScript("OnUpdate", placePin)
  frames[i] = f
  return f
end

function P.Draw()
  for _, f in ipairs(frames) do f:Hide() end
  local wm, sc, child = canvas()
  if not (wm and child and wm:IsShown() and type(wm.GetMapID) == "function") then return end
  local mapID = wm:GetMapID()
  local w, h = child:GetWidth(), child:GetHeight()
  if not (mapID and w and h and w > 0) then return end
  local i = 0
  local keys = {}
  for key in pairs(pins()) do keys[#keys + 1] = key end
  table.sort(keys)
  for _, key in ipairs(keys) do
    local p = pins()[key]
    local x, y = position(p, mapID)
    if x and not isWaypoint(p) then
      i = i + 1
      local f = pinFrame(i, child)
      f.key = key
      local c = PW.W.diamondColor(p.kind)
      f.icon:SetVertexColor(c[1], c[2], c[3])
      f.px, f.py, f.placedS = x, y, nil
      placePin(f)
      f:Show()
    end
  end
end

-- redraw when the map opens, changes zone or zooms
local hooked = false
local function hook()
  local wm, sc = canvas()
  if hooked or not wm then return end
  hooked = true
  wm:HookScript("OnShow", function() P.Draw() end)
  if type(wm.OnMapChanged) == "function" and hooksecurefunc then hooksecurefunc(wm, "OnMapChanged", function() P.Draw() end) end
  if sc and type(sc.OnCanvasScaleChanged) == "function" and hooksecurefunc then hooksecurefunc(sc, "OnCanvasScaleChanged", function() P.Draw() end) end
end
PW:On("PLAYER_LOGIN", hook)
PW:On("ADDON_LOADED", function(name) if name == "Blizzard_WorldMap" then hook() end end)
-- the game's waypoint set or cleared (by us or by the player): our diamond hides under it. Cleared while it sat on one
-- of our pins: that pin goes too (a friend, 2026-12-10: he took the waypoint off, and our diamond, hidden under it,
-- came back and stayed, at every log in)
local onPin
local function waypointPin()
  for key, p in pairs(pins()) do if isWaypoint(p) then return key end end
end
P.WaypointPin = function() return onPin end
PW:On("USER_WAYPOINT_UPDATED", function()
  local api = rawget(_G, "C_Map")
  local okH, has = pcall(api and api.HasUserWaypoint or function() return false end)
  if onPin and not (okH and has) and pins()[onPin] then
    pins()[onPin] = nil
    PW:Changed()
  end
  onPin = waypointPin()
  P.Draw()
end)
PW:On("PLAYER_ENTERING_WORLD", function() onPin = waypointPin() end)
