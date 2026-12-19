-- =========================================================
-- FS25_DairyCore - Constants (all tunables live here)
-- =========================================================
-- Author: TisonK
-- Global: DairyConstants. Categories: QUALITY, SPOILAGE, HERD, COLLECTION,
-- CONTRACTS, MYCOTOXIN, PROSTAFF, NETWORK.
--
-- NOTE (F12, gated on Tyson): the contract volume/payout figures below come from
-- the design balance pass but are NOT yet mapped to Ritter's per-cow age-curve.
-- They are tunable placeholders; confirm against the SDK base litersPerDay curve
-- before treating them as final.
-- =========================================================

DairyConstants = DairyConstants or {}

-- Milk quality tiers, evaluated from the herd health score (0-100).
DairyConstants.QUALITY = {
    -- ordered high to low; first tier whose minScore <= score wins. This is the
    -- grade of a barn that has no somatic cell count (see SCC below).
    -- maxScc is the grade of a cows' milk barn: the first tier whose maxScc is at or
    -- above the barn's 3 period average somatic cell count wins; the last tier has
    -- no ceiling. 400,000 and 750,000 are sourced (Regulation (EC) 853/2004 Annex III
    -- Section IX Chapter I gives 400,000 per ml as the raw cows' milk criterion;
    -- University of Minnesota Extension gives 750,000 as the US national maximum).
    -- 200,000 is a game choice with no source (maintainer decision on issue 87).
    TIERS = {
        { name = "Premium",  key = "premium",  minScore = 85, maxScc = 200000, priceMod = 1.20, processingMod = 1.15 },
        { name = "Standard", key = "standard", minScore = 60, maxScc = 400000, priceMod = 1.00, processingMod = 1.00 },
        { name = "Reduced",  key = "reduced",  minScore = 35, maxScc = 750000, priceMod = 0.85, processingMod = 1.00 },
        { name = "Poor",     key = "poor",     minScore = 0,  maxScc = nil,    priceMod = 0.70, processingMod = 1.00 },
    },
    -- Somatic cell count (cells per ml) derived from the herd health score. GAME
    -- CHOICES WITH NO SOURCE, recorded as such by the maintainers (issue 87,
    -- decision R-169), to tune later: the straight line from AT_SCORE_100 at a
    -- score of 100 to AT_SCORE_0 at a score of 0, and the 200,000 Premium boundary.
    -- The grade uses the average of the last WINDOW_PERIODS periods, a period being
    -- the calendar's daysPerPeriod days (the EU criterion is a 3 month average).
    -- Only cows' milk has an SCC: the EU text sets none for other species, so a barn
    -- whose milk is not cows' milk keeps the score grade.
    SCC = {
        AT_SCORE_100   = 100000,
        AT_SCORE_0     = 1000000,
        WINDOW_PERIODS = 3,
        DEFAULT_DAYS_PER_PERIOD = 1,
        MAX_DAYS_PER_PERIOD     = 28,
        COWS_MILK_FILLTYPE = "MILK",
    },
}

-- DC-19 / RSF-F166: the co-op herd advisory. A read of state that already exists,
-- gated by ProStaff's hasHerdAdvisory flag (L12). Advisory-only: it NEVER writes
-- state, moves money or applies economics. The health cutoff REUSES a tier
-- boundary from QUALITY.TIERS (by key) rather than inventing a number, so the
-- advisory language cannot drift from what _qualityTierForScore / the Financial
-- Cockpit already show. SPOILAGE_STAGES names the DC-8 lifecycle stages that
-- count as "Ageing or worse".
--
-- RSF-F166 REPLACED THE SENTENCE STRINGS WITH REASON CODES. The producer used to
-- format English here ("Barn %s: herd health trending down..."), which forced one
-- mod's prose onto every consumer and could not be localized by the machine that
-- displays it. It now emits semantic codes and each view owns its own words, in
-- its own locale, on the viewer. That is why SENTENCE, HEALTH, SPOILAGE and JOIN
-- are gone rather than merely unused: keeping them would leave a second, silent
-- source of advisory wording for someone to reach for later.
--
-- The codes are the contract. They are part of the published row schema, so they
-- are not free to rename: two views and their translation files key off them.
DairyConstants.HERD_ADVISORY = {
    -- The tier whose minScore is the "needs attention" health cutoff. A barn at
    -- or below this boundary is flagged. Referenced by key so the value is the
    -- SAME number the tiering constant already defines (reuse, not a copy).
    HEALTH_CUTOFF_TIER = "standard",
    -- DC-8 spoilage keys that qualify as terminal (Ageing or worse).
    SPOILAGE_STAGES = {
        ageing = true, atrisk = true, condemned = true,
    },
    -- Semantic reason codes. Emitted in this order when both apply.
    REASONS = {
        HEALTH = "HEALTH_ATTENTION",
        MILK   = "MILK_AGEING",
    },
}

