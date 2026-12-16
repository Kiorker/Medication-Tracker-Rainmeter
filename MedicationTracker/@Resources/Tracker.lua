-- Medication Tracker for Rainmeter
-- Local-only JSON storage. Medication names/doses are edited in @Resources/settings.json.
-- Each click records a timestamp. Re-clicking a checked day removes that event.
local settings = {}
local data = {}
local settingsPath = ""
local dataPath = ""
local currentWeek = ""
local currentDates = {}
local maxMeds = 8
local resetArmedAt = 0
local selectedMedicationId = ""
local archiveArmedAt = 0
local archivedPage = 1
local archivedPageSize = 5


local function readFile(path)
    local f = io.open(path, "r")
    if not f then return nil end
    local s = f:read("*a")
    f:close()
    return s
end

local function writeFile(path, content)
    local f = io.open(path, "w")
    if not f then return false end
    f:write(content)
    f:close()
    return true
end

local function jsonEncode(t)
    -- Rainmeter's Lua environment does not bundle a JSON library.
    -- This small encoder supports the strings/numbers/booleans/tables used here.
    local function esc(s)
        s = tostring(s or "")
        s = s:gsub("\\", "\\\\"):gsub('"', '\\"'):gsub("\b", "\\b")
             :gsub("\f", "\\f"):gsub("\n", "\\n"):gsub("\r", "\\r"):gsub("\t", "\\t")
        return '"' .. s .. '"'
    end
    local function enc(v)
        local typ = type(v)
        if typ == "nil" then return "null"
        elseif typ == "boolean" or typ == "number" then return tostring(v)
        elseif typ == "string" then return esc(v)
        elseif typ == "table" then
            local isArray = true
            local n = 0
            for k,_ in pairs(v) do
                if type(k) ~= "number" or k < 1 or k % 1 ~= 0 then isArray = false; break end
                if k > n then n = k end
            end
            local out = {}
            if isArray then
                for i=1,n do out[#out+1] = enc(v[i]) end
                return "[" .. table.concat(out, ",") .. "]"
            else
                for k,val in pairs(v) do out[#out+1] = esc(k) .. ":" .. enc(val) end
                return "{" .. table.concat(out, ",") .. "}"
            end
        end
        return "null"
    end
    return enc(t)
end

local function jsonDecode(s)
    if not s or s == "" then return nil end
    -- Small self-contained JSON parser so no external Lua module is required.
    local pos, len = 1, #s
    local function skip()
        while pos <= len and s:sub(pos,pos):match("%s") do pos = pos + 1 end
    end
    local function parseString()
        pos = pos + 1 -- opening quote
        local out = {}
        while pos <= len do
            local c = s:sub(pos,pos)
            if c == '"' then pos = pos + 1; return table.concat(out) end
            if c == "\\" then
                pos = pos + 1
                local e = s:sub(pos,pos)
                local map = {['"']='"', ['\\']='\\', ['/']='/', b='\\b', f='\\f', n='\\n', r='\\r', t='\\t'}
                if e == "u" then
                    local hex = s:sub(pos+1,pos+4)
                    local code = tonumber(hex,16)
                    if code then
                        if code < 128 then out[#out+1] = string.char(code)
                        elseif code < 2048 then
                            out[#out+1] = string.char(192 + math.floor(code/64), 128 + (code % 64))
                        else
                            out[#out+1] = string.char(224 + math.floor(code/4096), 128 + (math.floor(code/64)%64), 128 + (code%64))
                        end
                        pos = pos + 5
                    else
                        out[#out+1] = "?"
                        pos = pos + 1
                    end
                else
                    out[#out+1] = map[e] or e
                    pos = pos + 1
                end
            else
                out[#out+1] = c
                pos = pos + 1
            end
        end
        return table.concat(out)
    end
    local parseValue
    local function parseArray()
        pos = pos + 1
        local arr = {}
        skip()
        if s:sub(pos,pos) == "]" then pos = pos + 1; return arr end
        while pos <= len do
            arr[#arr+1] = parseValue()
            skip()
            local c = s:sub(pos,pos)
            pos = pos + 1
            if c == "]" then return arr end
            if c ~= "," then return nil end
            skip()
        end
        return nil
    end
    local function parseObject()
        pos = pos + 1
        local obj = {}
        skip()
        if s:sub(pos,pos) == "}" then pos = pos + 1; return obj end
        while pos <= len do
            if s:sub(pos,pos) ~= '"' then return nil end
            local key = parseString()
            skip()
            if s:sub(pos,pos) ~= ":" then return nil end
            pos = pos + 1
            obj[key] = parseValue()
            skip()
            local c = s:sub(pos,pos)
            pos = pos + 1
            if c == "}" then return obj end
            if c ~= "," then return nil end
            skip()
        end
        return nil
    end
    parseValue = function()
        skip()
        local c = s:sub(pos,pos)
        if c == '"' then return parseString()
        elseif c == "{" then return parseObject()
        elseif c == "[" then return parseArray()
        elseif s:sub(pos,pos+3) == "true" then pos = pos + 4; return true
        elseif s:sub(pos,pos+4) == "false" then pos = pos + 5; return false
        elseif s:sub(pos,pos+3) == "null" then pos = pos + 4; return nil
        else
            local token = s:sub(pos):match("^-?%d+%.?%d*[eE]?[+-]?%d*")
            if token and token ~= "" then pos = pos + #token; return tonumber(token) end
        end
        return nil
    end
    local ok, result = pcall(parseValue)
    if ok and type(result) == "table" then return result end
    return nil
end

local function save()
    writeFile(dataPath, jsonEncode(data))
end

local function pad(n) return string.format("%02d", n) end

local function dateKey(t)
    return os.date("%Y-%m-%d", t)
end

local function weekStart(t)
    local wday = tonumber(os.date("%w", t)) -- Sunday=0
    local offset = (wday + 6) % 7           -- Monday=0
    return os.time({
        year = tonumber(os.date("%Y", t)),
        month = tonumber(os.date("%m", t)),
        day = tonumber(os.date("%d", t)) - offset,
        hour = 12
    })
end

local function rebuildDates()
    local start = weekStart(os.time())
    currentWeek = dateKey(start)
    currentDates = {}
    for i=0,6 do currentDates[i+1] = dateKey(start + i * 86400) end
end

local function ensureWeek()
    if type(data.weeks) ~= "table" then data.weeks = {} end
    if type(data.events) ~= "table" then data.events = {} end
    if type(data.weeks[currentWeek]) ~= "table" then data.weeks[currentWeek] = {} end
end

local function medicationList()
    local meds = settings.medications or {}
    local out = {}

    for _, m in ipairs(meds) do
        -- Existing medications without an active field remain active.
        if m.active ~= false and #out < maxMeds then
            out[#out + 1] = {
                id = tostring(m.id or ("med" .. (#out + 1))),
                name = tostring(m.name or ("Medication " .. (#out + 1))),
                dose = tostring(m.dose or "")
            }
        end
    end

    return out
end

local function activeMedicationCount()
    local count = 0

    for _, m in ipairs(settings.medications or {}) do
        if m.active ~= false then
            count = count + 1
        end
    end

    return count
end

local function findMedicationById(id)
    for _, medication in ipairs(settings.medications or {}) do
        if tostring(medication.id) == tostring(id) then
            return medication 
        end
    end

    return nil
end

local function saveSettings()
    if not writeFile(settingsPath, jsonEncode(settings)) then
        SKIN:Bang("!Log", "ERROR: Could not save settings.json.", "Error")
        return false
    end

    return true
end

local function findEvent(medId, day)
    for i=#data.events,1,-1 do
        local e = data.events[i]
        if e.medicationId == medId and e.date == day and e.undone ~= true then
            return e, i
        end
    end
    return nil, nil
end

local function fmtTime(ts)
    if not ts then return "--:--" end
    local fmt = (settings.timeFormat == "24h") and "%H:%M" or "%I:%M %p"
    local s = os.date(fmt, tonumber(ts))
    if settings.timeFormat ~= "24h" then s = s:gsub("^0", "") end
    return s
end

local function setMeter(name, key, value)
    -- Only update meters that exist in the currently loaded skin.
    if not SKIN:GetMeter(name) then
        return
    end


    SKIN:Bang("!SetOption", name, key, tostring(value))
    SKIN:Bang("!UpdateMeter", name)
end

local function refresh()
    rebuildDates()
    ensureWeek()
    local meds = medicationList()
    local compactMode = SKIN:GetVariable("CompactMode") == "1"
    local today = dateKey(os.time())
    local compactLines = {}
    local takenCount = 0

    for i=1,maxMeds do
        local m = meds[i]
        local visible = m ~= nil
        local prefix = "Med" .. i
        setMeter(prefix .. "Panel", "Hidden", visible and "0" or "1")
        if visible then
            setMeter(prefix .. "Name", "Text", m.name)
            setMeter(prefix .. "Dose", "Text", m.dose)
            setMeter(prefix .. "Name", "Hidden", "0")
            
            setMeter(prefix .. "Dose", "Hidden", (compactMode or m.dose == "") and "1" or "0")
            local event = findEvent(m.id, today)
            local status = event and ("TAKEN  " .. fmtTime(event.timestamp)) or "NOT YET TAKEN"
            setMeter(prefix .. "Today", "Text", status)
            setMeter(prefix .. "Today", "Hidden", "0")
            if event then takenCount = takenCount + 1 end
            compactLines[#compactLines+1] = m.name .. "  |  " .. status
        else
            setMeter(prefix .. "Name", "Hidden", "1")
            setMeter(prefix .. "Dose", "Hidden", "1")
            setMeter(prefix .. "Today", "Hidden", "1")
        end

        if visible then
            for d=1,7 do
                local meter = prefix .. "Day" .. d
                local event = findEvent(m.id, currentDates[d])
                setMeter(meter .. "Mark", "Text", event and "[X]" or "[ ]")
                setMeter(meter .. "Time", "Text", event and fmtTime(event.timestamp) or "--:--")
                setMeter(meter .. "Mark", "Hidden", "0")
                setMeter(meter .. "Time", "Hidden", "0")
            end
        else
            for d=1,7 do
                setMeter(prefix .. "Day" .. d .. "Mark", "Hidden", "1")
                setMeter(prefix .. "Day" .. d .. "Time", "Hidden", "1")
            end
        end
    end

    setMeter("WeekLabel", "Text", "WEEK OF " .. currentWeek)
    setMeter("TodayCount", "Text", tostring(takenCount) .. " / " .. tostring(#meds) .. " TAKEN TODAY")
    setMeter("CompactCount", "Text", tostring(takenCount) .. " / " .. tostring(#meds) .. " TAKEN")
    if compactMode then
    -- Move unused medication meters out of the layout.
    for i=1,maxMeds do
        if meds[i] == nil then
            local prefix = "Med" .. i

            SKIN:Bang("!MoveMeter", 0, 0, prefix .. "Panel")
            SKIN:Bang("!MoveMeter", 0, 0, prefix .. "Name")
            SKIN:Bang("!MoveMeter", 0, 0, prefix .. "Dose")
            SKIN:Bang("!MoveMeter", 0, 0, prefix .. "Today")
        end
    end

    -- Position buttons below the last medication.
    local buttonY = 136 + math.max(0, #meds - 1) * 38

    SKIN:Bang("!MoveMeter", 22, buttonY, "RefreshButton")
    SKIN:Bang("!MoveMeter", 270, buttonY, "ExpandButton")
    SKIN:Bang("!MoveMeter", 105, buttonY, "AddMedicationButton")
end

SKIN:Bang("!UpdateMeter", "*")
SKIN:Bang("!Redraw")
end

function Initialize()
    local resourceDir = SKIN:GetVariable("ResourcePath") or ""
    settingsPath = resourceDir .. "settings.json"
    dataPath = resourceDir .. "data.json"
    SKIN:Bang("!Log", "Medication Tracker resources: " .. resourceDir, "Notice")
    local settingsText = readFile(settingsPath)
    settings = jsonDecode(settingsText or "") or {medications={}, maxMedications=8, timeFormat="12h"}
    if type(settings.medications) ~= "table" then settings.medications = {} end
    maxMeds = tonumber(settings.maxMedications) or 8
    if maxMeds > 8 then maxMeds = 8 end
    local dataText = readFile(dataPath)
    data = jsonDecode(dataText or "") or {version=1, weeks={}, events={}}
    if type(data.weeks) ~= "table" then data.weeks = {} end
    if type(data.events) ~= "table" then data.events = {} end
    if not settingsText then
        SKIN:Bang("!Log", "ERROR: settings.json not found at " .. settingsPath, "Error")
    elseif #settings.medications == 0 then
        SKIN:Bang("!Log", "WARNING: settings.json loaded but no medications were found.", "Warning")
    else
        SKIN:Bang("!Log", "Loaded " .. tostring(#settings.medications) .. " medication(s).", "Notice")
    end
    rebuildDates()
    ensureWeek()
    refresh()
    RefreshManager()
end

function Update()
    return 0
end

function Refresh()
    local s = jsonDecode(readFile(settingsPath) or "")
    if s and type(s.medications) == "table" then
        settings = s
        maxMeds = math.min(tonumber(settings.maxMedications) or 8, 8)
    else
        SKIN:Bang("!Log", "Could not parse settings.json. Check that it is valid JSON.", "Error")
    end
    local d = jsonDecode(readFile(dataPath) or "")
    if d then data = d end
    refresh()
    RefreshManager()
    SKIN:Bang("!Log", "Medication Tracker refreshed.", "Notice")
    return 0
end

function Toggle(medIndex, dayIndex)
    medIndex = tonumber(medIndex)
    dayIndex = tonumber(dayIndex)
    local meds = medicationList()
    local m = meds[medIndex]
    if not m or not currentDates[dayIndex] then return 0 end
    local day = currentDates[dayIndex]
    local existing, idx = findEvent(m.id, day)
    if existing then
        existing.undone = true
        existing.undoneAt = os.time()
    else
        local now = os.time()
        local event = {
            medicationId = m.id,
            medicationName = m.name,
            date = day,
            timestamp = now,
            time = os.date("%Y-%m-%d %H:%M:%S", now)
        }
        data.events[#data.events+1] = event
        if type(data.weeks[currentWeek]) ~= "table" then data.weeks[currentWeek] = {} end
        data.weeks[currentWeek][m.id .. "|" .. day] = now
    end
    save()
    refresh()
    return 0
end

function ResetWeek()
    -- Two-click confirmation avoids accidental clearing from a stray click.
    local now = os.time()
    if resetArmedAt == 0 or (now - resetArmedAt) > 6 then
        resetArmedAt = now
        SKIN:Bang('!Log', 'Click RESET WEEK again within 6 seconds to confirm.', 'Notice')
        return 0
    end
    resetArmedAt = 0
    -- Archive by marking the week reset; events remain intact in the history.
    ensureWeek()
    data.weeks[currentWeek].resetAt = os.time()
    data.weeks[currentWeek].reset = true
    -- Mark active events for this week as undone, preserving the audit trail.
    for _,e in ipairs(data.events) do
        if e.date >= currentWeek and e.date <= currentDates[7] and e.undone ~= true then
            e.undone = true
            e.undoneAt = os.time()
            e.resetBy = "weekly reset"
        end
    end
    save()
    refresh()
    return 0
end

function OpenExpanded()
    SKIN:Bang("!ActivateConfig", "MedicationTracker\\Expanded", "Expanded.ini")
    SKIN:Bang("!DeactivateConfig", "MedicationTracker\\Compact")
    return 0
end

function OpenCompact()
    SKIN:Bang("!ActivateConfig", "MedicationTracker\\Compact", "Compact.ini")
    SKIN:Bang("!DeactivateConfig", "MedicationTracker\\Expanded")
    return 0
end

function AddMedication()
    local name = SKIN:GetVariable("PendingMedicationName") or ""
    local dose = SKIN:GetVariable("PendingMedicationDose") or ""

    -- Remove leading and trailing whitespace.
    name = name:match("^%s*(.-)%s*$")
    dose = dose:match("^%s*(.-)%s*$")

    if name == "" then
        SKIN:Bang("!Log", "Medication name cannot be empty.", "Warning")
        return 0
    end

    -- Enforce the medication limit.
    if activeMedicationCount() >= maxMeds then
        SKIN:Bang("!Log", "Medication limit reached. Maximum: " .. maxMeds, "Warning")
        return 0
    end

    -- Generate a unique medication ID.
    local id
    repeat
        id = "med_" .. tostring(os.time()) .. "_" .. tostring(#settings.medications + 1)
        local exists = false

        for _, medication in ipairs(settings.medications) do
            if medication.id == id then
                exists = true
                break
            end
        end

        if not exists then break end
    until false

    -- Add the new medication.
    settings.medications[#settings.medications + 1] = {
        id = id,
        name = name,
        dose = dose,
        active = true
    }

    -- Save settings.
    if not writeFile(settingsPath, jsonEncode(settings)) then
        table.remove(settings.medications)
        SKIN:Bang("!Log", "ERROR: Could not save settings.json.", "Error")
        return 0
    end

    -- Clear the temporary input variables.
    SKIN:Bang("!SetVariable", "PendingMedicationName", "")
    SKIN:Bang("!SetVariable", "PendingMedicationDose", "")

    SKIN:Bang("!SetVariable", "MedicationEditorMode", "none")

    -- Refresh both views.
    RefreshAll()

    SKIN:Bang("!Log", "Added medication: " .. name, "Notice")
    return 0
end

function StartAddMedication()
    selectedMedicationId = ""
    archiveArmedAt = 0

    SKIN:Bang("!SetVariable", "SelectedMedicationId", "")
    SKIN:Bang("!SetVariable", "MedicationEditorMode", "add")
    SKIN:Bang("!SetVariable", "PendingMedicationName", "")
    SKIN:Bang("!SetVariable", "PendingMedicationDose", "")

    RefreshManager()
    return 0
end

function ApplyMedicationEditor()
    local mode = SKIN:GetVariable("MedicationEditorMode") or "none"

    if mode == "add" then
        return AddMedication()
    elseif mode == "edit" then
        return EditSelectedMedication()
    end

    SKIN:Bang("!Log", "Select a medication or start adding one first.", "Warning")
    return 0
end

function CancelMedicationEditor()
    local medication = findMedicationById(selectedMedicationId)

    SKIN:Bang("!SetVariable", "MedicationEditorMode", "none")

    if medication and medication.active ~= false then
        SKIN:Bang("!SetVariable", "PendingMedicationName", medication.name or "")
        SKIN:Bang("!SetVariable", "PendingMedicationDose", medication.dose or "")
    else
        SKIN:Bang("!SetVariable", "PendingMedicationName", "")
        SKIN:Bang("!SetVariable", "PendingMedicationDose", "")
    end

    RefreshManager()
    return 0
end

function SelectMedication(id)
    local medication = findMedicationById(id)

    if not medication or medication.active == false then
        SKIN:Bang("!Log", "Medication not found or is archived.", "Warning")
        return 0
    end

    selectedMedicationId = tostring(medication.id)
    archiveArmedAt = 0
    SKIN:Bang("!SetVariable", "MedicationEditorMode", "edit")

    -- Populate the management window's edit fields.
    SKIN:Bang("!SetVariable", "SelectedMedicationId", selectedMedicationId)
    SKIN:Bang("!SetVariable", "PendingMedicationName", medication.name or "")
    SKIN:Bang("!SetVariable", "PendingMedicationDose", medication.dose or "")

    SKIN:Bang("!Log", "Selected medication: " .. tostring(medication.name), "Notice")

    return 0
end

function EditSelectedMedication()
    if selectedMedicationId == "" then
        SKIN:Bang("!Log", "Select a medication first.", "Warning")
        return 0
    end

    local medication = findMedicationById(selectedMedicationId)

    if not medication or medication.active == false then
        SKIN:Bang("!Log", "Selected medication is no longer active.", "Warning")
        return 0
    end

    local name = SKIN:GetVariable("PendingMedicationName") or ""
    local dose = SKIN:GetVariable("PendingMedicationDose") or ""

    name = name:match("^%s*(.-)%s*$")
    dose = dose:match("^%s*(.-)%s*$")

    if name == "" then
        SKIN:Bang("!Log", "Medication name cannot be empty.", "Warning")
        return 0
    end

    -- Keep the old values in case saving fails.
    local oldName = medication.name
    local oldDose = medication.dose

    medication.name = name
    medication.dose = dose

    if not saveSettings() then
        medication.name = oldName
        medication.dose = oldDose
        return 0
    end

    RefreshAll()

    SKIN:Bang("!Log", "Updated medication: " .. name, "Notice")
    return 0
end

function ArchiveSelectedMedication()
    if selectedMedicationId == "" then
        SKIN:Bang("!Log", "Select a medication first.", "Warning")
        return 0
    end

    local medication = findMedicationById(selectedMedicationId)

    if not medication or medication.active == false then
        SKIN:Bang("!Log", "Medication not found or already archived.", "Warning")
        return 0
    end

    -- Require a second click within six seconds.
    local now = os.time()

    if archiveArmedAt == 0 or (now - archiveArmedAt) > 6 then
        archiveArmedAt = now

        SKIN:Bang(
            "!Log",
            "Click ARCHIVE again within 6 seconds to confirm.",
            "Warning"
        )

        return 0
    end

    archiveArmedAt = 0

    -- Archive without deleting the medication or its history.
    medication.active = false

    if not saveSettings() then
        medication.active = true
        return 0
    end

    local archivedName = medication.name

    selectedMedicationId = ""
    SKIN:Bang("!SetVariable", "SelectedMedicationId", "")
    SKIN:Bang("!SetVariable", "PendingMedicationName", "")
    SKIN:Bang("!SetVariable", "PendingMedicationDose", "")

    RefreshAll()

    SKIN:Bang("!Log", "Archived medication: " .. tostring(archivedName), "Notice")
    return 0
end

function RestoreMedication(id)
    local medication = findMedicationById(id)

    if not medication then
        SKIN:Bang("!Log", "Medication not found.", "Warning")
        return 0
    end

    if medication.active ~= false then
        SKIN:Bang("!Log", "Medication is already active.", "Notice")
        return 0
    end

    if activeMedicationCount() >= maxMeds then
        SKIN:Bang(
            "!Log",
            "Cannot restore medication. Maximum active medications: " .. maxMeds,
            "Warning"
        )

        return 0
    end

    medication.active = true

    if not saveSettings() then
        medication.active = false
        return 0
    end

    RefreshAll()

    SKIN:Bang("!Log", "Restored medication: " .. tostring(medication.name), "Notice")
    return 0
end

function RefreshManager()
    local active = {}
    local archived = {}

    -- Separate active and archived medications.
    for _, medication in ipairs(settings.medications or {}) do
        if medication.active == false then
            archived[#archived + 1] = medication
        else
            active[#active + 1] = medication
        end
    end

    -- Populate the active medication list.
    for i = 1, maxMeds do
        local meter = "ActiveMed" .. i
        local medication = active[i]

        if medication then
            local name = tostring(medication.name or "Unnamed")
            local dose = tostring(medication.dose or "")
            local id = tostring(medication.id or "")

            local display = name
            if dose ~= "" then
                display = display .. "  -  " .. dose
            end

            setMeter(meter, "Text", display)
            setMeter(meter, "Hidden", "0")

            local action =
                '[!CommandMeasure Tracker "SelectMedication(\'' ..
                id ..
                '\')"][!CommandMeasure Tracker "RefreshManager()"]'

            if SKIN:GetMeter(meter) then
                SKIN:Bang("!SetOption", meter, "LeftMouseUpAction", action)
            end
        else
            setMeter(meter, "Text", "")
            setMeter(meter, "Hidden", "1")

            if SKIN:GetMeter(meter) then
                SKIN:Bang("!SetOption", meter, "LeftMouseUpAction", "")
            end
        end
    end

    -- Calculate archived pages.
    local pageCount = math.max(
        1,
        math.ceil(#archived / archivedPageSize)
    )

    archivedPage = math.max(1, math.min(archivedPage, pageCount))

    local firstIndex = ((archivedPage - 1) * archivedPageSize) + 1

    -- Populate the archived medication list.
    for i = 1, archivedPageSize do
        local meter = "ArchivedMed" .. i
        local medication = archived[firstIndex + i - 1]

        if medication then
            local name = tostring(medication.name or "Unnamed")
            local dose = tostring(medication.dose or "")
            local id = tostring(medication.id or "")

            local display = name
            if dose ~= "" then
                display = display .. "  -  " .. dose
            end

            setMeter(meter, "Text", display)
            setMeter(meter, "Hidden", "0")

            local action =
                '[!CommandMeasure Tracker "RestoreMedication(\'' ..
                id ..
                '\')"]'

            if SKIN:GetMeter(meter) then
                SKIN:Bang("!SetOption", meter, "LeftMouseUpAction", action)
            end
        else
            setMeter(meter, "Text", "")
            setMeter(meter, "Hidden", "1")

            if SKIN:GetMeter(meter) then
                SKIN:Bang("!SetOption", meter, "LeftMouseUpAction", "")
            end
        end
    end

    -- Update the page indicator.
    setMeter(
        "ArchivedPageLabel",
        "Text",
        "PAGE " .. archivedPage .. " / " .. pageCount
    )

    -- Update the selected medication label.
    local selected = findMedicationById(selectedMedicationId)

    if selected and selected.active ~= false then
        setMeter(
            "SelectedMedicationLabel",
            "Text",
            "SELECTED: " .. tostring(selected.name or "Unnamed")
        )
    else
        setMeter("SelectedMedicationLabel", "Text", "NO MEDICATION SELECTED")
    end

    -- Update the medication editor fields.
    local editorMode = SKIN:GetVariable("MedicationEditorMode") or "none"

    local pendingName = SKIN:GetVariable("PendingMedicationName") or ""
    local pendingDose = SKIN:GetVariable("PendingMedicationDose") or ""

    if pendingName == "" then
        pendingName = "Click to enter medication name"
    end

    if pendingDose == "" then
        pendingDose = "Click to enter medication dose"
    end

    setMeter("MedicationNameValue", "Text", pendingName)
    setMeter("MedicationDoseValue", "Text", pendingDose)

    SKIN:Bang("!UpdateMeter", "*")
    SKIN:Bang("!Redraw")

    return 0
end

function PreviousArchivedPage()
    archivedPage = math.max(1, archivedPage - 1)
    RefreshManager()
    return 0
end

function NextArchivedPage()
    archivedPage = archivedPage + 1
    RefreshManager()
    return 0
end

function RefreshAll()
    Refresh()

    SKIN:Bang('!Refresh', 'MedicationTracker\\Compact')
    SKIN:Bang('!Refresh', 'MedicationTracker\\Expanded')
    SKIN:Bang('!Refresh', 'MedicationTracker\\Manage')

    return 0
end
