-- Realistic Sheep Production
-- v1.0.0.1
-- Adds sheep milk as a seasonal pallet output and applies seasonal wool handling where no external wool system is active.

RealisticSheepProduction = RealisticSheepProduction or {}

RealisticSheepProduction.MOD_NAME = g_currentModName or "FS25_DM_RealisticSheepProduction"
RealisticSheepProduction.MOD_DIR = g_currentModDirectory or ""

RealisticSheepProduction.settings = {
    debug = false,

    -- Fill a tracked milk pallet before Giants searches for/spawns another one.
    fillKnownMilkPalletBeforeSpawn = true,

    -- Base daily sheep milk rate before seasonal/RLRM modifiers.
    litresPerAdultSheepPerDay = 8,
    minMilkAgeMonths = 8,

    rlrmMilk = {
        enabled = true,
        maxLactationMonths = 10,
        requireParent = true
    },

    -- Giants calendar periods: 1 = March, 2 = April, ... 12 = February.
    seasonalMilk = {
        enabled = true,
        periodFactors = {
            [1]  = 0.60, -- March
            [2]  = 0.90, -- April
            [3]  = 1.00, -- May
            [4]  = 1.00, -- June
            [5]  = 0.85, -- July
            [6]  = 0.60, -- August
            [7]  = 0.30, -- September
            [8]  = 0.10, -- October
            [9]  = 0.00, -- November
            [10] = 0.00, -- December
            [11] = 0.00, -- January
            [12] = 0.20  -- February
        }
    },

    -- Seasonal continuous wool. Shearing/storage mechanics are left to dedicated wool mods.
    seasonalWool = {
        enabled = true,
        periodFactors = {
            [1]  = 0.35, -- March
            [2]  = 0.75, -- April
            [3]  = 1.00, -- May
            [4]  = 1.00, -- June
            [5]  = 0.90, -- July
            [6]  = 0.70, -- August
            [7]  = 0.45, -- September
            [8]  = 0.20, -- October
            [9]  = 0.00, -- November
            [10] = 0.00, -- December
            [11] = 0.00, -- January
            [12] = 0.10  -- February
        }
    },

    pastureWelfare = {
        enabled = true,
        affectsMilk = true,
        affectsWool = true,
        minMilkFactor = 0.25,
        minWoolFactor = 0.45
    },

    milkPalletXml = "pallets/sheepMilkPallet.xml"
}

RealisticSheepProduction.woolFillType = nil
RealisticSheepProduction.milkFillType = nil
RealisticSheepProduction.installed = false
RealisticSheepProduction.originalPalletSpawnerOnFindExistingPallet = nil
RealisticSheepProduction.originalPalletSpawnerOnFindPallet = nil
RealisticSheepProduction.originalHusbandryUpdatePallets = nil
RealisticSheepProduction.originalHusbandryUpdateInputAndOutput = nil

function RealisticSheepProduction:log(message, ...)
    if self.settings.debug then
        if select("#", ...) > 0 then
            Logging.info("%s: " .. message, self.MOD_NAME, ...)
        else
            Logging.info("%s: %s", self.MOD_NAME, message)
        end
    end
end

function RealisticSheepProduction:warning(message, ...)
    if select("#", ...) > 0 then
        Logging.warning("%s: " .. message, self.MOD_NAME, ...)
    else
        Logging.warning("%s: %s", self.MOD_NAME, message)
    end
end

function RealisticSheepProduction:initFillTypes()
    if self.woolFillType == nil and g_fillTypeManager ~= nil then
        self.woolFillType = g_fillTypeManager:getFillTypeIndexByName("WOOL")
    end

    if self.milkFillType == nil and g_fillTypeManager ~= nil then
        self.milkFillType = g_fillTypeManager:getFillTypeIndexByName("MILK")
    end

    return self.woolFillType ~= nil and self.milkFillType ~= nil
end

function RealisticSheepProduction:install()
    if self.installed then
        return
    end

    if PlaceableHusbandryPallets == nil then
        self:warning("PlaceableHusbandryPallets is not available; mod not installed")
        return
    end

    PlaceableHusbandryPallets.onLoad = Utils.appendedFunction(PlaceableHusbandryPallets.onLoad, function(placeable, savegame)
        RealisticSheepProduction:onHusbandryPalletsLoad(placeable, savegame)
    end)

    -- RLRM may load after us. Wait for all scripts, then wrap its final
    -- callbacks before the first pallet type captures updateInputAndOutput.
    local bound = false
    PlaceableHusbandryPallets.registerOverwrittenFunctions = Utils.prependedFunction(PlaceableHusbandryPallets.registerOverwrittenFunctions, function()
        if bound then return end
        bound = true
        PlaceableHusbandryPallets.onHusbandryAnimalsUpdate = Utils.appendedFunction(PlaceableHusbandryPallets.onHusbandryAnimalsUpdate, function(placeable, clusters)
            self:onHusbandryAnimalsUpdate(placeable, clusters)
        end)
        self:installUpdateInputAndOutputPatch()
    end)

    self:installPalletSpawnerLookupPatch()
    self:installUpdatePalletsPatch()

    self.installed = true
    self:log("hooks installed")
