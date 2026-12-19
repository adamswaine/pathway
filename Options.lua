-- Pathway's settings (plan 2026-12-18, step 4): a floating window of Pathway's own with a tab per page (the cog on the
-- Upgrades panel and /pw settings open it), and the same pages in Esc > Options > AddOns > Pathway as sub-pages, as
-- Questie has them (user 2026-12-18: the cog mustn't close Pathway for the game's settings). Every click is saved at once.
--   Pathway            the two halves, each with its on/off (Upgrades, Professions), Help (Report a problem), the credit
--   Upgrades           what you play, each activity with its own spec, gear focus and stat priorities; where to look;
--                      Adjust stat weights opens the weight editor in its place (this character)
--   (Tooltips & display went 2026-12-18, user: item tooltips and Highlight best sit under Upgrades on the Pathway
--   page, the AH Scan button in its own line there)
--   Advanced           diagnostics and the Debug menu: Pathway's window only, after /pw debug
-- The Auction House and Professions pages went 2026-12-18 (user): profession choices are in the profession tab's
-- Settings menu. Without the game's Settings (an older client), only the window has them.
local _, NS = ...
local PW = NS.PW
local call = PW.call
local Widgets = PW.W
local text, setFit = Widgets.text, Widgets.setFit
local WARN, GREY = Widgets.WARN, Widgets.GREY
local Parts = PW.Parts
local tipOn = Parts.tipOn

local O = {}
PW.Options = O
local LEFT = 14
local CREDIT = "Data from ForeverDB.net (https://foreverdb.net)"

-- the pages, in order; each { key, name, build(frame) -> paint function }
local PAGES = {}
local byKey = {}

local function versionText()
  local get = (rawget(_G, "C_AddOns") and C_AddOns.GetAddOnMetadata) or rawget(_G, "GetAddOnMetadata")
  local v = get and call(get, "Pathway", "Version")
  return v and ("Version " .. v) or ""
end
local function whoText()
  return ("Saved for %s (this character)."):format(call(UnitName, "player") or "this character")
end

-- a page's frame: a title, a line saying who it's saved for, a thin gold rule under them, and its content below (the
-- top of the content returned)
local function header(f, title, sub)
  f.title = text(f, "GameFontNormalLarge"); f.title:SetPoint("TOPLEFT", LEFT + 2, -12); f.title:SetText(title)
  f.sub = text(f, "GameFontHighlightSmall"); f.sub:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -5)
  f.sub:SetPoint("RIGHT", f, "RIGHT", -LEFT, 0); f.sub:SetText(sub or ""); f.sub:SetTextColor(0.7, 0.7, 0.7)
  if f.sub.SetWordWrap then f.sub:SetWordWrap(true) end
  f.rule = f:CreateTexture(nil, "ARTWORK"); f.rule:SetHeight(1)
  f.rule:SetPoint("TOPLEFT", LEFT, -48); f.rule:SetPoint("TOPRIGHT", -LEFT, -48)
  f.rule:SetColorTexture(1, 0.82, 0, 0.35)
  return -60
end
local function place(f, b, top, height)
  b:ClearAllPoints()
  b:SetPoint("TOPLEFT", f, "TOPLEFT", LEFT, top); b:SetPoint("RIGHT", f, "RIGHT", -LEFT, 0)
  b:SetHeight(height or b.height)
  return top - (height or b.height) - 10
end
-- a plain group (a heading and a thin rule; user 2026-12-18: no brown banners or inset boxes), placed under top;
-- returns it and the next top. Content starts at Widgets.GROUP_TOP.
local GT = Widgets.GROUP_TOP
local function group(f, label, top, height)
  local g = Widgets.group(f, label)
  g.height = height
  return g, place(f, g, top - 6)
end
-- a tick box with a line under it saying what it does
local function option(parent, label, what, get, set)
  local c = Widgets.check(parent, label)
  c.what = text(parent, "GameFontHighlightSmall"); c.what:SetPoint("TOPLEFT", c, "BOTTOMLEFT", 30, 2)
  c.what:SetPoint("RIGHT", parent, "RIGHT", -16, 0); c.what:SetJustifyH("LEFT"); c.what:SetText(what)
  c.what:SetTextColor(0.72, 0.72, 0.72)
  if c.what.SetWordWrap then c.what:SetWordWrap(true) end
  c:SetScript("OnClick", function(self) set(self:GetChecked() and true or false); O.Paint() end)
  c.pwPaint = function() c:SetChecked(get() and true or false) end
  return c
