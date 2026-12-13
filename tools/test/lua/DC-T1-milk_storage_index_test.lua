-- DC-T1: the barn's milk is read from the husbandry's own Storage at the numeric fill
-- type index, not from the unloading station by name.
--
-- The engine: PlaceableHusbandry.lua:89-92 builds spec.storage (a Storage); Storage keys
-- fillLevels by the numeric fill type index (Storage.lua:83, 278-280) and has the fill
-- level listeners (Storage.lua:387-392). spec.unloadingStation is an UnloadingStation: no
-- fillLevels table, and getFillLevel is farm-gated and sums the target storages
-- (UnloadingStation.lua:227-234). Before the fix _milkLevel read the station and indexed
-- it with the name "MILK", so every read was 0 in a game and no listener could attach.
--
--!load: src/Logger.lua, src/DairyConstants.lua, src/FeedProvenance.lua, src/DairyCoreManager.lua, src/DairyCollectionRefusal.lua, src/network/DairyCollectionStatusEvents.lua, src/DairyCollectionRoute.lua

local MILK = DairyConstants.CONTRACTS.MILK_FILLTYPE
local MILK_INDEX = 7   -- not 1: a name-keyed or first-slot read cannot match by luck
local SRC = DairyConstants.COLLECTION.SOURCES