end

function RealisticSheepProduction:installPalletSpawnerLookupPatch()
    if PalletSpawner == nil then
        return
    end

    if self.originalPalletSpawnerOnFindExistingPallet == nil and PalletSpawner.onFindExistingPallet ~= nil then
        self.originalPalletSpawnerOnFindExistingPallet = PalletSpawner.onFindExistingPallet
        PalletSpawner.onFindExistingPallet = function(palletSpawner, node)
            local result = RealisticSheepProduction.originalPalletSpawnerOnFindExistingPallet(palletSpawner, node)

            if palletSpawner.foundExistingPallet ~= nil then
                return false
            end

            return RealisticSheepProduction:onFindExistingPalletFallback(palletSpawner, node, palletSpawner.getOrSpawnPalletFilltype)
        end
    end

    if self.originalPalletSpawnerOnFindPallet == nil and PalletSpawner.onFindPallet ~= nil then
        self.originalPalletSpawnerOnFindPallet = PalletSpawner.onFindPallet
        PalletSpawner.onFindPallet = function(palletSpawner, node)
            RealisticSheepProduction.originalPalletSpawnerOnFindPallet(palletSpawner, node)
            RealisticSheepProduction:onFindPalletFallback(palletSpawner, node, palletSpawner.getAllPalletsFilltype)
        end
    end
end

function RealisticSheepProduction:installUpdatePalletsPatch()
    if PlaceableHusbandryPallets == nil or PlaceableHusbandryPallets.updatePallets == nil then
        return
    end

    if self.originalHusbandryUpdatePallets ~= nil then
        return
    end

    self.originalHusbandryUpdatePallets = PlaceableHusbandryPallets.updatePallets
    PlaceableHusbandryPallets.updatePallets = function(placeable, ...)
        RealisticSheepProduction:tryFillKnownMilkPallet(placeable)
        return RealisticSheepProduction.originalHusbandryUpdatePallets(placeable, ...)
    end
end

function RealisticSheepProduction:installUpdateInputAndOutputPatch()
    if not self:isRLRMActive() then
        return
    end

    if PlaceableHusbandryPallets == nil or PlaceableHusbandryPallets.updateInputAndOutput == nil then
        return
    end

    if self.originalHusbandryUpdateInputAndOutput ~= nil then
        return
    end

    self.originalHusbandryUpdateInputAndOutput = PlaceableHusbandryPallets.updateInputAndOutput
    PlaceableHusbandryPallets.updateInputAndOutput = function(placeable, superFunc, animals, ...)
        local result = RealisticSheepProduction.originalHusbandryUpdateInputAndOutput(placeable, superFunc, animals, ...)

        if RealisticSheepProduction:isRLRMActive() and placeable ~= nil and placeable.spec_husbandryPallets ~= nil then
            if RealisticSheepProduction:registerMilkOutput(placeable, "rlrmUpdateInputAndOutput") then
                RealisticSheepProduction:applySeasonalWoolOutput(placeable)
                RealisticSheepProduction:applySeasonalMilkOutput(placeable, animals)
            end
        end

        return result
    end
end

function RealisticSheepProduction:onFindExistingPalletFallback(palletSpawner, node, fillTypeIndex)
    local pallet = self:getNodeOrParentObject(node)

    if self:isUsablePartialPallet(pallet, fillTypeIndex) then
        palletSpawner.foundExistingPallet = pallet
        return false
    end

    return nil
end

function RealisticSheepProduction:onFindPalletFallback(palletSpawner, node, fillTypeIndex)
    local pallet = self:getNodeOrParentObject(node)

    if pallet ~= nil and pallet.isPallet and pallet.spec_pallet ~= nil and pallet.getFillUnitFillType ~= nil then
        local fillUnitIndex = pallet.spec_pallet.fillUnitIndex or 1
        if pallet:getFillUnitFillType(fillUnitIndex) == fillTypeIndex then
            palletSpawner.getAllPalletsFoundPallets[pallet] = true
        end
    end
end

function RealisticSheepProduction:getNodeOrParentObject(node)
    if g_currentMission == nil or g_currentMission.nodeToObject == nil or node == nil then
        return nil
    end

    local object = g_currentMission.nodeToObject[node]
    local currentNode = node
    local guard = 0

    while object == nil and currentNode ~= nil and currentNode ~= 0 and guard < 12 do
        currentNode = getParent(currentNode)
        if currentNode ~= nil then
            object = g_currentMission.nodeToObject[currentNode]
        end
        guard = guard + 1
    end

    return object
