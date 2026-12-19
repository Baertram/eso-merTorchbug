local tbug = TBUG or SYSTEMS:GetSystem("merTorchbug")
local isConsoleUI = tbug.IsConsoleUI

--local tsort = table.sort

local classes = tbug.classes
local BasicInspector = classes.BasicInspector
local GlobalInspector = classes.GlobalInspector .. BasicInspector

local types = tbug.types
local stringType = types.string
local numberType = types.number
local functionType = types.func
local tableType = types.table
local userDataType = types.userdata
local structType = types.struct

local libAS = LibAsync

local panelClassName2panelClass = tbug.panelClassNames
local panelNames = tbug.panelNames
local getTBUGGlobalInspectorPanelIdByName = tbug.getTBUGGlobalInspectorPanelIdByName

local tbug_glookup = tbug.glookup

local checkIfItemLinkFunc = tbug.checkIfItemLinkFunc
local sortItemLinkFunctions = tbug.sortItemLinkFunctions

--local customKeysForInspectorRows = tbug.customKeysForInspectorRows

--------------------------------

function tbug.getGlobalInspector(doNotCreate, initialTabIndex)
    doNotCreate = doNotCreate or false
    local inspector = tbug.globalInspector
    if not inspector and doNotCreate == false then
        inspector = GlobalInspector(1, tbugGlobalInspector, initialTabIndex)
        tbug.globalInspector = inspector
    end
    return inspector
end

--------------------------------
-- class GlobalInspectorPanel --
local TableInspectorPanel = classes.TableInspectorPanel
local GlobalInspectorPanel = classes.GlobalInspectorPanel .. TableInspectorPanel

GlobalInspectorPanel.CONTROL_PREFIX = "$(parent)PanelG"
GlobalInspectorPanel.TEMPLATE_NAME = "tbugTableInspectorPanel"

--Update the table tbug.panelClassNames with the GlobalInspectorPanel class
tbug.panelClassNames["globalInspector"] = GlobalInspectorPanel


local RT = tbug.RT


function GlobalInspectorPanel:buildMasterList(libAsyncTask)
    local inspector = self.inspector
    if inspector and not inspector._gScanCompleted and not inspector._gScanRunning then
        local panelKey = nil
        if inspector.tabs then
            for _, tabData in ipairs(inspector.tabs) do
                if tabData.panel == self then
                    panelKey = tabData._deferredPanelData and tabData._deferredPanelData.key
                    break
                end
            end
        end
        if panelKey == "classes" or panelKey == "objects" or panelKey == "controls" or panelKey == "fonts" or panelKey == "functions" or panelKey == "constants" then
            inspector:refresh()
            return true
        end
    end
    self:buildMasterListSpecial()
    return false
end


------------------------ Generic functions for panel
function tbug.makePanel(selfClassVar, panelClass, title, panelData)
    if selfClassVar == nil then return end
    local panelClassName
    if panelData ~= nil then
        panelClassName = panelData.panelClassName
        if panelClassName ~= nil and panelClassName ~= "" then
            panelClass = panelClassName2panelClass[panelClassName]
            if panelClass == nil then
                panelClass = GlobalInspectorPanel --fallback: GlobalInspectorPanel
            end
        end
    end
--d("[TB]makePanel-title: " ..tostring(title) .. ", panelClass: " ..tostring(panelClass) .. ", panelClassName: " ..tostring(panelClassName))
    if panelClass == nil then return end

    local panel = selfClassVar:acquirePanel(panelClass)
    --local tabControl = self:insertTab(title, panel, 0)
    selfClassVar:insertTab(title, panel, 0, nil, nil, true, false)
    return panel
end
local tbug_makePanel = tbug.makePanel



---------------------------
-- class GlobalInspector --

function GlobalInspector:__init__(id, control, initialTabIndex)
    control.isGlobalInspector = true
    BasicInspector.__init__(self, id, control)

    self.conf = tbug.savedTable("globalInspector" .. id)
    self:configure(self.conf)

    self.title:SetText("GLOBALS")

    local asyncLabel = control:GetNamedChild("AsyncLabel")
    if asyncLabel ~= nil then
        if libAS ~= nil then
            asyncLabel:SetHidden(false)
        else
            asyncLabel:SetHidden(true)
            asyncLabel:SetWidth(0)
        end
    end

    self.panels = {}
    self.deferredMasterData = {}

    if self.g_refreshRunning then
        self:UpdateLoadingState(false)
    end

    self:connectPanels(nil, false, false, nil)
    self:selectTab(initialTabIndex or 1)
