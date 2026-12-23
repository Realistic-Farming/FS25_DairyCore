# Roadmap: FS25_DairyCore

> Ecosystem role: **Dairy and Husbandry** - Part of the Realistic Farming connected suite
> Status: FILLED from the ecosystem audit/baseline.
> Forward-looking only. Shipped history lives in the releases and the ledger.

## How to use this file
- Populate the milestones below as briefs land and builds ship.
- Each item should be small enough to map to a `TODO.md` entry.
- Keep it honest: near-term is committed, mid-term is intended, long-term is aspirational.

## Current baseline
- Version at baseline: v1.0.5.0 (development).
- The mod reads the ecosystem (SoilFertilizer, MarketDynamics, RandomWorldEvents,
  WorkerCosts, FuelCosts, NPCFavor, TaxMod, ProStaff, Ritter RLRM) and rides the
  Time Guard clock. Companion reads are handle-gated + pcall-wrapped and degrade
  to neutral when a mod is absent.

## Near-term (next release cycle)

- [x] Feed-field designation surface (DC-11 section 3.1, 2026-08-23): the missing
  player surface that gives barns fields to feed. A deep engine dialog opened from
  the Dairy Esc glance ("Feed Fields" footer button) lists the farm's owned fields
  with the live SF state the herd score reads (organic matter, NPK status, weeds,
  rotation, disease), and Toggle adds or removes the field via the already-built
  `designateFeedField` / `undesignateFeedField`. Writes are server-gated (clients
  read and say "server only"); reads come from `getOwnedFeedFields(farmId)` and
  `getBarnDesignations(barnId)`. This is the last DC-15 predecessor: the herd score
  now has a way to move.