end

function RealisticSheepProduction:isUsablePartialPallet(pallet, fillTypeIndex)
    if pallet == nil or fillTypeIndex == nil then
        return false
    end

    if not pallet.isPallet or pallet.spec_pallet == nil then
        return false
    end

    if pallet.getFillUnitSupportsFillType == nil or pallet.getFillUnitFreeCapacity == nil then
        return false
    end

    local fillUnitIndex = pallet.spec_pallet.fillUnitIndex or 1
    return pallet:getFillUnitSupportsFillType(fillUnitIndex, fillTypeIndex) and pallet:getFillUnitFreeCapacity(fillUnitIndex, fillTypeIndex) > 0.1
end

function RealisticSheepProduction:tryFillKnownMilkPallet(placeable)
    if not self.settings.fillKnownMilkPalletBeforeSpawn then
        return
    end

    if placeable == nil or not placeable.isServer or placeable.spec_husbandryPallets == nil then
        return
    end

    if self.milkFillType == nil then
        return
    end

    local spec = placeable.spec_husbandryPallets
    if not spec.realisticSheepProductionMilkRegistered then
        return
    end

    local fillTypeIndex = self.milkFillType
    local pendingLiters = spec.pendingLiters[fillTypeIndex] or 0
    if pendingLiters <= 5 then
        return
    end

    local pallet = spec.currentPallets[fillTypeIndex]
    if not self:isUsablePartialPallet(pallet, fillTypeIndex) then
        spec.currentPallets[fillTypeIndex] = nil
        return
    end

    local spawner = spec.fillTypeIndexToPalletSpawner[fillTypeIndex]
    if not self:isPalletStillInSpawnerArea(pallet, spawner, fillTypeIndex) then
        spec.currentPallets[fillTypeIndex] = nil
        return
    end

    local fillUnitIndex = pallet.spec_pallet.fillUnitIndex or 1
    local addedLiters = pallet:addFillUnitFillLevel(placeable:getOwnerFarmId(), fillUnitIndex, pendingLiters, fillTypeIndex, ToolType.UNDEFINED)

    if addedLiters ~= nil and addedLiters > 0 then
        spec.pendingLiters[fillTypeIndex] = math.max(pendingLiters - addedLiters, 0)
        spec.pallets[pallet] = true

        if placeable.updatePalletInfo ~= nil then
            placeable:updatePalletInfo()
        end

        self:log("filled existing sheep milk pallet for '%s' with %.1f L; %.1f L pending", self:getPlaceableName(placeable), addedLiters, spec.pendingLiters[fillTypeIndex])
    end
end

function RealisticSheepProduction:isPalletStillInSpawnerArea(pallet, palletSpawner, fillTypeIndex)
    if pallet == nil or palletSpawner == nil then
        return false
    end

    local node = pallet.rootNode
    if node == nil and pallet.components ~= nil and pallet.components[1] ~= nil then
        node = pallet.components[1].node
    end

    if not self:isValidSceneNode(node) then
        return false
    end

    local x, _, z = getWorldTranslation(node)
    if x == nil or z == nil then
        return false
    end

    local spawnPlaces = palletSpawner.fillTypeToSpawnPlaces ~= nil and palletSpawner.fillTypeToSpawnPlaces[fillTypeIndex] or nil
    spawnPlaces = spawnPlaces or palletSpawner.spawnPlaces

    if spawnPlaces == nil then
        return false
    end

    for _, place in ipairs(spawnPlaces) do
        if place.startX ~= nil and place.startZ ~= nil and place.width ~= nil and place.dirX ~= nil and place.dirZ ~= nil then
            local centreX = place.startX + place.width / 2 * place.dirX
            local centreZ = place.startZ + place.width / 2 * place.dirZ
            local dx = x - centreX
            local dz = z - centreZ
            local allowedDistance = math.max(place.width + 1.5, 2.5)

            if dx * dx + dz * dz <= allowedDistance * allowedDistance then
                return true
            end
        end
    end

    return false
end

function RealisticSheepProduction:isValidSceneNode(node)
    if node == nil or node == 0 then
        return false
    end

    if entityExists ~= nil and not entityExists(node) then
        return false
    end

    return true
end

function RealisticSheepProduction:onHusbandryPalletsLoad(placeable, savegame)
    self:registerMilkOutput(placeable, "onLoad")
end

function RealisticSheepProduction:onHusbandryAnimalsUpdate(placeable, clusters)
    if not self:registerMilkOutput(placeable, "animalsUpdate") then
        return
    end

    self:applySeasonalWoolOutput(placeable)
    self:applySeasonalMilkOutput(placeable, clusters)
end

