# TODO: FS25_DairyCore

> Ecosystem role: **Dairy and Husbandry** - Part of the Realistic Farming connected suite
> Status: FILLED from the ecosystem audit/baseline, kept current.
> Convention: `[ ]` open - `[~]` in progress - `[x]` done - `[!]` blocked. Newest at the top of each section.

## Features / enhancements

- [x] Feed-field designation surface (DC-11 section 3.1, 2026-08-23): deep engine
  dialog opened from the Dairy Esc glance ("Feed Fields" footer button) lists owned
  fields with live SF state and Toggle calls the already-built designate/undesignate.
  Server-gated writes; reads via `getOwnedFeedFields` / `getBarnDesignations`. 24 new
  assertions in `dc11_designation_surface_test.lua`. The herd score now has a way to
  move; this was the last DC-15 predecessor.
- [x] Feed modifiers + mycotoxin apply in both modes (DC-11 4A placement, 2026-08-23): the mode-independent farm-business layer (`_farmBusinessModifiers`) now applies feed-field bonuses and penalties plus the mycotoxin penalty after either score path (Standard or Ritter/RL), and F106 makes `undesignateFeedField` dirty-mark symmetric with `designateFeedField`. 439 suite assertions green. On `feat/DC-11-feed-business-layer`, PR opening.
- [x] Esc framework table freeze (Dairy guest, #30): shared grid restated per show; 1.0.5.4.
- [~] In-game: Dairy table keeps its columns after visiting another Esc guest in the same session.
## Features / enhancements
- [x] Co-op herd advisory (DC-19, **DairyCore half**, 2026-08-14, modDesc 1.0.5.2):
  the gate flag `hasHerdAdvisory` read through the existing `_proStaff` accessor
  (neutral-false when absent), the `getHerdAdvisories(farmId)` getter, and the per-barn
  herd-advisory state computation (health at/below the Standard tier boundary, or spoilage
  stage Ageing/worse). Advisory-only: no write, no money, no economics. 28 assertions in
  `dc19_coop_herd_advisory_test.lua`. Branch `feat/DC-19-coop-herd-advisory` pushed; no PR.
- [x] Herd advisory repair (RSF-F166, **producer half**, 2026-09-19): farm-id admission before
  the provider call, the nil/all-barn route removed, barn admission against the native owner,
  and row tables of semantic codes in place of English sentences. 99 assertions in
  `dc19_coop_herd_advisory_test.lua`, 10 mutations killed. Wizard's view/Tablet/door half remains.
- [x] Contract archetypes + sovereign floor anchor (DC-16, 2026-08-14): two new
  contract rows in `CONTRACTS.TYPES` (spot_run 14d/1.15x, standing_order 60d/0.92x),
  both gated by `prostaffLevel` like the shipped standard row; the settlement floor
  now computes `max(contractPrice, entry.base * floorFraction)` at `_payContract`,
  anchored to MarketDynamics' crash-proof base snapshot pulled at pay time, with no
  ProStaff read (neutral). The old spot-divided-by-spot floor block is deleted.
  Built on `feat/DC-16-contract-archetypes`, PR into development open.

## SDS-unpinned values defaulted by DC-16 (awaiting Arissani's ratification)
- [ ] spot_run / standing_order `prostaffLevel` gates: defaulted to 0 (ladder base,
  same as the shipped standard row). PROVISIONAL until the SDS pins them.
- [ ] `sovereign_floor.floorFraction` (= 0.85, the shipped value) is reused as the
  settlement floor fraction; the brief's mechanism is carried, the magnitude stays
  SDS-owned.

## Bugs
- [x] DC-32 (2026-08-18): Dairy tab showed "no barns" on the dedicated server. `discoverBarns` enumerated via `husbandrySystem:getPlaceablesByFarm` (unverifiable, absent from every reference and the game scripts) with fallbacks that do not exist on the engine-native system, so discovery found 0 barns; the network sync is update-only and could not materialise them on clients. Fix: enumerate `g_currentMission.placeableSystem.placeables` (the verified table, walked by PlaceableBeehive.lua), owner from `getOwnerFarmId()`, with a 10 s retry for slow placeable loads. 418 suite assertions green. Corrected 2026-09-30: `getPlaceablesByFarm` is a real engine method (HusbandrySystem.lua:39-48, game 1.21.1.0 and 1.24.0.0) that `RLBridge:getBarnAnimals` depends on; "absent from the game scripts" was wrong.
- [x] The sovereign floor floored the live spot and divided by that same spot, so
  the floor crashed exactly when the market crashed (DC-16, 2026-08-14): the floor
  now rides `entry.base`, read as a pull, never the live spot.
- [ ] README conflict markers: `README.md` carries unmerged `<<<<<<< HEAD` /
  `>>>>>>> origin/development` markers on development (FP-1 vs DC-14 bullets).
  Outside DC-16's branch; resolve on its own item.

## Cross-mod integration
- [x] MarketDynamics: pull `entry.base` for the settlement floor; NOT a
  `registerPriceModifier` consumer (the callback context carries no farmId, so a
  per-farm gate cannot express through that door - DC-16 fold).
- [ ] Family `barn.farmId` plumbing (DC-6/DC-7): when it lands, re-add the ProStaff
  eligibility term on the floor as a per-farm read, replacing DC-16's neutral stance.

## Docs / localization
- [ ] Keep all 26 languages in step for any new contract row that surfaces a
  player-facing string.
- [ ] Update README/version on each release.

## Blocked / waiting on
- [!] ProStaff-gated floor eligibility (waits on: the family `barn.farmId` plumbing
  from DC-6/DC-7, named in DC-11's SDS). Until then settlement uses no ProStaff read.

## 2026-08-14 (Fred) - open after the DC-17 build

- [ ] **In-game acceptance for DC-17 (a person, with the game running).** The bench
      cannot see these: a mixed-genetics herd shows the AVERAGE in the grade, a
      season of breeding climbs the tier gradually, and the uninstall/reinstall
      cycle announces once and re-announces on the second uninstall (acceptance
      items 1, 2, 4, 5 of the DC-17 brief).
- [ ] **In-game pass owed on DC-8, DC-14, FP-1** (built 2026-08-14, none observed
      in a running game yet).
- [ ] **DC-12's bounded-retry defect still lands.** `RLBridge.safeRead` still
      latches `self.active = false` on the first pcall failure. DC-17 assumed the
      fix; the bridge should retry with a counter and announce once, not latch.
      Also the mode-change event (DC-12 section 3.2) is still log-only.
- [x] **The F105 mycotoxin half: harvest contamination routes into the barn
      penalty (2026-08-21).** DairyCore's second `soilHarvestBus` listener
      (`DairyCore_FeedContamination`) routes a harvest cut of a designated feed
      field into `applyFeedContaminationPenalty`; clean cuts never route. The
      designation surface is still callerless, so the adapter is latent today.
- [x] **The DC-11 feed-field designation surface is BUILT (2026-08-23).** Deep
      engine dialog from the Dairy Esc glance, backed by `getOwnedFeedFields` and
      `getBarnDesignations`; Toggle calls designate/undesignate. The feed-field
      bonuses and the mycotoxin penalty now have real fields to read; this was the
      last DC-15 predecessor and the herd score can now move.
- [ ] **`undesignateFeedField` does not mark the barn dirty** while
      `designateFeedField` does, five lines apart. Two-minute fix when someone is
      in that file.
- [ ] **The mod README still carries committed merge-conflict markers** (the
      DC-14/FP-1 PR wave committed them to `development`). Needs its own fix
      branch; not part of any member build.
- [ ] **The farm-business modifier layer for Ritter mode** (mycotoxin, feed-field
      NPK/OM/weed/legume, ProStaff L12 currently only apply in Standard mode).
      This is Defect C of DC-12's fold; DC-17's flag gives a surface the truth to
      show while it is missing.
- [ ] **F12 contract economics:** the per-cow daily yield placeholder (22 L/day)
      is about 15 percent of the SDK's 150 L/day curve; DC-10's volume targets are
      calibrated to the placeholder. Gated on Tyson.
- [ ] **FarmTablet Dairy tab:** the DC-14 read contract currently has no consuming
      app on a client.

## 2026-10-04 (Fred): the shared RF Esc door (Wizard, #74)

- [x] The four shared door files at the suite's STOCK page set, byte-same in all ten door mods; StockGuard's STOCK page chrome inert without StockGuard; the herd-advisory panel hidden.
- [~] In game (owed): TESTING row 412.

## 2026-10-05 (Fred): the Esc side panel's info box (Wizard, #76)

- [x] The side info boxes start clear of the selected tab; text bodies 352 and 348 px wide, so line length and the right edge are unchanged; byte-same in all ten door mods.
- [~] In game (owed): TESTING row 452.

## 2026-10-06 (Fred): modDesc.xml encoding repair (MAINTENANCE row 223)

- [x] 23 garbled description lines decoded back to the text already decided; nothing else touched.
- [~] In game (owed): TESTING row 482.

## 2026-10-07 (Fred): Soil harvest integration (MAINTENANCE rows 242 and 260)

- [x] Soil's manager read from the mission at both sites; the harvest bus called with a dot, so both listeners register.
- [~] In game (owed): TESTING row 505.
- [ ] Feed-field designation opener: MAINTENANCE row 261, LATER until Wizard's call.

## 2026-12-12: barn milk read (audit finding DairyCore T1)

- [x] The barn milk is read from the husbandry Storage at the numeric fill type index, not from the unloading station by name.
- [~] In game (owed): see the PR.

## 2026-12-10: a clock without Time Guard (DairyCore T2)

- [x] `_subscribeClock` falls back to `g_messageCenter` DAY_CHANGED and HOUR_CHANGED (`_subscribeClockFallback`); contracts settle from the day message, one settle per day crossed; hand-over to Time Guard registers the open contracts' accruals. Bar `dc_clock_fallback_test.lua`; battery `tools/test/mutate_dc_clock.py`.
- [~] In game (owed): TESTING row.
- [x] T8 with it: `_monotonicDay` reads `currentMonotonicDay` (the engine rescales `currentDay` when days per month changes), so milk age does not jump.
- [x] Double settle (decision 5 on #83): each open contract saves its last settled day (own file and StateLedger record); a settle never counts more days than the monotonic day moved since, so a Time Guard installed later cannot settle days the fallback paid. Rows I1 to I18, mutants M22 to M32.
- [ ] Not in this change: the milk read (T1), settings save (T5), contract term against days per month (a later change).
- [ ] Not in this change: the milk read (T1), settings save (T5). Known limit: if Time Guard is removed and later reinstalled, the months or days the fallback settled may be settled again by Time Guard's saved cursor (suspected, not tested).


## 2026-12-11: admin settings in the own save (D1)

- [x] `_serializeSettings` / `_applySettings`; ledger module `DairyCore_Settings`; `<settings>` in the own file. Bar `dc_own_file_test.lua`; battery `tools/test/mutate_dc_own_file.py`.
- [~] In game (owed): set Milk Sale Fee to a non-default value, save, reload, with and without StateLedger.
- [ ] Gap: a client does not receive the settings (the hub never calls `onChange` for a selfPersisted module there).
- [ ] Not changed (D3): `registerMilkTank` has no caller in the repo, so the milk tank registry is empty and nothing is lost today; when it is wired, the own file must carry it. Breed shares are not read back from the own file on purpose (`_readMilkBreedOwnFile`, DC-27); reading them back reverses that design choice and needs the maintainers.
## 2026-12-12: stand-down gates on update and save (DC-T3)

- [x] `DairyCoreManager:update` returns when `self.disabled`; `:save` writes the held own file back (`_holdOwnFile`, `_saveHeldOwnFile`), never the mod's own state. Bar `dc_standdown_test.lua`; battery `tools/test/mutate_dc_standdown.py`.
- [x] In game (single player, no StateLedger): file byte-identical after a Precision Farming save (development: emptied).
- [~] Owed: with StateLedger installed, multiplayer, and a real barn in the file (the test save had none).
- [x] `onMissionLoaded` clears `disabled` first, so a Precision Farming mission does not leave the next mission in the same process stood down.

## 2026-12-19: milk tier on a somatic cell count (issue 87, decision 1)

- [x] SCC per cows' milk barn from the herd score, 3 period mean, tier by ceiling; buffalo keeps the score grade; row `scc`; stride 24; saved in ledger and own file; advisory cutoff follows. Bar `dc87_scc_tier_test.lua`; battery `tools/test/mutate_issue87_scc.py`.
- [~] In game (owed): see the PR.
- [ ] Not in this change: price band, sale and dump entry point, spoilage bands, contracts on real litres, mycotoxin shape, ledger import once, feed toggle farm check (issue 87, in that order).