end
-- a button with a line beside it saying what it does
local function action(parent, label, what, onClick, w)
  local b = Widgets.button(parent, w or 150, 22, label)
  b:SetScript("OnClick", onClick)
  b.what = text(parent, "GameFontHighlightSmall"); b.what:SetPoint("LEFT", b, "RIGHT", 10, 0)
  b.what:SetPoint("RIGHT", parent, "RIGHT", -16, 0); b.what:SetJustifyH("LEFT"); b.what:SetText(what)
  b.what:SetTextColor(0.72, 0.72, 0.72)
  return b
end
local function addPage(key, name, build, debugOnly)
  local p = { key = key, name = name, build = build, debugOnly = debugOnly }
  PAGES[#PAGES + 1] = p
  byKey[key] = p
  return p
end

-- the pages that save per character work on a pick made fresh from what's saved, and save each click (a click that
-- would leave it unsaveable, like unticking the last activity, isn't saved: the page says why and shows what's saved)
local live = {}
live.pick = function() if not live.p then live.p = Parts.NewPick() end return live.p end
live.changed = function()
  local p = live.p
  local prob = p and Parts.Problem(p) or ""
  O.problem = prob ~= "" and prob or nil
  if p and prob == "" then Parts.Commit(p) end
  live.p = nil
  O.Paint()
end
-- a weight change: upgrades worked out again once the clicks stop
local weightTimer
live.onWeight = function()
  PW:CharData().builds = nil
  O.Paint()   -- (the priority lines above show it at once)
  if weightTimer then return end
  weightTimer = true
  local function run() weightTimer = nil; PW:Recompute() end
  if C_Timer and C_Timer.After then C_Timer.After(0.6, run) else run() end
end

