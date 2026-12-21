-- dc87_scc_tier_test.lua - ISSUE 87, D1: THE MILK TIER IS GRADED ON A SOMATIC CELL COUNT.
--
-- A cows' milk barn's tier comes from one SCC figure derived from the herd health
-- score (a straight line, 100,000 at a score of 100 to 1,000,000 at 0), graded on
-- the mean of the last 3 periods (3 x daysPerPeriod daily samples): Premium to
-- 200,000, Standard to 400,000, Reduced to 750,000, Poor above. Buffalo and other
-- barns keep the score grade. The line, the 200,000 boundary and the window are game
-- choices with no source (maintainers, issue 87). Everything here goes through the
-- real entries: updateAllBarns (the daily tick), the wire write and read, the ledger
-- and own-file save and load, getBarnRows, and the herd advisory.
--
--!load: src/Logger.lua, src/DairyConstants.lua, src/FeedProvenance.lua, src/DairyCoreManager.lua, src/DairyCollectionRefusal.lua, src/network/DairyCollectionStatusEvents.lua, src/DairyCollectionRoute.lua

local NET = DairyConstants.NETWORK

g_currentMission = {
  _isServer = true,
  missionInfo = { savegameDirectory = "savegame1" },
  environment = { currentDay = 100, daysPerPeriod = 1, dayTime = 12 * 3600 * 1000 },
  money = {},
}
function g_currentMission:getIsServer() return self._isServer end
g_fillTypeManager = {
  getFillTypeIndexByName = function(_, name)
    if name == "MILK" then return 1 elseif name == "BUFFALOMILK" then return 2 end
    return 0
  end,
  getFillTypeNameByIndex = function(_, idx)
    if idx == 1 then return "MILK" elseif idx == 2 then return "BUFFALOMILK" end
    return nil
  end,
}
g_server = {}
g_modIsLoaded = {}

local function asServer(flag) g_currentMission._isServer = flag end

-- A barn whose production factor (so its herd score) the test sets directly.
local function addBarn(m, id, opts)
  opts = opts or {}
  local placeable = {
    getGlobalProductionFactor = function() return (opts.holder or {}).score / 100 end,
    spec_husbandryMilk = opts.fillTypes and { fillTypes = opts.fillTypes } or nil,
  }
  local holder = opts.holder
  m.barns[id] = {
    barnId = id, farmId = 1, herdHealthScore = 60, milkQualityTier = "standard",
    feedSourceFields = {}, mycotoxinPenalty = 0, spoilageStatus = "fresh",
    _placeable = placeable, lastKnownMilkLevel = {}, lastCollectionLitres = {},
  }
  return m.barns[id], holder
end

local function newManager()
  local m = DairyCoreManager.new()
  m.disabled = false
  m.discoverBarns = function() end
  m._markBarnsDirty = function() end
  return m
end

-- One barn at a given score, ticked through the real daily entry once per call.
local function oneBarn(opts)
  local m = newManager()
  local holder = { score = opts.score or 60 }
  opts.holder = holder
  local b = addBarn(m, "b1", opts)
  local day = 0
  local function tick(score)
    holder.score = score
    day = day + 1
    m:updateAllBarns(day)
  end
  return m, b, tick, holder
end

-- ══════════════════════════════════════════════════════════
-- BAR 1: THE GRADE BOUNDARIES, ON ONE DAY'S FIGURE
-- ══════════════════════════════════════════════════════════
-- The line: SCC = 1,000,000 - 9,000 x score. 200,000 is a score of 88.89, 400,000
-- is 66.67, 750,000 is 27.78. Each pair is one step either side of a boundary.

for _, c in ipairs({
  { 89, "premium" }, { 88, "standard" },
  { 67, "standard" }, { 66, "reduced" },
  { 28, "reduced" },  { 27, "poor" },
  { 100, "premium" }, { 0, "poor" },
}) do
  local m, b, tick = oneBarn({ score = c[1] })
  tick(c[1])
  T.eq(string.format("score %d gives the %s tier", c[1], c[2]), b.milkQualityTier, c[2])
end

do
  local m, b, tick = oneBarn({ score = 100 })
  tick(100)
  T.near("score 100 gives 100,000 cells per ml", b.sccAvg, 100000, 1e-6)
  tick(0)
  -- two samples (100,000 and 1,000,000) at 1 day per period: window is 3 days
  T.near("the figure is the mean of the samples held", b.sccAvg, 550000, 1e-6)
  T.near("the line at score 0 is 1,000,000", m:_sccForScore(0), 1000000, 1e-6)
  T.near("a score off the scale is clamped (high)", m:_sccForScore(250), 100000, 1e-6)
  T.near("a score off the scale is clamped (low)", m:_sccForScore(-40), 1000000, 1e-6)
  T.near("a NaN score reads as the worst count", m:_sccForScore(0/0), 1000000, 1e-6)