function RealisticSheepProduction:applySeasonalMilkOutput(placeable, clusters)
    local spec = placeable.spec_husbandryPallets
    local milkFillType = self.milkFillType

    local milkProduction = self:calculateMilkProduction(placeable, clusters)
    local litresPerHour = milkProduction.litresPerHour or 0
    spec.realisticSheepProductionPastureWelfareMilkFactor = milkProduction.pastureWelfareFactor or 1
    spec.litersPerHour[milkFillType] = litresPerHour

    if litresPerHour > 0 then
        table.addElement(spec.activeFillTypes, milkFillType)
    else
        self:removeElement(spec.activeFillTypes, milkFillType)
    end
end

function RealisticSheepProduction:applySeasonalWoolOutput(placeable)
    if placeable == nil or placeable.spec_husbandryPallets == nil or self.woolFillType == nil then
        return
    end

    if self:isExternalSeasonalWoolActive() then
        return
    end

    local settings = self.settings.seasonalWool
    if settings == nil or not settings.enabled then
        return
    end

    local spec = placeable.spec_husbandryPallets
    local woolFillType = self.woolFillType
    local baseLitresPerHour = spec.litersPerHour[woolFillType] or 0

    if self:isRLRMActive() then
        local rlrmWoolLitresPerHour = self:calculateRLRMWoolLitresPerHour(placeable)
        if rlrmWoolLitresPerHour ~= nil then
            baseLitresPerHour = rlrmWoolLitresPerHour
        end
    end

    local seasonalFactor = self:getSeasonalWoolFactor()
    local pastureWelfareFactor = self:getPastureWelfareOutputFactor(placeable, "WOOL")
    local adjustedLitresPerHour = baseLitresPerHour * seasonalFactor * pastureWelfareFactor

    spec.realisticSheepProductionPastureWelfareWoolFactor = pastureWelfareFactor
    spec.litersPerHour[woolFillType] = adjustedLitresPerHour

    if adjustedLitresPerHour > 0 then
        table.addElement(spec.activeFillTypes, woolFillType)
    else
        self:removeElement(spec.activeFillTypes, woolFillType)
    end
end

function RealisticSheepProduction:registerMilkOutput(placeable, reason)
    if placeable == nil or placeable.spec_husbandryPallets == nil then
        return false
    end

    if not self:initFillTypes() then
        self:warning("WOOL or MILK fill type not found; sheep milk disabled")
        return false
    end

    local spec = placeable.spec_husbandryPallets
    local woolFillType = self.woolFillType
    local milkFillType = self.milkFillType

    if spec.realisticSheepProductionMilkRegistered then
        return true
    end

    if not self:isSheepHusbandry(placeable) then
        return false
    end

    if spec.fillTypeIndexToPalletSpawner == nil then
        return false
    end

    local woolSpawner = spec.fillTypeIndexToPalletSpawner[woolFillType]
    if woolSpawner == nil then
        self:warning("sheep husbandry '%s' has no wool pallet spawner; milk skipped", self:getPlaceableName(placeable))
        spec.realisticSheepProductionMilkSkipped = true
        return false
    end

    local targetSpawner = spec.fillTypeIndexToPalletSpawner[milkFillType]
    if targetSpawner == nil then
        targetSpawner = woolSpawner
        spec.fillTypeIndexToPalletSpawner[milkFillType] = targetSpawner
    end

    self:copyWoolSpawnPlacesToMilk(targetSpawner, woolFillType, milkFillType)
    self:loadLocalMilkPallet(targetSpawner, milkFillType)

    if targetSpawner.fillTypeIdToPallet == nil or targetSpawner.fillTypeIdToPallet[milkFillType] == nil then
        self:warning("no pallet XML available for MILK at '%s'; copy a valid milk pallet XML to that path or check basegame MILK pallet support", self.settings.milkPalletXml)
        spec.fillTypeIndexToPalletSpawner[milkFillType] = nil
        return false
    end

    self:ensurePalletSpecTables(spec, woolFillType, milkFillType)

    spec.realisticSheepProductionMilkRegistered = true

    if placeable.updatePalletInfo ~= nil then
        placeable:updatePalletInfo()
    end

    self:log("registered milk output for '%s' via %s", self:getPlaceableName(placeable), tostring(reason))
    return true
end

function RealisticSheepProduction:ensurePalletSpecTables(spec, woolFillType, milkFillType)
    if not self:tableContains(spec.fillTypes, milkFillType) then
        table.insert(spec.fillTypes, milkFillType)
    end

    spec.litersPerHour[milkFillType] = spec.litersPerHour[milkFillType] or 0
    spec.pendingLiters[milkFillType] = spec.pendingLiters[milkFillType] or 0
    spec.currentPallets[milkFillType] = spec.currentPallets[milkFillType]

    spec.maxNumPallets[milkFillType] = spec.maxNumPallets[milkFillType] or spec.maxNumPallets[woolFillType] or 1

    spec.capacities[milkFillType] = spec.capacities[milkFillType] or 0
    spec.capacitiesPending[milkFillType] = spec.capacitiesPending[milkFillType] or 0
    spec.capacitiesSent[milkFillType] = spec.capacitiesSent[milkFillType] or 0
    spec.maxCapacitiesPending[milkFillType] = spec.maxCapacitiesPending[milkFillType] or 0
    spec.fillLevels[milkFillType] = spec.fillLevels[milkFillType] or 0
    spec.fillLevelsPending[milkFillType] = spec.fillLevelsPending[milkFillType] or 0
    spec.fillLevelsSent[milkFillType] = spec.fillLevelsSent[milkFillType] or 0
