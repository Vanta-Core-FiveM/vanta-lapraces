-- vanta-lapraces client: the races page (/races), the track editor and the race itself. The server records
-- every checkpoint, runs the race and keeps the times; this side draws the gates, the HUD and the countdown,
-- and says when the car passes the next checkpoint.

Core = exports['vanta-core']:GetCoreObject()
RegisterNetEvent('Vanta:Client:UpdateObject', function() Core = exports['vanta-core']:GetCoreObject() end)

local PILE = joaat('prop_offroad_tyres02')
local pageOpen = false

local function ui(action, data) SendNUIMessage({ action = action, data = data }) end
local function notify(key, kind, subs, length) Core.Functions.Notify(Lang:t(key, subs), kind, length) end

local function loadModel(model)
    if HasModelLoaded(model) then return true end
    RequestModel(model)
    local timeout = GetGameTimer() + 5000
    while not HasModelLoaded(model) and GetGameTimer() < timeout do Wait(10) end
    return HasModelLoaded(model)
end

-- ── Gates (tyre piles and blips) ───────────────────────────────────────────

local gates = {} -- { left, right, blip }

local function clearGates()
    for _, g in ipairs(gates) do
        if g.left and DoesEntityExist(g.left) then DeleteObject(g.left) end
        if g.right and DoesEntityExist(g.right) then DeleteObject(g.right) end
        if g.blip and DoesBlipExist(g.blip) then RemoveBlip(g.blip) end
    end
    gates = {}
end

local function pile(c)
    local obj = CreateObject(PILE, c.x, c.y, c.z, false, false, false)
    PlaceObjectOnGroundProperly(obj)
    FreezeEntityPosition(obj, true)
    return obj
end

local function drawGates(checkpoints, scale)
    clearGates()
    if not loadModel(PILE) then return end
    for i, cp in ipairs(checkpoints or {}) do
        local blip = AddBlipForCoord(cp.coords.x, cp.coords.y, cp.coords.z)
        SetBlipSprite(blip, 1)
        SetBlipDisplay(blip, 4)
        SetBlipScale(blip, scale or 0.6)
        SetBlipAsShortRange(blip, true)
        SetBlipColour(blip, 26)
        ShowNumberOnBlip(blip, i)
        BeginTextCommandSetBlipName('STRING')
        AddTextComponentSubstringPlayerName(Lang:t('info.checkpoint', { number = i }))
        EndTextCommandSetBlipName(blip)
        gates[i] = { left = pile(cp.offset.left), right = pile(cp.offset.right), blip = blip }
    end
    SetModelAsNoLongerNeeded(PILE)
end

local function drawText3D(x, y, z, text)
    SetTextScale(0.35, 0.35)
    SetTextFont(4)
    SetTextProportional(true)
    SetTextColour(255, 255, 255, 215)
    BeginTextCommandDisplayText('STRING')
    SetTextCentre(true)
    AddTextComponentSubstringPlayerName(text)
    SetDrawOrigin(x, y, z, 0)
    EndTextCommandDisplayText(0.0, 0.0)
    ClearDrawOrigin()
end

-- ── Editor ─────────────────────────────────────────────────────────────────

local Editor = { active = false, name = nil, checkpoints = {}, tire = Config.TireDistance.default, confirm = false }

