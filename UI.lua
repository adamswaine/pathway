-- First setup (plan 2026-12-18, step 4): a short guided window, two steps: what you play (each activity with its spec
-- and gear focus, user 2026-12-18), where to look. Everything else, and changing these later, is in the game's AddOns settings (Options.lua). Built from
-- Blizzard's own templates so it looks like the game's UI. The AH scan button sits on the Auction House window after
-- CraftProfit Scan (below).
local _, NS = ...
local PW = NS.PW
local call = PW.call

local LEFT = 14
local Widgets = PW.W
local tbl, tryCreate, text, setFit = Widgets.tbl, Widgets.tryCreate, Widgets.text, Widgets.setFit
local WARN, GREY = Widgets.WARN, Widgets.GREY
local Parts = PW.Parts
local hideTip = Parts.hideTip

---------------------------------------------------------------------------
-- the frame
---------------------------------------------------------------------------
local SW, SH = 620, 420
local f = tryCreate("Frame", "PathwayFrame", UIParent, { "PortraitFrameTemplate", "ButtonFrameTemplate", "BasicFrameTemplateWithInset" })
f:SetSize(SW, SH)
f:SetPoint("CENTER")
f:SetFrameStrata("HIGH")
f:SetToplevel(true)
f:SetMovable(true); f:EnableMouse(true); f:SetClampedToScreen(true)
f:RegisterForDrag("LeftButton")
f:SetScript("OnDragStart", f.StartMoving)
f:SetScript("OnDragStop", f.StopMovingOrSizing)
f:Hide()
table.insert(UISpecialFrames, "PathwayFrame")
if tbl(f.Inset) then f.Inset:Hide() end
if ButtonFrameTemplate_HideButtonBar then pcall(ButtonFrameTemplate_HideButtonBar, f) end
local titleText = (tbl(f.TitleContainer) and tbl(f.TitleContainer.TitleText)) or tbl(f.TitleText)
if f.SetTitle and pcall(f.SetTitle, f, "Set up Pathway") then
elseif titleText then titleText:SetText("Set up Pathway")
else titleText = text(f, "GameFontNormal"); titleText:SetPoint("TOP", 0, -6); titleText:SetText("Set up Pathway") end
if not tbl(f.CloseButton) then local c = CreateFrame("Button", nil, f, "UIPanelCloseButton"); c:SetPoint("TOPRIGHT", 0, 0) end
local portrait = (tbl(f.PortraitContainer) and f.PortraitContainer.portrait) or f.portrait
local function paintPortrait()
  if f.SetPortraitToUnit and pcall(f.SetPortraitToUnit, f, "player") then return end
  if portrait and SetPortraitTexture then pcall(SetPortraitTexture, portrait, "player") end
end
if not tbl(f.NineSlice) and not tbl(f.Bg) then
  local bg = f:CreateTexture(nil, "BACKGROUND"); bg:SetAllPoints(); bg:SetColorTexture(.08, .07, .06, .95)
end

local who = text(f, "GameFontHighlightSmall"); who:SetPoint("TOPLEFT", 68, -32); who:SetPoint("RIGHT", f, "RIGHT", -20, 0)
local stepText = text(f, "GameFontNormalSmall"); stepText:SetPoint("TOPLEFT", 68, -48); stepText:SetPoint("RIGHT", f, "RIGHT", -20, 0)

---------------------------------------------------------------------------
-- the steps
---------------------------------------------------------------------------
PW.setupStep = 1
local ctx = { pick = function() return PW.pick end, changed = function() PW:Refresh() end }
local function place(b, top)
  b:ClearAllPoints()
  b:SetPoint("TOPLEFT", f, "TOPLEFT", LEFT, top); b:SetPoint("RIGHT", f, "RIGHT", -LEFT, 0)
  b:SetHeight(b.height)
  return top - b.height - 8