end

function RealisticSheepProduction:copyWoolSpawnPlacesToMilk(palletSpawner, woolFillType, milkFillType)
    if palletSpawner == nil or palletSpawner.fillTypeToSpawnPlaces == nil then
        return
    end

    if palletSpawner.fillTypeToSpawnPlaces[milkFillType] == nil and palletSpawner.fillTypeToSpawnPlaces[woolFillType] ~= nil then
        palletSpawner.fillTypeToSpawnPlaces[milkFillType] = palletSpawner.fillTypeToSpawnPlaces[woolFillType]
    end
end

function RealisticSheepProduction:loadLocalMilkPallet(palletSpawner, milkFillType)
    if palletSpawner == nil or palletSpawner.loadPalletFromFilename == nil then
        return nil
    end

    if palletSpawner.realisticSheepProductionLocalMilkPalletLoaded then
        return palletSpawner.fillTypeIdToPallet and palletSpawner.fillTypeIdToPallet[milkFillType]
    end

    palletSpawner.realisticSheepProductionLocalMilkPalletLoaded = true

    local filename = Utils.getFilename(self.settings.milkPalletXml, self.MOD_DIR)
    local pallet = palletSpawner:loadPalletFromFilename(filename, milkFillType)

    if pallet ~= nil then
        self:log("loaded local milk pallet XML: %s", filename)
    else
        self:log("local milk pallet XML not loaded: %s", filename)
    end

    return pallet
end

function RealisticSheepProduction:calculateMilkProduction(placeable, clusters)
    local animalData = self:getAnimalProductionData(placeable, clusters)
    local baseLitresPerHour = animalData.litresPerHour

    if baseLitresPerHour == nil then
        baseLitresPerHour = ((animalData.productiveAnimals or 0) * self.settings.litresPerAdultSheepPerDay) / 24
    end

    local seasonalFactor = self:getSeasonalMilkFactor()
    local pastureWelfareFactor = self:getPastureWelfareOutputFactor(placeable, "MILK")

    return {
        litresPerHour = baseLitresPerHour * seasonalFactor * pastureWelfareFactor,
        baseLitresPerHour = baseLitresPerHour,
        seasonalFactor = seasonalFactor,
        pastureWelfareFactor = pastureWelfareFactor,
        provider = animalData.provider or "basegame"
    }
end

function RealisticSheepProduction:getAnimalProductionData(placeable, clusters)
    local rlrmData = self:getRLRMAnimalProductionData(placeable, clusters)
    if rlrmData ~= nil then
        return rlrmData
    end

    return self:getBasegameAnimalProductionData(placeable, clusters)
end

function RealisticSheepProduction:getBasegameAnimalProductionData(placeable, clusters)
    local productiveAnimals = 0
    local totalSheep = 0
    local minAge = self.settings.minMilkAgeMonths

    if clusters ~= nil then
        for _, cluster in ipairs(clusters) do
            if self:isSheepCluster(cluster) then
                local age = self:getClusterAge(cluster)
                local numAnimals = self:getClusterNumAnimals(cluster)

                totalSheep = totalSheep + numAnimals

                if age >= minAge and numAnimals > 0 then
                    productiveAnimals = productiveAnimals + numAnimals
                end
            end
        end
    end

    return {
        provider = "basegame",
        totalSheep = totalSheep,
        productiveAnimals = productiveAnimals,
        averageHealth = 1,
        averageProductivity = 1
    }
end


-- RLRM resolves all disease stages and carriers together. A nil result
-- includes diseases being disabled, so never retry legacy records in that case.
local function applyDiseaseOutput(animal, channel, litresPerDay)
    if type(animal.getDiseaseMultipliers) == "function" then
        local factors = animal:getDiseaseMultipliers("RealisticSheepProduction")
        return litresPerDay * (factors and factors[channel] or 1)
    end

    for _, disease in pairs(animal.diseases or {}) do
        if type(disease.modifyOutput) == "function" then
            litresPerDay = disease:modifyOutput(channel, litresPerDay)
        end
    end
    return litresPerDay
end