-- Time-based spoilage. Stages are keyed off in-game days since last collection,
-- evaluated continuously on the hour tick from fractional elapsed days (DC-8).
-- `spoilageStatus` stores the stable l10n KEY (`key`), never English display text
-- (DC-14 invariant 3). `name` is the English fallback for a surface with no
-- translation, kept for reference. tierDrop reduces the quality tier by N steps;
-- "Condemned" forces Poor. The magnitudes are as shipped; DC-8's brief keeps the
-- thresholds and recommends a re-derivation pass only once the clock runs real.
DairyConstants.SPOILAGE = {
    FRESH_DAYS       = 1.0,   -- < 1 day: Fresh
    AGEING_DAYS      = 2.0,   -- 1-2 days: Ageing (-1 tier)
    ATRISK_DAYS      = 3.0,   -- 2-3 days: At Risk (-2 tiers)
    -- 3+ days: Condemned (Poor regardless)
    STAGES = {
        fresh     = { name = "Fresh",     key = "fresh",     tierDrop = 0 },
        ageing    = { name = "Ageing",    key = "ageing",    tierDrop = 1 },
        atrisk    = { name = "At Risk",   key = "atrisk",    tierDrop = 2 },
        condemned = { name = "Condemned", key = "condemned", tierDrop = 99 },
    },
    -- ProStaff L18 extends the Fresh window by this many in-game hours.
    L18_FRESH_BONUS_HOURS = 6,
}

-- Standard-mode herd-health modifiers (applied over the base globalProductionFactor).
DairyConstants.HERD = {
    OM_DEPLETED       = 3.5,   -- OM below this on a feed field: -5 herd health
    OM_SEVERE         = 2.0,   -- OM below this: severe penalty
    OM_DEPLETED_PEN   = 5,
    OM_SEVERE_PEN     = 12,
    BALANCED_NPK_BONUS = 5,    -- all of N/P/K "Good" on feed fields: +5
    WEED_PRESSURE_LIMIT = 50,  -- weed pressure above this at a feed field: -10 milk quality
    PEST_PRESSURE_LIMIT = 50,  -- pest pressure above this: herd health event risk
    WEED_QUALITY_PEN  = 10,
    LEGUME_QUALITY_FLOOR_BONUS = 5,  -- legume rotation on a feed field: +5 quality floor
    -- DC-17: the deeper genetics-weighted term (Ritter mode). DC-12's blended
    -- per-animal figure weights genetics.productivity at 0.4 of a 0..1 base; this
    -- member ADDS a term of RITTER_GENETICS_WEIGHT times the herd-average
    -- normalized productivity gene on top of DC-12's base score, so a season of
    -- deliberate breeding shows up in the barn's milk grade. The magnitude is an
    -- Engineering tuning value, NOT a measured constant: the default makes a
    -- genuinely better herd clearly visible (up to ~22 score points for an elite
    -- herd, a few points per breeding season for a typical one) without saturating
    -- the tier ladder. Tune against real RL data at Engineering, not here.
    RITTER_GENETICS_WEIGHT = 25,
    SCORE_MIN = 0,
    SCORE_MAX = 100,
}