end


function GlobalInspector:connectFilterComboboxToPanel(tabIndex)
--d("[TBUG]GlobalInspector:connectFilterComboboxToPanel-tabIndex: " ..tostring(tabIndex))
    --Prepare the combobox filters at the panel
    local comboBoxCtrl = self.filterComboBox
    local comboBox = ZO_ComboBox_ObjectFromContainer(comboBoxCtrl)
    --local dropdown = self.filterComboBoxDropdown
    --Clear the combobox/dropdown
    --dropdown:HideDropdownInternal()
    comboBox:ClearAllSelections()
    comboBox:ClearItems()
    self:SetSelectedFilterText()
    comboBoxCtrl:SetHidden(true)
    comboBox.filterMode = nil

    if not tabIndex then return end
    local tabIndexType = type(tabIndex)
    if tabIndexType == numberType then
        --All okay
    elseif tabIndexType == stringType then
        --Get pael's tabIndex number
        tabIndex = getTBUGGlobalInspectorPanelIdByName(tabIndex)
    else
        --Error
        return
    end
    comboBox.filterMode = tabIndex

    local panelData = panelNames[tabIndex]
    if not panelData then return end

    if panelData.comboBoxFilters == true then
        --Get the filter data to add to the combobox - TOOD: Different filters, by panel!
        local filterDataToAdd = tbug.filterComboboxFilterTypesPerPanel[tabIndex]
--TBUG._filterDataToAdd = filterDataToAdd
        if not ZO_IsTableEmpty(filterDataToAdd) then
            --Add the filter data to the combobox's dropdown
            for controlType, controlTypeName in pairs(filterDataToAdd) do
                if type(controlType) == numberType and controlType > -1 then
                    local entry = comboBox:CreateItemEntry(controlTypeName)
                    entry.filterType = controlType
                    comboBox:AddItem(entry)
                end
            end
        end
        --Update the (last) selected entries (if any filtered before)
        local panelOfComboboxFilter = self.panels[panelData.key] --Get the panel of the tab with tabIndex
        local dropdownFiltersSelected = panelOfComboboxFilter and panelOfComboboxFilter.dropdownFiltersSelected
        local ignoreCallback = true
        if not ZO_IsTableEmpty(dropdownFiltersSelected) then
            for selectedFilterType, wasSelected in pairs(dropdownFiltersSelected) do
                if wasSelected then
--d(">selected comboboxFilter filterType before: " ..tostring(selectedFilterType))
                    comboBox:SetSelectedItemByEval(function(item) return item.filterType == selectedFilterType end, ignoreCallback)
                end
            end
        end
        comboBoxCtrl:SetHidden(false)
    end
end


------------------------ Other functions of the class
function GlobalInspector:makePanel(title, panelData)
    return tbug_makePanel(self, GlobalInspectorPanel, title, panelData)
    --[[
    local panelClass = GlobalInspectorPanel
    local panelClassName
    if panelData ~= nil then
        panelClassName = panelData.panelClassName
        if panelClassName ~= nil and panelClassName ~= "" then
            panelClass = panelClassName2panelClass[panelClassName]
            if panelClass == nil then
                panelClass = GlobalInspectorPanel --fallback: GlobalInspectorPanel
            end
        end
    end
--d("[TB]makePanel-title: " ..tostring(title) .. ", panelClass: " ..tostring(panelClass) .. ", panelClassName: " ..tostring(panelClassName))

    local panel = self:acquirePanel(panelClass)
    --local tabControl = self:insertTab(title, panel, 0)
    self:insertTab(title, panel, 0, nil, nil, true, false)
    return panel
    ]]
end