---------------------------------------------------------------------------
-- the pages
---------------------------------------------------------------------------
-- what Pathway does, each half with its on/off (user 2026-12-18: one player may want only upgrades, another only
-- professions), help, and the credit
local HALVES = {
  { key = "upgrades", label = "Upgrades", on = function() return PW.UpgradesOn() end, open = "Open Upgrades",
    openFn = function() PW:OpenCharacterTab() end,
    about = "Gear upgrades for your spec and what you play, from the Auction House, vendors, quest rewards and drops. "
      .. "On the Upgrades tab of your Character window (/pw), and on item tooltips." },
  { key = "profs", label = "Professions", on = function() return PW.ProfsOn() end, open = "Open professions",
    openFn = function() PW:ShowProfessions() end,
    about = "A step-by-step route to level each profession, with a shopping list priced from the Auction House, and the "
      .. "crafts that make money. On the Pathway tab of the profession window (/pw prof)." },
}
addPage("main", "Pathway", function(f)
  local top = header(f, "Pathway", versionText())
  f.halves = {}
  for _, h in ipairs(HALVES) do
    local g
    g, top = group(f, h.label, top, h.key == "upgrades" and 112 or 84)
    local c = Widgets.check(g, "Use " .. h.label)
    c:SetPoint("TOPLEFT", 0, GT - 4)
    c:SetScript("OnClick", function(self)
      if not PW.SetHalf(h.key, self:GetChecked() and true or false) then O.halfNote = "One of the two stays on." end
      O.Paint()
    end)
    local about = text(g, "GameFontHighlightSmall"); about:SetPoint("TOPLEFT", c, "BOTTOMLEFT", 30, 0)
    about:SetPoint("RIGHT", g, "RIGHT", -170, 0); about:SetJustifyH("LEFT"); about:SetTextColor(0.78, 0.78, 0.78)
    if about.SetWordWrap then about:SetWordWrap(true) end
    about:SetText(h.about)
    local open = Widgets.button(g, 150, 22, h.open)
    open:SetPoint("TOPRIGHT", 0, GT - 4)
    open:SetScript("OnClick", h.openFn)
    f.halves[h.key] = { check = c, open = open, about = about }
    -- (user 2026-12-18: no Tooltips & display page; its Upgrades switches sit with Upgrades)
    if h.key == "upgrades" then
      local tips = Widgets.check(g, "Pathway on item tooltips")
      tips:SetPoint("TOPLEFT", 30, GT - 62)
      tips:SetScript("OnClick", function(self) PathwayDB.itemTips = self:GetChecked() and true or false; O.Paint() end)
      tipOn(tips, function() return { "Pathway on item tooltips", "How each of your builds rates the item, under the game's own lines." } end)
      local best = Widgets.check(g, "Highlight best")
      best:SetPoint("TOPLEFT", 270, GT - 62)
      best:SetScript("OnClick", function(self) PathwayDB.tableBest = self:GetChecked() and true or false; PW:PaintCharacterTab(); O.Paint() end)
      tipOn(best, function() return { "Highlight best", "A gold border on each slot's top pick in the expanded view." } end)
      f.tips, f.best = tips, best
    end
  end
  local note = text(f, "GameFontNormalSmall"); note:SetPoint("TOPLEFT", LEFT + 4, top + 4); note:SetPoint("RIGHT", f, "RIGHT", -LEFT, 0)
  note:SetJustifyH("LEFT")
  local reload = Widgets.button(f, 110, 22, "Reload now")
  reload:SetPoint("TOPRIGHT", -LEFT, top + 8)
  reload:SetScript("OnClick", function() if ReloadUI then ReloadUI() end end)
  f.note, f.reload = note, reload
  -- the waypoint tracker (both halves mark places on the map) and the AH Scan button (both read the prices it scans)
  local ahG
  ahG, top = group(f, "Map and Auction House", top - 18, 58)
  local trk = Widgets.check(ahG, "Waypoint tracker")
  trk:SetPoint("TOPLEFT", 0, GT - 4)
  trk:SetScript("OnClick", function(self) PW.Tracker.SetOn(self:GetChecked() and true or false); O.Paint() end)
  tipOn(trk, function() return { "Waypoint tracker", "A see-through list of the places you've marked on the map (vendors, quests, drops, trainers), with each quest's chain under it. Click one for the game's waypoint arrow. Shows while you have marks." } end)
  f.tracker = trk
  local ahBtn = Widgets.check(ahG, "Pathway Scan button")
  ahBtn:SetPoint("TOPLEFT", 240, GT - 4)
  ahBtn:SetScript("OnClick", function(self)
    if self:GetChecked() then PathwayDB.ahButton = nil else PathwayDB.ahButton = false end
    if PW.RefreshAHButton then PW.RefreshAHButton() end
    O.Paint()
  end)
  tipOn(ahBtn, function() return { "Pathway Scan button", "Beside the money at the bottom of the Auction House. Hide it if you scan with Auctionator: Pathway reads Auctionator's and other addons' full scans too." } end)
  f.ahBtn = ahBtn
  local help
  help, top = group(f, "Help", top, 80)
  local report = Widgets.button(help, 150, 22, "Report a problem")
  report:SetPoint("TOPLEFT", 0, GT - 6)
  report:SetScript("OnClick", function() O.ShowReport() end)
  tipOn(report, function() return { "Report a problem", "What Pathway sees (version, character, settings, talents, recent errors) in a box to copy and send with your report." } end)
  -- each place points to the other: the window to the game's AddOns settings, and back
  local other
  if f.pwSet == "sframe" then
    other = Widgets.button(help, 150, 22, "Pathway's window")
    other:SetScript("OnClick", function()
      local panel = rawget(_G, "SettingsPanel")
      if type(panel) == "table" and panel.IsShown and panel:IsShown() then
        if HideUIPanel then pcall(HideUIPanel, panel) else panel:Hide() end
      end
      O.Open("main")
    end)
    tipOn(other, function() return { "Pathway's window", "These pages in a window of Pathway's own, with a tab each (the cog on the Upgrades panel)." } end)
  else
    other = Widgets.button(help, 150, 22, "In game settings")
    other:SetScript("OnClick", function() O.OpenInGame("main") end)
    tipOn(other, function() return { "In game settings", "The same pages in Esc > Options > AddOns > Pathway." } end)
  end
  other:SetPoint("LEFT", report, "RIGHT", 8, 0)
  local cmds = text(help, "GameFontHighlightSmall"); cmds:SetPoint("TOPLEFT", report, "BOTTOMLEFT", 2, -8)
  cmds:SetPoint("RIGHT", help, "RIGHT", 0, 0); cmds:SetJustifyH("LEFT"); cmds:SetTextColor(0.72, 0.72, 0.72)
  cmds:SetText("/pw  Upgrades     /pw prof  Professions     /pw settings  this window     /pw help  every command")
  f.report, f.other = report, other
  local credit = text(f, "GameFontDisableSmall"); credit:SetPoint("BOTTOMLEFT", LEFT + 2, 14); credit:SetText(CREDIT)
  return function()
    for _, h in ipairs(HALVES) do
      local r = f.halves[h.key]
      local on = h.on()
      r.check:SetChecked(on); r.open:SetEnabled(on)
    end
    local up = PW.UpgradesOn()
    f.tips:SetChecked(PathwayDB.itemTips ~= false); f.tips:SetEnabled(up)
    f.best:SetChecked(PathwayDB.tableBest ~= false); f.best:SetEnabled(up)
    f.ahBtn:SetChecked(PathwayDB.ahButton ~= false)
    f.tracker:SetChecked(PW.Tracker.On())
    local msg = O.halfNote or (PW.ProfsNeedReload and "The profession tab goes after a reload.") or ""
    O.halfNote = nil
    setFit(note, msg ~= "" and (WARN .. msg .. "|r") or "")
    reload:SetShown(PW.ProfsNeedReload == true)
    other:SetShown(f.pwSet == "sframe" or O.root ~= nil)
  end
end)