function RealisticSheepProduction:calculateRLRMWoolLitresPerHour(placeable)
    if placeable == nil or placeable.spec_husbandryAnimals == nil then
        return nil
    end

    if self.woolFillType == nil then
        self:initFillTypes()
    end

    local woolFillType = self.woolFillType
    if woolFillType == nil then
        return nil
    end

    local clusterSystem = placeable.spec_husbandryAnimals.clusterSystem
    if clusterSystem == nil or type(clusterSystem.getClusters) ~= "function" then
        return nil
    end

    local animals = clusterSystem:getClusters() or {}
    local litresPerHour = 0
    local foundWoolAnimal = false

    for _, animal in pairs(animals) do
        local subType = animal ~= nil and animal.getSubType ~= nil and animal:getSubType() or nil
        local pallets = subType ~= nil and subType.output ~= nil and subType.output.pallets or nil

        if pallets ~= nil and pallets.fillType == woolFillType then
            foundWoolAnimal = true

            local age = animal.age or 0
            local litresPerDay = 0

            if pallets.curve ~= nil and pallets.curve.get ~= nil then
                litresPerDay = pallets.curve:get(age) or 0
            elseif pallets.get ~= nil then
                litresPerDay = pallets:get(age) or 0
            end

            if animal.genetics ~= nil and animal.genetics.productivity ~= nil then
                litresPerDay = litresPerDay * animal.genetics.productivity
            end

            litresPerDay = applyDiseaseOutput(animal, "pallets", litresPerDay)

            litresPerHour = litresPerHour + math.max(litresPerDay, 0) / 24
        end
    end

    if not foundWoolAnimal then
        return nil
    end

    return litresPerHour
end

function RealisticSheepProduction:getRLRMAnimalProductionData(placeable, clusters)
    local settings = self.settings.rlrmMilk
    if settings == nil or not settings.enabled or not self:isRLRMActive() or clusters == nil then
        return nil
    end

    local productiveAnimals = 0
    local totalSheep = 0
    local totalProductivity = 0
    local totalHealth = 0
    local litresPerHour = 0
    local foundRLRMAnimal = false

    for _, animal in ipairs(clusters) do
        if self:isRLRMSheepAnimal(animal) then
            foundRLRMAnimal = true
            totalSheep = totalSheep + 1
            totalHealth = totalHealth + self:getAnimalHealthFactor(animal)

            local milkLitresPerDay, countedProductive, productivity = self:calculateRLRMAnimalMilkLitresPerDay(animal)
            if countedProductive then
                productiveAnimals = productiveAnimals + 1
                totalProductivity = totalProductivity + productivity
            end

            litresPerHour = litresPerHour + (milkLitresPerDay / 24)
        end
    end

    if not foundRLRMAnimal then
        return nil
    end

    return {
        provider = "rlrm",
        totalSheep = totalSheep,
        productiveAnimals = productiveAnimals,
        averageHealth = totalSheep > 0 and totalHealth / totalSheep or 1,
        averageProductivity = productiveAnimals > 0 and totalProductivity / productiveAnimals or 1,
        litresPerHour = litresPerHour
    }
end

function RealisticSheepProduction:calculateRLRMAnimalMilkLitresPerDay(animal)
    local productivity = 1
    if animal ~= nil and animal.genetics ~= nil and animal.genetics.productivity ~= nil then
        productivity = animal.genetics.productivity
    end

    if animal == nil or (animal.age or 0) < self.settings.minMilkAgeMonths then
        return 0, false, productivity
    end

    local lactationFactor = self:getRLRMLactationFactor(animal)
    if lactationFactor <= 0 then
        return 0, false, productivity
    end

    local litresPerDay = self.settings.litresPerAdultSheepPerDay * lactationFactor * productivity

    litresPerDay = applyDiseaseOutput(animal, "milk", litresPerDay)

    return math.max(litresPerDay, 0), true, productivity
end

function RealisticSheepProduction:getRLRMLactationFactor(animal)
    local settings = self.settings.rlrmMilk or {}
    local monthsSinceLastBirth = animal.monthsSinceLastBirth or settings.maxLactationMonths or 10
    local maxLactationMonths = settings.maxLactationMonths or 10

    if settings.requireParent ~= false and not animal.isParent then
        return 0
    end

    -- RLRM currently sets isLactating for cows and goats, but not for sheep ewes.
    -- For sheep milk we therefore use the same birth-window curve, but do not
    -- require isLactating to be true for ewe subtypes.
    if monthsSinceLastBirth >= maxLactationMonths then
        return 0
    end

    local factor = 0.8
    if monthsSinceLastBirth <= 3 then
        factor = factor + (monthsSinceLastBirth / 6)
    else
        factor = factor + ((11 - monthsSinceLastBirth) / 15)
    end

    return math.max(factor, 0)
end