function GlobalInspector:bindDeferredPanelData(panelKey, panel)
    if panel == nil then return end
    if panelKey == "dialogs" then
        if tbug.ensureDialogsLoaded then tbug.ensureDialogsLoaded() end
        panel:bindMasterList(_G.ESO_Dialogs, RT.GENERIC)
    elseif panelKey == "strings" then
        panel:bindMasterList(_G.EsoStrings, RT.LOCAL_STRING)
    elseif panelKey == "sounds" then
        panel:bindMasterList(_G.SOUNDS, RT.SOUND_STRING)
    elseif panelKey == "scenes" then
        if tbug.ScenesOutput == nil then tbug.refreshScenes() end
        panel:bindMasterList(tbug.ScenesOutput, RT.SCENES_TABLE)
    elseif panelKey == "fragments" then
        if tbug.FragmentsOutput == nil then tbug.refreshScenes() end
        panel:bindMasterList(tbug.FragmentsOutput, RT.FRAGMENTS_TABLE)
    elseif panelKey == "libs" then
        panel:bindMasterList(tbug.LibrariesOutput, RT.LIB_TABLE)
    elseif panelKey == "addons" then
        panel:bindMasterList(tbug.AddOnsOutput, RT.ADDONS_TABLE)
    elseif panelKey == "scriptHistory" then
        if tbug.ScriptsData == nil then tbug.refreshScripts() end
        panel:bindMasterList(tbug.ScriptsData, RT.SCRIPTHISTORY_TABLE)
    elseif panelKey == "events" then
        tbug.RefreshTrackedEventsList()
        panel:bindMasterList(tbug.Events.eventsTable, RT.EVENTS_TABLE)
    elseif panelKey == "sv" then
        panel:bindMasterList(tbug.SavedVariablesOutput or {}, RT.SAVEDVARIABLES_TABLE)
        if not (tbug.isSavedVariablesScanCompleted and tbug.isSavedVariablesScanCompleted()) then
            tbug.refreshSavedVariablesTable(function(svOutput)
                local svPanel = self.panels and self.panels.sv
                if svPanel then
                    svPanel:bindMasterList(svOutput, RT.SAVEDVARIABLES_TABLE)
                    if svPanel.control and not svPanel.control:IsHidden() then
                        if svPanel._asyncRefreshInProgress then
                            zo_callLater(function()
                                if svPanel.control and not svPanel.control:IsHidden() then
                                    svPanel:refreshData()
                                end
                            end, 10)
                        else
                            svPanel:refreshData()
                        end
                    else
                        svPanel._isDirty = true
                    end
                end
            end)
        end
    elseif panelKey == "savedInsp" then
        if tbug.SavedInspectorsData == nil then tbug.refreshSavedInspectors() end
        panel:bindMasterList(tbug.SavedInspectorsData, RT.SAVEDINSPECTORS_TABLE)
    end
end

function GlobalInspector:createDeferredPanel(tabControl)
    local panelInfo = tabControl and tabControl._deferredPanelData
    if not panelInfo then return nil end

    local panelClass = GlobalInspectorPanel
    local panelClassName = panelInfo.panelClassName
    if panelClassName ~= nil and panelClassName ~= "" then
        panelClass = panelClassName2panelClass[panelClassName] or GlobalInspectorPanel
    end

    local panel = self:acquirePanel(panelClass)
    if panel and panel.control then
        panel.control:SetHidden(true)
        panel.control:SetParent(self.contents)
        panel.control:ClearAnchors()
        panel.control:SetAnchorFill()
    end

    local key = panelInfo.key
    self.panels[key] = panel

    if key == "classes" or key == "controls" or key == "fonts" or key == "functions" or key == "objects" or key == "constants" then
        panel.subject = _G
        if self.deferredMasterData and self.deferredMasterData[key] ~= nil then
            panel.masterList = self.deferredMasterData[key]
            self.deferredMasterData[key] = nil
        end
    else
        self:bindDeferredPanelData(key, panel)
    end

    return panel
end

function GlobalInspector:insertDeferredTab(v)
    local tabControl = self:insertTab(v.name, nil, 0, nil, nil, true, false)
    if tabControl ~= nil then
        tabControl._deferredPanelData = v
    end
    return tabControl
end

function GlobalInspector:connectPanels(panelName, rebuildMasterList, releaseAllTabs, tabIndex)
    rebuildMasterList = rebuildMasterList or false
    releaseAllTabs = releaseAllTabs or false
    if not self.panels then return end
    if releaseAllTabs == true then
        self:removeAllTabs()
        for k, panel in pairs(self.panels) do
            if panel and panel.release then
                panel:release()
            end
            self.panels[k] = nil
        end
    end
    for idx, v in ipairs(panelNames) do
        if tabIndex ~= nil and idx == tabIndex then
            self:insertDeferredTab(v)
        elseif panelName and panelName ~= "" then
            if v.name == panelName then
                self:insertDeferredTab(v)
                break
            end
        else
            self:insertDeferredTab(v)
        end
    end

    if rebuildMasterList == true then
        self:refresh()
    end
