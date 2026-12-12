-- dc_standdown_test.lua - with Precision Farming loaded DairyCore does nothing and never writes.
--
-- onMissionLoaded stands the mod down (self.disabled) and returns before it loads its own
-- file. update() and save() did not check the flag: every frame still bound StateLedger,
-- NetworkSync, Settings Hub and Time Guard, and save() with no StateLedger wrote an EMPTY
-- FS25_DairyCore.xml over the real one (barns, rota, provenance, contracts lost) for a player
-- who ran Precision Farming for a session and then removed it. Gating alone is not enough: the
-- engine drops a file a mod leaves unwritten in a save (measured in game), so a stood-down mod
-- writes back the file it held at load, unchanged. Every PF row goes through the
-- hooks the real main.lua installs (loadMission00Finished, FSBaseMission.update,
-- FSCareerMissionInfo.saveToXMLFile, FSBaseMission.delete), with an in-memory XML file.
--
--!load: src/Logger.lua, src/DairyConstants.lua, src/FeedProvenance.lua, src/DairyCoreManager.lua, src/DairyCollectionRefusal.lua, src/network/DairyCollectionStatusEvents.lua, src/DairyCollectionRoute.lua, tools/test/lua/standdown_hooks_stub.lua, main.lua

-- ── in-memory XMLFile (the subset the own-file path uses), counting creates ───
local DISK, CREATES, SAVES, OPEN = {}, 0, 0, 0
local UNREADABLE, SAVETO_FAILS = false, false
local XF = {}
XF.__index = XF
XMLFile = {}
function XMLFile.create(_, path, _) CREATES = CREATES + 1; return setmetatable({ path = path, data = {} }, XF) end
function XMLFile.loadIfExists(name, path, _)
  if DISK[path] == nil then return nil end
  if UNREADABLE and name == "dc_keepXML" then return nil end
  local copy = {}
  for k, v in pairs(DISK[path]) do copy[k] = v end
  if name == "dc_keepXML" then OPEN = OPEN + 1 end
  return setmetatable({ path = path, data = copy, name = name }, XF)
end
function XF:setString(k, v) self.data[k] = tostring(v) end
function XF:setInt(k, v)    self.data[k] = math.floor(v) end
function XF:setFloat(k, v)  self.data[k] = v + 0.0 end
function XF:getString(k, d) local v = self.data[k]; if v == nil then return d end return tostring(v) end
function XF:getInt(k, d)    local v = self.data[k]; if v == nil then return d end return math.floor(tonumber(v)) end
function XF:getFloat(k, d)  local v = self.data[k]; if v == nil then return d end return tonumber(v) end
function XF:save()
  SAVES = SAVES + 1
  local snap = {}
  for k, v in pairs(self.data) do snap[k] = v end
  DISK[self.path] = snap
end
function XF:saveTo(path)           -- the engine's saveXMLFileTo: the handle's content, to another path
  if SAVETO_FAILS then return false end
  SAVES = SAVES + 1
  local snap = {}
  for k, v in pairs(self.data) do snap[k] = v end
  DISK[path] = snap
  return true
end
function XF:delete() if self.name == "dc_keepXML" then OPEN = OPEN - 1 end end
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

