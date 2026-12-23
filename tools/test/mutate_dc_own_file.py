# DairyCore admin settings in the own file and the ledger (D1 of the persistence inventory): does the bar catch the
# versions that would ship the save wrong? Each mutant edits ONE file and must make
# tools/test/lua/dc_own_file_test.lua fail.
#
# Every anchor must apply EXACTLY once; restore is proved by sha256. "ANCHOR
# MISMATCH" never counts as a kill.
# Run from the repo root:  python3 tools/test/mutate_dc_own_file.py [id-prefix ...]
import hashlib, os, re, subprocess, sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
def p(rel): return os.path.join(ROOT, rel)

MAIN = "src/DairyCoreManager.lua"

MUTATIONS = [
 ("M01-own-file-no-fee", MAIN,
  [('    xml:setInt("dairyCore.settings#saleFeePer1000L", st.saleFeePer1000L)\n', "", 1)],
  "the sale fee is not written to the own file"),
 ("M02-own-file-settings-not-read", MAIN,
  [('    if savedEnabled ~= OWN_FILE_NONE_NUMBER then', "    if false then", 1)],
  "the own file loader ignores the settings element"),
 ("M03-ledger-settings-not-applied", MAIN,
  [("            deserialize = function(data) self:_applySettings(data) end,", "            deserialize = function(data) end,", 1)],
  "the ledger module delivers settings that nothing applies"),
 ("M04-nil-keeps-previous-settings", MAIN,
  [("    if type(data) ~= \"table\" then\n        self.settings = d\n        return\n    end", "    if type(data) ~= \"table\" then return end", 1)],
  "save B inherits save A's settings"),
 ("M05-old-file-no-reset", MAIN,
  [("    -- (No file at all: onMissionDelete already reset them.)\n    self:_applySettings(nil)\n", "", 1)],
  "an own file with no settings element inherits the last save's settings"),
 ("M06-no-mission-delete-reset", MAIN,
  [("    self.settings = DairyCoreManager.defaultSettings()\nend\n\nfunction DairyCoreManager:update", "end\n\nfunction DairyCoreManager:update", 1)],
  "a load with no file inherits the previous mission's settings"),
 ("M07-no-upper-clamp", MAIN,
  [("    return math.max(range.min, math.min(range.max, v))", "    return math.max(range.min, v)", 1)],
  "a stored interval of 200 loads as 200"),
 ("M08-no-lower-clamp", MAIN,
  [("    return math.max(range.min, math.min(range.max, v))", "    return math.min(range.max, v)", 1)],
  "a stored fee below the minimum loads below it"),
 ("M09-hub-read-missing", MAIN,
  [("            read = function(key) return self.settings[key] end,\n", "", 1)],
  "the hub shows its default, not the loaded value"),
 ("M10-settings-registered-last", MAIN,
  [("        ledger:registerModule(DairyCoreManager.SETTINGS_LEDGER, {\n            serialize   = function() return self:_serializeSettings() end,\n            deserialize = function(data) self:_applySettings(data) end,\n        })\n        ledger:registerModule(DairyCoreManager.LEDGER_BARNS, {", "        ledger:registerModule(DairyCoreManager.LEDGER_BARNS, {", 1),
   ("        -- DC-27: milk provenance records (litres and breed shares per barn and fill type).\n        ledger:registerModule(", "        ledger:registerModule(DairyCoreManager.SETTINGS_LEDGER, {\n            serialize   = function() return self:_serializeSettings() end,\n            deserialize = function(data) self:_applySettings(data) end,\n        })\n        -- DC-27: milk provenance records (litres and breed shares per barn and fill type).\n        ledger:registerModule(", 1)],
  "barns load before the interval default they fall back on"),
 ("M11-own-file-settings-never-seen", MAIN,
  [('    local savedEnabled = xml:getInt("dairyCore.settings#enabled", OWN_FILE_NONE_NUMBER)\n', '    local savedEnabled = OWN_FILE_NONE_NUMBER\n', 1)],
  "the own file settings are never seen"),
 ("M12-enabled-always-true", MAIN,
  [("        enabled = data.enabled ~= false,\n        defaultCollectionInterval = clampSettingInt", "        enabled = true,\n        defaultCollectionInterval = clampSettingInt", 1)],
  "an admin's off switch resets on load"),
 ("M13-spoilage-defaults-off", MAIN,
  [("        spoilageEnabled = data.spoilageEnabled ~= false,\n        contractsEnabled = data.contractsEnabled ~= false,\n        saleFeePer1000L = clampSettingInt", "        spoilageEnabled = data.spoilageEnabled == true,\n        contractsEnabled = data.contractsEnabled ~= false,\n        saleFeePer1000L = clampSettingInt", 1)],
  "a missing spoilage value reads as off"),
 ("M14-contracts-defaults-off", MAIN,
  [("        contractsEnabled = data.contractsEnabled ~= false,\n        saleFeePer1000L = clampSettingInt", "        contractsEnabled = data.contractsEnabled == true,\n        saleFeePer1000L = clampSettingInt", 1)],
  "a missing contracts value reads as off"),
 ("M15-nan-not-caught", MAIN,
  [("    if v == nil or v ~= v then return default end", "    if v == nil then return default end", 1)],
  "a NaN value loads as a number"),
 ("M16-absent-fee-reads-minimum", MAIN,
  [('            if v == OWN_FILE_NONE_NUMBER then return nil end\n', '', 1)],
  "an absent number in a newer file loads as the sentinel, clamped to the minimum"),
 ("M17-client-saves", MAIN,
  [("    if self:_getLedger() ~= nil then return end\n    if g_currentMission == nil or not g_currentMission:getIsServer() then return end\n    self:_saveOwnFile()", "    if self:_getLedger() ~= nil then return end\n    self:_saveOwnFile()", 1)],
  "a client writes the own file"),
 ("M19-save-unclamped", MAIN,
  [("             saleFeePer1000L = clampSettingInt(s.saleFeePer1000L, R.saleFeePer1000L, d.saleFeePer1000L) }", "             saleFeePer1000L = s.saleFeePer1000L }", 1)],
  "a nil or odd fee makes the own-file write throw and skips the barns"),
 ("M18-switch-written-inverted", MAIN,
  [('xml:setInt("dairyCore.settings#spoilageEnabled", st.spoilageEnabled and 1 or 0)', 'xml:setInt("dairyCore.settings#spoilageEnabled", 1)', 1)],
  "a switched-off spoilage is saved as on"),
]