function RealisticSheepProduction:isRLRMSheepAnimal(animal)
    if animal == nil then
        return false
    end

    if animal.isIndividual ~= true and animal.getSubType == nil then
        return false
    end

    if AnimalType ~= nil and AnimalType.SHEEP ~= nil and animal.animalTypeIndex ~= nil and animal.animalTypeIndex ~= AnimalType.SHEEP then
        return false
    end

    local subType = animal.getSubType ~= nil and animal:getSubType() or nil
    local subTypeName = animal.subType or (subType ~= nil and subType.name) or ""
    local normalisedName = tostring(subTypeName):upper()

    if normalisedName:find("GOAT", 1, true) ~= nil or normalisedName:find("RAM", 1, true) ~= nil then
        return false
    end

    if normalisedName:find("SHEEP", 1, true) == nil then
        return false
    end

    local gender = animal.gender or (subType ~= nil and subType.gender)
    if gender ~= nil and tostring(gender):lower() ~= "female" then
        return false
    end

    return true
end

function RealisticSheepProduction:getAnimalHealthFactor(animal)
    local health = animal ~= nil and animal.health or nil
    if health == nil then
        return 1
    end

    if health > 1 then
        return math.clamp(health / 100, 0, 1)
    end

    return math.clamp(health, 0, 1)
end

function RealisticSheepProduction:getPastureWelfareOutputFactor(placeable, outputName)
    local settings = self.settings.pastureWelfare
    if settings == nil or not settings.enabled then
        return 1
    end

    if outputName == "MILK" and settings.affectsMilk == false then
        return 1
    end

    if outputName == "WOOL" and settings.affectsWool == false then
        return 1
    end

    local manager = self:getSheepPastureWelfareManager()
    if manager == nil then
        return 1
    end

    if manager.getProductionOutputFactor ~= nil then
        local factor = manager:getProductionOutputFactor(placeable, outputName)
        if type(factor) == "number" then
            return math.clamp(factor, 0, 1)
        end
    end

    if manager.getProfileForPlaceable == nil then
        return 1
    end

    local profile = manager:getProfileForPlaceable(placeable)
    if profile == nil then
        return 1
    end

    if profile.refreshDynamicValues ~= nil then
        profile:refreshDynamicValues(manager)
    end

    return self:calculatePastureWelfareFactor(profile, outputName)
end

function RealisticSheepProduction:getSheepPastureWelfareManager()
    if g_currentMission ~= nil and g_currentMission.SheepPastureWelfare ~= nil then
        return g_currentMission.SheepPastureWelfare
    end

    if SheepPastureWelfare ~= nil then
        return SheepPastureWelfare
    end

    return nil
end

function RealisticSheepProduction:calculatePastureWelfareFactor(profile, outputName)
    local settings = self.settings.pastureWelfare or {}

    local condition = math.clamp(profile.currentCondition or 0.75, 0, 1)
    local welfare = math.clamp(profile.welfareScore or condition, 0, 1)
    local wetness = math.clamp(profile.effectiveWetness or profile.wetness or 0, 0, 1)
    local poaching = math.clamp(profile.poachingRisk or 0, 0, 1)
    local stocking = math.clamp(profile.stockingPressure or 0, 0, 3)
    local meadowFactor = math.clamp(profile.meadowCapacityFactor or 1, 0, 1)

    local isMilk = outputName == "MILK"
    local minimum = isMilk and (settings.minMilkFactor or 0.25) or (settings.minWoolFactor or 0.45)

    local conditionFactor = self:scaleBelowThreshold(condition, 0.70, minimum)
    local welfareFactor = self:scaleBelowThreshold(welfare, 0.70, minimum)
    local baseFactor = math.min(conditionFactor, welfareFactor)

    local wetnessPenalty = math.max(0, wetness - 0.55) * (isMilk and 0.35 or 0.20)
    local poachingPenalty = (poaching ^ 1.15) * (isMilk and 0.22 or 0.16)
    local stockingPenalty = math.max(0, stocking - 1.10) * 0.08
    local meadowPenalty = math.max(0, 0.70 - meadowFactor) * 0.20

    local pressureFactor = 1 - wetnessPenalty - poachingPenalty - stockingPenalty - meadowPenalty
    local factor = baseFactor * math.clamp(pressureFactor, 0, 1)

    return math.clamp(factor, minimum, 1)
end

function RealisticSheepProduction:scaleBelowThreshold(value, goodThreshold, minFactor)
    value = math.clamp(value or goodThreshold, 0, 1)

    if value >= goodThreshold then
        return 1
    end

    return minFactor + (value / goodThreshold) * (1 - minFactor)
end

function RealisticSheepProduction:getSeasonalMilkFactor()
    local settings = self.settings.seasonalMilk
    if settings == nil or not settings.enabled then
        return 1
    end

    local period = self:getCurrentPeriod()
    if settings.periodFactors ~= nil and settings.periodFactors[period] ~= nil then
        return settings.periodFactors[period]
    end

    return 1