-- user 2026-12-18: General (spec, what you play, where to look) and Stat priorities back together as Upgrades, the
-- weight editor a page of its own inside it ("Adjust stat weights", as before 0.39.110). The key stays "character".
addPage("character", "Upgrades", function(f)
  -- user 2026-12-18: "the first question should be What do you play, then under each option what spec and gear focus
  -- they want": a row per activity (tick, spec, gear focus, its stat priorities), then where to look. Plain headings,
  -- no banners or boxes. Adjust stat weights opens the weight editor in their place.
  local top = header(f, "Upgrades", "")
  local main = CreateFrame("Frame", nil, f); main:SetAllPoints()
  local plan = Parts.Plan(main, live)
  local src = Parts.Sources(main, live)
  f.planBox, f.srcBox = plan, src
  local adjust = Widgets.button(main, 170, 22, "Adjust stat weights...")
  tipOn(adjust, function() return { "Adjust stat weights", "What each stat is worth for each activity you play. Yours are saved for this character." } end)
  local note = text(main, "GameFontNormalSmall"); note:SetPoint("BOTTOMLEFT", LEFT + 4, 30); note:SetPoint("RIGHT", f, "RIGHT", -LEFT, 0)
  local credit = text(main, "GameFontDisableSmall"); credit:SetPoint("BOTTOMLEFT", LEFT + 2, 14); credit:SetText("Vendors, quests and drops: " .. CREDIT)
  -- the weight editor in place of the groups, with Back
  local wpage = CreateFrame("Frame", nil, f); wpage:SetAllPoints(); wpage:Hide()
  -- the ranked line of the build being edited, above the editor (it changes as you click)
  local wline = text(wpage, "GameFontHighlight"); wline:SetPoint("TOPLEFT", LEFT + 4, top); wline:SetPoint("RIGHT", wpage, "RIGHT", -LEFT, 0)
  wline:SetJustifyH("LEFT")
  local wts = Parts.Weights(wpage, live)
  wts:SetPoint("TOPLEFT", wpage, "TOPLEFT", LEFT, top - 24); wts:SetPoint("BOTTOMRIGHT", wpage, "BOTTOMRIGHT", -LEFT, 42)
  local back = Widgets.button(wpage, 110, 22, "Back")
  back:SetPoint("BOTTOMRIGHT", -LEFT, 12)
  f.wBox, f.adjust, f.back, f.weightsPage = wts, adjust, back, wpage
  local function paint()
    local editing = f.editing == true
    main:SetShown(not editing); wpage:SetShown(editing)
    if editing then
      f.title:SetText("Upgrades  " .. GREY .. ">|r  Stat weights")
      f.sub:SetText(whoText() .. " Points an item scores for each 1 of a stat (each 1% for hit and crit).")
      wts:Paint()
      local p = live.pick()
      local bd = wts.act and Parts.BuildOf(p, wts.act)
      setFit(wline, bd and ("|cffffd100" .. bd.title .. "|r  " .. bd.priority) or "")
      return
    end
    f.title:SetText("Upgrades")
    f.sub:SetText(whoText() .. " Each activity you tick is a tab on the Upgrades panel, with its own spec.")
    plan:Paint()
    local afterPlan = place(main, plan, top)
    -- on the Watch my talents line, at the right
    adjust:ClearAllPoints(); adjust:SetPoint("BOTTOMRIGHT", plan, "BOTTOMRIGHT", 0, 4)
    place(main, src, afterPlan - 8)
    src:Paint()
    adjust:SetEnabled(#Parts.TickedActs(live.pick()) > 0)
    setFit(note, O.problem and (O.problem .. GREY .. "  Not saved.|r") or "")
  end
  adjust:SetScript("OnClick", function() f.editing = true; live.p = nil; paint() end)
  back:SetScript("OnClick", function() f.editing = nil; live.p = nil; paint() end)
  f:HookScript("OnHide", function() f.editing = nil end)
  return paint
end)

addPage("advanced", "Advanced", function(f)
  local top = header(f, "Advanced", "Shown after /pw debug (again to hide). Reports for fixing problems: most save what they find for a /reload, so it can be read from Pathway's saved data.")
  local rows = {
    { "Debug menu", "The panel's view and looks to compare, and the talent question's test.", function(self) Widgets.menu(self, PW.DebugMenuItems()) end },
    { "Look again", "Look for upgrades again now (/pw refresh).", function() SlashCmdList.PATHWAY("refresh") end },
    { "Talents", "Your talent trees, the suggested build, dual spec (/pw talents).", function() SlashCmdList.PATHWAY("talents") end },
    { "Item tooltips", "Why the last item tooltip did or didn't get Pathway's lines (/pw tips why).", function() SlashCmdList.PATHWAY("tips why") end },
    { "Search report", "Vendor, quest and drop items found and loaded (/pw world).", function() SlashCmdList.PATHWAY("world") end },
    { "Memory", "How much memory Pathway uses (/pw mem).", function() SlashCmdList.PATHWAY("mem") end },
    { "Frames", "What Pathway reads from the game's windows (/pw frames).", function() SlashCmdList.PATHWAY("frames") end },
    { "Cut-off text", "Text that was cut off with ... while you played (/pw cutoff).", function() SlashCmdList.PATHWAY("cutoff") end },
  }
  local prev
  f.buttons = {}
  for i, r in ipairs(rows) do
    local b = action(f, r[1], r[2], r[3], 130)
    if prev then b:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, -6) else b:SetPoint("TOPLEFT", LEFT + 2, top) end
    prev = b
    f.buttons[r[1]] = b
  end
  local rec = option(f, "Record the next scan", "The next Auction House scan runs its full 2 minutes of loading details and saves them (/pw scanrec).",
    function() return PathwayDB.scanFull end, function(v) PathwayDB.scanFull = v or nil end)
  rec:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, -12)
  f.rec = rec
  return function() rec.pwPaint() end
