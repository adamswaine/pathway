-- Gathering professions (spec/SPEC-pw-professions.md): no recipes, so instead of a crafting route: where to gather
-- for your skill, and what your skill range sells for now. Routes from Wowhead Forever's profession overviews
-- (wow-forever-notes.md, "Tailoring / Herbalism / Fishing to 300"); prices from PW:PriceData().
local _, NS = ...
local PW = NS.PW

PW.GATHER = {
  Herbalism = {
    see = "grows",
    source = "Wowhead Forever herbalism overview (Nodge, updated 2026-11-09)",
    tip = "Herbs stay yellow about 40 points after they turn orange in Forever; keep picking everything you pass.",
    bands = {
      { 1, 70, "Any starter zone", { 2447, 765, 2449 } },
      { 70, 115, "Darkshore or Loch Modan", { 785, 2450, 3820 } },
      { 115, 170, "Hillsbrad Foothills, Wetlands or Stonetalon Mountains", { 2453, 3355, 3356, 3357 } },
      { 170, 205, "Stranglethorn Vale or Arathi Highlands", { 3818, 3821, 3358 } },
      { 205, 225, "Alterac Mountains, Tanaris or Searing Gorge", { 3819, 4625, 8831 } },
      { 225, 300, "Wowhead has no zone route past 225 yet", { 8836, 8838, 8839, 8845, 8846 } },
    },
  },
  Fishing = {
    source = "Wowhead Forever fishing overview (Nodge, updated 2026-11-24)",
    tip = "Every fish caught is a skill point, wherever you fish; lures and a better pole mean fewer misses.",
    bands = {
      { 1, 75, "Any starter zone (a Shiny Bauble helps until 25)" },
      { 75, 150, "Any capital city; train Journeyman at 75" },
      { 150, 225, "Buy Expert Fishing - The Bass and You from Old Man Heming (Booty Bay) at 150, then Dustwallow Marsh or any city" },
      { 225, 300, "Artisan: Nat Pagle's quest in Dustwallow Marsh (needs level 35); 300 catches everything in Tanaris" },
    },
  },
  -- zones per band from the guide; the leathers per band are worked out from the guide's skinnable mob levels
  -- (1-10 any skill, 11-20 (level - 10) x 10, 21+ level x 5), not listed by the guide. Item ids checked on Wowhead
  -- Forever 2026-12-05. Pristine Leather / Hide / Scale (Forever's new extra loot) at any band, odds unknown.
  Skinning = {
    see = "you skin",
    source = "Wowhead Forever skinning overview (Nodge, updated 2026-11-26); leathers per band worked out from the mob levels you can skin",
    tip = "You can skin mobs up to level 20 at skill 100, then level x 5 (a level 42 beast needs 210). Skin what others leave too, once looted.",
    bands = {
      { 1, 75, "Any starter zone (Elwynn Forest, Durotar)", { 2934, 2318, 783, 249427 } },
      { 75, 125, "The Barrens, Loch Modan or Darkshore", { 2318, 783, 2319, 249427 } },
      { 125, 175, "Ashenvale, Duskwood, Hillsbrad Foothills or Wetlands (bears and lions in central Hillsbrad)", { 2319, 4232, 4234, 249427, 249428 } },
      { 175, 225, "Arathi Highlands, Stranglethorn Vale or Thousand Needles (raptors around Refuge Point)", { 4234, 4235, 4304, 8167, 249427, 249428, 249429 } },
      { 225, 300, "Wowhead has no zone route past 225 yet", { 4304, 8169, 8154, 8170, 8171, 249427, 249428, 249429 } },
    },
  },
  -- veins, zones and what each vein gives (ore, stone, gems, Forever's Scarce materials) from the guide, with its item ids
  Mining = {
    see = "you mine",
    source = "Wowhead Forever mining overview (Nodge, updated 2026-11-21)",
    tip = "Veins stay yellow a little longer in Forever. Smelting levels you too, up to 185 (Copper, Tin, Bronze, Silver, Iron, Gold) if ore is cheap.",
    bands = {
      { 1, 65, "Any starter zone (Copper Veins)", { 2770, 2835, 774, 818, 249391 } },
      { 65, 125, "Ashenvale, Redridge Mountains, The Barrens or Thousand Needles (Tin from 65, Silver from 75)", { 2771, 2775, 2836, 1206, 1210, 249391 } },
      { 125, 175, "Arathi Highlands, Desolace, Stranglethorn Vale or Thousand Needles (Iron from 125, Gold from 155)", { 2772, 2776, 2838, 1529, 1705, 249391, 249425 } },
      { 175, 225, "Azshara, Tanaris or The Hinterlands (Mithril from 175)", { 3858, 2776, 7912, 3864, 7909, 249425 } },
      { 225, 300, "Wowhead has no zone route past 225 yet (Truesilver 230, Thorium 245)", { 7911, 10620, 12365, 7910, 12363, 248815 } },
    },
  },
}
PW.GATHER_KNOWN = { Herbalism = true, Fishing = true, Mining = true, Skinning = true }

-- the band for a skill, and the next one
function PW.GatherBands(prof, rank)
  local g = PW.GATHER[prof]
  if not g then return nil end
  local cur, nxt
  for i, b in ipairs(g.bands) do
    if rank >= b[1] and rank < b[2] then cur, nxt = b, g.bands[i + 1] end
  end
  return g, cur or g.bands[#g.bands], nxt
end

-- herbs (or other gathered items) you can gather now, best price first
function PW.GatherPrices(prof, rank, market)
  local g = PW.GATHER[prof]
  local prices = market and market.prices
  local out = {}
  if not g or not prices then return out end
  local seen = {}   -- an item in more than one band (Light Leather) once, with the highest band you reach
  for _, b in ipairs(g.bands) do
    if b[4] and b[1] <= rank then
      for _, id in ipairs(b[4]) do
        if prices[id] then
          if seen[id] then seen[id].band = b
          else seen[id] = { id = id, price = prices[id], band = b }; out[#out + 1] = seen[id] end
        end
      end
    end
  end
  table.sort(out, function(a, b) return a.price > b.price end)
  return out
end
