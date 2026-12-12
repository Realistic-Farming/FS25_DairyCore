-- standdown_hooks_stub.lua - the engine surface main.lua needs, so a test can load the REAL
-- main.lua and drive the mod through the hooks it installs (Utils.appendedFunction on
-- Mission00 / FSBaseMission / FSCareerMissionInfo). Not a test: the runner only runs *_test.lua.
-- Loaded through a test's --!load line, after the src modules and before main.lua.
g_currentModDirectory = "/mods/FS25_DairyCore/"
g_currentModName = "FS25_DairyCore"
source = function() end            -- the modules are already loaded by --!load
getfenv = getfenv or function() return _G end   -- FS25 is Lua 5.1; the bench is 5.3

Utils = {
  appendedFunction = function(old, new)
    return function(...)
      local r
      if old ~= nil then r = old(...) end
      new(...)
      return r
    end
  end,
  prependedFunction = function(old, new)
    return function(...)
      new(...)
      if old ~= nil then return old(...) end
    end
  end,
}
Mission00 = { load = function() end, loadMission00Finished = function() end }
FSBaseMission = { update = function() end, delete = function() end, onStartMission = function() end,
                  sendInitialClientState = function() end }
FSCareerMissionInfo = { saveToXMLFile = function() end }