end

local function pushToMasterlist(masterList, dataType, key, value)
    local data = {key = key, value = value}
    local n = #masterList + 1
    masterList[n] = ZO_ScrollList_CreateDataEntry(dataType, data)
end

function GlobalInspector:refresh()
    if self._gScanRunning then return end
    self._gScanRunning = true
    self._gScanCompleted = false

    local panels = self.panels
    self.deferredMasterData = self.deferredMasterData or {}
    local deferred = self.deferredMasterData

    local function getOrCreateGList(key)
        local p = panels[key]
        if p ~= nil then
            deferred[key] = nil
            return p:clearMasterList(_G)
        end
        deferred[key] = {}
        return deferred[key]
    end

    local panelClasses = getOrCreateGList("classes")
    local controls     = getOrCreateGList("controls")
    local fonts        = getOrCreateGList("fonts")
    local functions    = getOrCreateGList("functions")
    local objects      = getOrCreateGList("objects")
    local constants    = getOrCreateGList("constants")

    local itemLinkFunctionsUpdated = false

    if not (tbug.isSavedVariablesScanCompleted and tbug.isSavedVariablesScanCompleted()) then
        tbug.refreshSavedVariablesTable(function()
            if self.panels and self.panels.sv then
                self.panels.sv:bindMasterList(tbug.SavedVariablesOutput, RT.SAVEDVARIABLES_TABLE)
                if self.panels.sv.control and not self.panels.sv.control:IsHidden() then
                    self.panels.sv:refreshData()
                else
                    self.panels.sv._isDirty = true
                end
            end
        end)
    end
    local svTabs = tbug.SavedVariablesTabs

    local lookupTabClass = tbug.LookupTabs["class"]
    local lookupTabObject = tbug.LookupTabs["object"]

    --LibAsync is not provided? Use synchronous refresh
    if libAS == nil then
        --Refresh ALL tab's data!
        for k, v in zo_insecureNext, _G do
            local tv = type(v)
            if tv == userDataType or tv == structType then
                if v.IsControlHidden then
                    pushToMasterlist(controls, RT.GENERIC, k, v)
                elseif v.GetFontInfo then
                    pushToMasterlist(fonts, RT.FONT_OBJECT, k, v)
                else
                    pushToMasterlist(objects, RT.GENERIC, k, v)
                end
            elseif tv == tableType then
                if rawget(v, "__index") then
                    local classTabName = tbug_glookup(v)
                    if type(classTabName) == stringType then
                        lookupTabClass[classTabName] = true
                    end
                    pushToMasterlist(panelClasses, RT.GENERIC, k, v)
                else
                    if svTabs and svTabs[v] == nil and v ~= _G and v ~= EsoStrings then
                        local objectTabName = tbug_glookup(v)
                        if type(objectTabName) == stringType then
                            lookupTabObject[objectTabName] = true
                        end
                    end
                    pushToMasterlist(objects, RT.GENERIC, k, v)
                end
            elseif tv == functionType then
                pushToMasterlist(functions, RT.GENERIC, k, v)
                local l_updated = checkIfItemLinkFunc(k, v)
                if l_updated == true then itemLinkFunctionsUpdated = true end
            elseif tv ~= stringType or type(k) ~= stringType then
                pushToMasterlist(constants, RT.GENERIC, k, v)
            elseif IsPrivateFunction(k) then
                pushToMasterlist(functions, RT.GENERIC, k, "function: |cFF0000private|r")
            elseif IsProtectedFunction(k) then
                pushToMasterlist(functions, RT.GENERIC, k, "function: |c0000D2protected|r")
            else
                pushToMasterlist(constants, RT.GENERIC, k, v)
            end
        end

        if itemLinkFunctionsUpdated == true then
            sortItemLinkFunctions()
        end

        self._gScanRunning = false
        self._gScanCompleted = true
        self:completeRefresh(panels)
    else
        --LibAsync IS provided? Use async refresh in chunks
        local task = libAS:Create("TBug_task-GlobalInspector_refresh")
        local selfVar = self

        self:UpdateLoadingState(false)

        task:For(zo_insecureNext, _G):Do(function(k, v)
            local tv = type(v)
            if tv == userDataType or tv == structType then
                if v.IsControlHidden then
                    pushToMasterlist(controls, RT.GENERIC, k, v)
                elseif v.GetFontInfo then
                    pushToMasterlist(fonts, RT.FONT_OBJECT, k, v)
                else
                    pushToMasterlist(objects, RT.GENERIC, k, v)
                end
            elseif tv == tableType then
                if rawget(v, "__index") then
                    local classTabName = tbug_glookup(v)
                    if type(classTabName) == stringType then
                        lookupTabClass[classTabName] = true
                    end
                    pushToMasterlist(panelClasses, RT.GENERIC, k, v)
                else
                    if svTabs and svTabs[v] == nil and v ~= _G and v ~= EsoStrings then
                        local objectTabName = tbug_glookup(v)
                        if type(objectTabName) == stringType then
                            lookupTabObject[objectTabName] = true
                        end
                    end
                    pushToMasterlist(objects, RT.GENERIC, k, v)
                end
            elseif tv == functionType then
                pushToMasterlist(functions, RT.GENERIC, k, v)
                local l_updated = checkIfItemLinkFunc(k, v)
                if l_updated == true then itemLinkFunctionsUpdated = true end
            elseif tv ~= stringType or type(k) ~= stringType then
                pushToMasterlist(constants, RT.GENERIC, k, v)
            elseif IsPrivateFunction(k) then
                pushToMasterlist(functions, RT.GENERIC, k, "function: |cFF0000private|r")
            elseif IsProtectedFunction(k) then
                pushToMasterlist(functions, RT.GENERIC, k, "function: |c0000D2protected|r")
            else
                pushToMasterlist(constants, RT.GENERIC, k, v)
            end
        end):Then(function(p_task)
            if itemLinkFunctionsUpdated == true then
                sortItemLinkFunctions()
            end
        end):Then(function(p_task)
            selfVar._gScanRunning = false
            selfVar._gScanCompleted = true
            selfVar:completeRefresh(panels)
        end):Then(function(p_task)
            selfVar:UpdateLoadingState(true)
        end)
    end