end
local planBox = Parts.Plan(f, ctx)
local srcBox = Parts.Sources(f, ctx)
place(planBox, -76)
place(srcBox, -76)
f.planBox, f.srcBox = planBox, srcBox
local STEPS = {
  { title = "What you play", boxes = { planBox },
    say = "Each one you tick becomes a tab on the Upgrades panel. Give each its own spec: say Arcane for dungeons and Frost for AoE." },
  { title = "Where to look", boxes = { srcBox },
    say = "Where Pathway looks for upgrades. Change these and more any time: the cog on the Upgrades panel, or Esc > Options > AddOns > Pathway." },
}
local say = text(f, "GameFontHighlight"); say:SetPoint("BOTTOMLEFT", LEFT + 4, 50); say:SetPoint("RIGHT", f, "RIGHT", -LEFT - 4, 0)
say:SetWordWrap(true)
local nextBtn = Widgets.button(f, 120, 22, "Next")
nextBtn:SetPoint("BOTTOMRIGHT", -LEFT, 14)
local backBtn = Widgets.button(f, 96, 22, "Back")
backBtn:SetPoint("RIGHT", nextBtn, "LEFT", -6, 0)
local cancelBtn = Widgets.button(f, 96, 22, "Cancel")
cancelBtn:SetPoint("BOTTOMLEFT", LEFT, 14)
local note = text(f, "GameFontNormalSmall"); note:SetPoint("LEFT", cancelBtn, "RIGHT", 10, 0); note:SetPoint("RIGHT", backBtn, "LEFT", -10, 0)
f.nextBtn, f.backBtn, f.cancelBtn = nextBtn, backBtn, cancelBtn
cancelBtn:SetScript("OnClick", function() PW.pick = nil; f:Hide() end)
backBtn:SetScript("OnClick", function() PW.setupStep = math.max(1, PW.setupStep - 1); PW:Refresh() end)
-- what this step still needs before Next (spec, an activity, a place to look)
local function stepProblem()
  local p, n = PW.pick, PW.setupStep
  local prob = Parts.Problem(p)
  if n == 1 and (prob:find("spec", 1, true) or prob:find("activity", 1, true)) then return prob end
  if n == 2 then return prob end
  if prob:find("No builds", 1, true) then return prob end
  return ""
end
nextBtn:SetScript("OnClick", function()
  if stepProblem() ~= "" then return end
  if PW.setupStep < #STEPS then PW.setupStep = PW.setupStep + 1; PW:Refresh() return end
  local p = PW.pick
  PW.pick = nil
  Parts.Commit(p)
  f:Hide()
  PW:Recompute()
end)

---------------------------------------------------------------------------
-- refresh
---------------------------------------------------------------------------
function PW:IsShown() return f:IsShown() end