end, true)   -- (user 2026-12-18: tools for us, not players; /pw debug shows the tab)

---------------------------------------------------------------------------
-- building and showing them
---------------------------------------------------------------------------
local built = false
local win   -- Pathway's own window: the same pages, one tab each (the cog, /pw settings)
-- one set of page frames: name prefix, parent (nil for the game's Settings, which takes them as canvases)
local function makeFrames(set, prefix, parent)
  for _, p in ipairs(PAGES) do
    if set == "frame" or not p.debugOnly then
      local f = CreateFrame("Frame", prefix .. p.key, parent)
      f:Hide()
      f.pwSet = set
      p[set] = f
      p[set .. "Paint"] = p.build(f)
      local paint = p[set .. "Paint"]
      f:SetScript("OnShow", function() live.p, O.problem = nil, nil; pcall(paint) end)
    end
  end
end

-- user 2026-12-18: the cog shouldn't close Pathway and take you to the game's settings; a window of our own with
-- tab buttons, as it was, and the pages in Esc > Options > AddOns as well (as Questie has them). Always floating.
local WIN_W, WIN_H, TAB_TOP, PAGE_TOP = 760, 660, -24, -58
-- the tabs in a row: Advanced only after /pw debug
local function layoutTabs()
  local prev, used, shown = nil, 0, {}
  for i, p in ipairs(PAGES) do
    local b = win.tabs[i]
    local on = (not p.debugOnly or PathwayDB.debug == true) and (p.key ~= "character" or PW.UpgradesOn())
    b:SetShown(on)
    if on then
      Widgets.setTabText(b, p.name)
      b:ClearAllPoints()
      if prev then b:SetPoint("LEFT", prev, "RIGHT", 2, 0) else b:SetPoint("TOPLEFT", win, "TOPLEFT", 8, TAB_TOP) end
      prev = b
      used = used + (b:GetWidth() or 0) + 2
      shown[#shown + 1] = i
    end
  end
  -- too wide for the window (a bigger font): every tab the same width
  if used > WIN_W - 16 then
    local w = math.floor((WIN_W - 16) / #shown) - 2
    for _, i in ipairs(shown) do Widgets.setTabText(win.tabs[i], PAGES[i].name, w) end
  end
end
local function buildWindow()
  win = Widgets.tryCreate("Frame", "PathwayOptionsFrame", UIParent, { "BasicFrameTemplateWithInset", "PortraitFrameTemplate" })
  win:SetSize(WIN_W, WIN_H); win:SetPoint("CENTER"); win:SetFrameStrata("HIGH"); win:SetToplevel(true)
  win:SetMovable(true); win:EnableMouse(true); win:SetClampedToScreen(true)
  win:RegisterForDrag("LeftButton")
  win:SetScript("OnDragStart", win.StartMoving); win:SetScript("OnDragStop", win.StopMovingOrSizing)
  if win.SetTitle then pcall(win.SetTitle, win, "Pathway settings") end
  if not Widgets.tbl(win.CloseButton) then local c = CreateFrame("Button", nil, win, "UIPanelCloseButton"); c:SetPoint("TOPRIGHT", 0, 0) end
  win:Hide()
  table.insert(UISpecialFrames, "PathwayOptionsFrame")
  makeFrames("frame", "PathwayOptions_", win)
  win.tabs = {}
  for i, p in ipairs(PAGES) do
    local b = Widgets.tab(win, p.name)
    b:SetScript("OnClick", function() O.Show(p.key) end)
    win.tabs[i] = b
    p.frame:SetPoint("TOPLEFT", win, "TOPLEFT", 6, PAGE_TOP); p.frame:SetPoint("BOTTOMRIGHT", win, "BOTTOMRIGHT", -6, 6)
  end
  layoutTabs()
end
-- Upgrades turned on or off: the Upgrades tab with them
PW:OnHalves(function()
  if not win then return end
  layoutTabs()
  if O.current == "character" and not PW.UpgradesOn() and win:IsShown() then O.Show("main") end
end)
-- /pw debug: the Advanced tab shown or hidden (Pathway's window only; not in the game's settings)
function O.SetDebug(on)
  PathwayDB.debug = on or nil
  if not win then return end
  layoutTabs()
  if not on and O.current == "advanced" and win:IsShown() then O.Show("main") end
end

---------------------------------------------------------------------------
-- Report a problem (user 2026-12-18, in place of the Advanced page for players): what Pathway sees, in a box to copy
---------------------------------------------------------------------------
function O.ReportText()
  local L = {}
  local function add(s) L[#L + 1] = s end
  local function try(fn) local ok, v = pcall(fn); return ok and v or nil end
  add("Pathway " .. (versionText():gsub("^Version ", "")))
  local build = try(function() local v, b = GetBuildInfo(); return v .. " (" .. tostring(b) .. ")" end)
  add("Game: " .. tostring(build or "?") .. ", " .. tostring(try(GetLocale) or "?"))
  local _, class = call(UnitClass, "player")
  add(("Character: level %s %s, %s"):format(tostring(call(UnitLevel, "player") or "?"), tostring(class or "?"),
    tostring(call(UnitFactionGroup, "player") or "?")))
  local cd = PW:CharData()
  local acts = {}
  for k, v in pairs(cd.activities or {}) do
    if v then
      local sp, mx = PW:ActSpec(k, cd)
      acts[#acts + 1] = k .. " (" .. tostring(sp) .. (mx and ("/" .. tostring(mx.with or mx.style)) or "") .. ")"
    end
  end
  table.sort(acts)
  local srcs = {}
  local ok, s = pcall(PW.World.Sources)
  if ok and type(s) == "table" then for _, k in ipairs({ "ah", "vendor", "quest", "drop" }) do if s[k] then srcs[#srcs + 1] = k end end end
  add(("Settings: spec %s, plays %s, looks at %s, tooltips %s"):format(tostring(cd.spec or "none"),
    #acts > 0 and table.concat(acts, ", ") or "nothing", #srcs > 0 and table.concat(srcs, ", ") or "?",
    PathwayDB.itemTips == false and "off" or "on"))
  local prices = try(function() return Widgets.priceFreshness() end)
  local _, source = PW:PriceAge()
  if prices then add("Prices: " .. (tostring(prices):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) .. (source and (" (" .. source .. " scan)") or "")) end
  local tl = try(PW.TalentReport)
  if type(tl) == "table" and #tl > 0 then
    add("Talents:")
    for i = 1, math.min(12, #tl) do add("  " .. tostring(tl[i])) end
  end
  add("Last item tooltip: " .. tostring(PW.lastTipWhy or "nothing hovered yet"))
  local blocked = {}
  for _, e in ipairs(PathwayDB.blocked or {}) do if e.addon == "Pathway" then blocked[#blocked + 1] = e end end
  if #blocked > 0 then
    add("Actions the game blocked:")
    for i = math.max(1, #blocked - 4), #blocked do add(("  %s %s%s"):format(blocked[i].kind, blocked[i].fn, blocked[i].combat and " (in combat)" or "")) end
  end
  local cut = {}
  for t, e in pairs(PathwayDB.cutoffs or {}) do cut[#cut + 1] = { t = t, n = e.n or 0 } end
  table.sort(cut, function(x, y) return x.n > y.n end)
  if #cut > 0 then
    add("Text cut off:")
    for i = 1, math.min(5, #cut) do add("  " .. cut[i].t) end
  end
  return table.concat(L, "\n")
end
local report
function O.ShowReport()
  if not report then
    report = Widgets.tryCreate("Frame", "PathwayReportFrame", UIParent, { "BasicFrameTemplateWithInset", "PortraitFrameTemplate" })
    report:SetSize(520, 400); report:SetPoint("CENTER"); report:SetFrameStrata("DIALOG"); report:SetToplevel(true)
    report:SetMovable(true); report:EnableMouse(true); report:SetClampedToScreen(true)
    report:RegisterForDrag("LeftButton")
    report:SetScript("OnDragStart", report.StartMoving); report:SetScript("OnDragStop", report.StopMovingOrSizing)
    if report.SetTitle then pcall(report.SetTitle, report, "Pathway: report a problem") end
    if not Widgets.tbl(report.CloseButton) then local c = CreateFrame("Button", nil, report, "UIPanelCloseButton"); c:SetPoint("TOPRIGHT", 0, 0) end
    table.insert(UISpecialFrames, "PathwayReportFrame")
    report.how = text(report, "GameFontHighlight"); report.how:SetPoint("TOPLEFT", 14, -32); report.how:SetPoint("RIGHT", report, "RIGHT", -14, 0)
    report.how:SetJustifyH("LEFT"); if report.how.SetWordWrap then report.how:SetWordWrap(true) end
    report.how:SetText("Press Ctrl+C to copy, then paste it with what went wrong where you report the problem.")
    local sf = Widgets.tryCreate("ScrollFrame", nil, report, { "UIPanelScrollFrameTemplate" })
    sf:SetPoint("TOPLEFT", 14, -56); sf:SetPoint("BOTTOMRIGHT", -32, 14)
    local eb = CreateFrame("EditBox", nil, sf)
    eb:SetMultiLine(true); eb:SetAutoFocus(false); eb:SetFontObject("ChatFontNormal"); eb:SetWidth(460)
    eb:SetScript("OnEscapePressed", function() report:Hide() end)
    -- read-only: typing puts the report back
    eb:SetScript("OnTextChanged", function(self, user) if user then self:SetText(report.text or ""); self:HighlightText() end end)
    sf:SetScrollChild(eb)
    report.box = eb
  end
  report.text = O.ReportText()
  report.box:SetText(report.text)
  report:Show()
  report.box:SetFocus(); report.box:HighlightText()
end

-- the game's AddOns settings: Pathway and its sub-pages (nothing there on an older client: the window has them all)
local function registerSettings()
  local S = rawget(_G, "Settings")
  if not (S and S.RegisterCanvasLayoutCategory and S.RegisterCanvasLayoutSubcategory and S.RegisterAddOnCategory) then return end
  makeFrames("sframe", "PathwaySettings_", nil)
  local root
  for i, p in ipairs(PAGES) do
    local ok, cat = false, nil
    if p.sframe then
      ok, cat = pcall(i == 1 and S.RegisterCanvasLayoutCategory or S.RegisterCanvasLayoutSubcategory,
        unpack(i == 1 and { p.sframe, p.name } or { root, p.sframe, p.name }))
    end
    if ok and cat then
      p.category = cat
      if i == 1 then root = cat end
    end
  end
  if root then pcall(S.RegisterAddOnCategory, root); O.root = root end
end

function O.Build()
  if built then return end
  built = true
  buildWindow()
  registerSettings()
end

-- open Pathway's window on a page ("character" if none; "weights": the Upgrades page's weight editor)
function O.Open(key)
  O.Build()
  if key == "weights" then O.Show("weights") return end
  if key == "display" then key = "main" end   -- (the Tooltips & display page's switches are on the Pathway page now)
  local p = byKey[key or "character"] or byKey.character
  O.Show(p.key)
end
-- the same page in the game's AddOns settings (Pathway's window closes)
function O.OpenInGame(key)
  O.Build()
  local S = rawget(_G, "Settings")
  local p = byKey[key or "main"] or byKey.main
  local cat = p.category or O.root
  local id = cat and (cat.GetID and cat:GetID() or cat.ID)
  if not (S and id) then return false end
  if win:IsShown() then win:Hide() end
  local ok = pcall(S.OpenToCategory, id)
  if not ok and O.root then pcall(S.OpenToCategory, O.root:GetID()) end
  return true
end
-- Pathway's window on one page
function O.Show(key)
  O.Build()
  if byKey[key] and byKey[key].debugOnly and PathwayDB.debug ~= true then key = "main" end
  -- "weights": the Upgrades page's weight editor
  local weights = key == "weights"
  if weights then key = "character" end
  if key == "character" and not PW.UpgradesOn() then key = "main" end
  if byKey.character.frame then byKey.character.frame.editing = (weights and key == "character") or nil end
  for i, p in ipairs(PAGES) do
    local on = p.key == key
    if p.frame:IsShown() and not on then p.frame:Hide() end
    if on and not p.frame:IsShown() then p.frame:Show() end
    Widgets.selectTab(win.tabs[i], on)
  end
  if not win:IsShown() then win:Show() end
  O.current = key
  O.Paint()
end
-- paint the pages that are showing, in either place (anything changed: what's saved, prices, talents)
function O.Paint()
  for _, p in ipairs(PAGES) do
    for _, set in ipairs({ "frame", "sframe" }) do
      local f = p[set]
      if f and f:IsVisible() then
        live.p = nil
        local ok, err = pcall(p[set .. "Paint"])
        if not ok and rawget(_G, "STUB") then error(err, 0) end
      end
    end
  end
end
function O.Page(key) O.Build(); return byKey[key] and byKey[key].frame end   -- (tests)

-- registered once Pathway's saved data is there (the pages read it when shown)
PW:On("PLAYER_LOGIN", function() O.Build() end)
