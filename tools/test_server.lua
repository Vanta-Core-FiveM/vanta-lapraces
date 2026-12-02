-- Tests for vanta-lapraces's server, run with stock Lua 5.4 against fake natives and a fake Vanta Core.
-- Usage (from the repo root): lua tools/test_server.lua   (also: node --check html/app.js)
local failures, passes = 0, 0
local realPrint = print
local function check(name, cond, detail)
    if cond then passes = passes + 1 else
        failures = failures + 1
        realPrint('FAIL ' .. name .. (detail ~= nil and (': ' .. tostring(detail)) or ''))
    end
end
print = function() end

local function read(path)
    local f = assert(io.open(path, 'rb'))
    local s = f:read('a')
    f:close()
    return s
end
local function loadFile(path)
    local src = read(path):gsub('`([^`\n]*)`', "joaat('%1')"):gsub('([%w_%.%[%]\'"]+)%s*([%+%-%*/])=%s*', '%1 = %1 %2 ')
    assert(load(src, '@' .. path, 't', _G))()
end

-- ── natives ──
local V = {}
V.__sub = function(a, b) return setmetatable({ x = a.x - b.x, y = a.y - b.y, z = a.z - b.z }, V) end
V.__len = function(v) return math.sqrt(v.x * v.x + v.y * v.y + v.z * v.z) end
function vector3(x, y, z) return setmetatable({ x = x, y = y, z = z }, V) end
function joaat(s) local h = 0 for i = 1, #s do h = (h * 31 + s:lower():byte(i)) % 4294967296 end return h end
local stored, nstored = {}, 0
json = {
    encode = function(t) nstored = nstored + 1 local k = 'J' .. nstored stored[k] = t return k end,
    decode = function(s) return stored[s] end,
}
local now = 0
function GetGameTimer() return now end
local timers = {}
function CreateThread(fn) coroutine.resume(coroutine.create(fn)) end
function Wait() coroutine.yield() end
function SetTimeout(ms, fn) timers[#timers + 1] = { at = now + ms, fn = fn } end
local function runTimers() for i = #timers, 1, -1 do local t = timers[i] if t.at <= now then table.remove(timers, i) t.fn() end end end
function GetConvar(_, d) return d end
local rolls = {}
math.random = function(a, b) local r = table.remove(rolls, 1) if r then return r end if a and b then return a end return 0.5 end

local ents = {}
local online = {}
function GetPlayerPed(id) id = tonumber(id) return online[id] and (1000 + id) or 0 end
function GetEntityCoords(e) if ents[e].of then return ents[ents[e].of].coords end return ents[e].coords end
function GetEntityHeading(e) return ents[e].heading or 0.0 end
function GetVehiclePedIsIn(ped) return ents[ped].veh or 0 end
function GetPedInVehicleSeat(veh) return ents[veh].driver end

local sent = {}
function TriggerClientEvent(name, target, ...) sent[#sent + 1] = { name = name, target = target, args = { ... } } end
function TriggerEvent() end
local net, handlers = {}, {}
function RegisterNetEvent(name, fn) net[name] = fn end
function AddEventHandler(name, fn) handlers[name] = fn end
function GetCurrentResourceName() return 'vanta-lapraces' end

-- ── fake database ──
local queries = {}
local cp = function(x, y) return { coords = { x = x, y = y, z = 0 }, offset = { left = { x = x - 3, y = y, z = 0 }, right = { x = x + 3, y = y, z = 0 } } } end
stored.SEED = { cp(0, 0), cp(0, 500), cp(500, 500) } -- a saved track: 500 m + 500 m (+ 707 m back to the start)
MySQL = {
    query = { await = function(q, p)
        queries[#queries + 1] = { q = q, p = p }
        if q:find('^SELECT') then return { { name = 'Saved Loop', checkpoints = 'SEED', records = nil, creator = 'C1', distance = 1000, raceid = 'LR-0001' } } end
        return {}
    end },
    insert = { await = function(q, p) queries[#queries + 1] = { q = q, p = p } return 1 end },
    update = { await = function(q, p) queries[#queries + 1] = { q = q, p = p } return 1 end },
}

-- ── fake core ──
local players, callbacks, commands, notes, aces, offlineSaves = {}, {}, {}, {}, {}, 0
local Core = { Functions = {}, Commands = {} }
function Core.Functions.GetPlayer(id) return players[id] end
function Core.Functions.GetPlayerByCitizenId(cid) for _, p in pairs(players) do if p.PlayerData.citizenid == cid then return p end end end
function Core.Functions.GetOfflinePlayerByCitizenId() return nil end
function Core.Functions.Notify(id, text, kind) notes[#notes + 1] = { id = id, text = text, kind = kind } end
function Core.Functions.CreateCallback(name, fn) callbacks[name] = fn end
function Core.Functions.HasPermission(id, perm)
    for _, p in ipairs(type(perm) == 'table' and perm or { perm }) do if aces[id] and aces[id][p] then return true end end
    return false
end
function Core.Commands.Add(name, _, _, _, fn, perm) commands[name] = { fn = fn, perm = perm } end
exports = setmetatable({}, { __index = function(_, name)
    if name == 'vanta-core' then return { GetCoreObject = function() return Core end, ExecuteSqlFile = function() return true end } end
end })

local function join(id, pos, bank)
    online[id] = true
    local p = { PlayerData = { source = id, citizenid = 'C' .. id, money = { cash = 0, bank = bank or 0 }, charinfo = { firstname = 'P' .. id, lastname = 'L' } }, Functions = {} }
    function p.Functions.AddMoney(kind, n) p.PlayerData.money[kind] = p.PlayerData.money[kind] + n return true end
    function p.Functions.RemoveMoney(kind, n) if p.PlayerData.money[kind] < n then return false end p.PlayerData.money[kind] = p.PlayerData.money[kind] - n return true end
    players[id] = p
    ents[1000 + id] = { coords = pos }
    return p
end
local function drive(id, on)
    if on then
        ents[2000 + id] = { of = 1000 + id, driver = 1000 + id, heading = 0.0 }
        ents[1000 + id].veh = 2000 + id
    else
        ents[1000 + id].veh = nil
    end
end
local function walk(id, x, y) ents[1000 + id].coords = vector3(x, y, 0) end
local function from(src, name, ...) _G.source = src net[name](...) _G.source = nil end
local function cb(src, name, ...) local r callbacks[name](src, function(v) r = v end, ...) return r end
local function act(src, action, data) return cb(src, 'vanta-lapraces:server:Action', action, data) end
local function lastSent(name, target) for i = #sent, 1, -1 do if sent[i].name == name and sent[i].target == target then return sent[i].args end end end
local function pass(src, raceid, index) from(src, 'vanta-lapraces:server:Checkpoint', raceid, index) return lastSent('vanta-lapraces:client:Progress', src) end

loadFile('../vanta-core/shared/locale.lua')
loadFile('locales/en.lua')
loadFile('config.lua')
loadFile('server/main.lua')
local S = LapServer

-- ── the old holes are gone ──
for _, name in ipairs({ 'qb-lapraces:server:SaveRace', 'qb-lapraces:server:UpdateRaceState', 'qb-lapraces:server:UpdateRacerData', 'qb-lapraces:server:FinishPlayer' }) do
    check(name .. ' (client-trusted in qb) no longer exists', net[name] == nil)
end
check('tracks are loaded from the database', S.Tracks['LR-0001'] ~= nil and #S.Tracks['LR-0001'].Checkpoints == 3)

-- ── creating a track ──
local A = join(1, vector3(1000, 1000, 0), 10000)
local B = join(2, vector3(0, 10, 0), 10000)
local C = join(3, vector3(0, 20, 0), 100)
now = 1000
check('only whitelisted players or admins can create tracks', act(1, 'create', { name = 'Track' }) == false and S.Editors[1] == nil)
aces[1] = { admin = true }
now = now + 1000
check('a bad name is refused', act(1, 'create', { name = string.rep('x', 40) }) == false)
now = now + 1000
check('a name that is taken is refused', act(1, 'create', { name = 'saved loop' }) == false)
now = now + 1000
check('an admin can start the editor', act(1, 'create', { name = 'City <b>Run</b>' }) == true and S.Editors[1].name == 'City bRun/b')
check('adding a checkpoint on foot does nothing', cb(1, 'vanta-lapraces:server:EditorAdd', 3) == nil)
drive(1, true)
local list = cb(1, 'vanta-lapraces:server:EditorAdd', 999)
check('the checkpoint is where the server sees the vehicle (qb saved what the client sent)', list and list[1].coords.x == 1000 and list[1].coords.y == 1000)
check('the gate width is clamped', list and math.abs(list[1].offset.right.x - 1000 - Config.TireDistance.max) < 0.001)
check('a second one on top of it is refused', #cb(1, 'vanta-lapraces:server:EditorAdd', 3) == 1)
walk(1, 1000, 1100) cb(1, 'vanta-lapraces:server:EditorAdd', 3)
walk(1, 1100, 1100) cb(1, 'vanta-lapraces:server:EditorAdd', 3)
walk(1, 1100, 1200) cb(1, 'vanta-lapraces:server:EditorAdd', 3)
check('four checkpoints', #S.Editors[1].checkpoints == 4)
check('deleting removes the closest', #cb(1, 'vanta-lapraces:server:EditorDelete') == 3 and S.Editors[1].checkpoints[3].coords.y == 1100)
from(1, 'vanta-lapraces:server:EditorSave')
local newId
for id, t in pairs(S.Tracks) do if t.RaceName == 'City bRun/b' then newId = id end end
check('saving makes the track, with the server\'s distance', newId and S.Tracks[newId].Distance == 200 and S.Tracks[newId].Creator == 'C1')
check('saved with parameters', queries[#queries].q:find('VALUES %(%?, %?, %?, %?, %?, %?%)') ~= nil)

-- ── editing and deleting: creator or admin only ──
now = now + 1000
check('someone else can\'t edit it', act(2, 'edit', { raceId = newId }) == false)
now = now + 1000
check('or delete it', act(2, 'delete', { raceId = newId }) == false and S.Tracks[newId] ~= nil)
aces[1] = nil
now = now + 1000
check('its creator can edit it', act(1, 'edit', { raceId = newId }) == true and #S.Editors[1].checkpoints == 3)
from(1, 'vanta-lapraces:server:EditorCancel')
now = now + 1000
check('and delete it', act(1, 'delete', { raceId = newId }) == true and S.Tracks[newId] == nil and queries[#queries].p[1] == newId)

-- ── setting up a race ──
local R = 'LR-0001'
now = now + 1000
check('laps out of range are refused', act(2, 'setup', { raceId = R, laps = 99, buyIn = 0 }) == false)
now = now + 1000
check('a negative entry fee is refused', act(2, 'setup', { raceId = R, laps = 1, buyIn = -500 }) == false)
now = now + 1000
check('a race opens', act(2, 'setup', { raceId = R, laps = 1, buyIn = 1000 }) == true and S.Lobbies[R].BuyIn == 1000)
now = now + 1000
check('one race per track', act(3, 'setup', { raceId = R, laps = 1, buyIn = 0 }) == false)
check('the track can\'t be deleted while a race is open', S.DeleteTrack(1, R) == false)

-- ── joining ──
now = now + 1000
check('joining from too far away is refused', act(1, 'join', { raceId = R }) == false)
walk(1, 0, 5)
now = now + 1000
check('joining pays the entry fee (server-side amount)', act(1, 'join', { raceId = R }) == true and A.PlayerData.money.bank == 9000 and S.Lobbies[R].Pot == 1000)
now = now + 1000
check('not twice', act(1, 'join', { raceId = R }) == false and S.Lobbies[R].Pot == 1000)
now = now + 1000
check('no money, no entry', act(3, 'join', { raceId = R }) == false)
now = now + 1000
act(2, 'join', { raceId = R })
check('the host can race too', S.Lobbies[R].Pot == 2000)
C.PlayerData.money.bank = 5000
now = now + 1000
act(3, 'join', { raceId = R })
now = now + 1000
act(3, 'leave', {})
check('leaving before the start refunds the fee', C.PlayerData.money.bank == 5000 and S.Lobbies[R].Pot == 2000)

-- ── starting ──
now = now + 1000
check('only the host starts it', act(1, 'start', { raceId = R }) == false and not S.Lobbies[R].Started)
drive(1, true) drive(2, true)
now = now + 1000
check('the host starts it', act(2, 'start', { raceId = R }) == true and S.Lobbies[R].Started)
check('racers get the countdown', lastSent('qb-lapraces:client:RaceCountdown', 1) ~= nil)
now = now + 1000
check('joining a running race is refused', act(3, 'join', { raceId = R }) == false)

-- ── checkpoints ──
walk(1, 0, 500)
check('a checkpoint before the countdown ends doesn\'t count', S.Checkpoint(1, R, 2) == nil)
now = S.Lobbies[R].StartAt + 2000
walk(1, 500, 500)
check('skipping a checkpoint doesn\'t count', S.Checkpoint(1, R, 3) == nil)
walk(1, 0, 300)
check('reporting a checkpoint you aren\'t at doesn\'t count', S.Checkpoint(1, R, 2) == nil)
walk(1, 0, 500)
local st = pass(1, R, 2)
check('500 m in 2 s is impossible: disqualified (qb took any lap time the client sent)', st and st[1].dq == true and S.Lobbies[R].Racers.C1.dnf)
now = now + 20000
walk(2, 0, 500)
st = pass(2, R, 2)
check('a real checkpoint counts', st and st[1].next == 3)
now = now + 5000
walk(2, 0, 0)
check('the next must be in order', S.Checkpoint(2, R, 1) == nil)
now = now + 10000
walk(2, 500, 500)
pass(2, R, 3)
now = now + 15000
walk(2, 0, 0)
local bank = B.PlayerData.money.bank
st = pass(2, R, 1)
check('back at the start the lap and the race are done', st and st[1].finished == true and st[1].place == 1)
check('the time is the server\'s', st and st[1].total == 52000, st and st[1].total)
check('the winner gets the pot (the only finisher)', B.PlayerData.money.bank == bank + 2000)
check('a disqualified racer gets nothing', A.PlayerData.money.bank == 9000)
check('the record is the server\'s lap time', S.Tracks[R].Records.Time == 52 and queries[#queries].q:find('WHERE raceid = %?'))
check('the race is closed', S.Lobbies[R] == nil and #S.Tracks[R].LastLeaderboard == 2)

-- ── prizes split by place ──
now = now + 1000
act(2, 'setup', { raceId = R, laps = 0, buyIn = 500 })
walk(1, 0, 5) walk(2, 0, 6) walk(3, 0, 7) drive(3, true)
for _, id in ipairs({ 1, 2, 3 }) do now = now + 1000 act(id, 'join', { raceId = R }) end
now = now + 1000
act(2, 'start', { raceId = R })
now = S.Lobbies[R].StartAt
local banks = { A.PlayerData.money.bank, B.PlayerData.money.bank, C.PlayerData.money.bank }
for _, id in ipairs({ 3, 1, 2 }) do walk(id, 0, 500) end
now = now + 10000
for _, id in ipairs({ 3, 1, 2 }) do pass(id, R, 2) end
for _, id in ipairs({ 3, 1, 2 }) do walk(id, 500, 500) end
now = now + 10000
for _, id in ipairs({ 3, 1, 2 }) do pass(id, R, 3) end
check('a sprint ends at the last checkpoint, prizes by place (60/30/10 of $1500)',
    C.PlayerData.money.bank == banks[3] + 900 and A.PlayerData.money.bank == banks[1] + 450 and B.PlayerData.money.bank == banks[2] + 150,
    ('%d %d %d'):format(C.PlayerData.money.bank - banks[3], A.PlayerData.money.bank - banks[1], B.PlayerData.money.bank - banks[2]))

-- ── cancelling ──
now = now + 1000
act(2, 'setup', { raceId = R, laps = 1, buyIn = 200 })
walk(1, 0, 5)
now = now + 1000
act(1, 'join', { raceId = R })
bank = A.PlayerData.money.bank
now = now + 1000
check('a racer can\'t cancel someone else\'s race', act(1, 'cancel', { raceId = R }) == false and S.Lobbies[R] ~= nil)
now = now + 1000
check('the host can, and fees go back', act(2, 'cancel', { raceId = R }) == true and S.Lobbies[R] == nil and A.PlayerData.money.bank == bank + 200)

-- ── timeouts and leaving mid-race ──
now = now + 1000
act(2, 'setup', { raceId = R, laps = 1, buyIn = 0 })
now = now + Config.LobbyTimeout * 60000 + 1
runTimers()
check('an open race that never starts is cancelled', S.Lobbies[R] == nil)
now = now + 1000
act(2, 'setup', { raceId = R, laps = 1, buyIn = 0 })
now = now + 1000
act(1, 'join', { raceId = R })
now = now + 1000
act(2, 'start', { raceId = R })
now = now + 1000
act(1, 'leave', {})
check('leaving a running race is a DNF and ends it when nobody is left', S.Lobbies[R] == nil)

-- ── qb-phone names go through the same checks ──
from(3, 'qb-lapraces:server:CreateLapRace', 'Phone Track')
check('qb-phone\'s create is still checked for permission', S.Editors[3] == nil)
from(3, 'qb-lapraces:server:SetupRace', R, 99)
check('qb-phone\'s setup is checked', S.Lobbies[R] == nil)
local listed = cb(3, 'qb-lapraces:server:GetListedRaces')
check('lists for the phone carry no checkpoints or citizenids', listed[1].Checkpoints == 3 and listed[1].Creator == nil)

-- ── commands ──
check('/togglesetup is for creators', (function() commands.togglesetup.fn(3) return Config.RaceSetupAllowed end)() == true)

-- ── client files compile, and every text key exists ──
local ok, err = load(read('client/main.lua'), '@client/main.lua')
check('client/main.lua compiles', ok ~= nil, err)
for _, file in ipairs({ 'server/main.lua', 'client/main.lua' }) do
    local src = read(file)
    for key in src:gmatch("'(%a+%.[%w_]+)'") do
        if key:match('^error%.') or key:match('^success%.') or key:match('^info%.') or key:match('^commands%.') then check('English has ' .. key, Lang:t(key) ~= key) end
    end
end

realPrint(('%d passed, %d failed'):format(passes, failures))
os.exit(failures == 0 and 0 or 1)
