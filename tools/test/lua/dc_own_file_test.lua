-- dc_own_file_test.lua - the five admin settings survive a save and load.
--
-- Dairy Core registers its admin settings with Settings Hub as selfPersisted ("the
-- companion saves them itself"), and the hub then does not restore them. Dairy Core saved
-- none of them, so every load started from the defaults: a changed sale fee returned to
-- 11 per 1000 L, switched-off milk spoilage came back on. Every row goes through the real
-- onMissionLoaded, onMissionDelete, save(), the hub's onChange and the registered ledger
-- functions, with an in-memory XML file and a fake ledger and hub that keep what they get.
--
--!load: src/Logger.lua, src/DairyConstants.lua, src/FeedProvenance.lua, src/DairyCoreManager.lua, src/DairyCollectionRefusal.lua, src/network/DairyCollectionStatusEvents.lua, src/DairyCollectionRoute.lua

-- ── in-memory XMLFile (the subset the own-file path uses) ─────────────────────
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

-- ── fake ledger and hub ───────────────────────────────────────────────────────
local PATH = "savegame1/FS25_DairyCore.xml"
local SETTINGS_MOD = "DairyCore_Settings"
local ledger, hub
local function newWorld(withLedger)
  ledger = nil
  if withLedger then
    ledger = { mods = {}, order = {} }
    function ledger:registerModule(name, spec) self.mods[name] = spec; self.order[#self.order + 1] = name end
  end
  g_stateLedger = ledger
  hub = { mods = {} }
  function hub:registerModule(name, spec) self.mods[name] = spec end
  g_settingsHub = hub
end
local function ledgerSave()
  local blocks = {}
  for _, name in ipairs(ledger.order) do
    local ok, v = pcall(ledger.mods[name].serialize)
    if ok then blocks[name] = v end
  end
  return blocks
end
local function ledgerDeliver(blocks)
  for _, name in ipairs(ledger.order) do ledger.mods[name].deserialize(blocks[name]) end
end
local function hubSet(key, value) hub.mods.DairyCore.onChange(key, value) end
local function hubRead(k)
  local r = hub.mods.DairyCore.read
  if r == nil then return "no read function" end
  return r(k)
end

g_currentMission.placeableSystem = { placeables = {} }
local function newMgr()
  local m = DairyCoreManager.new()
  m._markBarnsDirty = function() end
  m.milkTankRegistry.serialize = function() return {} end     -- the prelude's registry stub has no persistence
  m.milkTankRegistry.deserialize = function() end
  return m
end
local function boot()
  local m = newMgr()
  m:onMissionLoaded()
  return m
end

local SET = { enabled = false, defaultCollectionInterval = 48, spoilageEnabled = false, contractsEnabled = false, saleFeePer1000L = 30 }
local KEYS = { "enabled", "defaultCollectionInterval", "spoilageEnabled", "contractsEnabled", "saleFeePer1000L" }
local DEFAULTS = { enabled = true, defaultCollectionInterval = 24, spoilageEnabled = true, contractsEnabled = true, saleFeePer1000L = 11 }
local function setAll() for _, k in ipairs(KEYS) do hubSet(k, SET[k]) end end
local function same(name, m, want)
  for _, k in ipairs(KEYS) do T.eq(name .. " " .. k, m.settings[k], want[k]) end
end
T.eq("0 [reached: the defaults this bar assumes]", DairyConstants.SALE.FEE_PER_1000L, 11)

-- A: no ledger: the five values come back from the own file
DISK = {}
newWorld(false)
local a = boot()
setAll()
a:save()
a:onMissionDelete()
newWorld(false)
local a2 = boot()
same("A1 own file", a2, SET)
T.eq("A2 hub shows the loaded value", hubRead("saleFeePer1000L"), 30)
T.eq("A3 hub shows the loaded switch", hubRead("spoilageEnabled"), false)
T.eq("A4 the module is selfPersisted", hub.mods.DairyCore.selfPersisted, true)

-- B: ledger: the values come back through a module of their own, registered first
DISK = {}
newWorld(true)
local b = boot()
setAll()
local blocks = ledgerSave()
T.ok("B0 the settings are a module of their own", blocks[SETTINGS_MOD] ~= nil)
T.eq("B0b and it is registered first (the barns read the interval)", ledger.order[1], SETTINGS_MOD)
newWorld(true)
local b2 = boot()
ledgerDeliver(blocks)
same("B1 ledger", b2, SET)
T.eq("B2 hub shows the loaded value", hubRead("defaultCollectionInterval"), 48)

-- C: out of range loads at the limit; junk loads as the default
DISK = {}
newWorld(true)
local c = boot()
ledgerDeliver({ [SETTINGS_MOD] = { defaultCollectionInterval = 200, saleFeePer1000L = -3 } })
T.eq("C1 an interval of 200 loads as 72", c.settings.defaultCollectionInterval, 72)
T.eq("C2 a fee below the minimum loads as 0", c.settings.saleFeePer1000L, 0)
ledgerDeliver({ [SETTINGS_MOD] = { defaultCollectionInterval = 1, saleFeePer1000L = 900 } })
T.eq("C3 an interval of 1 loads as 4", c.settings.defaultCollectionInterval, 4)
T.eq("C4 a fee of 900 loads as 50", c.settings.saleFeePer1000L, 50)
ledgerDeliver({ [SETTINGS_MOD] = { defaultCollectionInterval = "x", saleFeePer1000L = 0 / 0 } })
T.eq("C5 a non-number interval loads as the default", c.settings.defaultCollectionInterval, 24)
T.eq("C6 a NaN fee loads as the default", c.settings.saleFeePer1000L, 11)
ledgerDeliver({ [SETTINGS_MOD] = { saleFeePer1000L = 20 } })
T.eq("C7 a block without the spoilage switch reads it as on", c.settings.spoilageEnabled, true)
T.eq("C8 a block without the contracts switch reads it as on", c.settings.contractsEnabled, true)
T.eq("C9 a block without the Dairy switch reads it as on", c.settings.enabled, true)
local reg = hub.mods.DairyCore.adminSettings
local function regOf(id) for _, d in ipairs(reg) do if d.id == id then return d end end end
T.eq("C10 the hub range of the interval is 4 to 72", regOf("defaultCollectionInterval").min * 1000 + regOf("defaultCollectionInterval").max, 4072)
T.eq("C11 the hub range of the fee is 0 to 50", regOf("saleFeePer1000L").min * 1000 + regOf("saleFeePer1000L").max, 50)
T.eq("C12 the registered interval default is the manager default", regOf("defaultCollectionInterval").default, 24)
T.eq("C13 the registered fee default is the manager default", regOf("saleFeePer1000L").default, 11)

-- D: old saves load the defaults; one process, two saves
DISK = {}
newWorld(false)
local d0 = boot()
d0:save()
local old = DISK[PATH]
for k in pairs(old) do if k:find("^dairyCore%.settings#") then old[k] = nil end end
newWorld(false)
local d = newMgr()
d.settings.saleFeePer1000L = 30   -- save A left this behind in the same process
d:onMissionLoaded()
T.eq("D1 an own file with no settings element loads the defaults", d.settings.saleFeePer1000L, 11)
newWorld(true)
local d3 = newMgr()
d3.settings.saleFeePer1000L = 30
d3:onMissionLoaded()
ledgerDeliver({})
T.eq("D2 a ledger with no settings block loads the defaults", d3.settings.saleFeePer1000L, 11)
-- no file at all: the mission delete of the first save reset them
DISK = {}
newWorld(false)
local d4 = boot()
hubSet("saleFeePer1000L", 30)
d4:onMissionDelete()
d4:onMissionLoaded()
T.eq("D3 a mission delete and a load with no file starts from the defaults", d4.settings.saleFeePer1000L, 11)

-- a file that has the element but lacks a number reads that number as the default
DISK = {}
newWorld(false)
local d5 = boot()
hubSet("saleFeePer1000L", 30)
hubSet("defaultCollectionInterval", 48)
d5:save()
DISK[PATH]["dairyCore.settings#saleFeePer1000L"] = nil
DISK[PATH]["dairyCore.settings#defaultCollectionInterval"] = nil
d5:onMissionDelete()
newWorld(false)
local d6 = boot()
T.eq("D4 an absent fee in a settings element loads as the default, not the minimum", d6.settings.saleFeePer1000L, 11)
T.eq("D5 an absent interval in a settings element loads as the default", d6.settings.defaultCollectionInterval, 24)

-- E: the loaded interval is the fallback of a barn in the same file (settings read first)
DISK = {}
newWorld(false)
local e = boot()
hubSet("defaultCollectionInterval", 48)
local p = {
  spec_husbandry = { unloadingStation = { fillLevels = {}, listeners = {} } }, spec_husbandryMilk = {},
  getUniqueId = function() return "b1" end, getOwnerFarmId = function() return 1 end,
  getNumOfAnimals = function() return 3 end,
}
local barn = e:_getOrCreateBarn("b1", 1, p)
e:save()
for k in pairs(DISK[PATH]) do if k:find("#interval$") then DISK[PATH][k] = nil end end
e:onMissionDelete()
newWorld(false)
local e2 = boot()
T.eq("E1 a barn with no stored interval takes the loaded default, not the constructor's", e2.barns["b1"] and e2.barns["b1"].collectionInterval, 48)

-- F: only the server saves
DISK = {}
newWorld(false)
local f = boot()
setAll()
g_currentMission._isServer = false
f:save()
g_currentMission._isServer = true
T.eq("F1 a client writes no file", DISK[PATH], nil)

-- G: a value outside the range (a console write) cannot stop the own-file write, and is saved clamped
DISK = {}
newWorld(false)
local g = boot()
local gp = {
  spec_husbandry = { unloadingStation = { fillLevels = {}, listeners = {} } }, spec_husbandryMilk = {},
  getUniqueId = function() return "b1" end, getOwnerFarmId = function() return 1 end,
  getNumOfAnimals = function() return 3 end,
}
g:_getOrCreateBarn("b1", 1, gp)
g.settings.saleFeePer1000L = nil
g.settings.defaultCollectionInterval = 500
local okSave = pcall(function() g:save() end)
T.ok("G1 the save does not throw on a nil fee", okSave)
T.ok("G2 the barn after the settings is still written", DISK[PATH] ~= nil and DISK[PATH]["dairyCore.barn(0)#id"] == "b1")
T.eq("G3 a nil fee is saved as the default", DISK[PATH] and DISK[PATH]["dairyCore.settings#saleFeePer1000L"], 11)
T.eq("G4 an interval of 500 is saved as 72", DISK[PATH] and DISK[PATH]["dairyCore.settings#defaultCollectionInterval"], 72)
