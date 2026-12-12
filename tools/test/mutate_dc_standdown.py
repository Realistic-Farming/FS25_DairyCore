# DairyCore stand-down battery: with Precision Farming loaded the mod does nothing and never
# writes (update and save gated on self.disabled). Each mutant edits ONE file and must make
# tools/test/lua/dc_standdown_test.lua fail.
#
# Every anchor must apply EXACTLY once; restore is proved by sha256. "ANCHOR MISMATCH" never
# counts as a kill. KILLED* means killed only by a Lua error: a weak kill, treated as a failure.
# Not run: releasing the held file at the top of onMissionLoaded (_holdOwnFile releases first, and
# the delete hook releases at the end of every mission, so no row can see it); a save gate that holds only without a ledger (the next line of save() already returns
# when a ledger is present, so no behaviour differs).
# Run it alone, from the repo root:  python3 tools/test/mutate_dc_standdown.py [id-prefix ...]
import hashlib, os, re, subprocess, sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
def p(rel): return os.path.join(ROOT, rel)

MGR = "src/DairyCoreManager.lua"
MAIN = "main.lua"
GATE_U = "    -- Precision Farming stand-down: a disabled mod binds, subscribes and routes nothing.\n    if self.disabled then return end\n"
GATE_S = "    -- A stood-down mod never loaded its file, so its state is empty: writing that would\n    -- replace the real file with an empty one. It writes back what it held instead.\n    if self.disabled then self:_saveHeldOwnFile() return end\n"
BINDS = "    if not self.bedrockBound then self:_bindBedrock() end\n    if not self.clockBound then self:_subscribeClock() end\n"

MUTATIONS = [
 ("S01-update-gate-removed", MGR, [(GATE_U, "", 1)],
  "update binds, subscribes and routes under PF"),
 ("S02-save-gate-removed", MGR, [(GATE_S, "", 1)],
  "save writes an empty own file over the real one under PF"),
 ("S03-update-gate-below-binds", MGR, [(GATE_U + BINDS, BINDS + GATE_U, 1)],
  "the gate sits below the two bind calls, so registrations still happen"),
 ("S04-update-gate-below-retry", MGR,
  [(GATE_U + BINDS + "    self:_retryDiscovery(dt)\n", BINDS + "    self:_retryDiscovery(dt)\n" + GATE_U, 1)],
  "the gate sits below discovery, so discovery still runs"),
 ("S05-update-gate-server-only", MGR,
  [("    if self.disabled then return end\n    if not self.bedrockBound", "    if self.disabled and self:_isServer() then return end\n    if not self.bedrockBound", 1)],
  "a client under PF still binds everything"),
 ("S06-save-gate-inverted", MGR,
  [(GATE_S, GATE_S.replace("if self.disabled then", "if not self.disabled then"), 1)],
  "save is skipped on a healthy mod and runs under PF"),
 ("S07-update-gate-inverted", MGR,
  [(GATE_U, GATE_U.replace("if self.disabled then", "if not self.disabled then"), 1)],
  "update is skipped on a healthy mod and runs under PF"),
 ("S08-stand-down-flag-not-set", MGR,
  [("        self.disabled = true\n        DCLogger.info(\"Precision Farming detected", "        self.disabled = false\n        DCLogger.info(\"Precision Farming detected", 1)],
  "PF is detected and the mod does not mark itself disabled"),
 ("S09-pf-key-misspelt", MGR,
  [('g_modIsLoaded["FS25_precisionFarming"] then\n        self.disabled = true', 'g_modIsLoaded["FS25_precisionfarming"] then\n        self.disabled = true', 1)],
  "the PF check reads another key"),
 ("S10-stand-down-does-not-return", MGR,
  [('self:_holdOwnFile()\n        return\n    end\n\n    RLBridge:init()', 'self:_holdOwnFile()\n    end\n\n    RLBridge:init()', 1)],
  "the stand-down falls through into the normal load"),
 ("S11-save-hook-dropped", MAIN,
  [("local function onMissionSave()\n    dairyCore:save()\nend", "local function onMissionSave()\nend", 1)],
  "a healthy mission never saves through the hook"),
 ("S12-update-hook-dropped", MAIN,
  [("local function onMissionUpdate(mission, dt)\n    dairyCore:update(dt)\nend", "local function onMissionUpdate(mission, dt)\nend", 1)],
  "a healthy mission never updates through the hook"),
 ("S13-gate-on-settings-enabled", MGR,
  [(GATE_S, GATE_S.replace("if self.disabled then", "if self.settings.enabled == false then"), 1)],
  "save is gated on the admin switch instead of the stand-down flag"),
 ("S14-update-gate-on-ledger", MGR,
  [(GATE_U, GATE_U.replace("if self.disabled then", "if self.disabled and self:_getLedger() == nil then"), 1)],
  "the update gate holds only when no ledger is present"),
 ("S15-disabled-never-reset", MGR,
  [("    -- The manager outlives a mission: a stand-down belongs to this load only.\n    self.disabled = false\n", "", 1)],
  "a PF mission leaves every later mission in the same process stood down"),
 ("S17-file-not-held", MGR,
  [("        self:_holdOwnFile()\n        return\n", "        return\n", 1)],
  "the stand-down keeps nothing, so the engine drops the real file at the next save"),
 ("S18-held-file-not-written-back", MGR,
  [(GATE_S, GATE_S.replace("self:_saveHeldOwnFile() return end", "return end"), 1)],
  "the save returns without writing the held file back: the engine removes it"),
 ("S19-held-file-leaks-at-delete", MGR,
  [("function DairyCoreManager:onMissionDelete()\n    self:_releaseHeldOwnFile()\n", "function DairyCoreManager:onMissionDelete()\n", 1)],
  "the held file handle is never closed"),
 ("S20-held-write-ignores-ledger", MGR,
  [("    if self._heldOwnFile == nil or self:_getLedger() ~= nil then return end", "    if self._heldOwnFile == nil then return end", 1)],
  "with StateLedger present the stood-down mod still writes an own file"),
 ("S21-held-write-on-client", MGR,
  [("    if self._heldOwnFile == nil or self:_getLedger() ~= nil then return end\n    if g_currentMission == nil or not g_currentMission:getIsServer() then return end\n", "    if self._heldOwnFile == nil or self:_getLedger() ~= nil then return end\n", 1)],
  "a client writes the held file"),
 ("S22-held-written-to-wrong-path", MGR,
  [("self._heldOwnFile:saveTo(path) end)", "self._heldOwnFile:saveTo(path .. \".bak\") end)", 1)],
  "the held file goes to another path"),
 ("S23-held-write-creates-empty-file", MGR,
  [("self._heldOwnFile:saveTo(path) end)", "self:_saveOwnFile() end)", 1)],
  "the stand-down writes the mod's empty own state instead of the held file"),
 ("S24-unreadable-hold-silent", MGR,
  [("    if self._heldOwnFile == nil and fileExists ~= nil and fileExists(path) then", "    if false then", 1)],
  "a file that cannot be held is lost without a log line"),
 ("S25-failed-writeback-silent", MGR,
  [("    if not ok or saved == false then", "    if false then", 1)],
  "a failed write-back is silent"),
 ("S26-warns-when-no-file", MGR,
  [("    if self._heldOwnFile == nil and fileExists ~= nil and fileExists(path) then", "    if self._heldOwnFile == nil then", 1)],
  "a first run with no own file reports a failure"),
 ("S16-delete-hook-skips-teardown", MAIN,
  [("local function onMissionDelete()\n    dairyCore:onMissionDelete()\n", "local function onMissionDelete()\n", 1)],
  "mission delete never tears the manager down, so a second mission starts bound"),
]


