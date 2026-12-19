# DairyCore issue 87 (SCC tier) mutation battery.
#
# Each mutation reintroduces one plausible wrong version of the SCC grade: the
# line, the ceilings, the window, the daily sample, the cows-only rule, the wire
# slot, the saves, the advisory cutoff. The anchors must apply exactly once. A
# mutation must be KILLED by a named row; KILLED* (a Lua error only) counts as a
# failure of the battery. Restores are hash-checked.
#
# Usage: python3 tools/test/mutate_issue87_scc.py [id-prefix ...]
import hashlib, os, re, subprocess, sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
def p(rel): return os.path.join(ROOT, rel)

M = "src/DairyCoreManager.lua"

# (id, file, [(old, new, want), ...], the defect it reintroduces)
MUTATIONS = [
 ("S1-line-slope", "src/DairyCoreManager.lua",
  [("(s - DairyConstants.HERD.SCORE_MIN) / span", "(s - DairyConstants.HERD.SCORE_MIN) / (span + 1)", 1)],
  "the score to SCC line is slightly off, so every boundary sits at the wrong score"),
 ("S2-ceiling-exclusive", "src/DairyCoreManager.lua",
  [("if tier.maxScc ~= nil and scc <= tier.maxScc then", "if tier.maxScc ~= nil and scc < tier.maxScc then", 1)],
  "a count of exactly 400,000 or 750,000 falls to the lower tier"),
 ("S3-premium-ceiling-moved", "src/DairyConstants.lua",
  [("maxScc = 200000,", "maxScc = 250000,", 1)],
  "the Premium ceiling is not the decided 200,000"),
 ("S4-standard-ceiling-moved", "src/DairyConstants.lua",
  [("maxScc = 400000,", "maxScc = 450000,", 1)],
  "the sourced EU 400,000 ceiling moves"),
 ("S5-window-one-period", "src/DairyCoreManager.lua",
  [("local window = DairyConstants.QUALITY.SCC.WINDOW_PERIODS * self:_daysPerPeriod()",
    "local window = 1 * self:_daysPerPeriod()", 1)],
  "the average runs over 1 period, not 3"),
 ("S6-window-ignores-calendar", "src/DairyCoreManager.lua",
  [("local window = DairyConstants.QUALITY.SCC.WINDOW_PERIODS * self:_daysPerPeriod()",
    "local window = DairyConstants.QUALITY.SCC.WINDOW_PERIODS", 1)],
  "the window ignores daysPerPeriod, so 28 day periods grade on 3 days"),
 ("S7-same-day-sampled-twice", "src/DairyCoreManager.lua",
  [("if currentDay ~= nil and barn.sccLastDay ~= currentDay then", "if currentDay ~= nil then", 1)],
  "a repeated tick, or a reload, samples the same day again"),
 ("S8-direct-call-samples", "src/DairyCoreManager.lua",
  [("if currentDay ~= nil and barn.sccLastDay ~= currentDay then", "if barn.sccLastDay ~= currentDay then\n        currentDay = currentDay or (barn.sccLastDay or 0) + 1", 1)],
  "a call with no day takes a sample"),
 ("S9-buffalo-gets-scc", "src/DairyCoreManager.lua",
  [("COWS_MILK_FILLTYPE then return true end\n    end\n    return false\nend", "COWS_MILK_FILLTYPE then return true end\n    end\n    return true\nend", 1)],
  "a buffalo barn is graded on an SCC the EU text does not set"),
 ("S10-tier-ignores-scc", "src/DairyCoreManager.lua",
  [("return self:_qualityTierForScc(barn.sccAvg)", "return self:_qualityTierForScore(barn.herdHealthScore)", 1)],
  "the tier still comes from the score"),
 ("S11-wire-wrong-slot", "src/DairyCoreManager.lua",
  [("b.sccAvg = arr[i+23] ~= net.NONE_NUMBER and arr[i+23] or nil", "b.sccAvg = arr[i+22] ~= net.NONE_NUMBER and arr[i+22] or nil", 1)],
  "the client reads the count from the wrong slot"),
 ("S12-wire-never-nil", "src/DairyCoreManager.lua",
  [("arr[#arr + 1] = b.sccAvg ~= nil and b.sccAvg or net.NONE_NUMBER", "arr[#arr + 1] = b.sccAvg or 0", 1)],
  "a barn with no count travels as 0 and reads as a perfect herd"),
 ("S13-ledger-drops-history", "src/DairyCoreManager.lua",
  [("sccHistory = self:_sccHistoryToString(b), sccLastDay = b.sccLastDay,", "sccLastDay = b.sccLastDay,", 1)],
  "the history is not saved to the ledger, so a reload restarts the average"),
 ("S14-ledger-drops-last-day", "src/DairyCoreManager.lua",
  [("b.sccLastDay = tonumber(lastDay)", "b.sccLastDay = nil", 1)],
  "a reload forgets the last sampled day and samples it twice"),
 ("S15-own-file-drops-history", "src/DairyCoreManager.lua",
  [('xml:setString(key .. "#scc", self:_sccHistoryToString(b))', '-- history not written', 1)],
  "the own file does not keep the history"),
 ("S16-advisory-keeps-old-cutoff", "src/DairyCoreManager.lua",
  [("return self:_scoreForScc(tier.maxScc)", "return tier.minScore", 1)],
  "the herd advisory cutoff drifts from the tier it is meant to follow"),
 ("S17-history-uncapped", "src/DairyCoreManager.lua",
  [("while #hist > window do table.remove(hist, 1) end\n    if #hist == 0 then", "if #hist == 0 then", 1)],
  "the history grows without a bound and the average never forgets"),
 ("S18-row-trust-missing", "src/DairyCoreManager.lua",
  [('"lastCollectionLitres", "storeFull", "ritterSource", "scc",', '"lastCollectionLitres", "storeFull", "ritterSource",', 1)],
  "the row's scc has no trust mark"),
 ("S19-clamp-removed", "src/DairyCoreManager.lua",
  [("s = math.max(DairyConstants.HERD.SCORE_MIN, math.min(DairyConstants.HERD.SCORE_MAX, s))", "", 1)],
  "a score off the scale gives an impossible count"),
 ("S20-period-uncapped", "src/DairyCoreManager.lua",
  [("return math.min(c.MAX_DAYS_PER_PERIOD, math.floor(d))", "return math.floor(d)", 1)],
  "an absurd daysPerPeriod gives an unbounded window"),
 ("S21-row-scc-missing", "src/DairyCoreManager.lua",
  [("scc = b.sccAvg ~= nil and math.floor(b.sccAvg + 0.5) or nil,", "", 1)],
  "the row does not carry the count"),
 ("S23-skipped-days-one-sample", "src/DairyCoreManager.lua",
  [("for _ = 1, gap do hist[#hist + 1] = figure end", "hist[#hist + 1] = figure", 1)],
  "a long skip of days adds one sample, so old healthy days outweigh the days that passed"),
 ("S24-no-placeable-flips-grade", "src/DairyCoreManager.lua",
  [("    if barn._placeable == nil then return end\n    if not self:_barnHasScc(barn) then", "    if not self:_barnHasScc(barn) then", 1)],
  "a barn whose placeable is missing this pass is regraded and its history reset or started"),
 ("S25-advisory-cutoff-reads-placeable", "src/DairyCoreManager.lua",
  [("and barn ~= nil and barn.sccAvg ~= nil then", "and barn ~= nil and self:_barnHasScc(barn) then", 1)],
  "a client barn with no placeable counts as cows' milk for the advisory cutoff"),
 ("S22-stride-not-grown", "src/DairyConstants.lua",
  [("BARN_STRIDE = 24,", "BARN_STRIDE = 23,", 1)],
  "the wire stride is not grown with the slot"),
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
    print("  %s %s" % (tag, mid))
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