- [x] Feed-field modifiers and the mycotoxin penalty apply in both modes (DC-11 4A placement, 2026-08-23): the feed-field bonuses and penalties plus the mycotoxin subtraction moved out of `_herdScoreStandard` into a mode-independent farm-business layer (`_farmBusinessModifiers`) that `_updateBarnHealth` applies after either score path (Standard or Ritter/RL). Ritter-mode farms were silently exempt before, because the Ritter bypass at `DairyCoreManager.lua:374-378` never runs the Standard function. Also F106: `undesignateFeedField` now marks the barn dirty, symmetric with `designateFeedField`. Bench: 10 assertions in `dc11_feed_business_layer_test.lua`.
- [x] Dedicated-server barn discovery (DC-32, 2026-08-18): the Dairy tab showed "no barns" on the dedicated server even with barns placed. `discoverBarns` enumerated through `husbandrySystem:getPlaceablesByFarm`, a method present in no game script, LUADOC or reference, with fallbacks (`hs.placeables` / `hs.husbandries`) that do not exist on the engine-native husbandry system, so discovery found 0 barns on every dedicated server and the update-only network sync could not materialise them on clients. Discovery now iterates the placeable system's own list (`g_currentMission.placeableSystem.placeables`, the table the game itself walks in PlaceableBeehive.lua), reads each placeable's owner via `getOwnerFarmId()`, and retries every 500 ms for 10 s when the list is not yet populated (client join / slow loads). F75's per-owning-farm intent is preserved; the enumerator is now the verified one. Corrected 2026-09-30: `getPlaceablesByFarm` and `hs.placeables` do exist in the game scripts (HusbandrySystem.lua:39-48 and :10, game 1.21.1.0 and 1.24.0.0), and `RLBridge:getBarnAnimals` depends on the method; only `hs.husbandries` is absent. The claim above that the method was missing was wrong, and the source comment in `discoverBarns` now says so.
- [x] Harvest-contamination routing (DC-11 / F105, 2026-08-21): DairyCore subscribes to SoilFertilizer's `soilHarvestBus` a second time (`DairyCore_FeedContamination`, beside FP-1's provenance listener). A harvest cut of a field a barn has designated as a feed source routes the field's live `diseasePressure` into `applyFeedContaminationPenalty`, setting the barn's mycotoxin penalty and countdown. Clean cuts (`diseasePressure` 0) never route, because a zero-severity call would still impose MIN_PENALTY for MIN_DAYS on a healthy field. Latent until the DC-11 designation surface gives barns fields (zero callers today). Bench: 11 assertions in `dc11_mycotoxin_harvest_bus_test.lua`.
- [x] Esc framework table freeze (Dairy guest, #30, 2026-08-15): the shared 4-bay column grid is restated on every show. Merged; 1.0.5.4.
- [x] Co-op herd advisory (DC-19, **DairyCore half**, 2026-08-14): the gate flag
  `hasHerdAdvisory` is read through the existing `_proStaff` accessor (neutral-false when
  absent); `getHerdAdvisories(farmId)` returns one advisory string per barn needing
  attention, or an empty list below the gate. A barn is flagged when its herd health is at
  or below the needs-attention cutoff (reused from the QUALITY tiering constant, never a
  new number) or its spoilage stage is Ageing or worse (DC-8 lifecycle). Advisory-only: a
  formatted read of state that already exists; no writes, no money, no economics. The
  strings live in `DairyConstants.HERD_ADVISORY`. Bench: 28 assertions in
  `dc19_coop_herd_advisory_test.lua`. **The ProStaff half remains:** the one-row
  `hasHerdAdvisory = 12` FLAGS row + the `ProStaffManager:hasHerdAdvisory` getter on the
  ProStaffCoOp side (SF-40 shape), and the ProStaffApp "Dairy & Logistics" render wiring.

- [x] Herd advisory repair (RSF-F166, **DairyCore producer half**, 2026-09-19): the DC-19
  getter above was reachable but not safe to show a player. `getHerdAdvisories(farmId)` now
  RETURNS ROW TABLES, not sentences: `{ barnId, farmId, label, reasons }` with semantic
  codes `HEALTH_ATTENTION` and `MILK_AGEING`, in stable barn-id order, health reason first.
  Each view owns its own words in its own locale; `HERD_ADVISORY.SENTENCE/HEALTH/SPOILAGE/JOIN`
  are gone. Both entry points now admit the farm id before asking the provider (a nil used to
  truncate the `_proStaff` varargs call and report farm 1's entitlement), and the nil/all-barn
  route is removed. Barn admission requires a live record, a farmId equal to the requested farm,
  server or `_wireReceived` facts, a currently resolvable placeable and a native
  `getOwnerFarmId()` that agrees. A missing or malformed health fact now produces no reason,
  where it used to read as 0 and publish the worst possible observation. Bench: 99 assertions
  in `dc19_coop_herd_advisory_test.lua`, 10 mutations killed in `tools/test/mutate_f166.py`.
  **Wizard's half remains:** the Dairy module view, the FarmTablet consumer, `appText`'s
  `literalText` bypass, the locale strings and the ten-host shared-door distribution.
- [ ] FarmTablet Dairy tab / DairyRfPdaGuest consumption of the read model.
- [ ] Contract economics confirmations (DC-10/DC-13): SDK per-cow yield curve, the
  conversion-chain hooks, the exact storage aggregate, the trough consumption trigger.

- [x] Contract archetypes + the sovereign floor anchor (DC-16, 2026-08-14): two new
  contract types are pure data rows in `CONTRACTS.TYPES` (spot_run: 14 days at 1.15x,
  standing_order: 60 days at 0.92x), each gated by `prostaffLevel` like the shipped
  standard row. The settlement floor is re-anchored: `_payContract` now applies
  `max(contractPrice, entry.base * floorFraction)` with `entry.base` pulled from
  MarketDynamics' crash-proof base snapshot, so a market crash cannot drag the
  floor down with it. The ProStaff L20 gate on the floor is dropped until the
  family's `barn.farmId` plumbing lands (neutral settlement). No registry write,
  no `registerPriceModifier` consumer. PROVISIONAL: the archetype gates and the
  floor's magnitudes are SDS-unpinned and defaulted here (see TODO). Built on
  `feat/DC-16-contract-archetypes`, PR into development open.

## Mid-term (this season)
- [ ] The dairy read contract surfaces (DC-14) continue to be the UI contract the
  PDA apps read from; keep the row fields and their server/local/unknown marking
  stable as new systems ship.
- [ ] Contract accrual and the collection scheduling settle their volumes against
  the SDK base `litersPerDay` age-curve once the F12 gate lifts.
- [ ] Family `barn.farmId` plumbing (DC-6/DC-7 fold): when it lands, the ProStaff
  eligibility term that DC-16 intentionally left neutral can gate the floor again,
  this time per-farm instead of farm-blind.

## Long-term / aspirational
- [ ] Per-farm ProStaff-gated eligibility terms across the whole contract menu,
  once the family-level plumbing lands.

## Cross-mod / ecosystem dependencies
- [x] MarketDynamics: consumed as a PULL (`entry.base`) for the settlement floor;
  DairyCore is not a `registerPriceModifier` consumer (DC-16 fold).
- [x] Time Guard: contract accrue-and-settle + the day/hour ticks.
- [x] StateLedger / NetworkSync / SettingsHub bedrock bridges.
- [ ] The ProStaff eligibility term waits on the family `barn.farmId` plumbing
  (DC-6/DC-7), not on this member.

## Deferred / parked
- ProStaff-gated floor eligibility: parked by design until the family plumbing
  lands; settlement is neutral (no ProStaff read) until then.

## DATED ADDITION 2026-08-14 (Fred): DC-17 RITTER GENETICS BUILT

**DC-17, DEEPER USE OF RITTER GENETICS, IS BUILT (modDesc 1.0.5.1).** Milk from
breeding: a dairy farmer who breeds good animals within RealisticLivestock now
sees it in his barn's milk grade, not only in Ritter's animal screen.

**The mechanism (re-scoped fold 2026-08-05):** on each barn's daily tick, when
`RLBridge.active` is true, DC-17 attempts one atomic per-animal read of `health`
and `genetics.productivity` together. If either field fails to read for an animal,
that animal contributes NOTHING to the genetics-weighted average this pass
(all-or-nothing, never partial credit); DC-12's own base score still covers every
animal. When both succeed, the animal's normalized productivity gene enters the
herd average, and the barn score gains
`DairyConstants.HERD.RITTER_GENETICS_WEIGHT` (Engineering-tuned, not measured;
default 25) times that average. The barn is graded on the AVERAGE, not the peak,
so one prize cow does not carry a mediocre herd. The two nonexistent pre-fold
mechanisms (reproduction state, age bands) and the meat-side `genetics.quality`
are CUT, exactly as the fold ruled.

**The flag.** `barn.herdHealthScore_RitterSource` is a strict sub-state of DC-12's
`barn.ritterMode`: true only when the deeper genetics were actually read for at
least one animal. It persists (both save paths and the wire, slot 23 of the 22-to-
23 record) so a surface can distinguish "Ritter supplied the score" from "Ritter
supplied the score AND the deeper genetics were read", and so the uninstall
fallback can detect a barn that lost its source between loads.

**The fallbacks.** All animals missing the atomic read: the score is DC-12's base
score with no genetics term, the flag is false, no divide-by-zero. Ritter removed
mid-save: a barn whose stored flag is true falls back to Standard mode and
publishes a one-time message (save-scoped latch, one per uninstall event, never
twice per barn; a second uninstall/reinstall announces anew).

**F13 read-only fence untouched:** DC-17 adds zero writes into RealisticLivestock.
The per-animal pcall in `RLBridge:computeGeneticsContribution` is deliberately
NOT `safeRead`, so one bad animal cannot trip the whole bridge to Standard mode.

**Bench:** `dc17_ritter_genetics_test.lua`, 32 assertions, 0 failed. Full suite
358/0 across 7 files. **Not yet observed in a running game; in-game acceptance
owed** (mixed-genetics herd, season-by-season breeding climb, uninstall/reinstall
cycle).

## 2026-10-04 (Fred): the shared RF Esc door at the suite's STOCK page set (Wizard, #74)

- [x] The four shared Esc door files (`xml/gui/RfPdaMenuPage.xml`, `src/gui/RfPdaMenuPage.lua`, `src/gui/RfEscModules.lua`, `xml/gui/rfEscProfiles.xml`) are at the set every door mod carries, byte-same in all ten (Wizard's STOCK page chain build, #74, merged at fc2a7bc0): wider sheet cells, the explanation band at up to four lines, the ids and callbacks StockGuard's STOCK page uses (inert without StockGuard), the hidden ids and profiles of DairyCore's herd-advisory panel, ProStaff in the closed-module list, and Soil Fertilizer's AUTO target card kept.
- The door's in-game check is TESTING row 412. Docs by Fred's catch-up, on Tyson's word of 2026-10-04.

## 2026-10-05 (Fred): the Esc side panel's info box clear of the selected tab (Wizard, #76)

- [x] The shared Esc door file `xml/gui/RfPdaMenuPage.xml`, byte-same in all ten door mods (Wizard, #76, merged at c468d694): the side info boxes (`rfSideInfoShell`, `wcSideInfoShell`, `mdSideInfoShell`, `csSideInfoShell`) take an explicit position and size, 16 px further right and 16 px narrower (384 to 368 px), so the dark box starts clear of the selected tab's lime edge and its right edge stays where it was. The side text bodies narrow by the same 16 px, to 352 px (the main side text, from 368) and 348 px (the Worker Costs and Market Dynamics side help, from 364), so the text starts 16 px further right and each line ends where it did.
- The change's in-game check is TESTING row 452. Docs by Fred's catch-up, on Tyson's word of 2026-10-05.

## 2026-10-06 (Fred): the mod's description readable again in every language (MAINTENANCE row 223)

- [x] `modDesc.xml`: 23 description lines (every language but English, Dutch and Indonesian) had been saved through two wrong code pages (UTF-8 read as cp1252 and saved, then read as the DOS cp850 page and saved again), so the mod manager showed garbled text. Each is decoded back to the exact text the file held before the damage (it matches the file at the parent of 613500a, 2026-08-10, line for line). No other line changes.

## 2026-10-07 (Fred): DairyCore's Soil harvest integration works in a game (MAINTENANCE rows 242 and 260)

- [x] Soil's manager is read from the mission (`g_currentMission.soilFertilityManager`) before the bare global, at both sites: the contract's organic credit (`_barnOrganicFraction`) and the harvest capture (`FeedProvenance:onHarvestCut`). Soil writes its global into its own mod environment, so the bare read was nil in a game.
- [x] Soil's harvest bus is called with a dot, `bus.subscribe(name, fn)` and `bus.unsubscribe(name)`, the shape Soil publishes; the colon call registered nothing. Grain harvests now seed the feed provenance, with organic from Soil's certification; diseased harvested grain raises the farm's feed pool, and from the next day every barn on the farm carries a mycotoxin penalty; a diseased harvest of a designated feed field sets that barn's penalty at once.
- The in-game check is TESTING row 505. Feed-field designation has no in-game opener since 2026-09-06 (MAINTENANCE row 261, LATER until Wizard's call).

## 2026-12-12: the barn milk read comes from the husbandry Storage (audit finding DairyCore T1)

- [x] `_milkStorageOf` returns the husbandry's own Storage (`spec_husbandry.storage`) and `_milkLevel` reads it at the numeric fill type index. It read the unloading station and indexed it with the name "MILK": a station has no `fillLevels` table, so the passive collection detector, the rota and office sale and `totalMilkAvailable` read zero milk in a game, and the fill level listener never attached.
- The office sale and the rota still find no barn milk to sell (`DairyConstants.SALE.BARN_MILK_SELLABLE = false`) until the open sale design questions are answered; the read, the haul detector, the listener (server only) and `totalMilkAvailable` work.
- The new bar is `DC-T1-milk_storage_index_test.lua` with an engine shaped barn; the milk round and refusal bars now use the same shape.
- [~] In game (owed): see the PR.

## 2026-12-10: a clock without Time Guard (Time Guard #11, DairyCore T2)

- [x] With no Time Guard the daily herd update, hourly spoilage and collection round, and contract settlement run from the game's own DAY_CHANGED and HOUR_CHANGED messages (the ones Time Guard relays). A Time Guard that arrives later takes over. `dairyStatus` shows `clock=timeguard|calendar`.
- [x] Decided on #83 (2026-12-15): Time Guard stays a soft dependency, and a contract remembers its last settled day so a later-installed Time Guard cannot settle days the fallback paid.
- [ ] Later, separate change: contract term days scale by days per month over 15, and the DairyCore rates per calendar unit.
- [ ] Waits on the maintainers: whether Time Guard stays a soft dependency (recommended), contract term days against days per month, and the DairyCore rates per calendar unit (proposal on the repo).


## 2026-12-11: the five admin settings are saved (persistence inventory D1)

- [x] A `<settings>` element in the own file and a StateLedger module `DairyCore_Settings` (registered first, so the barns see the interval default). Out-of-range values load at the limit; an old save loads the defaults; a mission delete resets them for the next save. The hub shows the loaded value (`read`).
- [ ] Not in this change: a client still runs with the default settings; the milk tank registry and breed shares in the own file (see TODO).
## 2026-12-12: a stood-down DairyCore does nothing and never writes (persistence audit, DC-T3)

- [x] With Precision Farming loaded, `update` returns at once and `save` writes none of the mod's state; it writes back the file it held at load, unchanged, because a save drops a file its mod leaves unwritten (seen in game). Before, every frame still bound StateLedger, NetworkSync, Settings Hub and Time Guard, and a save with no StateLedger wrote an empty `FS25_DairyCore.xml` over the real one (barns, rota, provenance, contracts lost) for a player who ran Precision Farming for a session and then removed it.
- [x] Bar `dc_standdown_test.lua` (through the hooks of the real `main.lua`); battery `tools/test/mutate_dc_standdown.py`.
- [~] Not proved: in game with Precision Farming installed.

## 2026-12-19: the milk tier is graded on a somatic cell count (issue 87, decision 1)

- [x] A cows' milk barn has one somatic cell count (SCC, cells per ml) derived from its herd health score, and its tier is graded on the mean of the last 3 periods (3 x days per period daily samples): Premium to 200,000, Standard to 400,000, Reduced to 750,000, Poor above. A barn whose milk is not cows' milk (buffalo) has no SCC and keeps the score grade. The row carries `scc`; the wire record grows from 23 to 24 slots; the history is saved in the ledger record and in the own file.
- [x] The herd advisory's health cutoff follows the Standard ceiling: a cows' barn is flagged at the score where the line gives 400,000 (66.7), other barns at 60 as before. The Esc card shows the count.
- [x] Sourced: the 400,000 ceiling (Regulation (EC) 853/2004, Annex III, Section IX, Chapter I) and the 750,000 ceiling (University of Minnesota Extension). Game choices with no source, to tune later (maintainers, issue 87): the straight line from 100,000 at score 100 to 1,000,000 at score 0, the 200,000 boundary, the 3 period window.
- [ ] Next, in the order of the proposal: the +3 / -3 / -8 percent price band and the player sale and dump entry point (tier at the sale, Condemned refused), the 48 / 72 / 96 hour spoilage bands and clock rules, contracts startable on real litres, the mycotoxin shape, the ledger import once, and the feed toggle farm check in its own PR. The base game haul still pays the full price (stated gap).