end

-- The ceilings are inclusive: a count of exactly 400,000 is Standard, 750,000 Reduced.
do
  local m = newManager()
  T.eq("exactly 200,000 is Premium", m:_qualityTierForScc(200000).key, "premium")
  T.eq("200,001 is Standard", m:_qualityTierForScc(200001).key, "standard")
  T.eq("exactly 400,000 is Standard", m:_qualityTierForScc(400000).key, "standard")
  T.eq("400,001 is Reduced", m:_qualityTierForScc(400001).key, "reduced")
  T.eq("exactly 750,000 is Reduced", m:_qualityTierForScc(750000).key, "reduced")
  T.eq("750,001 is Poor", m:_qualityTierForScc(750001).key, "poor")
end

-- ══════════════════════════════════════════════════════════
-- BAR 2: THE 3 PERIOD AVERAGE, AT 1 AND AT 28 DAYS PER PERIOD
-- ══════════════════════════════════════════════════════════

do
  -- 1 day per period: the window is 3 samples. 100, 100, 100 then two bad days.
  g_currentMission.environment.daysPerPeriod = 1
  local m, b, tick = oneBarn({ score = 100 })
  tick(100); tick(100); tick(100)
  T.eq("1 d/period: a clean herd is Premium", b.milkQualityTier, "premium")
  tick(0)   -- (100,000 + 100,000 + 1,000,000) / 3 = 400,000 exactly
  T.near("1 d/period: one bad day averages to 400,000", b.sccAvg, 400000, 1e-6)
  T.eq("1 d/period: exactly 400,000 is Standard", b.milkQualityTier, "standard")
  tick(0)   -- (100,000 + 1,000,000 + 1,000,000) / 3 = 700,000
  T.eq("1 d/period: two bad days are Reduced", b.milkQualityTier, "reduced")
  T.eq("1 d/period: the history holds 3 samples", #b.sccHistory, 3)
  tick(0)
  T.eq("1 d/period: three bad days are Poor", b.milkQualityTier, "poor")
  T.eq("1 d/period: the history stays at 3 samples", #b.sccHistory, 3)

  -- 28 days per period: the window is 84 samples, so a bad week barely moves it.
  g_currentMission.environment.daysPerPeriod = 28
  local m2, b2, tick2 = oneBarn({ score = 100 })
  for _ = 1, 28 do tick2(100) end
  for _ = 1, 7 do tick2(0) end   -- 28 clean days then 7 bad: (28 x 100k + 7 x 1M) / 35
  T.near("28 d/period: a bad week is diluted", b2.sccAvg, (28 * 100000 + 7 * 1000000) / 35, 1e-6)
  T.eq("28 d/period: the same bad week is still Standard", b2.milkQualityTier, "standard")
  for _ = 1, 100 do tick2(0) end
  T.eq("28 d/period: the history is capped at 84 samples", #b2.sccHistory, 84)
  T.eq("28 d/period: a long bad spell is Poor", b2.milkQualityTier, "poor")
  g_currentMission.environment.daysPerPeriod = 1
end

-- A day is sampled once, however often the entry runs.
do
  local m, b, tick, holder = oneBarn({ score = 100 })
  holder.score = 100
  m:updateAllBarns(7); m:updateAllBarns(7); m:updateAllBarns(7)
  T.eq("the same day is sampled once", #b.sccHistory, 1)
  m:updateAllBarns(8)
  T.eq("the next day is sampled", #b.sccHistory, 2)  -- a direct call with no day (a test, a console command) takes no sample
  m:_updateBarnHealth(b)
  m:_updateBarnHealth(b)
  T.eq("a call with no day takes no sample", #b.sccHistory, 2)
end

-- An absurd or missing daysPerPeriod falls back to a window of 3 days.
do
  for _, dpp in ipairs({ 0, -4, "x", 1e9 }) do
    g_currentMission.environment.daysPerPeriod = dpp
    local m = newManager()
    local d = m:_daysPerPeriod()
    T.ok("daysPerPeriod " .. tostring(dpp) .. " reads inside 1..28", d >= 1 and d <= 28)
  end
  g_currentMission.environment.daysPerPeriod = nil
  T.eq("a missing daysPerPeriod reads 1", newManager():_daysPerPeriod(), 1)
  g_currentMission.environment.daysPerPeriod = 1
end

-- ══════════════════════════════════════════════════════════
-- BAR 3: COWS' MILK ONLY
-- ══════════════════════════════════════════════════════════

do
  -- Buffalo only: no SCC, the score grade (score 60 is Standard by minScore, and 70
  -- is Standard on either grade, so use 62: Standard by score, Reduced by SCC).
  local m, b, tick = oneBarn({ score = 62, fillTypes = { 2 } })
  tick(62)
  T.eq("a buffalo barn has no SCC", b.sccAvg, nil)
  T.eq("a buffalo barn keeps the score grade", b.milkQualityTier, "standard")
  local mc, bc, tickc = oneBarn({ score = 62, fillTypes = { 1 } })
  tickc(62)
  T.eq("a cows' milk barn at the same score is graded on SCC", bc.milkQualityTier, "reduced")
  local mm, bm, tickm = oneBarn({ score = 62, fillTypes = { 2, 1 } })
  tickm(62)
  T.ok("a barn with cows' milk among its milk has an SCC", bm.sccAvg ~= nil)
  local m2, b2, tick2 = oneBarn({ score = 62 })
  tick2(62)
  T.ok("a barn with no readable milk type is a cows' barn", b2.sccAvg ~= nil)

  local rows = m:getBarnRows()
  T.eq("a buffalo row has no scc", rows[1].scc, nil)
  local crow = mc:getBarnRows()[1]
  T.eq("a cows' row carries the whole count", crow.scc, math.floor(bc.sccAvg + 0.5))
  T.eq("the row's scc is a server fact on the server", crow.trust.scc, DairyConstants.TRUST.SERVER)
end

-- ══════════════════════════════════════════════════════════
-- BAR 4: THE WIRE (STRIDE 24) AND THE SAVES
-- ══════════════════════════════════════════════════════════

T.eq("the barn record is 24 slots", NET.BARN_STRIDE, 24)

do
  asServer(true)
  local m = newManager()
  local h1, h2 = { score = 80 }, { score = 30 }
  local b1 = addBarn(m, "cow", { holder = h1, fillTypes = { 1 } })
  local b2 = addBarn(m, "buf", { holder = h2, fillTypes = { 2 } })
  m:updateAllBarns(1)
  local arr = m:_onWriteBarnState()
  T.eq("two barns write two whole records", #arr, NET.BARN_STRIDE * 2)
  local nilSeen = false
  for i = 1, #arr do if arr[i] == nil then nilSeen = true end end
  T.ok("no nil slot on the wire", not nilSeen)

  asServer(false)
  local client = newManager()
  client.barns["cow"] = { barnId = "cow", farmId = 1, feedSourceFields = {} }
  client.barns["buf"] = { barnId = "buf", farmId = 1, feedSourceFields = {} }
  client:_onReadBarnState(arr)
  T.near("the client holds the server's count", client.barns["cow"].sccAvg, b1.sccAvg, 1e-6)
  T.eq("a barn with no count reads no count on the client", client.barns["buf"].sccAvg, nil)
  T.eq("the buffalo barn's tier still arrives", client.barns["buf"].milkQualityTier, b2.milkQualityTier)
  T.eq("the client tier is the server's", client.barns["cow"].milkQualityTier, b1.milkQualityTier)
  local row = nil
  for _, r in ipairs(client:getBarnRows()) do if r.barnId == "cow" then row = r end end
  T.eq("the client row shows the count", row.scc, math.floor(b1.sccAvg + 0.5))
  T.eq("the client row marks the count as a server fact", row.trust.scc, DairyConstants.TRUST.SERVER)
  asServer(true)

  -- a record one slot short is refused, not read at the wrong offset
  local short = {}
  for i = 1, #arr - 1 do short[i] = arr[i] end
  local c2 = newManager()
  c2.barns["cow"] = { barnId = "cow", farmId = 1, feedSourceFields = {} }
  c2:_onReadBarnState(short)
  T.eq("a short payload applies nothing", c2.barns["cow"].sccAvg, nil)
end

-- The ledger: history and last sampled day survive; a restored barn does not
-- sample its day again.
do
  asServer(true)
  local m, b, tick = oneBarn({ score = 90 })
  tick(90); tick(70); tick(50)
  local data = m:_serializeBarns()
  local m2 = newManager()
  m2:_deserializeBarns(data)
  local r = m2.barns["b1"]
  T.eq("the history survives the ledger", #r.sccHistory, 3)
  T.near("the count survives the ledger", r.sccAvg, b.sccAvg, 1)
  T.eq("the last sampled day survives", r.sccLastDay, b.sccLastDay)
  r.herdHealthScore = 50
  r._placeable = { getGlobalProductionFactor = function() return 0.5 end }
  m2.discoverBarns = function() end
  m2:updateAllBarns(3)   -- day 3 was already sampled before the save
  T.eq("a reloaded barn does not sample the same day twice", #r.sccHistory, 3)
  m2:updateAllBarns(4)
  T.eq("it samples the next day", #r.sccHistory, 3)  -- window of 3 at 1 d/period
  T.eq("and keeps the newest sample", math.floor(r.sccHistory[3] + 0.5), 550000)
end

-- An old save (no history): the stored tier stands until the first sample, no error.
do
  local m = newManager()
  m:_deserializeBarns({ b1 = { herdHealthScore = 61, milkQualityTier = "standard" } })
  local r = m.barns["b1"]
  T.eq("an old save has no count yet", r.sccAvg, nil)
  T.eq("an old save keeps its stored tier", r.milkQualityTier, "standard")
  T.eq("an old save row has no scc", (function()
    for _, x in ipairs(m:getBarnRows()) do return x.scc end
  end)(), nil)
end

-- The own file (no StateLedger).
do
  local DISK = {}
  local XF = {}
  XF.__index = XF
  XMLFile = {}
  function XMLFile.create(_, path, _) return setmetatable({ path = path, data = {} }, XF) end
  function XMLFile.loadIfExists(_, path, _)
    if DISK[path] == nil then return nil end
    local copy = {}
    for k, v in pairs(DISK[path]) do copy[k] = v end
    return setmetatable({ path = path, data = copy }, XF)
  end
  function XF:setString(k, v) self.data[k] = tostring(v) end
  function XF:setInt(k, v)    self.data[k] = math.floor(v) end
  function XF:setFloat(k, v)  self.data[k] = v + 0.0 end
  function XF:getString(k, d) local v = self.data[k]; if v == nil then return d end return tostring(v) end
  function XF:getInt(k, d)    local v = self.data[k]; if v == nil then return d end return math.floor(tonumber(v)) end
  function XF:getFloat(k, d)  local v = self.data[k]; if v == nil then return d end return tonumber(v) end
  function XF:save()
    local snap = {}
    for k, v in pairs(self.data) do snap[k] = v end
    DISK[self.path] = snap
  end
  function XF:delete() end
  function XF:iterate(base, fn)
    local i = 0
    while true do
      local prefix = string.format("%s(%d)#", base, i)
      local found = false
      for k in pairs(self.data) do
        if k:sub(1, #prefix) == prefix then found = true break end
      end
      if not found then break end
      fn(i + 1, string.format("%s(%d)", base, i))
      i = i + 1
    end
  end

  asServer(true)
  local m, b, tick = oneBarn({ score = 90 })
  tick(90); tick(70); tick(50)
  m:_saveOwnFile()
  local m2 = newManager()
  m2:_loadOwnFile()
  local r = m2.barns["b1"]
  T.ok("the barn survives the own file", r ~= nil)
  T.eq("the history survives the own file", r and #r.sccHistory, 3)
  T.near("the count survives the own file", r and r.sccAvg, b.sccAvg, 1)
  T.eq("the last sampled day survives the own file", r and r.sccLastDay, 3)
end

-- ══════════════════════════════════════════════════════════
-- BAR 5: THE HERD ADVISORY CUTOFF FOLLOWS THE GRADE
-- ══════════════════════════════════════════════════════════

do
  local m = newManager()
  local cowBarn = { barnId = "c", farmId = 1, sccAvg = 300000 }
  local buffaloBarn = { barnId = "bf", farmId = 1,
    _placeable = { spec_husbandryMilk = { fillTypes = { 2 } } } }
  local clientBuffalo = { barnId = "cb", farmId = 1 }   -- a client: no placeable, no count on the wire
  T.near("a barn with a count is flagged at the score of the 400,000 ceiling",
    m:_herdAdvisoryCutoff(cowBarn), 600000 / 9000, 1e-9)
  T.eq("a buffalo barn keeps the Standard score boundary", m:_herdAdvisoryCutoff(buffaloBarn), 60)
  T.eq("a client barn with no count keeps the Standard score boundary (no placeable to read)",
    m:_herdAdvisoryCutoff(clientBuffalo), 60)
end

-- ══════════════════════════════════════════════════════════
-- BAR 6: SKIPPED DAYS, AND A BARN WHOSE MILK CANNOT BE READ THIS PASS
-- ══════════════════════════════════════════════════════════

do
  -- 1 d/period, window 3. A healthy barn then a 20 day jump at score 0: the window
  -- is days, so the old healthy samples are gone, not still averaged in.
  g_currentMission.environment.daysPerPeriod = 1
  local m, b, tick, holder = oneBarn({ score = 100 })
  m:updateAllBarns(1)
  holder.score = 0
  m:updateAllBarns(21)
  T.eq("a 20 day jump fills the window with the current figure", #b.sccHistory, 3)
  T.eq("so the tier follows the days that passed", b.milkQualityTier, "poor")
end

do
  local m, b, tick, holder = oneBarn({ score = 100 })
  tick(100)
  local before = b.sccAvg
  local placeable = b._placeable
  b._placeable = nil
  holder.score = 0
  m:updateAllBarns(2)
  T.near("a barn with no placeable keeps its count", b.sccAvg, before, 1e-9)
  T.eq("and its history", #b.sccHistory, 1)
  b._placeable = placeable
end
