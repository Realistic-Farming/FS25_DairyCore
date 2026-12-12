# DC-T1 mutation battery: the barn milk read (src/DairyCoreManager.lua _milkStorageOf,
# _milkLevel). Rows live in DC-T1-milk_storage_index_test.lua and the milk round bars.
#
# KILLED* means killed only by a Lua error: a weak kill, treated as a failure.
# RUN IT ALONE, THROUGH THE TEST LOCK. A battery edits production files in place.
#
# Usage: python3 tools/test/mutate_dc_t1.py [id-prefix ...]
import hashlib, os, re, subprocess, sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
def p(rel): return os.path.join(ROOT, rel)

MGR = "src/DairyCoreManager.lua"
FT = "        pcall(function()\n            local ftm = g_fillTypeManager\n            if ftm ~= nil then index = ftm:getFillTypeIndexByName(fillType) end\n        end)"

MUTATIONS = [
 ("T1-station-instead-of-storage", MGR,
  [("    return p.spec_husbandry.storage\n", "    return p.spec_husbandry.unloadingStation\n", 1)],
  "the milk is read from the unloading station again"),
 ("T2-loading-station", MGR,
  [("    return p.spec_husbandry.storage\n", "    return p.spec_husbandry.loadingStation\n", 1)],
  "the milk is read from the loading station"),
 ("T3-name-not-resolved", MGR,
  [("    if type(fillType) == \"string\" then", "    if false then", 1)],
  "the name is used as the Storage key"),
 ("T4-numeric-passthrough-lost", MGR,
  [("    local index = fillType\n", "    local index = nil\n", 1)],
  "a numeric fill type is not accepted"),
 ("T5-index-hardcoded", MGR,
  [("index = ftm:getFillTypeIndexByName(fillType) end", "index = 1 end", 1)],
  "the index is the first slot, not the resolved one"),
 ("T6-unresolved-falls-to-one", MGR,
  [("    if type(index) ~= \"number\" then return 0 end", "    if type(index) ~= \"number\" then index = 1 end", 1)],
  "an unresolved fill type reads slot 1"),
 ("T7-malformed-level-passes", MGR,
  [("    if type(level) ~= \"number\" then return 0 end\n", "", 1)],
  "a string level reaches the comparison"),
 ("T8-getfilllevel-fallback-zero", MGR,
  [("        level = ok and v or 0", "        level = 0", 1)],
  "the getFillLevel fallback is never used"),
 ("T9-resolver-unprotected", MGR,
  [(FT, FT.replace("        pcall(function()", "        ;(function()").replace("        end)", "        end)()"), 1)],
  "a throwing fill type manager raises out of the read"),
 ("T10-nil-storage-unguarded", MGR,
  [("    local storage = self:_milkStorageOf(barn)\n    if storage == nil then return 0 end\n    local index = fillType",
    "    local storage = self:_milkStorageOf(barn)\n    local index = fillType", 1)],
  "a barn with no Storage raises"),
 ("T11-level-scaled", MGR,
  [("    return level\nend\n\n-- DC-9 3.2", "    return level * 1000\nend\n\n-- DC-9 3.2", 1)],
  "the level is returned in the wrong unit"),
 ("T12-missing-entry-nonzero", MGR,
  [("        level = storage.fillLevels[index] or 0", "        level = storage.fillLevels[index] or 1", 1)],
  "a Storage with no MILK entry reads a phantom litre"),
 ("T14-client-attaches", MGR,
  [("    if not self:_isServer() then return end\n    local storage = self:_milkStorageOf(barn)\n    if storage == nil or storage.addFillLevelChangedListeners", "    local storage = self:_milkStorageOf(barn)\n    if storage == nil or storage.addFillLevelChangedListeners", 1)],
  "a client attaches the listener and records collections of its own"),
 ("T15-sale-default-on", "src/DairyConstants.lua",
  [("    BARN_MILK_SELLABLE = false,", "    BARN_MILK_SELLABLE = true,", 1)],
  "the barn milk is sellable by default"),
 ("T16-sale-ignores-flag", MGR,
  [("    if DairyConstants.SALE.BARN_MILK_SELLABLE then barnAvailable = self:_milkLevel(barn, fillType) end", "    barnAvailable = self:_milkLevel(barn, fillType)", 1)],
  "the sale reads the barn milk whatever the flag says"),
 ("T13-spec-guard-dropped", MGR,
  [("    if p == nil or p.spec_husbandry == nil then return nil end\n    return p.spec_husbandry.storage",
    "    return p.spec_husbandry.storage", 1)],
  "a barn without a husbandry spec raises"),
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
