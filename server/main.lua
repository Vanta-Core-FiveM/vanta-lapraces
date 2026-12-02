-- vanta-lapraces server. Tracks (their checkpoints) live here and in the database; races are run here.
-- Checkpoints are recorded from the creator's real position, entry fees and prizes are handled here, and every
-- checkpoint a racer reports is checked: in order, at the checkpoint, and not impossibly fast. Lap times are
-- the server's clock.

Core = exports['vanta-core']:GetCoreObject()

local Server = {}
LapServer = Server -- for the tests

local Tracks = {}    -- [raceid] = { RaceId, RaceName, Checkpoints, Records, Creator, Distance, LastLeaderboard }
local Lobbies = {}   -- [raceid] = open or running race on that track
local Editors = {}   -- [src] = { name, checkpoints, editing = raceid|nil }
local lastAction = {} -- [src] = ms

local function now() return GetGameTimer() end

local function notify(src, key, kind, subs)
    if not src then return end
    Core.Functions.Notify(src, Lang:t(key, subs), kind or 'primary')
end

local function v3(c) return vector3(c.x + 0.0, c.y + 0.0, c.z + 0.0) end

local function citizenid(src)
    local Player = Core.Functions.GetPlayer(src)
    return Player and Player.PlayerData.citizenid, Player
end

local function name(Player)
    local c = Player and Player.PlayerData.charinfo or {}
    return { c.firstname or '?', c.lastname or '' }
end

local function pos(src)
    local ped = GetPlayerPed(src)
    if not ped or ped == 0 then return nil end
    return GetEntityCoords(ped)
end

local function vehicleOf(src)
    local ped = GetPlayerPed(src)
    if not ped or ped == 0 then return 0 end
    local veh = GetVehiclePedIsIn(ped, false)
    if veh ~= 0 and GetPedInVehicleSeat(veh, -1) ~= ped then return 0 end -- the driver only
    return veh
end

local function limited(src, ms)
    local t = now()
    if lastAction[src] and t - lastAction[src] < (ms or 500) then return true end
    lastAction[src] = t
    return false
end

local function isAdmin(src) return Core.Functions.HasPermission(src, { 'god', 'admin' }) == true end

--- May this player create tracks?
function Server.CanCreate(src)
    local cid = citizenid(src)
    if not cid then return false end
    if Config.AnyoneCanCreate or isAdmin(src) then return true end
    for _, c in ipairs(Config.WhitelistedCreators) do if c == cid then return true end end
    return false
end

--- May this player edit or delete this track? Only its creator, or an admin.
function Server.CanEdit(src, track)
    local cid = citizenid(src)
    return track ~= nil and cid ~= nil and (track.Creator == cid or isAdmin(src))
end

local function cleanName(value)
    if type(value) ~= 'string' then return nil end
    value = value:gsub('[%c<>]', ''):gsub('^%s+', ''):gsub('%s+$', '')
    if #value < 1 or #value > Config.NameLength then return nil end
    return value
end

local function nameTaken(raceName, except)
    for id, t in pairs(Tracks) do
        if id ~= except and t.RaceName:lower() == raceName:lower() then return true end
    end
    return false
end

local function trackDistance(cps)
    local d = 0
    for i = 2, #cps do d = d + #(v3(cps[i - 1].coords) - v3(cps[i].coords)) end
    return math.ceil(d)
end

local function newRaceId()
    local id
    repeat id = 'LR-' .. math.random(1111, 9999) until not Tracks[id]
    return id
end

-- ── What clients see ───────────────────────────────────────────────────────