def sha(b): return hashlib.sha256(b).hexdigest()


def run_suite():
    r = subprocess.run(["node", "run-tests.mjs"], cwd=os.path.join(ROOT, "tools", "test"),
                       capture_output=True, text=True, encoding="utf-8", errors="replace")
    out = r.stdout + r.stderr
    strip = lambda l: (re.sub(r"\x1b\[[0-9;]*m", "", l).strip()
                       .encode("ascii", "replace").decode("ascii"))
    fails = [strip(l) for l in out.splitlines() if "FAIL" in l and "assertions passed" not in l]
    crashes = [strip(l) for l in out.splitlines() if "Lua error while loading/running" in l]
    return r.returncode, fails, crashes


only = sys.argv[1:]
rc, fails, crashes = run_suite()
if rc != 0:
    print("BASELINE IS NOT GREEN; fix that before trusting any mutation result.")
    for l in fails[:10]:
        print("   " + l)
    sys.exit(2)
print("baseline green")

killed, crashkills, survived, badedit = [], [], [], []

for mid, rel, edits, why in MUTATIONS:
    if only and not any(mid.startswith(o) for o in only):
        continue
    path = p(rel)
    with open(path, "rb") as f:
        original = f.read()
    crlf = b"\r\n" in original
    enc = lambda s: (s.replace("\n", "\r\n") if crlf else s).encode("utf-8")

    ok, mutated = True, original
    for old, new, want in edits:
        ob, nb = enc(old), enc(new)
        n = mutated.count(ob)
        if n != want:
            badedit.append((mid, "anchor matched %dx, expected %d" % (n, want)))
            print("  !! %s: ANCHOR MISMATCH (%d != %d), mutation NOT applied" % (mid, n, want))
            ok = False
            break
        mutated = mutated.replace(ob, nb, want)
    if not ok:
        continue

    with open(path, "wb") as f:
        f.write(mutated)
    with open(path, "rb") as f:
        landed = f.read()
    if landed == original or landed != mutated:
        with open(path, "wb") as f:
            f.write(original)
        badedit.append((mid, "edit did not land"))
        print("  !! %s: EDIT DID NOT LAND" % mid)
        continue

    try:
        rc, fails, crashes = run_suite()
    finally:
        with open(path, "wb") as f:
            f.write(original)
    with open(path, "rb") as f:
        if sha(f.read()) != sha(original):
            print("  !! %s: RESTORE FAILED, stopping" % mid)
            sys.exit(3)

    named = [l for l in fails if l.startswith("FAIL ")]
    if rc != 0:
        killed.append(mid)
        tag = "KILLED  "
        if crashes and not named:
            crashkills.append(mid)
            tag = "KILLED* "
    else:
        survived.append((mid, why))
        tag = "SURVIVED"
    print("  %s %s  [%s]" % (tag, mid, rel))
    print("        (%s)" % why)
    for l in named[:4]:
        print("        " + l[:170])
    for l in crashes[:2]:
        print("        CRASH " + l[:170])

print("\n==== MUTATION RESULT ====")
print("killed   %d (of which %d only by a Lua error, marked KILLED*)" % (len(killed), len(crashkills)))
print("survived %d" % len(survived))
print("bad edit %d" % len(badedit))
for mid, why in survived:
    print("--- SURVIVED %s: %s" % (mid, why))
for mid, msg in badedit:
    print("--- BAD EDIT %s: %s" % (mid, msg))
print("all files restored byte-identical (hash-checked per mutation)")
sys.exit(1 if (survived or badedit or crashkills) else 0)