local function editorHud()
    ui('editor', Editor.active and { name = Editor.name, count = #Editor.checkpoints, tire = Editor.tire, min = Config.MinCheckpoints } or false)
end

local function stopEditor()
    Editor.active = false
    Editor.checkpoints = {}
    clearGates()
    editorHud()
end

local function editorUpdate(list)
    if not list then return end
    Editor.checkpoints = list
    drawGates(list, 0.8)
    editorHud()
end

RegisterNetEvent('qb-lapraces:client:StartRaceEditor', function(raceName, checkpoints)
    if Editor.active then return notify('error.already_editing', 'error') end
    Editor.active, Editor.name, Editor.confirm = true, raceName, false
    editorUpdate(checkpoints or {})
    CreateThread(function()
        while Editor.active do
            local ped = PlayerPedId()
            local veh = GetVehiclePedIsIn(ped, false)
            if veh ~= 0 then
                local l = GetOffsetFromEntityInWorldCoords(veh, -Editor.tire, 0.0, 0.0)
                local r = GetOffsetFromEntityInWorldCoords(veh, Editor.tire, 0.0, 0.0)
                drawText3D(l.x, l.y, l.z, Lang:t('info.gate_left'))
                drawText3D(r.x, r.y, r.z, Lang:t('info.gate_right'))
                if IsControlJustPressed(0, 161) or IsDisabledControlJustPressed(0, 161) then   -- 7
                    editorUpdate(Core.Functions.TriggerCallback('vanta-lapraces:server:EditorAdd', Editor.tire))
                end
                if IsControlJustPressed(0, 162) or IsDisabledControlJustPressed(0, 162) then   -- 8
                    editorUpdate(Core.Functions.TriggerCallback('vanta-lapraces:server:EditorDelete'))
                end
                if IsControlJustPressed(0, 40) or IsDisabledControlJustPressed(0, 40) then     -- ]
                    Editor.tire = math.min(Config.TireDistance.max, Editor.tire + 1.0)
                    editorHud()
                end
                if IsControlJustPressed(0, 39) or IsDisabledControlJustPressed(0, 39) then     -- [
                    Editor.tire = math.max(Config.TireDistance.min, Editor.tire - 1.0)
                    editorHud()
                end
                if IsControlJustPressed(0, 311) or IsDisabledControlJustPressed(0, 311) then   -- K
                    if #Editor.checkpoints >= Config.MinCheckpoints then
                        TriggerServerEvent('vanta-lapraces:server:EditorSave')
                        stopEditor()
                    else
                        notify('error.need_checkpoints', 'error', { amount = Config.MinCheckpoints })
                    end
                end
            else
                local c = GetEntityCoords(ped)
                drawText3D(c.x, c.y, c.z, Lang:t('error.need_vehicle'))
            end
            if IsControlJustPressed(0, 163) or IsDisabledControlJustPressed(0, 163) then       -- 9
                if not Editor.confirm then
                    Editor.confirm = true
                    notify('info.confirm_cancel', 'error', nil, 5000)
                else
                    TriggerServerEvent('vanta-lapraces:server:EditorCancel')
                    stopEditor()
                    notify('info.editor_cancelled', 'error')
                end
            end
            Wait(0)
        end
    end)
end)

-- ── Racing ─────────────────────────────────────────────────────────────────

local Race = { id = nil }

local function raceHud()
    if not Race.id then return ui('race', false) end
    ui('race', {
        name = Race.name, checkpoint = Race.next and (Race.next - 1) or 1, total = #Race.checkpoints, lap = Race.lap, laps = Race.laps,
        started = Race.started, lapTime = Race.started and (GetGameTimer() - Race.lapStart) or 0,
        total_time = Race.started and (GetGameTimer() - Race.startAt) or 0, best = Race.best,
    })
end

local function leaveRace()
    if Race.id then FreezeEntityPosition(GetVehiclePedIsIn(PlayerPedId(), false), false) end
    Race = { id = nil }
    clearGates()
    raceHud()
end

local function setTarget(index)
    for i, g in ipairs(gates) do
        if g.blip and DoesBlipExist(g.blip) then SetBlipScale(g.blip, i == index and 1.0 or 0.6) end
    end
    local cp = Race.checkpoints[index]
    if cp then SetNewWaypoint(cp.coords.x, cp.coords.y) end
end

RegisterNetEvent('qb-lapraces:client:JoinRace', function(data, laps)
    if Race.id then return end
    Race = { id = data.RaceId, name = data.RaceName, checkpoints = data.Checkpoints, laps = laps, lap = 1, next = 2, started = false, best = nil }
    drawGates(Race.checkpoints, 0.6)
    raceHud()
    CreateThread(function()
        local hudAt = 0
        while Race.id == data.RaceId do
            if not Race.started then -- a marker on the start line while waiting
                local cp = Race.checkpoints[1]
                DrawMarker(4, cp.coords.x, cp.coords.y, cp.coords.z + 1.5, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.9, 1.5, 1.5, 255, 255, 255, 255, false, true, 2, false, nil, nil, false)
            end
            if GetGameTimer() - hudAt >= 100 then -- the HUD ten times a second
                hudAt = GetGameTimer()
                raceHud()
            end
            Wait(Race.started and 100 or 0)
        end
    end)
end)

RegisterNetEvent('qb-lapraces:client:LeaveRace', function() leaveRace() end)

RegisterNetEvent('qb-lapraces:client:RaceCountdown', function(seconds)
    if not Race.id then return end
    local id = Race.id
    local veh = GetVehiclePedIsIn(PlayerPedId(), false)
    FreezeEntityPosition(veh, true)
    for left = (tonumber(seconds) or 10), 1, -1 do
        if Race.id ~= id then FreezeEntityPosition(veh, false) return end
        if left == 10 or left <= 5 then
            Core.Functions.Notify(left == 10 and Lang:t('info.starts_in', { seconds = left }) or tostring(left), 'error', 800)
            PlaySoundFrontend(-1, 'slow', 'SHORT_PLAYER_SWITCH_SOUND_SET', true)
        end
        Wait(1000)
    end
    FreezeEntityPosition(veh, false)
    if Race.id ~= id then return end
    Race.started, Race.startAt, Race.lapStart = true, GetGameTimer(), GetGameTimer()
    notify('info.go', 'success', nil, 1000)
    setTarget(Race.next)
end)

-- The server's answer to a checkpoint: where to go next, the lap, and whether we're done
RegisterNetEvent('vanta-lapraces:client:Progress', function(state)
    if not Race.id then return end
    Race.pending = nil
    if state.dq then return end
    if state.lap ~= Race.lap then Race.lapStart = GetGameTimer() end
    Race.next, Race.lap, Race.best = state.next, state.lap, state.best
    PlaySoundFrontend(-1, 'SELECT', 'HUD_FRONTEND_DEFAULT_SOUNDSET', true)
    if state.finished then
        notify('success.finished', 'success', { time = ('%.2f'):format((state.total or 0) / 1000), place = state.place or '?' }, 6000)
        leaveRace()
    else
        setTarget(Race.next)
    end
end)

local function gateSize(cp)
    local l, r = cp.offset.left, cp.offset.right
    return #(vector3(l.x, l.y, l.z) - vector3(r.x, r.y, r.z)) > 20.0 and 12.5 or 7.5
end

-- Passing the next checkpoint: tell the server once, then wait for its answer
CreateThread(function()
    while true do
        if Race.id and Race.started and Race.next then
            local cp = Race.checkpoints[Race.next]
            local here = GetEntityCoords(PlayerPedId())
            if cp and (not Race.pending or GetGameTimer() - Race.pending > 2000)
                and #(here - vector3(cp.coords.x, cp.coords.y, cp.coords.z)) < gateSize(cp) then
                Race.pending = GetGameTimer()
                TriggerServerEvent('vanta-lapraces:server:Checkpoint', Race.id, Race.next)
            end
            Wait(0)
        else
            Wait(500)
        end
    end
end)

exports('IsInEditor', function() return Editor.active end)
exports('IsInRace', function() return Race.id ~= nil end)

-- ── The races page ─────────────────────────────────────────────────────────

local function openPage()
    if pageOpen then return end
    local data = Core.Functions.TriggerCallback('vanta-lapraces:server:Overview')
    if not data then return end
    pageOpen = true
    SetNuiFocus(true, true)
    ui('open', data)
end

local function closePage()
    pageOpen = false
    SetNuiFocus(false, false)
    ui('close')
end

RegisterCommand('races', openPage, false)
RegisterNetEvent('vanta-lapraces:client:OpenMenu', openPage)

RegisterNUICallback('action', function(data, cb)
    if not pageOpen or type(data) ~= 'table' then return cb({}) end
    local ok = Core.Functions.TriggerCallback('vanta-lapraces:server:Action', data.action, data)
    if ok and data.action == 'create' or ok and data.action == 'edit' then closePage() return cb({ closed = true }) end
    cb({ ok = ok, data = Core.Functions.TriggerCallback('vanta-lapraces:server:Overview') })
end)

RegisterNUICallback('close', function(_, cb) closePage() cb('ok') end)
RegisterNUICallback('vantaAccent', function(_, cb) cb({ accent = exports['vanta-core']:GetUIAccent() }) end)

RegisterNetEvent('vanta-lapraces:client:Refresh', function()
    if not pageOpen then return end
    ui('update', Core.Functions.TriggerCallback('vanta-lapraces:server:Overview'))
end)

RegisterNetEvent('Vanta:Client:OnPlayerUnload', function()
    if Editor.active then stopEditor() end
    leaveRace()
end)

AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() then return end
    clearGates()
    if pageOpen then SetNuiFocus(false, false) end
    if Race.id then FreezeEntityPosition(GetVehiclePedIsIn(PlayerPedId(), false), false) end
end)