-- Collection scheduling (administrative; no AI pathing).
DairyConstants.COLLECTION = {
    DEFAULT_INTERVAL_HOURS = 24,   -- in-game hours between scheduled collections
    -- Worker skill effect keyed to WorkerCosts' FOUR real levels (novice/experienced/
    -- master/legendary). speedMod < 1 = faster run.
    SKILL = {
        novice      = { speedMod = 1.00, fuelMod = 1.15, earlyFlag = false },
        experienced = { speedMod = 0.92, fuelMod = 1.00, earlyFlag = false },
        master      = { speedMod = 0.85, fuelMod = 1.00, earlyFlag = true  },  -- flags low feed/water early
        legendary   = { speedMod = 0.80, fuelMod = 1.00, earlyFlag = true  },  -- + herd-decline flag at ProStaff L16
    },
    -- The four ways milk can leave a barn (DC-9). `self` and `hauled` are detected
    -- passively from the level; `rota` and `office` are the mod's own active paths
    -- (DC-9's rota and DC-21's office sale) and record the collection themselves.
    SOURCES = {
        self   = "self",
        hauled = "hauled",
        rota   = "rota",
        office = "office",
    },
    -- The rota's published state. HireHall publishes EIGHT lifecycle states; three
    -- of them (available/hired/training/injured/onLeave/contract) are still on the
    -- round, the terminal states mean the man is gone, and anything unknown is
    -- treated as still on the round (DC-9 3.5).
    ROTA_STATES = {
        UNASSIGNED    = "unassigned",
        ASSIGNED_OK   = "assigned_ok",
        ASSIGNED_DEPARTED = "assigned_departed",
    },
    -- The six HireHall lifecycle values that mean the worker is STILL on the round
    -- (keys lowercase: lifecycle values are compared lowercased). `injured` and
    -- `onleave` are deliberately included: HireHallEvolution auto-moves a worker to
    -- onLeave at fatigue 95, and a two-way read would lapse the round the harder a
    -- farmer works his best man. The terminal states are the two NOT here.
    ON_ROUND_STATES = {
        available = true, hired = true, training = true,
        injured = true, onleave = true, contract = true,
    },
    -- The only KNOWN terminal states. Everything else, recognised or not, is treated
    -- as still on the round (DC-9 3.5: an unknown lifecycle must not silently lapse
    -- a round).
    TERMINAL_STATES = {
        retired = true, fired = true,
    },
}

-- DC-21 / RSF-F216: administrative milk disposal. The charge is the handling cost of
-- an office/rota sale with no truck and no fuel, so it is a fixed amount per litre and
-- not a share of the price: handling costs what it costs whatever the market pays.
-- Magnitude is Arissani's ruling, 2026-09-19.
--
-- Stored and exposed as an integer per 1000 litres, because the shared settings editor
-- steps a float by 0.1 and prints %.2f, which cannot display or reach 0.011. The
-- per-litre values are DERIVED by the sale, never stored twice:
--   11 / 1000 = 0.011 per litre (default)
--    0 / 1000 = 0.0   per litre (floor; an admin may waive the charge)
--   50 / 1000 = 0.05  per litre (ceiling)
-- Named and tunable via SettingsHub, never hardcoded inline.
DairyConstants.SALE = {
    FEE_PER_1000L     = 11,
    FEE_MIN_PER_1000L = 0,
    FEE_MAX_PER_1000L = 50,
    FEE_DIVISOR       = 1000,
    INCOME_LABEL      = "Milk Sale (Administrative)",
    -- The office sale and the rota sell the milk in the barn only when this is true. It is
    -- false until the open sale design questions are answered (the sale works from
    -- anywhere, the rota has no wage, the tier does not change the price). The barn
    -- milk is read either way: detection, the listener and the totals work.
    BARN_MILK_SELLABLE = false,
}