g_currentMission = {
  _isServer = true,
  missionInfo = { savegameDirectory = "savegame1" },
  environment = { currentDay = 100, dayTime = 12 * 3600 * 1000 },
  money = {},
}
function g_currentMission:getIsServer() return self._isServer end
function g_currentMission:addMoney(income, farmId, mtype) self.money[#self.money + 1] = income end
MoneyType = { OTHER = 1 }
g_fillTypeManager = {
  getFillTypeIndexByName = function(_, name) if name == "MILK" then return MILK_INDEX end return nil end,
  getFillTypeByIndex = function() return { pricePerLiter = 1.0 } end,
}
g_server = {}
g_modIsLoaded = {}

-- Engine-shaped barn: Storage by index, an UnloadingStation with no fillLevels.
local function makeBarn(level, opts)
  opts = opts or {}
  local storage = { fillTypes = { [MILK_INDEX] = true }, fillLevels = { [MILK_INDEX] = level }, listeners = {} }
  function storage:getFillLevel(ft) return self.fillLevels[ft] or 0 end
  function storage:addFillLevelChangedListeners(fn) self.listeners[#self.listeners + 1] = fn end
  function storage:removeFillLevelChangedListeners(fn)
    for i, f in ipairs(self.listeners) do if f == fn then table.remove(self.listeners, i) break end end
  end
  local station = { targetStorages = { [storage] = storage } }
  -- UnloadingStation:getFillLevel (UnloadingStation.lua:227): by index, through the targets.
  function station:getFillLevel(ft, farmId) return storage:getFillLevel(ft) end
  local p = { spec_husbandry = { unloadingStation = station, loadingStation = {} } }
  if not opts.noStorage then p.spec_husbandry.storage = storage end
  function p:removeHusbandryFillLevel(farmId, delta, ft)
    local cur = storage.fillLevels[MILK_INDEX] or 0
    local removed = math.min(delta, cur)
    if removed > 0 then
      storage.fillLevels[MILK_INDEX] = cur - removed
      for _, fn in ipairs(storage.listeners) do fn(MILK_INDEX, -removed) end
    end
    return delta - removed
  end
  p._storage = storage
  return p
end

local function newManager()
  local m = DairyCoreManager.new()
  m.disabled = false
  return m
end

local m = newManager()
local p = makeBarn(500)
local barn = m:_getOrCreateBarn("b1", 1, p)

-- Reads.
T.eq("T1a the level is read from the Storage by the numeric index", m:_milkLevel(barn, MILK), 500)
T.eq("T1b a numeric fill type index is accepted too", m:_milkLevel(barn, MILK_INDEX), 500)
T.eq("T1c totalMilkAvailable sees the milk", m:totalMilkAvailable(barn), 500)
T.ok("T1d the milk storage is the husbandry Storage", m:_milkStorageOf(barn) == p.spec_husbandry.storage)

-- Passive detection: a drop is a collection.
m:_observeBarnLevels(barn, 2412, 100)
p._storage.fillLevels[MILK_INDEX] = 300
m:_observeBarnLevels(barn, 2412, 100)
T.eq("T2a a level drop records a collection day", barn.lastCollectionDay, 100)
T.eq("T2b the collection litres are the difference", barn.lastCollectionLitres[MILK], 200)
T.eq("T2c the source is hauled", barn.lastCollectionSource, SRC.hauled)

-- Listener: attaches to the Storage, fires detection, detaches.
local m2 = newManager()
local p2 = makeBarn(400)
local b2 = m2:_getOrCreateBarn("b2", 1, p2)
m2:_observeBarnLevels(b2, 2412, 100)
m2:_attachStorageListeners(b2)
T.eq("T3a one listener is attached to the Storage", #p2._storage.listeners, 1)
p2:removeHusbandryFillLevel(1, 100, MILK_INDEX)
T.eq("T3b a haul fires the listener and records the litres", b2.lastCollectionLitres[MILK], 100)
m2:_detachStorageListeners(b2)
T.eq("T3c detach removes the listener", #p2._storage.listeners, 0)

-- Sale through the real entry.
local m3 = newManager()
local p3 = makeBarn(900)
local b3 = m3:_getOrCreateBarn("b3", 1, p3)
m3:_observeBarnLevels(b3, 2412, 100)
-- Shipped default: the barn milk is read but not sold (the sale design is still open).
T.eq("T4-0 the barn milk is not sellable by default", DairyConstants.SALE.BARN_MILK_SELLABLE, false)
local r0, s0 = m3:_adminSellMilk(b3, nil, SRC.rota, 2412, 100)
T.eq("T4-1 the sale finds no milk while it is off", tostring(r0) .. "/" .. tostring(s0), "nil/no_milk")
T.eq("T4-2 the Storage is untouched", p3._storage.fillLevels[MILK_INDEX], 900)
DairyConstants.SALE.BARN_MILK_SELLABLE = true
local removed, status = m3:_adminSellMilk(b3, nil, SRC.rota, 2412, 100)
T.eq("T4a the sale removes the barn's milk", tostring(removed) .. "/" .. tostring(status), "900/ok")
T.eq("T4b the Storage is empty", p3._storage.fillLevels[MILK_INDEX], 0)
T.eq("T4c money was credited once", #g_currentMission.money, 1)
T.eq("T4d no double count by the detector", b3.lastCollectionLitres[MILK], 900)

-- Edges.
local m5 = newManager()
local p5 = makeBarn(500, { noStorage = true })
local b5 = m5:_getOrCreateBarn("b5", 1, p5)
T.eq("T5a no Storage on the husbandry: zero, no error", m5:_milkLevel(b5, MILK), 0)
T.eq("T5b station only: the sale finds no milk", select(2, m5:_adminSellMilk(b5, nil, SRC.rota, 1, 1)), "no_milk")

local p6 = makeBarn(500)
local b6 = m5:_getOrCreateBarn("b6", 1, p6)
p6._storage.fillLevels[MILK_INDEX] = "500"
T.eq("T6a a malformed level reads zero", m5:_milkLevel(b6, MILK), 0)
p6._storage.fillLevels[MILK_INDEX] = 500
p6._storage.fillLevels[1] = 77   -- another fill type sits in slot 1
local saved = g_fillTypeManager.getFillTypeIndexByName
g_fillTypeManager.getFillTypeIndexByName = function() return nil end
T.eq("T6b an unresolved fill type name reads zero", m5:_milkLevel(b6, MILK), 0)
g_fillTypeManager.getFillTypeIndexByName = function() error("boom") end
T.eq("T6c a throwing fill type manager reads zero", m5:_milkLevel(b6, MILK), 0)
g_fillTypeManager.getFillTypeIndexByName = saved
p6._storage.fillLevels = {}
T.eq("T6d a Storage with no entry for MILK is a zero", m5:_milkLevel(b6, MILK), 0)
p6._storage.fillLevels = nil
T.eq("T6e a Storage read through getFillLevel only", m5:_milkLevel(b6, MILK), 0)
local lv = 33
p6._storage.getFillLevel = function(_, ft) if ft == MILK_INDEX then return lv end return 0 end
T.eq("T6f getFillLevel fallback is called with the index", m5:_milkLevel(b6, MILK), 33)

-- A station keyed by name (the old test shape) is not a source.
local p7 = makeBarn(0)
p7.spec_husbandry.unloadingStation.fillLevels = { [MILK] = 999 }
local b7 = m5:_getOrCreateBarn("b7", 1, p7)
T.eq("T7 a name-keyed station table is never read", m5:_milkLevel(b7, MILK), 0)

-- A client attaches no listener and records no collection of its own.
g_currentMission._isServer = false
local mc = newManager()
local pc = makeBarn(400)
local bc = mc:_getOrCreateBarn("bc", 1, pc)
mc:_attachStorageListeners(bc)
T.eq("T8a a client attaches no listener", #pc._storage.listeners, 0)
T.eq("T8b a client's barn is not marked bound", bc._storageListenerBound, nil)
g_currentMission._isServer = true