BAR = "dc_own_file_test.lua"

def sha(b): return hashlib.sha256(b).hexdigest()

def run_suite():
    r = subprocess.run(["node", "run-tests.mjs"], cwd=os.path.join(ROOT, "tools", "test"),
                       capture_output=True, text=True, encoding="utf-8", errors="replace")
    out = r.stdout + r.stderr
    bar_failed = any(l.startswith("✗") and BAR in l for l in out.splitlines())
    fails = [l.strip() for l in out.splitlines() if "FAIL" in l]
    return r.returncode, bar_failed, fails

only = sys.argv[1:]
rc, bar_failed, fails = run_suite()
if rc != 0:
    print("BASELINE IS NOT GREEN; fix that before trusting any mutation result.")
    for l in fails[:10]: print("   " + l)
    sys.exit(2)
print("baseline green")

killed, survived, badedit = [], [], []
for mid, rel, edits, why in MUTATIONS:
    if only and not any(mid.startswith(o) for o in only): continue
    path = p(rel)
    with open(path, "rb") as f: original = f.read()
    ok, mutated = True, original
    for old, new, want in edits:
        ob, nb = old.encode("utf-8"), new.encode("utf-8")
        n = mutated.count(ob)
        if n != want:
            badedit.append((mid, "anchor matched %dx, expected %d" % (n, want)))
            print("  !! %s: ANCHOR MISMATCH (%d != %d), mutation NOT applied" % (mid, n, want))
            ok = False; break
        mutated = mutated.replace(ob, nb, want)
    if not ok: continue
    with open(path, "wb") as f: f.write(mutated)
    try:
        rc, bar_failed, fails = run_suite()
    finally:
        with open(path, "wb") as f: f.write(original)
    with open(path, "rb") as f:
        if sha(f.read()) != sha(original):
            print("  !! %s: RESTORE FAILED, stopping" % mid); sys.exit(3)
    if rc != 0 and bar_failed:
        killed.append(mid); tag = "KILLED  "
    elif rc != 0:
        killed.append(mid); tag = "KILLED* "   # killed by another file only
    else:
        survived.append((mid, why)); tag = "SURVIVED"
    print("  %s %s" % (tag, mid)); print("        (%s)" % why)
    for l in [x for x in fails if True][:2]:
        print("        " + l[:170].encode("ascii", "replace").decode("ascii"))

print("\nkilled %d, survived %d, bad anchors %d" % (len(killed), len(survived), len(badedit)))
for mid, why in survived: print("  SURVIVED: %s (%s)" % (mid, why))
sys.exit(1 if survived or badedit else 0)