-- Dairy contracts. termDays are in-game DAYS (Time Guard clock; no "week").
-- volumeTarget is total litres over the term. premiumRate multiplies the spot price.
DairyConstants.CONTRACTS = {
    TYPES = {
        standard = {
            key = "standard", name = "Standard Dairy Contract",
            volumeTarget = 8000,  termDays = 30, premiumRate = 1.12, qualityRequired = nil,
            prostaffLevel = 0,
        },
        spot_run = {
            -- DC-16: a short, high-premium contract for cash now. 14 days at the spot
            -- rate plus 15% for taking short-contract risk. PROVISIONAL from the
            -- design; the prostaffLevel gate is SDS-unpinned and defaults here to the
            -- ladder base (0, same as the shipped standard archetype).
            key = "spot_run", name = "Spot Run Dairy Contract",
            volumeTarget = 4000, termDays = 14, premiumRate = 1.15, qualityRequired = nil,
            prostaffLevel = 0,
        },
        standing_order = {
            -- DC-16: a long, low-premium contract for the floor to matter over a bad
            -- season. 60 days at the term rate minus 8% for the floor's protection.
            -- PROVISIONAL from the design; the prostaffLevel gate is SDS-unpinned and
            -- defaults here to the ladder base (0, same as the shipped standard row).
            key = "standing_order", name = "Standing Order Dairy Contract",
            volumeTarget = 16000, termDays = 60, premiumRate = 0.92, qualityRequired = nil,
            prostaffLevel = 0,
        },
        premium_quality = {
            key = "premium_quality", name = "Premium Quality Contract",
            volumeTarget = 21000, termDays = 45, premiumRate = 1.18, qualityRequired = "standard",
            prostaffLevel = 0,
        },
        syndicate = {
            key = "syndicate", name = "Syndicate Dairy Contract",
            volumeTarget = 52000, termDays = 60, premiumRate = 1.22, qualityRequired = "standard",
            prostaffLevel = 15,
        },
        sovereign_floor = {
            -- Not a standalone contract: an ongoing modifier at ProStaff L20 that floors
            -- any active contract at 85% of the base-game sell price (pre-volatility).
            key = "sovereign_floor", name = "Sovereign Floor", floorFraction = 0.85,
            prostaffLevel = 20,
        },
    },
    -- Fill type name used to read the milk spot price from MarketDynamics / base game.
    MILK_FILLTYPE = "MILK",
    -- DairyCore's own premium applied while a "livestock_boom" world event is active.
    LIVESTOCK_BOOM_MILK_BONUS = 1.12,
    LIVESTOCK_BOOM_PROCESSING_BONUS = 1.08,
    -- OM-211: organic-fed herd milk premium, PER FARM, at settlement. SHIP value
    -- 1.0 is NEUTRAL (no premium until Arissani's unlock pass sets it, steward
    -- C2); the pay line floors at 1.0 so organic can only add. Awaiting the
    -- Economy spine.
    ORGANIC_MILK_PREMIUM_MAX = 1.0,
    INCOME_LABEL = "Livestock Contract Income",
}

-- Mycotoxin / contaminated-feed penalty (read-only herd-health penalty in BOTH modes;
-- never a Ritter disease injection - F13).
DairyConstants.MYCOTOXIN = {
    MIN_PENALTY = 15,
    MAX_PENALTY = 25,
    MIN_DAYS = 3,
    MAX_DAYS = 5,
}