end

function RealisticSheepProduction:getSeasonalWoolFactor()
    local settings = self.settings.seasonalWool
    if settings == nil or not settings.enabled then
        return 1
    end

    local period = self:getCurrentPeriod()
    if settings.periodFactors ~= nil and settings.periodFactors[period] ~= nil then
        return settings.periodFactors[period]
    end

    return 1
end

function RealisticSheepProduction:isRLRMActive()
    if RealisticLivestock ~= nil or RealisticLivestock_AnimalSystem ~= nil then
        return true
    end

    if g_modIsLoaded ~= nil then
        for modName, isLoaded in pairs(g_modIsLoaded) do
            if isLoaded and type(modName) == "string" then
                local normalisedName = modName:lower()
                if normalisedName == "fs25_realisticlivestockrm"
                    or normalisedName:find("realisticlivestock", 1, true) ~= nil
                    or normalisedName:find("rlrm", 1, true) ~= nil then
                    return true
                end
            end
        end
    end

    return false
end

function RealisticSheepProduction:isExternalSeasonalWoolActive()
    if g_seasonalWoolProduction ~= nil or SeasonalWoolProduction ~= nil then
        return true
    end

    if g_modIsLoaded ~= nil then
        for modName, isLoaded in pairs(g_modIsLoaded) do
            if isLoaded and type(modName) == "string" then
                local normalisedName = modName:lower()
                if normalisedName == "fs25_seasonalwoolproduction"
                    or normalisedName:find("seasonalwoolproduction", 1, true) ~= nil
                    or normalisedName:find("seasonal_wool", 1, true) ~= nil then
                    return true
                end
            end
        end
    end

    return false
end

function RealisticSheepProduction:getCurrentPeriod()
    local env = g_currentMission ~= nil and g_currentMission.environment or nil
    if env ~= nil then
        if env.currentPeriod ~= nil then
            return ((env.currentPeriod - 1) % 12) + 1
        end

        local day = env.currentDay or 1
        local daysPerPeriod = env.daysPerPeriod or 1
        local period = math.ceil(day / daysPerPeriod)
        return ((period - 1) % 12) + 1
    end

    return 1
end

function RealisticSheepProduction:isSheepHusbandry(placeable)
    if placeable == nil then
        return false
    end

    if placeable.getAnimalTypeIndex ~= nil and g_currentMission ~= nil and g_currentMission.animalSystem ~= nil then
        local animalTypeIndex = placeable:getAnimalTypeIndex()
        local animalType = g_currentMission.animalSystem:getTypeByIndex(animalTypeIndex)

        if animalType ~= nil then
            if self:nameLooksLikeSheep(animalType.name) or self:nameLooksLikeSheep(animalType.type) then
                return true
            end

            if animalType.subTypes ~= nil then
                for _, subTypeIndex in ipairs(animalType.subTypes) do
                    local subType = g_currentMission.animalSystem:getSubTypeByIndex(subTypeIndex)
                    if subType ~= nil and self:nameLooksLikeSheep(subType.name) then
                        return true
                    end
                end
            end
        end
    end

    return false
end

function RealisticSheepProduction:isSheepCluster(cluster)
    if cluster == nil or cluster.subTypeIndex == nil or g_currentMission == nil or g_currentMission.animalSystem == nil then
        return false
    end

    local subType = g_currentMission.animalSystem:getSubTypeByIndex(cluster.subTypeIndex)
    return subType ~= nil and self:nameLooksLikeSheep(subType.name)
end

function RealisticSheepProduction:nameLooksLikeSheep(name)
    return name ~= nil and tostring(name):upper():find("SHEEP") ~= nil
end

function RealisticSheepProduction:getClusterAge(cluster)
    if cluster.getAge ~= nil then
        return cluster:getAge() or 0
    end

    return cluster.age or 0
end

function RealisticSheepProduction:getClusterNumAnimals(cluster)
    if cluster.getNumAnimals ~= nil then
        return cluster:getNumAnimals() or 0
    end

    return cluster.numAnimals or 0
end

function RealisticSheepProduction:tableContains(tbl, value)
    if tbl == nil then
        return false
    end

    for _, existing in ipairs(tbl) do
        if existing == value then
            return true
        end
    end

    return false
end

function RealisticSheepProduction:removeElement(tbl, value)
    if tbl == nil then
        return
    end

    for i = #tbl, 1, -1 do
        if tbl[i] == value then
            table.remove(tbl, i)
        end
    end
end

function RealisticSheepProduction:getPlaceableName(placeable)
    if placeable ~= nil and placeable.getName ~= nil then
        local name = placeable:getName()
        if name ~= nil and name ~= "" then
            return name
        end
    end

    return "unknown sheep husbandry"
end

RealisticSheepProduction:install()
