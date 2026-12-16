# DairyCore clock fallback (Class A theme 1, T2): does the bar catch the versions that
# would ship the fallback clock wrong? Each mutant edits ONE file and must make
# tools/test/lua/dc_clock_fallback_test.lua fail.
#
# Every anchor must apply EXACTLY once; restore is proved by sha256. "ANCHOR
# MISMATCH" never counts as a kill.
# Run from the repo root:  python3 tools/test/mutate_dc_clock.py [id-prefix ...]
import hashlib, os, re, subprocess, sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
def p(rel): return os.path.join(ROOT, rel)

MAIN = "src/DairyCoreManager.lua"

MUTATIONS = [
 ("M01-fallback-never-subscribes", MAIN,
  [("    if self.clockFallbackBound then return end\n    if g_messageCenter == nil or MessageType == nil", "    if true then return end\n    if g_messageCenter == nil or MessageType == nil", 1)],
  "without Time Guard nothing runs, silently (the original bug)"),
 ("M02-no-day-subscription", MAIN,
  [("    g_messageCenter:subscribe(MessageType.DAY_CHANGED, self.onFallbackDay, self)\n", "", 1)],
  "hourly updates run, daily ones do not"),
 ("M03-no-hour-subscription", MAIN,
  [("    g_messageCenter:subscribe(MessageType.HOUR_CHANGED, self.onFallbackHour, self)\n", "", 1)],
  "daily updates run, spoilage does not"),
 ("M04-context-day-zero", MAIN,
  [("return { monotonicDay = day, tickEvent = event }", "return { monotonicDay = 0, tickEvent = event }", 1)],
  "the tick context carries no day"),
 ("M05-skip-settles-one-day", MAIN,
  [("if last ~= nil and ctx.monotonicDay > last then crossed = ctx.monotonicDay - last end", "", 1)],
  "a sleep over several days pays one"),
 ("M06-handover-keeps-fallback", MAIN,
  [("        local handedOver = self:_unsubscribeClockFallback()\n        self.clockBound = true", "        local handedOver = false\n        self.clockBound = true", 1)],
  "Time Guard and the game messages both drive the clock"),
 ("M07-handover-skips-accruals", MAIN,
  [("        if handedOver then self:_registerOpenContractAccruals() end\n", "", 1)],
  "contracts opened without Time Guard never settle after it arrives"),
 ("M08-delete-keeps-subscription", MAIN,
  [("    self:_unsubscribeClockFallback()\n    self.clockSource = \"none\"\n    self.bedrockBound = false", "    self.clockSource = \"none\"\n    self.bedrockBound = false", 1)],
  "a closed mission keeps its game message subscriptions"),
 ("M09-client-settles", MAIN,
  [("    if not self:_isServer() or self.disabled then return end\n    -- Contracts settle", "    if self.disabled then return end\n    -- Contracts settle", 1)],
  "a client settles contracts from the day message"),
 ("M10-disabled-settles", MAIN,
  [("    if not self:_isServer() or self.disabled then return end\n    -- Contracts settle", "    if not self:_isServer() then return end\n    -- Contracts settle", 1)],
  "a stood-down mod settles contracts"),
 ("M11-no-notice", MAIN,
  [("    DCLogger.info(\"Time Guard not found: daily and hourly updates run from the game calendar\")\n", "", 1)],
  "the fallback runs without saying so"),
 ("M12-fallback-not-idempotent", MAIN,
  [("    if self.clockFallbackBound then return end\n    if g_messageCenter == nil or MessageType == nil", "    if g_messageCenter == nil or MessageType == nil", 1)],
  "every frame stacks another subscription"),
 ("M13-fallback-also-with-timeguard", MAIN,
  [("        local handedOver = self:_unsubscribeClockFallback()\n        self.clockBound = true", "        local handedOver = self:_unsubscribeClockFallback()\n        self:_subscribeClockFallback()\n        self.clockBound = true", 1)],
  "the fallback binds even with Time Guard present"),
 ("M14-unsubscribe-leaves-flag", MAIN,
  [("    self.clockFallbackBound = false\n    self._fallbackLastDay = nil\n    self.clockSource", "    self._fallbackLastDay = nil\n    self.clockSource", 1)],
  "the bound flag survives, so the next mission never rebinds"),
 ("M15-last-day-stored-first", MAIN,
  [("    local last = self._fallbackLastDay\n    self._fallbackLastDay = ctx.monotonicDay\n", "    self._fallbackLastDay = ctx.monotonicDay\n    local last = self._fallbackLastDay\n", 1)],
  "the crossed count is always 1"),
 ("M16-handover-never-happens", MAIN,
  [("    if tg ~= nil and tg.subscribeTick ~= nil then\n        -- Time Guard is here", "    if tg ~= nil and tg.subscribeTick ~= nil and not self.clockFallbackBound then\n        -- Time Guard is here", 1)],
  "Time Guard arriving later is ignored"),
 ("M18-status-hides-clock", MAIN,
  [('    table.insert(lines, string.format("  clock=%s%s"', '    local _ = (string.format("  clock=%s%s"', 1)],
  "dairyStatus no longer names the clock source"),
 ("M19-failed-handover-drops-fallback", MAIN,
  [("        if not okSub then\n            self:_subscribeClockFallback()\n            return\n        end\n", "", 1)],
  "a failing Time Guard leaves no clock"),
 ("M20-delete-keeps-clock-source", MAIN,
  [("    self:_unsubscribeClockFallback()\n    self.clockSource = \"none\"\n    self.bedrockBound = false", "    self:_unsubscribeClockFallback()\n    self.bedrockBound = false", 1)],
  "a closed mission still reports its clock"),
 ("M21-now-hours-on-rescaled-day", MAIN,
  [("day = env and (env.currentMonotonicDay or env.currentDay) or 0", "day = env and env.currentDay or 0", 1)],
  "milk age jumps when days per month changes"),
 ("M17-no-monotonic-fallback", MAIN,
  [("local day = env ~= nil and (env.currentMonotonicDay or env.currentDay) or 0", "local day = env ~= nil and (env.currentMonotonicDay) or 0", 1)],
  "a mission without currentMonotonicDay reads day 0"),
 ("M22-no-settled-day-clamp", MAIN,
  [("            n = math.min(n, today - last)\n            if n <= 0 then return end\n", "", 1)],
  "Time Guard settles days the fallback already paid"),
 ("M23-stamp-jumps-to-today", MAIN,
  [("            c.lastSettledDay = last + n                  -- only the days really settled", "            c.lastSettledDay = today", 1)],
  "a short settle loses the days it left"),
 ("M24-settled-day-never-stamped", MAIN,
  [("        else\n            c.lastSettledDay = today\n        end\n    end\n", "        end\n    end\n", 1)],
  "a first settle records no day"),
 ("M25-ledger-drops-day", MAIN,
  [("                lastSettledDay = c.lastSettledDay }", "                lastSettledDay = nil }", 1)],
  "the ledger record loses the day"),
 ("M26-ledger-load-drops-day", MAIN,
  [("                lastSettledDay = s.lastSettledDay }", "                lastSettledDay = nil }", 1)],
  "a ledger reload loses the day"),
 ("M27-file-save-drops-day", MAIN,
  [('            xml:setInt(key .. "#lastSettledDay",\n                c.lastSettledDay ~= nil and math.floor(c.lastSettledDay) or OWN_FILE_NONE_NUMBER)\n', "", 1)],
  "the own file loses the day"),
 ("M28-file-load-drops-day", MAIN,
  [('local d = xml:getInt(key .. "#lastSettledDay", OWN_FILE_NONE_NUMBER)', 'local d = OWN_FILE_NONE_NUMBER', 1)],
  "an own-file reload loses the day"),
 ("M29-clamp-off-by-one", MAIN,
  [("n = math.min(n, today - last)", "n = math.min(n, today - last + 1)", 1)],
  "one day is paid twice"),
 ("M30-clamp-uses-wrapping-day", MAIN,
  [("    local today = self:_monotonicDay()\n    if today > 0 then", "    local today = (g_currentMission.environment.currentDay)\n    if today > 0 then", 1)],
  "the clamp reads the rescaled day"),
 ("M31-stale-stamp-freezes", MAIN,
  [("            if today < last then last = today - 1 end    -- a stale stamp (older save): one day\n", "", 1)],
  "a stamp ahead of the clock freezes the contract"),
 ("M32-zero-boundaries-stamp", MAIN,
  [("    if n <= 0 then return end\n    local today = self:_monotonicDay()", "    local today = self:_monotonicDay()", 1)],
  "zero boundaries still move the stamp"),
]

BAR = "dc_clock_fallback_test.lua"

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
    for l in [x for x in fails if "clock" in x.lower() or "RWE-clock" in x][:2]:
        print("        " + l[:170].encode("ascii", "replace").decode("ascii"))

print("\nkilled %d, survived %d, bad anchors %d" % (len(killed), len(survived), len(badedit)))
for mid, why in survived: print("  SURVIVED: %s (%s)" % (mid, why))
sys.exit(1 if survived or badedit else 0)