-- Feed Provenance (authority #5, FP-1). The per-farm per-fill-type fraction vector.
-- Numbers ride the Option-Scaling Spine once it exists; these are the neutral
-- values the design ratified. CONTAMINATED_DECAY_PER_DAY is the fraction of the
-- remaining contamination healed each in-game day (Biological dial, neutral here).
-- ORGANIC_THRESHOLD is the share of the consumed organic fraction above which a
-- diet classifies organic (the ratified THRESHOLD default; strictness rides the
-- Livestock dial, neutral here).
DairyConstants.FEED_PROVENANCE = {
    LEDGER = "DairyCore_FeedProvenance",
    CONTAMINATED_DECAY_PER_DAY = 0.15,
    ORGANIC_THRESHOLD = 0.8,
}

-- D1: the paid contaminated-feed recovery flush (the C5 recovery hatch).
-- RATE_PER_LITRE is the per-litre purge rate, the mid of the LOCKED C5 band
-- (0.05-0.10 at Standard; see systems/escape-hatch-pricing). The cost scales by
-- the Economy recovery-hatch curve (0.2 / 1.0 / 2.75, neutral 1.0 when the spine
-- is absent). The passive daily decay stays the free never-stuck floor; paying
-- only buys speed.
DairyConstants.FEED_FLUSH = {
    RATE_PER_LITRE      = 0.08,
    ECONOMY_HATCH_CURVE = { 0.2, 1.0, 2.75 },
    LABEL               = "Contaminated-Feed Flush",
    ACTION              = "DairyCore_FeedFlush",
}

-- ProStaff ladder multipliers DairyCore reads (all neutral 1.0 when absent).
DairyConstants.PROSTAFF = {
    L3_LOGISTICS = 1.05,
    L12_QUALITY  = 1.05,
    L19_GLOBAL   = 1.05,
    L20_GLOBAL   = 1.15,   -- supersedes L19 (does not stack)
    -- F143: "Herdsman Automation" renamed 2026-08-07. RealisticLivestock owns
    -- the word Herdsman (it ships a wage-bearing Herdsman subsystem); no
    -- player-facing string of ours uses it. DairyCore's own vocabulary for this
    -- job is collection scheduling, hence Collection. Internal identifier stays.
    HERDSMAN_EXPENSE_LABEL = "Collection Automation",
}

-- Wire contract for CHANNEL_BARNS. The NetworkSync value encoding carries
-- bool/int32/float32/string and nothing else, and a nil neither writes a slot nor
-- advances the array length, so every slot on the wire is a non-nil scalar and an
-- absent value travels as an explicit sentinel. Writer and reader must agree on
-- BARN_STRIDE exactly: a record one slot short reads every later barn at the wrong
-- offset, which puts one barn's numbers into another barn's typed fields.
-- DC-14 grew the record from 10 to 22 slots: the read contract now carries the
-- fields the published row must be able to state on a client without guessing
-- (activeContractId, the contract progress band, the spoilage KEY, the store-full
-- state, the owning farm, the feed signal with its severity, and the milk-round
-- fields). DC-17 grew it to 23: slot 23 is herdHealthScore_RitterSource, the
-- sub-state flag that tells a surface whether a Ritter-mode barn's score included
-- the deeper genetics-weighted read. Issue 87 grew it to 24: slot 24 is the barn's
-- 3 period average somatic cell count (NONE_NUMBER when the barn has none). Every
-- new slot obeys the same scalar-and-sentinel rules.
DairyConstants.NETWORK = {
    CHANNEL_BARNS = "DairyCore_BarnState",
    CHANNEL_COLLECTIONS = "DairyCore_Collections",
    BARN_STRIDE = 24,
    NONE_STRING = "",   -- absent string slot (worker id, feed field list)
    NONE_NUMBER = -1,   -- absent numeric slot (last collection day, next due)
}

-- DC-14: a published row field declares WHICH machine produced it. The marking
-- exists so a surface never presents a default as a fact: `server` is the server's
-- own books (or the server's value as received over the wire), `local` is a read
-- this machine made itself and may disagree about, `unknown` is no value at all.
DairyConstants.TRUST = {
    SERVER  = "server",
    LOCAL   = "local",
    UNKNOWN = "unknown",
}

-- DC-14: the contract progress band published on each row, computed server-side.
-- 0 = no active contract. The three live bands answer the farmer's decision, not
-- the whole record: is this contract on track, slipping, or not going to make it.
DairyConstants.CONTRACT_PROGRESS = {
    NONE          = 0,
    ON_TRACK      = 1,
    BEHIND        = 2,
    WILL_NOT_MAKE = 3,
    -- Tolerances for the band read: within ON_TRACK_TOL the contract is on track,
    -- within BEHIND_TOL it is behind, beyond that it will not make it. Fractions of
    -- delivered volume versus the term position. Tuning values, not a contract.
    ON_TRACK_TOL  = 0.10,
    BEHIND_TOL    = 0.30,
}

-- NetworkSync admin-gated actions (all default adminOnly = true; DC-9 and DC-21
-- take the default rather than overriding it).
DairyConstants.ACTIONS = {
    SELL_MILK     = "DairyCore_SellMilk",      -- DC-21 office sale (args: barnId, quantity)
    ASSIGN_ROTA   = "DairyCore_AssignRota",    -- DC-9 rota assignment (args: barnId, workerId)
    UNASSIGN_ROTA = "DairyCore_UnassignRota",  -- DC-9 rota release (args: barnId)
}

-- DC-14 collection refusal (SDS v0.9, brief v1.0): the session-lived, farm-private
-- explanation of a scheduled round that left milk behind. View states and reasons
-- are the getter's; row states, their wire codes and the per-row reasons are the
-- producer's; the module id is slice B's NetworkSync scoped module.
DairyConstants.COLLECTION_REFUSAL = {
    NETWORK_MODULE = "dairy.collectionRefusal.v1",
    SCHEMA = 1,
    STATES = { WAITING = "WAITING", READY = "READY", UNAVAILABLE = "UNAVAILABLE" },
    REASONS = {
        FIRST_SNAPSHOT    = "FIRST_SNAPSHOT",
        NS_READY_WAIT     = "NS_READY_WAIT",
        TRANSPORT_TIMEOUT = "TRANSPORT_TIMEOUT",
        TRANSPORT_ERROR   = "TRANSPORT_ERROR",
        SETTINGS_OFF      = "SETTINGS_OFF",
        NO_REAL_FARM      = "NO_REAL_FARM",
    },
    ROW_STATES = { NONE_RECORDED = "NONE_RECORDED", FEE_EXCEEDS_PRICE = "FEE_EXCEEDS_PRICE", UNAVAILABLE = "UNAVAILABLE" },
    ROW_CODES  = { NONE_RECORDED = 0, FEE_EXCEEDS_PRICE = 1, UNAVAILABLE = 2 },
    ROW_REASONS = { OWNER_UNRESOLVED = "OWNER_UNRESOLVED", EVALUATION_ERROR = "EVALUATION_ERROR" },
    MAX_KEY_BYTES = 128,
    MAX_LABEL_BYTES = 128,
    LABEL_FALLBACK_PREFIX = "Barn ",
    -- Slice B, the transports (SDS v0.9 sections 4 and 5).
    NS_WAIT_MS = 10000,                 -- WAITING_NS bound from the first enabled wait
    NS_AVAILABILITY_MS = 10000,         -- visible demand with no APPLIED replica, then DIRECT
    DIRECT_BUDGET_BYTES = 8192,         -- conservative application budget per response chunk
    DIRECT_MAX_CHUNKS = 1024,
    DIRECT_MAX_ROWS_PER_CHUNK = 512,
    DIRECT_TIMEOUT_MS = 10000,
    DIRECT_RETRY_MS = 5000,
    DIRECT_MAX_REQUESTS_PER_SECOND = 8, -- per connection, excess ignored without reply
    DEMAND_WINDOW_MS = 2500,            -- the Esc light refresh (2 s) plus 500 ms
}

-- DC-25: milk tank placeable. A mod-owned storage within reach of a barn.
DairyConstants.MILK_TANK = {
    TANK_RADIUS = 150,
    DEFAULT_CAPACITY = 10000,
    LEDGER = "DairyCore_MilkTanks",
    NETWORK_CHANNEL = "DairyCore_MilkTanks",
    CONFIRM_KEY = "dc_milkTank_deleteConfirm",
}

-- DC-27: herd breed composition and milk provenance (records only, no score,
-- premium or price). Identifiers for the ledger module, the NetworkSync module
-- and channel, the wire schema token, and the persisted row versions. The
-- REASON tokens are the stable unavailable-reasons a surface may translate.
DairyConstants.BREED_SURFACE = {
    LEDGER          = "DairyCore_MilkBreed",
    NETWORK_MODULE  = "DairyCore_BreedSurface",
    NETWORK_CHANNEL = "DairyCore_BreedSurface",
    SCHEMA          = "DC27_BREED_SURFACE/v1",
    PERSIST_VERSION = 1,
    ROW_VERSION     = 1,           -- getBarnRows().breedSurfaceVersion
    -- Milk fill types the record tracks. Anything else in a barn's own tank is
    -- outside the contract (no DC-25 tanks, no other fill types).
    MILK_FILLTYPES  = { "MILK", "BUFFALOMILK" },
    -- Fallback mirror cadence (ms) when NetworkSync is absent; the direct event
    -- only carries a snapshot that often.
    FALLBACK_DIRTY_MS = 1000,
    -- Which herd model produced the counts.
    SOURCE_STANDARD = "STANDARD",
    SOURCE_RL       = "REALISTIC_LIVESTOCK",
    REASON = {
        WAITING_FOR_SERVER       = "WAITING_FOR_SERVER",
        UNRESOLVED_FILLTYPE      = "UNRESOLVED_FILLTYPE",
        NO_INTERNAL_STORAGE      = "NO_INTERNAL_STORAGE",
        NON_SINGLE_STORAGE_ROUTE = "NON_SINGLE_STORAGE_ROUTE",
        HERD_UNRESOLVED          = "HERD_UNRESOLVED",
    },
    -- A cluster whose sub type carries milk output but no readable name.
    UNKNOWN_SUBTYPE = "UNKNOWN",
    -- Wire sentinel for "no farm id on this row".
    NONE_FARM       = 0,
    -- Mirror validation: |unknown + sum(known) - litres| must stay within
    -- CONSERVATION_ABS + litres * CONSERVATION_REL after float32 transport.
    CONSERVATION_ABS = 0.01,
    CONSERVATION_REL = 0.0001,
}

-- Time Guard accrual priorities (lower settles first). Money-moving before reads.
DairyConstants.SETTLE_PRIORITY = {
    CONTRACT = 20,
}