local PATH = "savegame1/FS25_DairyCore.xml"
local function bytes(path)       -- a deterministic image of the stored file
  local d = DISK[path]
  if d == nil then return "<no file>" end
  local keys = {}
  for k in pairs(d) do keys[#keys + 1] = k end
  table.sort(keys)
  local out = {}
  for _, k in ipairs(keys) do out[#out + 1] = k .. "=" .. tostring(d[k]) end
  return table.concat(out, "\n")
end

-- ── fake companions that count what they are given ───────────────────────────
local C
local function world(opts)
  C = { ledgerMods = 0, nsMods = 0, hubMods = 0, ticks = 0, ledgerSerialized = 0 }
  g_stateLedger, g_networkSync, g_settingsHub, g_timeGuard = nil, nil, nil, nil
  if opts.ledger then
    g_stateLedger = { registerModule = function() C.ledgerMods = C.ledgerMods + 1 end }
  end
  g_networkSync = { registerModule = function() C.nsMods = C.nsMods + 1; return true end,
                    markDirty = function() end }
  g_settingsHub = { registerModule = function() C.hubMods = C.hubMods + 1 end }
  g_timeGuard = { subscribeTick = function() C.ticks = C.ticks + 1 end }
  g_currentMission._isServer = opts.server ~= false
  g_currentMission.stateLedger, g_currentMission.networkSync = nil, nil
  g_currentMission.settingsHub, g_currentMission.timeGuard = nil, nil
  g_currentMission.placeableSystem = { placeables = {} }
end

local function savedBarn(id, score)
  return {
    barnId = id, farmId = 1, herdHealthScore = score, milkQualityTier = "premium", spoilageStatus = "Fresh",
    feedSourceFields = {}, feedDiseaseFlag = false, assignedWorkerId = 17,
    lastKnownMilkLevel = {}, lastCollectionLitres = {},
    rotaState = DairyConstants.COLLECTION.ROTA_STATES.UNASSIGNED, ritterMode = false,
  }
end

-- The "real file": written by an earlier session that did not run PF.
local GOLD
local function restore()
  local snap = {}
  for k, v in pairs(GOLD) do snap[k] = v end
  DISK[PATH] = snap
end
local function realFile()
  DISK = {}
  world({})
  g_stateLedger = nil
  local prev = g_modIsLoaded.FS25_precisionFarming
  g_modIsLoaded.FS25_precisionFarming = nil
  local m = DairyCoreManager.new()
  m.barns[7] = savedBarn(7, 83)
  m.barns[9] = savedBarn(9, 41)
  m.nextContractId = 12
  m:_saveOwnFile()
  g_modIsLoaded.FS25_precisionFarming = prev
  GOLD = {}
  for k, v in pairs(DISK[PATH]) do GOLD[k] = v end
  return bytes(PATH)
end

-- The engine's own part of a save (the function main.lua appends to) removes a file the mod does not
-- write again: measured in game, a save by a mod that left its file alone ended with no file.
local realSave = FSCareerMissionInfo.saveToXMLFile
FSCareerMissionInfo.saveToXMLFile = function(...) DISK[PATH] = nil return realSave(...) end
-- main.lua appended its hook to the stub already; model the engine by wrapping the appended chain
local mgr = g_dairyCoreManager          -- built by the real main.lua

-- ── G: the same hooks drive a normal mission (no PF): the stand-down gates must not leak ──
DISK = {}
world({})
g_modIsLoaded.FS25_precisionFarming = nil
CREATES = 0
g_currentMission.dairyCoreManager = mgr
local fakeNs, fakeHub, fakeTg = g_networkSync, g_settingsHub, g_timeGuard
g_networkSync, g_settingsHub, g_timeGuard = nil, nil, nil      -- the companions load after DairyCore
Mission00.loadMission00Finished()
T.eq("G0 nothing to bind at load", C.nsMods + C.hubMods + C.ticks, 0)
g_networkSync, g_settingsHub, g_timeGuard = fakeNs, fakeHub, fakeTg
FSBaseMission.update(g_currentMission, 600)
T.eq("G1 no PF: the update hook binds NetworkSync", C.nsMods > 0, true)
T.eq("G2 no PF: the update hook binds Settings Hub", C.hubMods > 0, true)
T.eq("G3 no PF: the update hook has Time Guard subscribed", C.ticks > 0, true)
FSCareerMissionInfo.saveToXMLFile()
T.eq("G4 no PF, server, no ledger: the save hook writes the own file", CREATES, 1)
FSBaseMission.delete()
mgr.barns = {}
T.ok("0 [reached: main.lua built the manager and installed its hooks]",
  mgr ~= nil and Mission00.loadMission00Finished ~= nil and FSBaseMission.update ~= nil
  and FSCareerMissionInfo.saveToXMLFile ~= nil)
g_currentMission.dairyCoreManager = mgr

-- Spies on the per-frame work, so a call is counted even when it changes nothing visible.
local SPY = {}
for _, name in ipairs({ "_bindBedrock", "_subscribeClock", "_retryDiscovery", "discoverBarns",
                        "_updateBreedSurfaceFallback", "_collectionRouteUpdate", "_saveOwnFile" }) do
  local orig = mgr[name]
  SPY[name] = 0
  mgr[name] = function(self, ...) SPY[name] = SPY[name] + 1; return orig(self, ...) end
end
local function spyTotal() local n = 0 for _, v in pairs(SPY) do n = n + v end return n end

-- ── A: PF loaded, no StateLedger (the destructive case) ──────────────────────
local before = realFile()
T.ok("A0 [reached: the real file has two barns]", before:find("barn%(1%)") ~= nil)
world({})
g_modIsLoaded.FS25_precisionFarming = true
CREATES, SAVES = 0, 0
for k in pairs(SPY) do SPY[k] = 0 end
Mission00.loadMission00Finished()
T.eq("A1 the mod stood down", mgr.disabled, true)
for _ = 1, 8 do FSBaseMission.update(g_currentMission, 600) end
T.eq("A2 no StateLedger module registered", C.ledgerMods, 0)
T.eq("A3 no NetworkSync module registered", C.nsMods, 0)
T.eq("A4 no Settings Hub registration", C.hubMods, 0)
T.eq("A5 no Time Guard subscription", C.ticks, 0)
T.eq("A6 bedrock never bound", mgr.bedrockBound, false)
T.eq("A7 clock never bound", mgr.clockBound, false)
T.eq("A8 no bind, retry, discovery or route work ran in update", spyTotal(), 0)
T.eq("A9 discovery is not left to retry", mgr._discoveryRetries, 0)
FSCareerMissionInfo.saveToXMLFile()
T.eq("A10 the save hook created no file", CREATES, 0)
T.eq("A11 the held file was written back once", SAVES, 1)
T.eq("A12 the own file is byte-identical", bytes(PATH), before)
T.eq("A12b the held handle is open until the mission ends", OPEN, 1)
T.eq("A13 [precondition] the manager never loaded the file", mgr:_countBarns(), 0)
-- A second save and the mission delete (the engine saves again and then tears down)
FSCareerMissionInfo.saveToXMLFile()
T.eq("A14 still byte-identical after a second save", bytes(PATH), before)
FSBaseMission.delete()
T.eq("A14b the held handle is released at the mission delete", OPEN, 0)
T.eq("A15 still nothing registered after the delete", C.ledgerMods + C.nsMods + C.hubMods + C.ticks, 0)

-- ── B: PF loaded with a StateLedger present ──────────────────────────────────
world({ ledger = true })
restore()
SAVES = 0
Mission00.loadMission00Finished()
for _ = 1, 8 do FSBaseMission.update(g_currentMission, 600) end
FSCareerMissionInfo.saveToXMLFile()
T.eq("B1 ledger: no module registered per frame", C.ledgerMods, 0)
T.eq("B2 ledger: NetworkSync and hub and Time Guard quiet too", C.nsMods + C.hubMods + C.ticks, 0)
T.eq("B3 ledger: the mod writes nothing", SAVES, 0)
FSBaseMission.delete()
T.eq("B4 ledger: no handle left open", OPEN, 0)

-- ── C: PF on a client ────────────────────────────────────────────────────────
world({ server = false })
restore()
SAVES, CREATES = 0, 0
Mission00.loadMission00Finished()
for _ = 1, 8 do FSBaseMission.update(g_currentMission, 600) end
FSCareerMissionInfo.saveToXMLFile()
T.eq("C1 client: nothing registered", C.ledgerMods + C.nsMods + C.hubMods + C.ticks, 0)
T.eq("C2 client: nothing written", SAVES + CREATES, 0)
FSBaseMission.delete()
T.eq("C3 client: no handle left open", OPEN, 0)

-- ── D: next session without PF: the data survived and the mod runs as before ──
g_modIsLoaded.FS25_precisionFarming = nil
world({})
restore()
local d = DairyCoreManager.new()
d._markBarnsDirty = function() end
d:onMissionLoaded()
T.eq("D1 no PF: not disabled", d.disabled, false)
T.eq("D2 both barns came back from the file", d:_countBarns(), 2)
T.eq("D3 barn 7 score kept", d.barns[7] ~= nil and d.barns[7].herdHealthScore, 83)
T.eq("D4 barn 9 score kept", d.barns[9] ~= nil and d.barns[9].herdHealthScore, 41)
T.eq("D5 contract counter kept", d.nextContractId, 12)
d:update(600)
T.eq("D6 no PF: update binds NetworkSync", C.nsMods > 0, true)
T.eq("D7 no PF: update binds Settings Hub", C.hubMods > 0, true)
T.eq("D8 no PF: update has Time Guard subscribed", C.ticks > 0, true)
CREATES = 0
d:save()
T.eq("D9 no PF, server, no ledger: save writes the file", CREATES, 1)
T.eq("D10 the written file carries both barns", (bytes(PATH):find("barn%(1%)") ~= nil), true)
CREATES = 0
g_currentMission._isServer = false
d:save()
T.eq("D11 no PF, client: save writes nothing (unchanged)", CREATES, 0)
g_currentMission._isServer = true

-- E: no PF with a ledger: the ledger path registers and save leaves the own file alone
world({ ledger = true })
local e = DairyCoreManager.new()
e._markBarnsDirty = function() end
e:onMissionLoaded()
T.eq("E1 no PF with ledger: modules registered", C.ledgerMods > 0, true)
CREATES = 0
e:save()
T.eq("E2 no PF with ledger: save writes no own file (unchanged)", CREATES, 0)

-- F: a disabled manager that is saved directly (not through the hook) also writes nothing
g_modIsLoaded.FS25_precisionFarming = true
world({})
local f = DairyCoreManager.new()
f:onMissionLoaded()
CREATES = 0
f:save()
f:update(600)
T.eq("F1 direct save() on a disabled manager writes nothing", CREATES, 0)
T.eq("F2 direct update() on a disabled manager registers nothing", C.nsMods + C.hubMods + C.ticks, 0)
g_modIsLoaded.FS25_precisionFarming = nil

-- H: the manager outlives a mission (main.lua builds it once per process): a PF load must not
-- leave the next, PF-free mission stood down.
FSBaseMission.delete()
g_modIsLoaded.FS25_precisionFarming = nil
world({})
g_currentMission.dairyCoreManager = mgr
CREATES = 0
Mission00.loadMission00Finished()
T.eq("H1 PF-free mission after a PF one: not disabled", mgr.disabled, false)
FSBaseMission.update(g_currentMission, 600)
T.eq("H2 it binds again", C.nsMods > 0 and C.hubMods > 0 and C.ticks > 0, true)
FSCareerMissionInfo.saveToXMLFile()
T.eq("H3 it saves again", CREATES, 1)

-- I: a file the stand-down cannot hold, or cannot write back, is said in the log
local WARN = {}
local realWarn = Logging.warning
Logging.warning = function(...) WARN[#WARN + 1] = table.concat({ ... }, " ") end
fileExists = function(path) return DISK[path] ~= nil end
g_modIsLoaded.FS25_precisionFarming = true
world({})
restore()
UNREADABLE = true
local i1 = DairyCoreManager.new()
i1:onMissionLoaded()
T.eq("I1 an unreadable own file is reported at load", #WARN, 1)
T.eq("I2 the report names the path", (WARN[1] or ""):find(PATH, 1, true) ~= nil, true)
UNREADABLE = false
WARN = {}
local i2 = DairyCoreManager.new()
i2:onMissionLoaded()
T.eq("I3 a readable file reports nothing", #WARN, 0)
SAVETO_FAILS = true
i2:save()
T.eq("I4 a failed write-back is reported", #WARN, 1)
SAVETO_FAILS = false
WARN = {}
DISK = {}
SAVES = 0
local i3 = DairyCoreManager.new()
i3:onMissionLoaded()
T.eq("I5 no own file at all (a first run with Precision Farming) reports nothing", #WARN, 0)
i3:save()
T.eq("I6 and writes nothing", SAVES, 0)
Logging.warning = realWarn
fileExists = nil
g_modIsLoaded.FS25_precisionFarming = nil