local function lobbyPublic(l)
    local racers = {}
    for _, r in pairs(l.Racers) do
        racers[#racers + 1] = { name = r.name, finished = r.finished, dnf = r.dnf, place = r.place }
    end
    return { RaceId = l.RaceId, Laps = l.Laps, BuyIn = l.BuyIn, Pot = l.Pot, Started = l.Started, Host = l.HostName, Racers = racers }
end

function Server.Overview(src)
    local cid = citizenid(src)
    local tracks, open = {}, {}
    for id, t in pairs(Tracks) do
        tracks[#tracks + 1] = { RaceId = id, RaceName = t.RaceName, Distance = t.Distance, Checkpoints = #t.Checkpoints,
            Records = t.Records, CreatorName = t.CreatorName, CanEdit = Server.CanEdit(src, t), LastLeaderboard = t.LastLeaderboard,
            Lobby = Lobbies[id] and lobbyPublic(Lobbies[id]) or nil,
            Mine = Lobbies[id] and Lobbies[id].Racers[cid] ~= nil or false,
            Hosting = Lobbies[id] and Lobbies[id].Host == cid or false }
        if Lobbies[id] then open[#open + 1] = id end
    end
    table.sort(tracks, function(a, b) return a.RaceName:lower() < b.RaceName:lower() end)
    return { Tracks = tracks, CanCreate = Server.CanCreate(src), SetupAllowed = Config.RaceSetupAllowed,
        MaxLaps = Config.MaxLaps, MaxBuyIn = Config.MaxBuyIn, Open = #open }
end

local function refresh() TriggerClientEvent('vanta-lapraces:client:Refresh', -1) TriggerClientEvent('qb-phone:client:UpdateLapraces', -1) end

-- ── Loading and saving tracks ──────────────────────────────────────────────

CreateThread(function()
    local ok, err = exports['vanta-core']:ExecuteSqlFile(GetCurrentResourceName(), 'vanta-lapraces.sql')
    if not ok then print(('^1vanta-lapraces: database setup failed: %s^0'):format(tostring(err))) return end
    for _, row in ipairs(MySQL.query.await('SELECT name, checkpoints, records, creator, distance, raceid FROM lapraces') or {}) do
        local cps = json.decode(row.checkpoints or '[]')
        if row.raceid and type(cps) == 'table' and #cps >= 2 then
            Tracks[row.raceid] = { RaceId = row.raceid, RaceName = row.name or row.raceid, Checkpoints = cps,
                Records = json.decode(row.records or 'null') or {}, Creator = row.creator, Distance = row.distance or trackDistance(cps),
                LastLeaderboard = {} }
        end
    end
end)

-- ── Track editor: the server records each checkpoint where the creator really is ──

function Server.StartEditor(src, raceName, editId)
    if not Server.CanCreate(src) and not editId then notify(src, 'error.not_authorized', 'error') return nil end
    if Editors[src] then notify(src, 'error.already_editing', 'error') return nil end
    local checkpoints = {}
    if editId then
        local t = Tracks[editId]
        if not Server.CanEdit(src, t) then notify(src, 'error.not_authorized', 'error') return nil end
        if Lobbies[editId] then notify(src, 'error.race_open', 'error') return nil end
        raceName = t.RaceName
        for i, cp in ipairs(t.Checkpoints) do checkpoints[i] = cp end
    else
        raceName = cleanName(raceName)
        if not raceName then notify(src, 'error.bad_name', 'error') return nil end
        if nameTaken(raceName) then notify(src, 'error.name_taken', 'error') return nil end
    end
    Editors[src] = { name = raceName, checkpoints = checkpoints, editing = editId }
    TriggerClientEvent('qb-lapraces:client:StartRaceEditor', src, raceName, checkpoints)
    return true
end

--- Adds a checkpoint at the creator's vehicle, with gates `tire` metres to each side (from its heading).
function Server.EditorAdd(src, tire)
    local e = Editors[src]
    local veh = vehicleOf(src)
    if not e or veh == 0 then return nil end
    if #e.checkpoints >= Config.MaxCheckpoints then notify(src, 'error.too_many_checkpoints', 'error') return e.checkpoints end
    tire = math.max(Config.TireDistance.min, math.min(Config.TireDistance.max, tonumber(tire) or Config.TireDistance.default))
    local p = GetEntityCoords(veh)
    local last = e.checkpoints[#e.checkpoints]
    if last and #(p - v3(last.coords)) < Config.MinCheckpointGap then notify(src, 'error.too_close', 'error') return e.checkpoints end
    local h = math.rad(GetEntityHeading(veh))
    local rx, ry = math.cos(h), math.sin(h) -- the vehicle's right-hand side
    e.checkpoints[#e.checkpoints + 1] = {
        coords = { x = p.x, y = p.y, z = p.z },
        offset = {
            left = { x = p.x - rx * tire, y = p.y - ry * tire, z = p.z },
            right = { x = p.x + rx * tire, y = p.y + ry * tire, z = p.z },
        },
    }
    return e.checkpoints
end

--- Removes the checkpoint closest to the creator.
function Server.EditorDelete(src)
    local e = Editors[src]
    local here = pos(src)
    if not e or not here or #e.checkpoints == 0 then return e and e.checkpoints or nil end
    local best, bestD
    for i, cp in ipairs(e.checkpoints) do
        local d = #(here - v3(cp.coords))
        if not bestD or d < bestD then best, bestD = i, d end
    end
    table.remove(e.checkpoints, best)
    return e.checkpoints
end

function Server.EditorCancel(src) Editors[src] = nil end

--- Saves the track (a new one, or over the one being edited).
function Server.EditorSave(src)
    local e = Editors[src]
    local cid = citizenid(src)
    if not e or not cid then return false end
    if #e.checkpoints < Config.MinCheckpoints then notify(src, 'error.need_checkpoints', 'error', { amount = Config.MinCheckpoints }) return false end
    local distance = trackDistance(e.checkpoints)
    if e.editing then
        local t = Tracks[e.editing]
        if not Server.CanEdit(src, t) or Lobbies[e.editing] then Editors[src] = nil return false end
        t.Checkpoints, t.Distance, t.Records = e.checkpoints, distance, {} -- a changed track starts without a record
        MySQL.update.await('UPDATE lapraces SET checkpoints = ?, distance = ?, records = ? WHERE raceid = ?', { json.encode(t.Checkpoints), distance, '[]', t.RaceId })
    else
        if nameTaken(e.name) then notify(src, 'error.name_taken', 'error') return false end
        local id = newRaceId()
        local n = name(Core.Functions.GetPlayer(src))
        Tracks[id] = { RaceId = id, RaceName = e.name, Checkpoints = e.checkpoints, Records = {}, Creator = cid, CreatorName = n[1] .. ' ' .. n[2],
            Distance = distance, LastLeaderboard = {} }
        MySQL.insert.await('INSERT INTO lapraces (name, checkpoints, records, creator, distance, raceid) VALUES (?, ?, ?, ?, ?, ?)',
            { e.name, json.encode(e.checkpoints), '[]', cid, distance, id })
    end
    Editors[src] = nil
    notify(src, 'success.race_saved', 'success', { name = e.name })
    refresh()
    return true
end

--- Deletes a track: its creator or an admin, and not while a race is open on it.
function Server.DeleteTrack(src, raceid)
    local t = Tracks[raceid]
    if not Server.CanEdit(src, t) then notify(src, 'error.not_authorized', 'error') return false end
    if Lobbies[raceid] then notify(src, 'error.race_open', 'error') return false end
    Tracks[raceid] = nil
    MySQL.query.await('DELETE FROM lapraces WHERE raceid = ?', { raceid })
    notify(src, 'success.race_deleted', 'success', { name = t.RaceName })
    refresh()
    return true
end

-- ── Money ──────────────────────────────────────────────────────────────────

--- Pays a character (online or not) from server-side amounts only.
local function pay(cid, amount, reason)
    if amount <= 0 then return end
    local Player = Core.Functions.GetPlayerByCitizenId(cid)
    if Player then
        Player.Functions.AddMoney(Config.FeeAccount, amount, reason)
    else
        local Offline = Core.Functions.GetOfflinePlayerByCitizenId(cid)
        if Offline then
            Offline.Functions.AddMoney(Config.FeeAccount, amount, reason)
            Offline.Functions.Save()
        end
    end
end

-- ── Races ──────────────────────────────────────────────────────────────────

local function racerOf(src)
    local cid = citizenid(src)
    if not cid then return nil end
    for id, l in pairs(Lobbies) do
        if l.Racers[cid] then return l, l.Racers[cid], id end
    end
end

local function close(l)
    Lobbies[l.RaceId] = nil
    for _, r in pairs(l.Racers) do
        if r.src and GetPlayerPed(r.src) ~= 0 then TriggerClientEvent('qb-lapraces:client:LeaveRace', r.src, l.RaceId) end
    end
    refresh()
end

--- Cancels a race: every entry fee goes back.
function Server.Cancel(l, src)
    for cid, r in pairs(l.Racers) do
        pay(cid, r.paid or 0, 'vanta-lapraces:refund')
        notify(r.src, 'info.race_cancelled', 'error')
    end
    l.Pot = 0
    close(l)
    if src then notify(src, 'info.race_cancelled', 'success') end
end

--- Ends a running race: prizes for the finishers, by place, from the pot; everyone else a DNF.
function Server.End(l)
    if l.ended then return end
    l.ended = true
    local t = Tracks[l.RaceId]
    local board, finishers = {}, {}
    for _, r in pairs(l.Racers) do
        if r.finished then finishers[#finishers + 1] = r end
    end
    table.sort(finishers, function(a, b) return a.place < b.place end)
    local pot = math.floor(l.Pot * (1 - Config.HouseCut))
    local shares, used = {}, 0
    for i = 1, math.min(#finishers, #Config.Prizes) do shares[i] = Config.Prizes[i] used = used + Config.Prizes[i] end
    for i, r in ipairs(finishers) do
        local prize = shares[i] and used > 0 and math.floor(pot * shares[i] / used) or 0
        r.prize = prize
        pay(r.cid, prize, 'vanta-lapraces:prize')
        if prize > 0 then notify(r.src, 'success.prize', 'success', { place = i, amount = prize }) end
        board[#board + 1] = { Holder = r.name, TotalTime = r.total / 1000, BestLap = r.best / 1000, Place = i }
    end
    for _, r in pairs(l.Racers) do
        if not r.finished then board[#board + 1] = { Holder = r.name, TotalTime = 'DNF', BestLap = 'DNF' } end
    end
    if t then t.LastLeaderboard = board end
    close(l)
end

local function everyoneDone(l)
    for _, r in pairs(l.Racers) do if not r.finished and not r.dnf then return false end end
    return true
end

--- Opens a race on a track. Any player can host (while setup is allowed); laps and entry fee are checked.
function Server.Setup(src, raceid, laps, buyIn)
    local cid, Player = citizenid(src)
    local t = Tracks[raceid]
    if not cid or not t then notify(src, 'error.race_not_exist', 'error') return false end
    if not Config.RaceSetupAllowed then notify(src, 'error.setup_off', 'error') return false end
    if Lobbies[raceid] then notify(src, 'error.race_open', 'error') return false end
    for _, l in pairs(Lobbies) do if l.Host == cid then notify(src, 'error.already_hosting', 'error') return false end end
    laps = math.tointeger(tonumber(laps))
    buyIn = math.tointeger(tonumber(buyIn or 0))
    if not laps or laps < 0 or laps > Config.MaxLaps then notify(src, 'error.bad_laps', 'error', { max = Config.MaxLaps }) return false end
    if not buyIn or buyIn < 0 or buyIn > Config.MaxBuyIn then notify(src, 'error.bad_buyin', 'error', { max = Config.MaxBuyIn }) return false end
    local l = { RaceId = raceid, Host = cid, HostName = name(Player)[1] .. ' ' .. name(Player)[2], Laps = laps, BuyIn = buyIn, Pot = 0,
        Racers = {}, Started = false, CreatedAt = now() }
    Lobbies[raceid] = l
    SetTimeout(Config.LobbyTimeout * 60000, function()
        if Lobbies[raceid] == l and not l.Started then Server.Cancel(l) end
    end)
    refresh()
    return true
end

--- Joins an open race: near the start, not in another race, entry fee paid.
function Server.Join(src, raceid)
    local cid, Player = citizenid(src)
    local l = Lobbies[raceid]
    local t = Tracks[raceid]
    if not cid or not l or not t then notify(src, 'error.race_not_exist', 'error') return false end
    if l.Started then notify(src, 'error.race_running', 'error') return false end
    if racerOf(src) then notify(src, 'error.already_in_race', 'error') return false end
    local here = pos(src)
    if not here or #(here - v3(t.Checkpoints[1].coords)) > Config.JoinDistance then notify(src, 'error.too_far_start', 'error') return false end
    if l.BuyIn > 0 and not Player.Functions.RemoveMoney(Config.FeeAccount, l.BuyIn, 'vanta-lapraces:entry') then
        notify(src, 'error.no_money', 'error', { amount = l.BuyIn }) return false
    end
    l.Pot = l.Pot + l.BuyIn
    l.Racers[cid] = { cid = cid, src = src, name = name(Player), paid = l.BuyIn, next = 2, lap = 1, finished = false, dnf = false }
    TriggerClientEvent('qb-lapraces:client:JoinRace', src, { RaceId = raceid, RaceName = t.RaceName, Checkpoints = t.Checkpoints }, l.Laps)
    local host = Core.Functions.GetPlayerByCitizenId(l.Host)
    if host and host.PlayerData.source ~= src then notify(host.PlayerData.source, 'info.racer_joined', 'primary', { name = l.Racers[cid].name[1] }) end
    refresh()
    return true
end

--- Leaves: before the start the fee comes back; after it, it's a DNF.
function Server.Leave(src)
    local l, r = racerOf(src)
    if not l then return false end
    if not l.Started then
        l.Racers[r.cid] = nil
        l.Pot = l.Pot - (r.paid or 0)
        pay(r.cid, r.paid or 0, 'vanta-lapraces:refund')
    else
        r.dnf = true
    end
    TriggerClientEvent('qb-lapraces:client:LeaveRace', src, l.RaceId)
    if l.Started and everyoneDone(l) then Server.End(l) else refresh() end
    return true
end

--- Starts the countdown: the host (or an admin). Racers who wandered off are taken out and refunded.
function Server.Start(src, raceid)
    local cid = citizenid(src)
    local l = Lobbies[raceid]
    local t = Tracks[raceid]
    if not l or not t then notify(src, 'error.race_not_exist', 'error') return false end
    if l.Host ~= cid and not isAdmin(src) then notify(src, 'error.not_host', 'error') return false end
    if l.Started then return false end
    local start = v3(t.Checkpoints[1].coords)
    for rcid, r in pairs(l.Racers) do
        local p = pos(r.src)
        if not p or #(p - start) > Config.JoinDistance then
            l.Racers[rcid] = nil
            l.Pot = l.Pot - (r.paid or 0)
            pay(rcid, r.paid or 0, 'vanta-lapraces:refund')
            notify(r.src, 'error.too_far_start', 'error')
            if p then TriggerClientEvent('qb-lapraces:client:LeaveRace', r.src, raceid) end
        end
    end
    if not next(l.Racers) then Server.Cancel(l) return false end
    l.Started = true
    l.StartAt = now() + Config.CountdownSeconds * 1000
    for _, r in pairs(l.Racers) do
        r.last, r.lastIndex, r.lapStart = l.StartAt, 1, l.StartAt
        TriggerClientEvent('qb-lapraces:client:RaceCountdown', r.src, Config.CountdownSeconds)
    end
    SetTimeout((Config.CountdownSeconds + Config.RaceTimeout * 60) * 1000, function()
        if Lobbies[raceid] == l then Server.End(l) end
    end)
    refresh()
    return true
end

local function finish(l, r, t)
    r.finished = true
    r.total = t - l.StartAt
    local place = 1
    for _, o in pairs(l.Racers) do if o ~= r and o.finished then place = place + 1 end end
    r.place = place
    local track = Tracks[l.RaceId]
    r.best = r.best or r.total -- a sprint: the whole race is the lap
    local best = r.best
    if track and (not track.Records.Time or best / 1000 < track.Records.Time) then
        track.Records = { Time = best / 1000, Holder = r.name }
        MySQL.update.await('UPDATE lapraces SET records = ? WHERE raceid = ?', { json.encode(track.Records), l.RaceId })
        notify(r.src, 'success.new_record', 'success', { name = track.RaceName, time = ('%.2f'):format(best / 1000) })
    end
    for _, o in pairs(l.Racers) do notify(o.src, 'info.racer_finished', 'primary', { name = r.name[1], place = place }) end
    if everyoneDone(l) then Server.End(l) end
end

--- A racer reports passing checkpoint `index`. Returns the racer's state, or nil if it doesn't count.
function Server.Checkpoint(src, raceid, index)
    local l, r = racerOf(src)
    if not l or l.RaceId ~= raceid or not l.Started or r.finished or r.dnf then return nil end
    local t = now()
    if t < l.StartAt then return nil end            -- jumped the start
    if index ~= r.next then return nil end           -- out of order, or skipped one
    local track = Tracks[raceid]
    local cps = track.Checkpoints
    local cp = cps[index]
    local here = pos(src)
    if not cp or not here or vehicleOf(src) == 0 or #(here - v3(cp.coords)) > Config.CheckpointRadius then return nil end
    -- the fastest anyone can get there: straight-line distance at Config.MaxSpeed
    local d = #(v3(cps[r.lastIndex].coords) - v3(cp.coords))
    local fastest = math.max(Config.MinSegmentTime, d / Config.MaxSpeed * 1000)
    if t - r.last < fastest then
        r.dnf, r.dq = true, true
        notify(src, 'error.disqualified', 'error')
        TriggerClientEvent('qb-lapraces:client:LeaveRace', src, raceid)
        if everyoneDone(l) then Server.End(l) end
        return { dq = true }
    end
    r.last, r.lastIndex = t, index
    local n = #cps
    if l.Laps == 0 then
        if index == n then finish(l, r, t) else r.next = index + 1 end
    elseif index == 1 then
        local lap = t - r.lapStart
        r.best = r.best and math.min(r.best, lap) or lap
        r.lapStart = t
        if r.lap >= l.Laps then finish(l, r, t) else r.lap = r.lap + 1 r.next = 2 end
    else
        r.next = index == n and 1 or index + 1
    end
    return { next = r.next, lap = r.lap, best = r.best, finished = r.finished, total = r.total, place = r.place }
end

-- ── Events and callbacks ───────────────────────────────────────────────────

Core.Functions.CreateCallback('vanta-lapraces:server:Overview', function(source, cb) cb(Server.Overview(source)) end)

-- One callback for the page's buttons; each action has its own checks above.
Core.Functions.CreateCallback('vanta-lapraces:server:Action', function(source, cb, action, data)
    if limited(source, 750) then return cb(false) end
    data = type(data) == 'table' and data or {}
    local ok = false
    if action == 'create' then ok = Server.StartEditor(source, data.name) == true
    elseif action == 'edit' then ok = Server.StartEditor(source, nil, data.raceId) == true
    elseif action == 'delete' then ok = Server.DeleteTrack(source, data.raceId)
    elseif action == 'setup' then ok = Server.Setup(source, data.raceId, data.laps, data.buyIn)
    elseif action == 'join' then ok = Server.Join(source, data.raceId)
    elseif action == 'leave' then ok = Server.Leave(source)
    elseif action == 'start' then ok = Server.Start(source, data.raceId)
    elseif action == 'cancel' then
        local l = Lobbies[data.raceId]
        if l and (l.Host == citizenid(source) or isAdmin(source)) then Server.Cancel(l, source) ok = true end
    end
    cb(ok == true)
end)

Core.Functions.CreateCallback('vanta-lapraces:server:EditorAdd', function(source, cb, tire) cb(Server.EditorAdd(source, tire)) end)
Core.Functions.CreateCallback('vanta-lapraces:server:EditorDelete', function(source, cb) cb(Server.EditorDelete(source)) end)
RegisterNetEvent('vanta-lapraces:server:EditorSave', function() Server.EditorSave(source) end)
RegisterNetEvent('vanta-lapraces:server:EditorCancel', function() Server.EditorCancel(source) end)

RegisterNetEvent('vanta-lapraces:server:Checkpoint', function(raceid, index)
    local src = source
    local state = Server.Checkpoint(src, raceid, tonumber(index))
    if state then TriggerClientEvent('vanta-lapraces:client:Progress', src, state) end
end)

-- qb-phone's racing app names, through the same checks
RegisterNetEvent('qb-lapraces:server:CreateLapRace', function(raceName) Server.StartEditor(source, raceName) end)
RegisterNetEvent('qb-lapraces:server:SetupRace', function(raceid, laps) Server.Setup(source, raceid, laps, 0) end)
RegisterNetEvent('qb-lapraces:server:JoinRace', function(data) if type(data) == 'table' then Server.Join(source, data.RaceId) end end)
RegisterNetEvent('qb-lapraces:server:LeaveRace', function() Server.Leave(source) end)
RegisterNetEvent('qb-lapraces:server:StartRace', function(raceid) Server.Start(source, raceid) end)
RegisterNetEvent('qb-lapraces:server:CancelRace', function(raceid)
    local l = Lobbies[raceid]
    if l and (l.Host == citizenid(source) or isAdmin(source)) then Server.Cancel(l, source) end
end)

-- Read-only lists for qb-phone: names, distances, records and open races, never racers' citizenids
Core.Functions.CreateCallback('qb-lapraces:server:GetRaces', function(source, cb)
    local list = {}
    for id, l in pairs(Lobbies) do list[#list + 1] = { RaceId = id, Laps = l.Laps, RaceData = { RaceName = Tracks[id].RaceName, Started = l.Started } } end
    cb(list)
end)
Core.Functions.CreateCallback('qb-lapraces:server:GetListedRaces', function(source, cb) cb(Server.Overview(source).Tracks) end)
Core.Functions.CreateCallback('qb-lapraces:server:GetRacingLeaderboards', function(source, cb) cb(Server.Overview(source).Tracks) end)
Core.Functions.CreateCallback('qb-lapraces:server:CanRaceSetup', function(_, cb) cb(Config.RaceSetupAllowed) end)
Core.Functions.CreateCallback('qb-lapraces:server:IsAuthorizedToCreateRaces', function(source, cb, trackName)
    local n = cleanName(trackName)
    cb(Server.CanCreate(source), n ~= nil and not nameTaken(n))
end)
Core.Functions.CreateCallback('qb-lapraces:server:HasCreatedRace', function(source, cb)
    local cid = citizenid(source)
    for _, l in pairs(Lobbies) do if l.Host == cid then return cb(true) end end
    cb(false)
end)

AddEventHandler('playerDropped', function()
    local src = source
    Editors[src], lastAction[src] = nil, nil
    local l, r = racerOf(src)
    if l then
        if l.Started then r.dnf = true if everyoneDone(l) then Server.End(l) end
        else
            l.Racers[r.cid] = nil
            l.Pot = l.Pot - (r.paid or 0)
            pay(r.cid, r.paid or 0, 'vanta-lapraces:refund')
        end
    end
end)

-- ── Commands ───────────────────────────────────────────────────────────────

Core.Commands.Add('cancelrace', Lang:t('commands.cancelrace'), { { name = 'name', help = 'Track name' } }, true, function(source, args)
    local raceName = table.concat(args, ' ')
    for id, t in pairs(Tracks) do
        if t.RaceName == raceName and Lobbies[id] then
            local l = Lobbies[id]
            if l.Host == citizenid(source) or isAdmin(source) then return Server.Cancel(l, source) end
            return notify(source, 'error.not_authorized', 'error')
        end
    end
    notify(source, 'error.race_not_exist', 'error')
end)

Core.Commands.Add('togglesetup', Lang:t('commands.togglesetup'), {}, false, function(source)
    if not Server.CanCreate(source) then return notify(source, 'error.not_authorized', 'error') end
    Config.RaceSetupAllowed = not Config.RaceSetupAllowed
    notify(source, Config.RaceSetupAllowed and 'success.setup_on' or 'error.setup_off', Config.RaceSetupAllowed and 'success' or 'error')
end)

Server.Tracks, Server.Lobbies, Server.Editors = Tracks, Lobbies, Editors -- for the tests
