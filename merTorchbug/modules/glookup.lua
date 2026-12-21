local tbug = TBUG or SYSTEMS:GetSystem("merTorchbug")
local isConsoleUI = tbug.IsConsoleUI

local types = tbug.types
local stringType = types.string
local numberType = types.number
local functionType = types.func
local tableType = types.table
local userDataType = types.userdata
local structType = types.struct
local isObjectType = {
    [tableType]    = true,
    [userDataType] = true,
    [functionType] = true,
}

local libAS = LibAsync

local autovivify = tbug.autovivify

local tos = tostring
local strbyte = string.byte
local strfind = string.find
local strmatch = string.match
local strsub = string.sub
local strup = string.upper
local strlower = string.lower

local strsplit = tbug.strSplit
local zo_strsplit = zo_strsplit
local tconcat = table.concat
local zo_insecureNext = zo_insecureNext

local EsoStrings = EsoStrings

local DEBUG = 1
local authorDisplayNames = {["Baertram"]=true, ["Baerkloppt"]=true}
local currentAcc = UndecorateDisplayName(GetDisplayName())
tbug.logLookupTiming = authorDisplayNames[currentAcc] or false -- Set to false to disable timing chat messages for _G / ENUM lookups
local SI_LAST = SI_NONSTR_PUBLICALLINGAMESGAMEPADSTRINGS_LAST_ENTRY --10944, old one was: SI_NONSTR_INGAMESHAREDSTRINGS_LAST_ENTRY  10468

local g_objects = tbug.LookupTabs["_G"] -- = {}

local g_nonEnumPrefixes = tbug.nonEnumPrefixes
local mtEnum = { __index = function (_, v) return v end }
local g_enums = setmetatable({}, autovivify(mtEnum))
tbug.enums = g_enums
local enumsContextMenuCache = {}
tbug.enumsContextMenuCache = enumsContextMenuCache

local g_objectsNeedRefresh = true
local g_objectsRefreshRunning = false
local g_enumsNeedRefresh = true
local g_enumsRefreshRunning = false
local g_staticEnumsInitialized = false
local g_staticEnumKeys = {}
local g_pendingEnumContextMenu = nil
local g_pendingEnumPanels = setmetatable({}, { __mode = "k" })

local g_tmpGroups = setmetatable({}, autovivify(nil))
tbug.enumTmpGroups = g_tmpGroups
local g_tmpKeys = {}
--tbug._g_tmpKeys = g_tmpKeys
local g_tmpStringIds = {}
--tbug._tmpStringIds = g_tmpStringIds

local getTBUGGlobalInspectorPanelIdByName = tbug.getTBUGGlobalInspectorPanelIdByName
local hideLoadingSpinner = tbug.hideLoadingSpinner

local libraryPrefixComparisonVar = tbug.libraryPrefixComparisonVar
--local isSpecialInspectorKey = tbug.isSpecialInspectorKey
local keyToSpecialEnum = tbug.keyToSpecialEnum
local keyToSpecialEnumNoSubtablesInEnum = tbug.keyToSpecialEnumNoSubtablesInEnum
local keyToSpecialEnumExclude = tbug.keyToSpecialEnumExclude
local keyToSpecialEnumTmpGroupKey = tbug.keyToSpecialEnumTmpGroupKey
local keyToEnums = tbug.keyToEnums
local checkIfItemLinkFunc = tbug.checkIfItemLinkFunc
local sortItemLinkFunctions = tbug.sortItemLinkFunctions

local specialEnumNoSubtables_subTables = {}


local function isIterationOrMinMaxConstant(stringToSearch)
    local stringsToFind = {
        ["_MIN_VALUE"] = -11,
        ["_MAX_VALUE"] = -11,
        ["_ITERATION_BEGIN"] = -17,
        ["_ITERATION_END"] = -15,
    }
    for searchStr, offsetFromEnd in pairs(stringsToFind) do
        if strfind(stringToSearch, searchStr, offsetFromEnd, true) ~= nil then
            return true
        end
    end
    return false
end

local function longestCommonPrefix(tab, pat)
    local key, val = zo_insecureNext(tab)
    local lcp = val and strmatch(val, pat)

    if not lcp then
        return nil
    end

    if DEBUG >= 2 then
        df("... lcp start %q => %q", val, lcp)
    end

    for key, val in zo_insecureNext, tab, key do
        while strfind(val, lcp, 1, true) ~= 1 do
            lcp = strmatch(lcp, pat)
            if not lcp then
                return nil
            end
            if DEBUG >= 2 then
                df("... lcp cut %q", lcp)
            end
        end
    end
    return lcp
end

