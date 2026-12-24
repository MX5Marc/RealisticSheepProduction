-- Run from the RSP worktree under Lua 5.1 with two arguments, the local
-- scripts_decompiled directory and the unpacked RLRM scripts directory.
-- The GIANTS and RLRM sources stay outside the mod and are read only.
local dataS, rl = ...
assert(dataS and rl)
dofile(dataS .. "/utils/Utils.lua")
dofile(dataS .. "/specialization/SpecializationUtil.lua")
local function noop() end
RmLogging = {getLogger = function() return setmetatable({}, {__index = function() return noop end}) end}
Log = RmLogging.getLogger("RLRM")
string.isNilOrWhitespace = function(v) return v == nil or v == "" end
math.clamp = function(x, lo, hi) return math.max(lo, math.min(x, hi)) end
table.addElement = function(t, value)
    for _, current in ipairs(t) do if current == value then return end end
    table.insert(t, value)
end
g_fillTypeManager = {getFillTypeNameByIndex = function() return "WOOL" end}
FillType = {WOOL = 1, MILK = 2}
AnimalType = {SHEEP = 5}
local wool = {fillType = 1, curve = {get = function(_, age) assert(age == 24) return 12 end}}
local subtype = {name = "SHEEP_BLACK_WELSH", output = {pallets = wool}}
g_currentMission = {
    animalSystem = {getSubTypeByName = function() return subtype end,
        getSubTypeByIndex = function() return subtype end},
    environment = {currentPeriod = 3}
}
dofile(rl .. "/disease/RLDiseaseRecord.lua")
dofile(rl .. "/disease/RLDiseaseEffects.lua")
dofile(rl .. "/disease/RLDiseaseGenetics.lua")
-- Other Animal methods use the GIANTS-only continue keyword. Load only
-- the original methods exercised here, with the same logger in local scope.
local file = assert(io.open(rl .. "/animal/RealisticLivestock_Animal.lua", "r"))
local source = file:read("*a"):gsub("\r\n", "\n")
file:close()
Animal = {}
for _, name in ipairs({"getSubType", "getOutput", "updateOutput", "getDiseaseMultipliers"}) do
    local code = assert(source:match("function Animal:" .. name .. "%(.-\nend\n"), name)
    assert(loadstring("local Log = RmLogging.getLogger('RLRM')\n" .. code))()
end
local ewe = setmetatable({
    isIndividual = true, age = 24, health = 100, gender = "female", isParent = true,
    monthsSinceLastBirth = 3, isLactating = false, animalTypeIndex = AnimalType.SHEEP,
    subType = subtype.name, subTypeIndex = 1, numAnimals = 1, output = {},
    genetics = {productivity = 1.25}
}, {__index = Animal})
local function near(actual, expected)
    assert(math.abs(actual - expected) < 1e-8, tostring(actual) .. " vs " .. tostring(expected))
end
for _, order in ipairs({"RSP first", "RLRM first", "base game"}) do
    RealisticSheepProduction = nil
    PlaceableHusbandryPallets = {onHusbandryAnimalsUpdate = noop, onLoad = noop}
    g_modIsLoaded = {}
    local function loadRLRM()
        g_modIsLoaded.FS25_RealisticLivestockRM = true
        dofile(rl .. "/animals/husbandry/placeables/RealisticLivestock_PlaceableHusbandryPallets.lua")
    end
    if order == "RLRM first" then loadRLRM() end
    dofile("src/RealisticSheepProduction.lua")
    if order == "RSP first" then loadRLRM() end
    local rsp = RealisticSheepProduction
    rsp.woolFillType, rsp.milkFillType = 1, 2
    local function register()
        local t = {functions = {updateInputAndOutput = noop}}
        PlaceableHusbandryPallets.registerOverwrittenFunctions(t)
        return t.functions.updateInputAndOutput
    end
    local hourly = register()
    local later = register()
    local spec = {litersPerHour = {0, 0}, activeFillTypes = {}, realisticSheepProductionMilkRegistered = true}
    local pen = {spec_husbandryPallets = spec,
        spec_husbandryAnimals = {clusterSystem = {getClusters = function() return {ewe} end}}}
    if order == "base game" then
        assert(hourly == noop)
        PlaceableHusbandryPallets.onHusbandryAnimalsUpdate(pen, {{subTypeIndex = 1, age = 8, numAnimals = 10}})
        near(spec.litersPerHour[2], 80 / 24)
    else
        g_diseaseManager = {diseasesEnabled = true, diseases = {
            test = {effects = {output = {milk = 0.4, pallets = 0.6}}},
            gene = {carrier = {output = {milk = 0.5, pallets = 0.25}}}
        }}
        local illness = {title = "test", state = "INFECTIOUS"}
        local carrier = {title = "gene", state = "EXPOSED", isCarrier = true, archetype = "genetic"}
        local function check(milk, woolFactor, handler)
            ewe:updateOutput(18)
            local expectedWool = 12 * 1.25 * woolFactor / 24
            near(ewe:getOutput("pallets"), expectedWool)
            local expectedMilk = 8 * 1.3 * 1.25 * milk / 24
            for _, callback in ipairs({PlaceableHusbandryPallets.onHusbandryAnimalsUpdate, handler or hourly}) do
                callback(pen, {ewe})
                near(spec.litersPerHour[1], expectedWool)
                near(spec.litersPerHour[2], expectedMilk)
            end
        end
        ewe.diseases = {}
        check(1, 1)
        ewe.diseases = {illness}
        check(0.4, 0.6)
        ewe.diseases = {illness, carrier}
        check(0.2, 0.15, later)
        illness.modifyOutput = function() error("double application") end
        check(0.2, 0.15)
        g_diseaseManager.diseasesEnabled = false
        check(1, 1)
        g_diseaseManager.diseasesEnabled = true
        ewe.diseases = {illness}
        illness.modifyOutput = nil
        g_diseaseManager.diseases.test.effects.output = {milk = 0, pallets = 1.2}
        check(0, 1.2)
        g_diseaseManager.diseases.test.effects.output = {milk = 0.4, pallets = 0.6}
        illness.state = "EXPOSED"
        check(0.7, 0.8)
        illness.state = "RECOVERED"
        check(1, 1)
        ewe.monthsSinceLastBirth = 10
        check(0, 1)
        ewe.monthsSinceLastBirth, ewe.isParent = 3, false
        check(0, 1)
        ewe.isParent = true
        g_modIsLoaded.FS25_SeasonalWoolProduction = true
        spec.litersPerHour[1] = 123
        rsp:applySeasonalWoolOutput(pen)
        near(spec.litersPerHour[1], 123)
        local legacy = {age = 12, isParent = true, monthsSinceLastBirth = 0, diseases = {
            {modifyOutput = function(_, channel, rate) assert(channel == "milk") return rate * 0.5 end}
        }}
        near(rsp:calculateRLRMAnimalMilkLitresPerDay(legacy), 3.2)
    end
    print("Passed " .. order)
end