function PW:Refresh()
  if PW.Options and PW.Options.Paint then PW.Options.Paint() end
  if not f:IsShown() then return end
  local name = call(UnitName, "player") or "?"
  local level = call(UnitLevel, "player") or 0
  local className = call(UnitClass, "player") or ""
  setFit(who, ("%s, level %d %s"):format(name, level, className))
  if not PW.pick then PW.pick = Parts.NewPick() end
  local n = PW.setupStep
  local st = STEPS[n]
  setFit(stepText, ("Step %d of %d: %s"):format(n, #STEPS, st.title))
  for _, s in ipairs(STEPS) do
    for _, b in ipairs(s.boxes) do b:SetShown(s == st) end
  end
  for _, b in ipairs(st.boxes) do b:Paint() end
  say:SetText(st.say)
  backBtn:SetShown(n > 1)
  nextBtn:SetText(n < #STEPS and "Next" or "Finish")
  local prob = stepProblem()
  nextBtn:SetEnabled(prob == "")
  setFit(note, prob)
end
PW:OnChange(function() PW:Refresh() end)

-- first setup, from the start (prefilled with what's saved, or what's suggested)
function PW:Setup()
  PW.pick, PW.setupStep = nil, 1
  paintPortrait()
  f:Show()
  call(PlaySound, SOUNDKIT and SOUNDKIT.IG_CHARACTER_INFO_OPEN)
  PW:Refresh()
end
-- whether this character has been set up (a spec and at least one activity)
function PW:IsSetUp()
  local cd = PW:CharData()
  return cd.spec ~= nil and cd.activities ~= nil and next(cd.activities) ~= nil
end
-- the settings (the cog, /pw settings, the question's Settings): Pathway's settings window, a tab per page, once set
-- up (the same pages are in the game's AddOns settings too); first setup before that. page: "character" (default), "sources", "weights", "main", "advanced"
function PW:Toggle(open, page)
  if f:IsShown() and not open then f:Hide() return end
  if PW.UpgradesOn() and not PW:IsSetUp() then PW:Setup() return end
  if PW.Options and PW.Options.Open then PW.Options.Open(page or (PW.UpgradesOn() and "character" or "main")) return end
  PW:Setup()
end
PW.OpenSettings = function(_, page) PW:Toggle(1, page) end

---------------------------------------------------------------------------
-- the Scan button on the Auction House. History: 2026-12-05 after the money display it sat over the buy page's bid
-- boxes; then under the bottom-right corner (RXP's tab covered it); 2026-12-15 the title bar (hidden there).
---------------------------------------------------------------------------
local ahBtn
-- 2026-12-17 (user screenshot: in the title bar it was gone, hidden under the bar's art): in the AH's bottom row, right
-- of the money display and of any other addon's button chained there (CraftProfit, AuctionMaster). Those addons
-- chain the same way: a button's first point is LEFT on the previous one's RIGHT, so we walk that chain to its end.
-- If one of them chained itself onto ours (it opened first), we splice ours out so theirs stays left of ours.
-- No money display: under the bottom-right corner.
local function firstPoint(fr)
  if not (type(fr) == "table" and fr.GetPoint and fr.GetNumPoints) then return nil end
  local ok, n = pcall(fr.GetNumPoints, fr)
  if not ok or not n or n < 1 then return nil end
  local ok2, point, rel, relPoint, x, y = pcall(fr.GetPoint, fr, 1)
  if ok2 then return point, rel, relPoint, x, y end
end
local function chainedOn(fr, anchor)
  if fr.IsForbidden and fr:IsForbidden() then return false end
  if fr.IsShown and not fr:IsShown() then return false end
  local point, rel, relPoint = firstPoint(fr)
  return point == "LEFT" and rel == anchor and relPoint == "RIGHT"
end
local function placeAHButton()
  local house = AuctionHouseFrame
  if not (ahBtn and house) then return end
  local money = type(house.MoneyFrameBorder) == "table" and house.MoneyFrameBorder or nil
  local children = house.GetChildren and { house:GetChildren() } or {}
  -- splice ours out of the chain: whatever hangs on ours moves onto what ours hung on
  local point, rel, relPoint = firstPoint(ahBtn)
  if point == "LEFT" and relPoint == "RIGHT" and rel then
    for _, fr in ipairs(children) do
      if fr ~= ahBtn and chainedOn(fr, ahBtn) then
        local _, _, _, x, y = firstPoint(fr)
        fr:ClearAllPoints(); fr:SetPoint("LEFT", rel, "RIGHT", x or 8, y or 0)
      end
    end
  end
  ahBtn:ClearAllPoints()
  if not money then
    ahBtn:SetPoint("TOPRIGHT", house, "BOTTOMRIGHT", -8, -2)
    return
  end
  local anchor = money
  for _ = 1, 8 do
    local nextOne
    for _, fr in ipairs(children) do
      if fr ~= ahBtn and fr ~= anchor and chainedOn(fr, anchor) then nextOne = fr; break end
    end
    if not nextOne then break end
    anchor = nextOne
  end
  ahBtn:SetPoint("LEFT", anchor, "RIGHT", 8, 0)
end
PW.PlaceAHButton = placeAHButton   -- (for tests)

local recheckAt   -- the time a re-check of the greyed button is set for
local function refreshAHButton()
  if not ahBtn then return end
  -- (Settings > Auction House: the button can be hidden, for those who scan with Auctionator; Pathway still reads it)
  ahBtn:SetShown(PathwayDB.ahButton ~= false)
  local p, phase = PW:ScanProgress()
  if p then
    ahBtn.bar:SetWidth(math.max(1, ((ahBtn:GetWidth() or 140) - 8) * p))
    ahBtn.bar:Show()
    local waited = PW:ScanWaited()
    ahBtn:SetText(phase == "wait" and (waited and ("Waiting %d:%02d"):format(math.floor(waited / 60), waited % 60) or "Waiting...")
      or ("%s %d%%"):format(phase == "read" and "Reading" or "Details", math.floor(p * 100)))
    ahBtn:Enable()
  else
    ahBtn.bar:Hide()
    ahBtn:SetText("Pathway Scan")
    local wait = PW:ScanWait()
    if wait then
      ahBtn:Disable()
      -- back when the 15 minutes are up
      if C_Timer and recheckAt ~= wait then
        recheckAt = wait
        C_Timer.After(math.max(1, wait - time() + 1), function() recheckAt = nil; refreshAHButton() end)
      end
    else
      ahBtn:Enable()
    end
  end
  -- an open tooltip follows along
  if GameTooltip.IsOwned and GameTooltip:IsOwned(ahBtn) then ahBtn:GetScript("OnEnter")(ahBtn) end
end

PW.RefreshAHButton = function() refreshAHButton() end
function PW:AddAHButton()
  if not AuctionHouseFrame then return end
  if not ahBtn then
    ahBtn = CreateFrame("Button", "PathwayScanButton", AuctionHouseFrame, "UIPanelButtonTemplate")
    ahBtn:SetSize(120, 22)
    ahBtn:SetText("Pathway Scan")
    ahBtn:SetScript("OnClick", function() PW:StartScan() end)
    -- greyed inside the game's 15 minutes, its tooltip saying when (user 2026-12-05: people don't see the chat), so
    -- the tooltip has to work while it's disabled
    if ahBtn.SetMotionScriptsWhileDisabled then ahBtn:SetMotionScriptsWhileDisabled(true) end
    -- the scan's progress as a bar filling the button (user 2026-12-05), its step and percent as the label
    ahBtn.bar = ahBtn:CreateTexture(nil, "ARTWORK", nil, 7)
    ahBtn.bar:SetPoint("TOPLEFT", 4, -4); ahBtn.bar:SetPoint("BOTTOMLEFT", 4, 4)
    ahBtn.bar:SetColorTexture(1, .82, 0, .35); ahBtn.bar:Hide()
    ahBtn:SetScript("OnEnter", function(self)
      local scan = PW:Scan()
      local p, phase, left = PW:ScanProgress()
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:AddLine("Pathway")
      if p then
        -- one step at a time, in plain words (user 2026-12-05: simpler, and say what's happening)
        local waited = PW:ScanWaited() or 0
        if phase == "wait" then
          GameTooltip:AddLine(("Step 1 of 3: waiting for the list  %d:%02d"):format(math.floor(waited / 60), waited % 60), 1, 1, 1)
          -- (2026-12-05 probe: the list streams in during this step; Pathway reads it as it comes)
          local got = PW:ScanReceived()
          GameTooltip:AddLine(((got and got > 0) and ((BreakUpLargeNumbers and BreakUpLargeNumbers(got) or got) .. " auctions so far. ") or "")
            .. "Up to 2 minutes: stay at the Auction House.", .9, .9, .9, true)
        elseif phase == "read" then
          GameTooltip:AddLine(("Step 2 of 3: reading every auction  %d%%"):format(math.floor(p / 0.6 * 100)), 1, 1, 1)
          GameTooltip:AddLine("Leaving now cancels it; your last prices stay.", .6, .6, .6, true)
        else
          GameTooltip:AddLine(("Step 3 of 3: loading gear details  %d left"):format(left or 0), 1, 1, 1)
          GameTooltip:AddLine("Leaving now keeps every price; a few gear details would be missing.", .6, .6, .6, true)
        end
      else
        -- short (user 2026-12-05: a lot to read): when, how long ago, what it's for
        local wait = PW:ScanWait()
        if wait then
          GameTooltip:AddLine(("Next scan at %s (in %d min)"):format(date("%H:%M", wait),
            math.max(1, math.ceil((wait - time()) / 60))), 1, .82, 0)
          GameTooltip:AddLine("One full scan every 15 minutes.", .9, .9, .9, true)
        end
        GameTooltip:AddLine(scan and ("Last scan: " .. PW.ago(scan.at)) or "No scan yet", 1, 1, 1)
        -- Auctionator's prices only said when they're the newer ones in use
        local atr = PW:AuctionatorInfo()
        if atr and (not scan or atr > (scan.at or 0)) then
          GameTooltip:AddLine("Using Auctionator's newer prices (" .. PW.ago(atr) .. ")", .6, .6, .6, true)
        end
        if not wait then
          GameTooltip:AddLine("Prices every auction for upgrades and professions. 2-3 minutes.", .6, .6, .6, true)
        end
      end
      GameTooltip:Show()
    end)
    ahBtn:SetScript("OnLeave", hideTip)
    PW:OnChange(refreshAHButton)
  end
  refreshAHButton()
  placeAHButton()
  -- (and again later, for addons that add theirs after the AH opens)
  if C_Timer then C_Timer.After(0.2, placeAHButton); C_Timer.After(1, placeAHButton) end
end
