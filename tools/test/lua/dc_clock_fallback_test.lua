-- dc_clock_fallback_test.lua - THEME 1 CLOCK: DairyCore without Time Guard.
--
-- DairyCore's daily herd update, hourly spoilage and collection round, and its contract
-- settlement all ran only from Time Guard's ticks and accruals. Without Time Guard
-- nothing subscribed, nothing ran, and nothing said so. It now runs the same updates
-- from the game's own DAY_CHANGED and HOUR_CHANGED messages (the ones Time Guard relays),
-- and hands over to Time Guard if that appears later. Every row drives the real
-- DairyCoreManager:update (the per-frame bind) and publishes the engine messages; no row
-- calls a tick handler directly. Nothing here reads real time.
--
--!load: src/Logger.lua, src/DairyConstants.lua, src/FeedProvenance.lua, src/DairyCoreManager.lua, src/DairyCollectionRefusal.lua, src/network/DairyCollectionStatusEvents.lua, src/DairyCollectionRoute.lua

local STAGES = DairyConstants.SPOILAGE.STAGES

-- ── Engine mock ─────────────────────────────────────────────
local env = { currentDay = 100, currentMonotonicDay = 100, dayTime = 12 * 3600 * 1000 }
g_currentMission = { _isServer = true, missionInfo = { savegameDirectory = "savegame1" }, environment = env, money = {} }
function g_currentMission:getIsServer() return self._isServer end
function g_currentMission:addMoney(income, farmId, mtype) self.money[#self.money + 1] = { income = income, farmId = farmId } end
MoneyType = { OTHER = 1 }
g_fillTypeManager = {
  getFillTypeIndexByName = function(_, name) if name == "MILK" then return 1 end return 0 end,
  getFillTypeByIndex = function() return { pricePerLiter = 1.0 } end,
}
g_server = {}
g_modIsLoaded = {}
g_timeGuard = nil

MessageType = { DAY_CHANGED = "DAY_CHANGED", HOUR_CHANGED = "HOUR_CHANGED" }
local subs = {}
g_messageCenter = {
  subscribe = function(_, msg, fn, target) subs[#subs + 1] = { msg = msg, fn = fn, target = target } end,
  unsubscribe = function(_, msg, target)
    for i = #subs, 1, -1 do if subs[i].msg == msg and subs[i].target == target then table.remove(subs, i) end end
  end,
  unsubscribeAll = function(_, target)
    for i = #subs, 1, -1 do if subs[i].target == target then table.remove(subs, i) end end
  end,
  publish = function(_, msg, ...)
    local list = {}
    for _, s in ipairs(subs) do if s.msg == msg then list[#list + 1] = s end end
    for _, s in ipairs(list) do s.fn(s.target, ...) end
  end,
}
local function subCount(target)
  local n = 0
  for _, s in ipairs(subs) do if s.target == target then n = n + 1 end end
  return n
end

local infoLines = {}
Logging.info = function(fmt, ...) local ok, s = pcall(string.format, fmt, ...); infoLines[#infoLines + 1] = ok and s or tostring(fmt) end
local function logged(pattern)
  for _, l in ipairs(infoLines) do if string.find(l, pattern, 1, true) then return true end end
  return false
end

local function makePlaceable(cows)
  return {
    spec_husbandry = { unloadingStation = { fillLevels = {}, listeners = {} } },
    spec_husbandryMilk = {},
    getUniqueId = function() return "b1" end,
    getOwnerFarmId = function() return 1 end,
    getNumOfAnimals = function() return cows or 0 end,
  }
end

local function newManager()
  local m = DairyCoreManager.new()
  m.disabled = false
  m._markBarnsDirty = function() end
  return m
end

local function newBarn(m)
  local p = makePlaceable(6)
  g_currentMission.placeableSystem = { placeables = { p } }   -- the engine's own list: discovery finds the barn each day
  local b = m:_getOrCreateBarn("b1", 1, p)
  b.lastCollectionHours = 2100
  b.lastCollectionDay = 87
  b.nextCollectionDue = 1
  return b
end

local function addContract(m, id, days)
  m.contracts[id] = {
    contractId = id, barnId = "b1", farmId = 1, type = "standard", volumeTarget = 1e9, termDays = days,
    daysRemaining = days, premiumRate = 1.1, qualityRequired = "standard", delivered = 0, settled = false,
  }
end

local function setDay(day) env.currentMonotonicDay = day; env.currentDay = day end
local function publishHour() g_messageCenter:publish(MessageType.HOUR_CHANGED) end
local function publishDay() g_messageCenter:publish(MessageType.DAY_CHANGED) end

-- ══════════════════════════════════════════════════════════
-- A: no Time Guard: the mod binds the game calendar and says so
-- ══════════════════════════════════════════════════════════
local m = newManager()
local barn = newBarn(m)
T.eq("A0 [reached: no Time Guard in this world]", m:_getTimeGuard(), nil)
T.eq("A1 before the first frame nothing is bound", subCount(m), 0)
m:update(16)
T.eq("A2 the first frame binds the day and hour messages", subCount(m), 2)
T.eq("A3 the clock source is the game calendar", m.clockSource, "calendar")
T.ok("A4 the mod says it is running without Time Guard", logged("Time Guard not found"))
local lines = #infoLines
for _ = 1, 5 do m:update(16) end
T.eq("A5 more frames do not stack subscriptions", subCount(m), 2)
T.eq("A6 and do not repeat the notice", #infoLines, lines)

local status = m:consoleCommandStatus()
T.ok("A7 dairyStatus names the clock source", string.find(tostring(status), "clock=calendar", 1, true) ~= nil)

-- ══════════════════════════════════════════════════════════
-- B: the hourly update runs from HOUR_CHANGED
-- ══════════════════════════════════════════════════════════
T.ok("B0 the barn has no spoilage reading yet", barn.spoilageStatus == nil or barn.spoilageStatus == STAGES.fresh.key)
publishHour()
T.ok("B1 an hour message ages the milk (the spoilage band moved off Fresh)",
  barn.spoilageStatus ~= nil and barn.spoilageStatus ~= STAGES.fresh.key)

-- ══════════════════════════════════════════════════════════
-- C: the daily update and contract settlement run from DAY_CHANGED
-- ══════════════════════════════════════════════════════════
addContract(m, 1, 5)
local before = m.barns["b1"].herdHealthScore
publishDay()
T.eq("C1 a day message settles a contract day", m.contracts[1].daysRemaining, 4)
T.ok("C2 and accrues delivery", m.contracts[1].delivered > 0)
T.ok("C3 and scores the herd (the daily herd update ran)", m.barns["b1"].herdHealthScore ~= nil)
setDay(104)                                    -- a sleep skips from day 100 to 104; one message arrives
publishDay()
T.eq("C4 a skip from day 100 to 104 settles four days, not one", m.contracts[1].daysRemaining, 0)
T.ok("C5 the last day pays and closes the contract", m.contracts[1].settled == true and #g_currentMission.money == 1)
setDay(106)
publishDay()
T.eq("C6 a settled contract is not paid again", #g_currentMission.money, 1)

-- ══════════════════════════════════════════════════════════
-- D: Time Guard present: it is the clock, the fallback never binds
-- ══════════════════════════════════════════════════════════
local ticks, accruals = {}, {}
local tg = {
  subscribeTick = function(_, ev, id, fn) ticks[ev] = { id = id, fn = fn } end,
  registerAccrual = function(_, id, spec) accruals[id] = spec end,
}
local noticesBefore = 0
for _, l in ipairs(infoLines) do if string.find(l, "Time Guard not found", 1, true) then noticesBefore = noticesBefore + 1 end end
g_timeGuard = tg
local m2 = newManager()
newBarn(m2)
m2:update(16)
T.eq("D1 with Time Guard the day tick is its subscription", ticks.day and ticks.day.id, "DairyCore_daily")
T.eq("D2 the hour tick is its subscription", ticks.hour and ticks.hour.id, "DairyCore_collection")
T.eq("D3 no game message is bound", subCount(m2), 0)
T.eq("D4 the clock source is Time Guard", m2.clockSource, "timeguard")
local noticesAfter = 0
for _, l in ipairs(infoLines) do if string.find(l, "Time Guard not found", 1, true) then noticesAfter = noticesAfter + 1 end end
T.eq("D5 no 'not found' notice when Time Guard is there", noticesAfter, noticesBefore)

-- ══════════════════════════════════════════════════════════
-- E: Time Guard arrives after the fallback started: hand over, no double run
-- ══════════════════════════════════════════════════════════
g_timeGuard = nil
for k in pairs(ticks) do ticks[k] = nil end
local m3 = newManager()
newBarn(m3)
addContract(m3, 7, 10)
m3:update(16)
T.eq("E1 [reached: the fallback is bound]", m3.clockSource, "calendar")
g_timeGuard = tg
m3:update(16)
T.eq("E2 Time Guard takes over", m3.clockSource, "timeguard")
T.eq("E3 the game messages are released", subCount(m3), 0)
T.ok("E4 the open contract gets its Time Guard accrual", accruals["DairyCore_contract_7"] ~= nil)
local days = m3.contracts[7].daysRemaining
setDay(env.currentMonotonicDay + 1)
publishDay()
T.eq("E5 a game day message no longer settles (Time Guard does)", m3.contracts[7].daysRemaining, days)
g_timeGuard = nil

-- ══════════════════════════════════════════════════════════
-- F: gates: a client simulates nothing, a stood-down mod runs nothing, teardown unbinds
-- ══════════════════════════════════════════════════════════
local m4 = newManager()
newBarn(m4)
addContract(m4, 3, 5)
m4:update(16)
g_currentMission._isServer = false
setDay(env.currentMonotonicDay + 1)
publishDay()
T.eq("F1 a client does not settle contracts from the day message", m4.contracts[3].daysRemaining, 5)
g_currentMission._isServer = true
m4.disabled = true
setDay(env.currentMonotonicDay + 1)
publishDay()
T.eq("F2 a stood-down mod (Precision Farming) settles nothing", m4.contracts[3].daysRemaining, 5)
m4.disabled = false
m4:onMissionDelete()
T.eq("F3 mission delete releases the game messages", subCount(m4), 0)
T.eq("F4 and clears the bound flag so the next mission binds again", m4.clockFallbackBound, false)
m4:update(16)
T.eq("F5 the next mission binds the calendar again", subCount(m4), 2)

-- ══════════════════════════════════════════════════════════
-- G: edges
-- ══════════════════════════════════════════════════════════
local m5 = newManager()
local savedMC = g_messageCenter
g_messageCenter = nil
local ok = pcall(function() m5:update(16) end)
T.ok("G1 no message center: the frame does not throw", ok and m5.clockSource == "none")
g_messageCenter = savedMC
local m6 = newManager()
newBarn(m6)
addContract(m6, 9, 3)
m6:update(16)
local d0 = m6.contracts[9].daysRemaining
m6:update(5000000)                              -- a huge frame: a fast time scale. Real time moves nothing.
m6:update(5000000)
T.eq("G2 frame length (dt) settles nothing: only the calendar does", m6.contracts[9].daysRemaining, d0)
env.currentMonotonicDay = nil                    -- a mission with only currentDay
env.currentDay = 120
publishDay()
T.eq("G3 a mission without currentMonotonicDay falls back to currentDay", m6.contracts[9].daysRemaining, d0 - 1)
env.currentDay = 122
publishDay()
T.eq("G4 and counts the days between messages from currentDay too", m6.contracts[9].daysRemaining, 0)

-- Time Guard whose subscription fails: the calendar clock keeps running
local m7 = newManager()
newBarn(m7)
m7:update(16)
g_timeGuard = { subscribeTick = function() error("subscribe failed") end }
m7:update(16)
T.eq("G5 a failing Time Guard leaves the calendar clock bound", m7.clockSource, "calendar")
T.eq("G6 and the message subscriptions are kept", subCount(m7), 2)
g_timeGuard = nil
m7:onMissionDelete()
T.eq("G7 mission delete resets the clock source", m7.clockSource, "none")

-- a mission torn down while Time Guard is the clock reports no clock
g_timeGuard = { subscribeTick = function() end, registerAccrual = function() end }
local m8 = newManager()
m8:update(16)
T.eq("G8 [reached: Time Guard is the clock]", m8.clockSource, "timeguard")
m8:onMissionDelete()
T.eq("G9 mission delete resets the clock source", m8.clockSource, "none")
g_timeGuard = nil

-- days per month changes in a save: the engine rescales currentDay, not currentMonotonicDay.
-- Milk age (absolute hours) must not jump, and the hour tick must not age the barn.
local m9 = newManager()
local b9 = newBarn(m9)
env.currentMonotonicDay = 100
env.currentDay = 100
local hoursBefore = m9:_nowHours()
env.currentDay = 7                               -- the rescaled day count after a month length change
T.eq("H1 milk age hours do not jump when the engine rescales currentDay", m9:_nowHours(), hoursBefore)