end

function GlobalInspector:completeRefresh(panels)
    if panels.dialogs then
        if tbug.ensureDialogsLoaded then tbug.ensureDialogsLoaded() end
        panels.dialogs:bindMasterList(_G.ESO_Dialogs, RT.GENERIC)
    end
    if panels.strings then panels.strings:bindMasterList(_G.EsoStrings, RT.LOCAL_STRING) end
    if panels.sounds then panels.sounds:bindMasterList(_G.SOUNDS, RT.SOUND_STRING) end

    tbug.refreshScenes()
    if panels.scenes then panels.scenes:bindMasterList(tbug.ScenesOutput, RT.SCENES_TABLE) end
    if panels.fragments then panels.fragments:bindMasterList(tbug.FragmentsOutput, RT.FRAGMENTS_TABLE) end

    if panels.libs then panels.libs:bindMasterList(tbug.LibrariesOutput, RT.LIB_TABLE) end
    if panels.addons then panels.addons:bindMasterList(tbug.AddOnsOutput, RT.ADDONS_TABLE) end

    tbug.refreshScripts()
    if panels.scriptHistory then panels.scriptHistory:bindMasterList(tbug.ScriptsData, RT.SCRIPTHISTORY_TABLE) end
    tbug.RefreshTrackedEventsList()
    if panels.events then panels.events:bindMasterList(tbug.Events.eventsTable, RT.EVENTS_TABLE) end

    if panels.sv then panels.sv:bindMasterList(tbug.SavedVariablesOutput, RT.SAVEDVARIABLES_TABLE) end

    tbug.refreshSavedInspectors()
    if panels.savedInsp then panels.savedInsp:bindMasterList(tbug.SavedInspectorsData, RT.SAVEDINSPECTORS_TABLE) end

    local activePanel = self.activeTab and self.activeTab.panel
    for _, panel in next, panels do
        if panel == activePanel or (panel.control and not panel.control:IsHidden()) then
            panel:refreshData()
        else
            panel._isDirty = true
        end
    end
end


function GlobalInspector:release()
    -- do not release anything
    if not self.control or not self.control.SetHidden then return end
    self.control:SetHidden(true)
end