local function getPrefix(str, sepparator, prefixDepth)
    sepparator = sepparator or "_"
    prefixDepth = prefixDepth or 1 --find the 1st sepparator, or which "depth"?
    --local retVar

    --if prefixDepth == 1 then
    --    retVar = strmatch(str, "^([A-Z][A-Z0-9]*%"..sepparator..")[%"..sepparator.."A-Z0-9]*$") --2023--12-04 Does not find PCHAT_lowerCasHere
    --    if retVar == nil then
    --        retVar = strmatch(str, "^([A-Z][A-Z0-9]*%"..sepparator..")[%"..sepparator.."%w]*$")
    --    end
    --else
    --Split the string at the sepparator into a table
    --    local splitAtSepparatorTab = strsplit(str, sepparator)
    --    if not ZO_IsTableEmpty(splitAtSepparatorTab) then
    --        retVar = ""
    --        for i=1, prefixDepth, 1 do
    --            retVar = retVar .. splitAtSepparatorTab[i] .. sepparator
    --        end
    --    end
    --end
    local parts = { zo_strsplit(sepparator, str) }
    local retVar = tconcat(parts, sepparator, 1, prefixDepth) .. sepparator
    return retVar
end
tbug.getPrefix = getPrefix

local function makeEnum(group, prefix, minKeys, calledFromTmpGroupsLoop)
    ZO_ClearTable(g_tmpKeys)

    local numKeys = 0
    for k2, v2 in zo_insecureNext, group do
        if strfind(k2, prefix, 1, true) == 1 then
            if g_tmpKeys[v2] == nil then
                g_tmpKeys[v2] = k2
                numKeys = numKeys + 1
            else
                -- duplicate value
                return nil
            end
        end
    end

    if minKeys then
        if numKeys < minKeys then
            return nil
        end
        prefix = longestCommonPrefix(g_tmpKeys, "^(.*[^_]_).")
        if not prefix then
            return nil
        end
    end

    local prefixWithoutLastUnderscore = strsub(prefix, 1, -2)
    local enum = g_enums[prefixWithoutLastUnderscore]
    for v2, k2 in zo_insecureNext, g_tmpKeys do
        enum[v2] = k2
        g_tmpKeys[v2] = nil
        --IMPORTANT: remove g_tmpGroups constant entry (set = nil) here -> to prevent endless loop in calling while . do
        group[k2] = nil
    end

    --Is the while not makeEnum(group, p, 2, true) do run on tmpGroups actually active?
    if calledFromTmpGroupsLoop then
        --Is the current prefix a specical one which could be split into multiple subTables at g_enums?
        --And should these split subTables be combined again to one in the end, afer the while ... do loop was finished?
        -->e.g. SPECIALIZED_ITEMTYPE_*, ITEMTYPE_*
        for prefixRecordAllSubtables, isActivated in pairs(keyToSpecialEnumNoSubtablesInEnum) do
            if isActivated and strfind(prefix, prefixRecordAllSubtables, 1) == 1 then
                --d(">anti-split into subtables found: " ..tos(prefix))
                local ref = specialEnumNoSubtables_subTables[prefixRecordAllSubtables]
                if ref == nil then
                    specialEnumNoSubtables_subTables[prefixRecordAllSubtables] = {}
                    ref = specialEnumNoSubtables_subTables[prefixRecordAllSubtables]
                end
                specialEnumNoSubtables_subTables[prefixRecordAllSubtables][#ref+1] = prefixWithoutLastUnderscore
                --table.insert(specialEnumNoSubtables_subTables[prefixRecordAllSubtables], prefixWithoutLastUnderscore)
            end
        end
    end

    return enum
end

local function makeEnumWithMinMaxAndIterationExclusion(group, prefix, key)
    local doDebug = false --true --todo change to false before release!
    --[[
    local firstEntryKey = next(group)
    if strfind(firstEntryKey, "ITEM_", 1, true) then
        doDebug = true
    end
    ]]

    if doDebug then
        d("==========================================")
        d("[TBUG]makeEnumWithMinMaxAndIterationExclusion - prefix: " ..tos(prefix) .. ", group: " ..tos(group) .. ", key: " ..tos(key))
    end
    ZO_ClearTable(g_tmpKeys)

    local keyToSpecialEnumExcludeEntries = keyToSpecialEnumExclude[key]

    local goOn = true
    for k2, v2 in zo_insecureNext, group do
        local strFoundPos = strfind(k2, prefix, 1, true)
        if strFoundPos ~= nil then
            --Exclude _MIN_VALUE and _MAX_VALUE
            if isIterationOrMinMaxConstant(k2) == false then
                if doDebug then
                    d(">k: " ..tos(k2) .. ", v: " ..tos(v2) .. ", pos: " ..tos(strFoundPos))
                end
                if keyToSpecialEnumExcludeEntries ~= nil then
                    for _, vExclude in ipairs(keyToSpecialEnumExcludeEntries) do
                        if strfind(k2, vExclude, 1, true) == 1 then
                            if doDebug then
                                d("<<excluded: " ..tos(k2))
                            end
                            goOn = false
                            break
                        end
                    end
                end
                if goOn then
                    if g_tmpKeys[v2] == nil then
                        if doDebug then
                            d(">added g_tmpKeys - value: " ..tos(v2) .. ", key: " ..tos(k2))
                        end
                        g_tmpKeys[v2] = k2
                    else
                        if doDebug then
                            d("<<<<<<<<<duplicate value: " ..tos(v2))
                        end
                        -- duplicate value
                        return nil
                    end
                end
                --else
                --d("<<<<<--------------------------")
                --d("<<iterationOrMinMax")
            end
        end
    end

    if goOn then
        if doDebug then
            d("~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~")
        end

        local prefixWithoutLastUnderscore = strsub(prefix, 1, -2)
        local enum = g_enums[prefixWithoutLastUnderscore]
        if doDebug then
            d(">prefixWOLastUnderscore: " ..tos(prefixWithoutLastUnderscore).. ", enum: " ..tos(enum))
        end
        for v2, k2 in zo_insecureNext, g_tmpKeys do
            if doDebug then
                d(">added value to enum: " .. tos(v2) .. ", key: " ..tos(k2) .." !Deleted key from tmpGroup!")
            end
            enum[v2] = k2
            group[k2] = nil
            g_tmpKeys[v2] = nil
        end
        return enum
    end
end

local function mapEnum(k, v)
    local prefix = getPrefix(k, "_")
    local skip = g_nonEnumPrefixes[prefix]

    if skip ~= nil then
        if skip == true then
            --prefix = strmatch(k, "^([A-Z][A-Z0-9]*_[A-Z0-9]+_)")
            prefix = getPrefix(k, "_", 2)
        elseif type(skip) == stringType and strfind(k, skip) then
            return
        end
    end

    if prefix ~= nil then
        --[[
                if strfind(prefix, "ITEM_", 1, true) == 1 then
        d(">Adding tmpGroup: " ..tos(prefix .. ", k: " .. tos(k) .. " = " .. tos(v)))
                end
        ]]
        g_tmpGroups[prefix][k] = v
        --For ESOStrings comparison, start with number after last vanilla game's SI_ string constant
        -->Addon added ones
        if v > SI_LAST and EsoStrings[v] ~= nil then
            if g_tmpStringIds[v] ~= nil then
                g_tmpStringIds[v] = false
            else
                g_tmpStringIds[v] = k
            end
        end
    end
end


local function mapObject(k, v)
    if g_objects[v] == nil then
        g_objects[v] = k
    else
        g_objects[v] = false
    end
end


local typeMappings = {
    [numberType] = mapEnum;
    [tableType] = mapObject;
    [userDataType] = mapObject;
    [functionType] = mapObject;
}


local function doRefreshLib(lname, ltab)
    for k, v in zo_insecureNext, ltab do
        if type(k) == stringType then
            local mapFunc = typeMappings[type(v)]
            if mapFunc then
                mapFunc(lname .. "." .. k, v)
            end
        end
    end
end

local refreshStartTime

local function registerStaticEnum(enumKey, entries)
    if not enumKey or enumKey == "" then return end
    g_staticEnumKeys[enumKey] = true
    local target = g_enums[enumKey]
    for k, v in zo_insecureNext, entries do
        target[k] = v
    end
end

local function ensureStaticEnums()
    if g_staticEnumsInitialized then return end
    g_staticEnumsInitialized = true

    registerStaticEnum(keyToEnums["point"], {
        [BOTTOM] = "BOTTOM", [BOTTOMLEFT] = "BOTTOMLEFT", [BOTTOMRIGHT] = "BOTTOMRIGHT",
        [CENTER] = "CENTER", [LEFT] = "LEFT", [RIGHT] = "RIGHT",
        [TOP] = "TOP", [TOPLEFT] = "TOPLEFT", [TOPRIGHT] = "TOPRIGHT",
    })
    registerStaticEnum(keyToEnums["actorCategories"], {
        [GAMEPLAY_ACTOR_CATEGORY_PLAYER] = "GAMEPLAY_ACTOR_CATEGORY_PLAYER",
        [GAMEPLAY_ACTOR_CATEGORY_COMPANION] = "GAMEPLAY_ACTOR_CATEGORY_COMPANION",
    })
    registerStaticEnum(keyToEnums["anchorConstrains"], {
        [ANCHOR_CONSTRAINS_X] = "ANCHOR_CONSTRAINS_X",
        [ANCHOR_CONSTRAINS_XY] = "ANCHOR_CONSTRAINS_XY",
        [ANCHOR_CONSTRAINS_Y] = "ANCHOR_CONSTRAINS_Y",
    })
    registerStaticEnum(keyToEnums["type"], {
        [CT_INVALID_TYPE] = "CT_INVALID_TYPE", [CT_CONTROL] = "CT_CONTROL", [CT_LABEL] = "CT_LABEL",
        [CT_DEBUGTEXT] = "CT_DEBUGTEXT", [CT_TEXTURE] = "CT_TEXTURE", [CT_TOPLEVELCONTROL] = "CT_TOPLEVELCONTROL",
        [CT_ROOT_WINDOW] = "CT_ROOT_WINDOW", [CT_TEXTBUFFER] = "CT_TEXTBUFFER", [CT_BUTTON] = "CT_BUTTON",
        [CT_STATUSBAR] = "CT_STATUSBAR", [CT_EDITBOX] = "CT_EDITBOX", [CT_COOLDOWN] = "CT_COOLDOWN",
        [CT_TOOLTIP] = "CT_TOOLTIP", [CT_SCROLL] = "CT_SCROLL", [CT_SLIDER] = "CT_SLIDER",
        [CT_BACKDROP] = "CT_BACKDROP", [CT_MAPDISPLAY] = "CT_MAPDISPLAY", [CT_COLORSELECT] = "CT_COLORSELECT",
        [CT_LINE] = "CT_LINE", [CT_COMPASS] = "CT_COMPASS", [CT_TEXTURECOMPOSITE] = "CT_TEXTURECOMPOSITE",
        [CT_POLYGON] = "CT_POLYGON", [CT_VECTOR] = "CT_VECTOR", [CT_CANVAS] = "CT_CANVAS",
    })
    registerStaticEnum(keyToEnums["layer"], {
        [DL_BACKGROUND] = "DL_BACKGROUND", [DL_CONTROLS] = "DL_CONTROLS",
        [DL_OVERLAY] = "DL_OVERLAY", [DL_TEXT] = "DL_TEXT",
    })
    registerStaticEnum(keyToEnums["tier"], {
        [DT_LOW] = "DT_LOW", [DT_MEDIUM] = "DT_MEDIUM", [DT_HIGH] = "DT_HIGH", [DT_PARENT] = "DT_PARENT",
    })
    registerStaticEnum("TradeParticipant", {
        [TRADE_ME] = "TRADE_ME", [TRADE_THEM] = "TRADE_THEM",
    })
    registerStaticEnum(keyToEnums["horizontalAlignment"], {
        [TEXT_ALIGN_LEFT] = "TEXT_ALIGN_LEFT", [TEXT_ALIGN_CENTER] = "TEXT_ALIGN_CENTER", [TEXT_ALIGN_RIGHT] = "TEXT_ALIGN_RIGHT",
    })
    registerStaticEnum(keyToEnums["verticalAlignment"], {
        [TEXT_ALIGN_CENTER] = "TEXT_ALIGN_CENTER", [TEXT_ALIGN_TOP] = "TEXT_ALIGN_TOP", [TEXT_ALIGN_BOTTOM] = "TEXT_ALIGN_BOTTOM",
    })
    registerStaticEnum(keyToEnums["modifyTextType"], {
        [TEXT_TYPE_ALL] = "TEXT_TYPE_ALL", [TEXT_TYPE_PASSWORD] = "TEXT_TYPE_PASSWORD",
        [TEXT_TYPE_NUMERIC] = "TEXT_TYPE_NUMERIC", [TEXT_TYPE_NUMERIC_UNSIGNED_INT] = "TEXT_TYPE_NUMERIC_UNSIGNED_INT",
        [TEXT_TYPE_ALPHABETIC] = "TEXT_TYPE_ALPHABETIC", [TEXT_TYPE_ALPHABETIC_NO_FULLWIDTH_LATIN] = "TEXT_TYPE_ALPHABETIC_NO_FULLWIDTH_LATIN",
    })
    registerStaticEnum(keyToEnums["addressMode"], {
        [TEX_MODE_CLAMP] = "TEX_MODE_CLAMP", [TEX_MODE_WRAP] = "TEX_MODE_WRAP",
    })
    registerStaticEnum(keyToEnums["blendMode"], {
        [TEX_BLEND_MODE_ALPHA] = "TEX_BLEND_MODE_ALPHA", [TEX_BLEND_MODE_ADD] = "TEX_BLEND_MODE_ADD",
        [TEX_BLEND_MODE_COLOR_DODGE] = "TEX_BLEND_MODE_COLOR_DODGE",
    })
    registerStaticEnum(keyToEnums["buttonState"], {
        [BSTATE_NORMAL] = "BSTATE_NORMAL", [BSTATE_PRESSED] = "BSTATE_PRESSED",
        [BSTATE_DISABLED] = "BSTATE_DISABLED", [BSTATE_DISABLED_PRESSED] = "BSTATE_DISABLED_PRESSED",
    })
    registerStaticEnum(keyToEnums["bagId"], {
        [BAG_WORN] = "BAG_WORN", [BAG_BACKPACK] = "BAG_BACKPACK", [BAG_BANK] = "BAG_BANK",
        [BAG_GUILDBANK] = "BAG_GUILDBANK", [BAG_BUYBACK] = "BAG_BUYBACK", [BAG_VIRTUAL] = "BAG_VIRTUAL",
        [BAG_SUBSCRIBER_BANK] = "BAG_SUBSCRIBER_BANK", [BAG_HOUSE_BANK_ONE] = "BAG_HOUSE_BANK_ONE",
        [BAG_HOUSE_BANK_TWO] = "BAG_HOUSE_BANK_TWO", [BAG_HOUSE_BANK_THREE] = "BAG_HOUSE_BANK_THREE",
        [BAG_HOUSE_BANK_FOUR] = "BAG_HOUSE_BANK_FOUR", [BAG_HOUSE_BANK_FIVE] = "BAG_HOUSE_BANK_FIVE",
        [BAG_HOUSE_BANK_SIX] = "BAG_HOUSE_BANK_SIX", [BAG_HOUSE_BANK_SEVEN] = "BAG_HOUSE_BANK_SEVEN",
        [BAG_HOUSE_BANK_EIGHT] = "BAG_HOUSE_BANK_EIGHT", [BAG_HOUSE_BANK_NINE] = "BAG_HOUSE_BANK_NINE",
        [BAG_HOUSE_BANK_TEN] = "BAG_HOUSE_BANK_TEN", [BAG_COMPANION_WORN] = "BAG_COMPANION_WORN",
        [BAG_FURNITURE_VAULT] = "BAG_FURNITURE_VAULT", [BAG_VENGEANCE] = "BAG_VENGEANCE",
    })

    tbug.filterComboboxFilterTypesPerPanel = tbug.filterComboboxFilterTypesPerPanel or {}
    tbug.filterComboboxFilterTypesPerPanel[getTBUGGlobalInspectorPanelIdByName("controls")] = g_enums[keyToEnums["type"]]
end

local function isLibraryGlobal(name, valueType)
    if valueType == tableType then
        return type(name) == stringType and (strlower(strsub(name, 1, 3)) == libraryPrefixComparisonVar)
    end
    return false
end

local function doRefreshObjects(triggerObj, subject, parentSubject, propKey)
    if not g_objectsNeedRefresh or g_objectsRefreshRunning then return end
    g_objectsRefreshRunning = true
    local startMs = tbug.logLookupTiming and GetGameTimeMilliseconds() or nil

    ZO_ClearTable(g_objects)
    ZO_ClearTable(tbug.functionsItemLink)
    ZO_ClearTable(tbug.functionsItemLinkSorted)

    for k, v in zo_insecureNext, _G do
        local valueType = type(v)
        if isObjectType[valueType] then
            if type(k) == stringType then
                mapObject(k, v)
                if isLibraryGlobal(k, valueType) then
                    doRefreshLib(k, v)
                end
            end
            if valueType == functionType then
                checkIfItemLinkFunc(k, v)
            end
        end
    end

    sortItemLinkFunctions()

    if LibStub and LibStub.libs then
        doRefreshLib("LibStub", LibStub)
        for libName, lib in zo_insecureNext, LibStub.libs do
            doRefreshLib(libName, lib)
        end
    end

    g_objectsNeedRefresh = false
    g_objectsRefreshRunning = false
    if startMs then
        local function resolveContainerName(container)
            if container == nil then return nil end
            local foundName = g_objects[container]
            if type(foundName) == stringType and foundName ~= "" then
                return foundName
            end
            if type(container) == userDataType and type(container.GetName) == functionType then
                local ctrlName = container:GetName()
                if type(ctrlName) == stringType and ctrlName ~= "" then
                    return ctrlName
                end
            end
            return nil
        end

        local subjectName = resolveContainerName(subject)
        local parentName = resolveContainerName(parentSubject)
        local containerLabel = subjectName or parentName
        if subjectName and parentName and subjectName ~= parentName then
            containerLabel = parentName .. " -> " .. subjectName
        end

        local triggerLabel
        if containerLabel and propKey ~= nil then
            triggerLabel = string.format("'%s', %s", tos(containerLabel), tos(propKey))
        elseif propKey ~= nil then
            triggerLabel = string.format("%s (%s)", tos(propKey), tos(triggerObj))
        else
            local resolvedTrigger = triggerObj ~= nil and g_objects[triggerObj] or nil
            if type(resolvedTrigger) == stringType and resolvedTrigger ~= "" then
                triggerLabel = resolvedTrigger .. " (" .. tos(triggerObj) .. ")"
            else
                triggerLabel = tos(triggerObj)
            end
        end
        df("[TBUG] FULL _G Objects scan finished after %ims (triggered by %s)", GetGameTimeMilliseconds() - startMs, triggerLabel)
    end
end

local function finalizeDynamicEnums(globalInspector, doDebug, start)
    if specialEnumNoSubtables_subTables and not ZO_IsTableEmpty(specialEnumNoSubtables_subTables) then
        for prefixWhichGotSubtables, subtableNames in pairs(specialEnumNoSubtables_subTables) do
            local prefixWithoutLastUnderscore = strsub(prefixWhichGotSubtables, 1, -2)
            g_enums[prefixWithoutLastUnderscore] = g_enums[prefixWithoutLastUnderscore] or {}
            for _, subTablePrefixWithoutUnderscore in ipairs(subtableNames) do
                local subTableData = g_enums[subTablePrefixWithoutUnderscore]
                if subTableData ~= nil then
                    for constantValue, constantName in pairs(subTableData) do
                        if type(constantName) == stringType then
                            g_enums[prefixWithoutLastUnderscore][constantValue] = constantName
                        end
                    end
                end
            end
        end
    end

    local alreadyCheckedValues = {}
    for k, v in pairs(keyToSpecialEnum) do
        if not alreadyCheckedValues[v] then
            alreadyCheckedValues[v] = true
            local tmpGroupEntry = keyToSpecialEnumTmpGroupKey[k]
            local selectedTmpGroupTable = tmpGroupEntry ~= nil and g_tmpGroups[tmpGroupEntry] or nil
            if selectedTmpGroupTable ~= nil then
                makeEnumWithMinMaxAndIterationExclusion(selectedTmpGroupTable, v, k)
            end
        end
    end

    local enumStringId = g_enums["SI"]
    for v, k in zo_insecureNext, g_tmpStringIds do
        if k then
            enumStringId[v] = k
        end
    end

    ZO_ClearTable(enumsContextMenuCache)
    g_enumsNeedRefresh = false
    g_enumsRefreshRunning = false

    if globalInspector ~= nil then
        globalInspector.g_refreshRunning = false
        hideLoadingSpinner(globalInspector.control, true)
    end

    for panel in zo_insecureNext, g_pendingEnumPanels do
        if panel and panel.list and panel.control and not panel.control:IsHidden() then
            ZO_ScrollList_RefreshVisible(panel.list)
        end
    end
    ZO_ClearTable(g_pendingEnumPanels)

    local pendingCtx = g_pendingEnumContextMenu
    g_pendingEnumContextMenu = nil
    local isMenuStillOpen = (type(IsCustomScrollableMenuShown) == "function" and IsCustomScrollableMenuShown()) or false
    local isRowValid = pendingCtx and pendingCtx.row and (not pendingCtx.row.IsHidden or not pendingCtx.row:IsHidden())
    if isMenuStillOpen and isRowValid and pendingCtx.panel and tbug.buildRowContextMenuData then
        tbug.buildRowContextMenuData(pendingCtx.panel, pendingCtx.row, pendingCtx.data, pendingCtx.isKey, pendingCtx.mouseIsOverRightKey)
    end

    if (tbug.logLookupTiming or doDebug) and start then
        df("[TBUG] LibAsync dynamic ENUM generation finished after %ims", GetGameTimeMilliseconds() - start)
    end
end

local function doRefreshEnums()
    if not g_enumsNeedRefresh or g_enumsRefreshRunning then return end
    if tbug.savedVars and tbug.savedVars.enableDynamicEnums == false then return end

    ensureStaticEnums()
    local doDebug = tbug.doDebug
    refreshStartTime = GetTimeStamp()
    g_enumsRefreshRunning = true
    if tbug.logLookupTiming then
        d("[TBUG] LibAsync dynamic ENUM generation started...")
    end

    local globalInspector = tbug.getGlobalInspector(false)
    if globalInspector ~= nil then
        globalInspector.g_refreshRunning = true
        hideLoadingSpinner(globalInspector.control, false)
    end

    ZO_ClearTable(g_tmpStringIds)
    ZO_ClearTable(specialEnumNoSubtables_subTables)
    tbug.foreachValue(g_tmpGroups, ZO_ClearTable)

    for k, v in zo_insecureNext, _G do
        if type(v) == numberType and type(k) == stringType then
            local firstLetter = strbyte(k, 1)
            if not (firstLetter < 65 or firstLetter > 90) then
                mapEnum(k, v)
            end
        end
    end

    local explicitEnums = {
        { "ANIMATION_", "ANIMATION_PLAYBACK_" }, { "ATTRIBUTE_", "ATTRIBUTE_BAR_STATE_" },
        { "ATTRIBUTE_", "ATTRIBUTE_TOOLTIP_COLOR_" }, { "ATTRIBUTE_", "ATTRIBUTE_VISUAL_" },
        { "BUFF_", "BUFF_TYPE_COLOR_" }, { "CD_", "CD_TIME_TYPE_" },
        { "CHAT_", "CHAT_CATEGORY_HEADER_" }, { "EVENT_", "EVENT_REASON_" },
        { "GAME_", "GAME_CREDITS_ENTRY_TYPE_" }, { "GAME_", "GAME_NAVIGATION_TYPE_" },
        { "GUILD_", "GUILD_HISTORY_ALLIANCE_WAR_" }, { "INVENTORY_", "INVENTORY_UPDATE_REASON_" },
        { "JUSTICE_", "JUSTICE_SKILL_" }, { "MOVEMENT_", "MOVEMENT_CONTROLLER_DIRECTION_" },
        { "NOTIFICATIONS_", "NOTIFICATIONS_MENU_OPENED_FROM_" }, { "OBJECTIVE_", "OBJECTIVE_CONTROL_EVENT_" },
        { "OBJECTIVE_", "OBJECTIVE_CONTROL_STATE_" }, { "OPTIONS_", "OPTIONS_CUSTOM_SETTING_" },
        { "PPB_", "PPB_CLASS_" }, { "RIDING_", "RIDING_TRAIN_SOURCE_" },
        { "STAT_", "STAT_BONUS_OPTION_" }, { "STAT_", "STAT_SOFT_CAP_OPTION_" },
        { "STAT_", "STAT_VALUE_COLOR_" }, { "TRADING_", "TRADING_HOUSE_SORT_LISTING_" },
    }
    for _, pair in ipairs(explicitEnums) do
        makeEnum(g_tmpGroups[pair[1]], pair[2])
    end

    if libAS == nil then
        for prefix, group in zo_insecureNext, g_tmpGroups do
            repeat
                local final = true
                for k, _ in zo_insecureNext, group do
                    local p, f = prefix, false
                    while not makeEnum(group, p, 2, true) do
                        local _, me = strfind(k, "[^_]_", #p + 1)
                        if not me then f = final break end
                        p = strsub(k, 1, me)
                    end
                    final = f
                end
            until final
        end
        finalizeDynamicEnums(globalInspector, doDebug, GetGameTimeMilliseconds())
    else
        local start = GetGameTimeMilliseconds()
        local task = libAS:Create("TBug_task-_G_ENUMs_Parse")
        local enumError = false

        task:For(zo_insecureNext, g_tmpGroups):Do(function(prefix, group)
            local i, final = 0, true
            task:While(function() return final == true and i < 15000 end):Do(function()
                i = i + 1
                task:For(zo_insecureNext, group):Do(function(k, _)
                    local doAbort = false
                    local p, f = prefix, false
                    task:While(function()
                        if doAbort then doAbort = false return false end
                        return not makeEnum(group, p, 2, true)
                    end):Do(function()
                        local _, me = strfind(k, "[^_]_", #p + 1)
                        if not me then f = final doAbort = true else p = strsub(k, 1, me) end
                    end)
                    final = f
                end)
            end)
        end):Then(function()
            finalizeDynamicEnums(globalInspector, doDebug, start)
        end):OnError(function()
            enumError = true
        end):Finally(function()
            if enumError then
                g_enumsNeedRefresh = true
                g_enumsRefreshRunning = false
                if globalInspector ~= nil then
                    globalInspector.g_refreshRunning = false
                    hideLoadingSpinner(globalInspector.control, true)
                end
            end
        end)
    end
end

local function doRefresh()
    ensureStaticEnums()
    doRefreshObjects()
    doRefreshEnums()
end
tbug.doRefresh = doRefresh

function tbug.isGlookupRunning()
    return g_enumsRefreshRunning == true
end

function tbug.isDynamicEnumsEnabled()
    return not (tbug.savedVars and tbug.savedVars.enableDynamicEnums == false)
end

function tbug.requestDynamicEnumsForPanel(panel)
    if panel ~= nil then
        g_pendingEnumPanels[panel] = true
    end
    if g_enumsNeedRefresh and not g_enumsRefreshRunning and tbug.isDynamicEnumsEnabled() then
        doRefreshEnums()
    end
end

function tbug.setPendingEnumContextMenu(panel, row, data, isKey, mouseIsOverRightKey)
    g_pendingEnumContextMenu = {
        panel = panel, row = row, data = data,
        isKey = isKey, mouseIsOverRightKey = mouseIsOverRightKey,
    }
end

function tbug.clearPendingEnumContextMenu()
    g_pendingEnumContextMenu = nil
end

function tbug.scanSingleEnumPrefix(rawEnumKey)
    if type(rawEnumKey) ~= stringType or rawEnumKey == "" then
        return nil, nil
    end

    ensureStaticEnums()

    local resolvedKey = rawEnumKey
    if strsub(resolvedKey, -1) == "_" then
        resolvedKey = strsub(resolvedKey, 1, -2)
    end

    if resolvedKey == "" or resolvedKey == "SI" then
        return nil, resolvedKey
    end

    local existing = rawget(g_enums, resolvedKey)
    if existing ~= nil and zo_insecureNext(existing) ~= nil then
        return existing, resolvedKey
    end

    local prefix = resolvedKey .. "_"
    local prefixLen = #prefix
    local found = nil

    for k, v in zo_insecureNext, _G do
        if type(k) == stringType and type(v) == numberType then
            if strsub(k, 1, prefixLen) == prefix and not isIterationOrMinMaxConstant(k) then
                if not found then
                    found = {}
                end
                found[v] = k
            end
        end
    end

    if found then
        local target = g_enums[resolvedKey]
        for enumVal, enumName in zo_insecureNext, found do
            target[enumVal] = enumName
        end
        enumsContextMenuCache[resolvedKey] = nil
        return target, resolvedKey
    end

    return nil, resolvedKey
end

function tbug.resolveEnumTable(rawEnumKey, triggerAsync, panel)
    if not rawEnumKey or rawEnumKey == "" then return nil, nil end
    ensureStaticEnums()

    local resolvedKey = rawEnumKey
    if strsub(resolvedKey, -1) == "_" then
        resolvedKey = strsub(resolvedKey, 1, -2)
    end

    local tab = rawget(g_enums, resolvedKey)
    if tab ~= nil and next(tab) ~= nil then
        return tab, resolvedKey
    end

    if triggerAsync and g_enumsNeedRefresh and tbug.isDynamicEnumsEnabled() then
        tbug.requestDynamicEnumsForPanel(panel)
    end
    return nil, resolvedKey
end

function tbug.getSortedEnumContextMenuEntries(resolvedEnumKey)
    if not resolvedEnumKey or resolvedEnumKey == "" then return nil end
    if enumsContextMenuCache[resolvedEnumKey] ~= nil then
        return enumsContextMenuCache[resolvedEnumKey]
    end
    local tab = rawget(g_enums, resolvedEnumKey)
    if tab == nil or next(tab) == nil then return nil end

    local list = {}
    for enumVal, enumName in zo_insecureNext, tab do
        if type(enumName) == stringType then
            list[#list + 1] = { enumValue = enumVal, enumName = enumName }
        end
    end
    table.sort(list, function(a, b) return a.enumName < b.enumName end)
    enumsContextMenuCache[resolvedEnumKey] = list
    return list
end

function tbug.glookup(obj, subject, parentSubject, propKey)
    if obj == nil then
        return nil
    end
    local cached = g_objects[obj]
    if cached ~= nil then
        return cached
    end
    if type(obj) == userDataType and type(obj.GetName) == functionType then
        local ctrlName = obj:GetName()
        if type(ctrlName) == stringType and ctrlName ~= "" and _G[ctrlName] == obj then
            g_objects[obj] = ctrlName
            return ctrlName
        end
    end
    if g_objectsNeedRefresh and not g_objectsRefreshRunning then
        doRefreshObjects(obj, subject, parentSubject, propKey)
    end
    return g_objects[obj]
end

function tbug.glookupEnum(prefix, panel)
    local tab = tbug.resolveEnumTable(prefix, true, panel)
    return tab or g_enums[prefix]
end

function tbug.glookupRefresh(now)
    g_objectsNeedRefresh = true
    g_enumsNeedRefresh = true
    ZO_ClearTable(enumsContextMenuCache)
    if now then
        doRefreshObjects()
        if tbug.isDynamicEnumsEnabled() then
            doRefreshEnums()
        end
    end
end

