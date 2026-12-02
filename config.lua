Config = {}

-- ── Who can do what ────────────────────────────────────────────────────────
Config.WhitelistedCreators = { -- citizenids that may create tracks (admins and gods always can)
    'PUTCID',
}
Config.RaceSetupAllowed = true   -- Can players set up races? (/togglesetup switches it, for creators)
Config.AnyoneCanCreate = false   -- true: every player may create tracks, not only the whitelist

-- ── Tracks ─────────────────────────────────────────────────────────────────
Config.MinCheckpoints = 3        -- A track needs at least this many checkpoints
Config.MaxCheckpoints = 60
Config.MinCheckpointGap = 15.0   -- Metres between two checkpoints, at least
Config.TireDistance = { min = 2.0, max = 15.0, default = 3.0 } -- Width of a checkpoint gate (each side)
Config.NameLength = 30

-- ── Races ──────────────────────────────────────────────────────────────────
Config.MaxLaps = 10              -- 0 laps = a sprint (start to the last checkpoint)
Config.MaxBuyIn = 50000          -- Entry fee a host may set; 0 = free
Config.FeeAccount = 'bank'       -- Where entry fees are taken from and prizes paid to ('cash' or 'bank')
Config.Prizes = { 0.6, 0.3, 0.1 } -- Share of the pot for 1st, 2nd, 3rd (split among finishers if fewer)
Config.HouseCut = 0.0            -- Share of the pot that is kept (0.1 = 10%)
Config.JoinDistance = 150.0      -- How close to the start you must be to join, and to stay in at the start
Config.CountdownSeconds = 10
Config.LobbyTimeout = 5          -- Minutes an open race waits for the host to start it
Config.RaceTimeout = 30          -- Minutes after the start a race is ended (racers still out get a DNF)

-- ── Lap time checks (server) ───────────────────────────────────────────────
Config.CheckpointRadius = 30.0   -- How close (server position) you must be to a checkpoint you report
Config.MaxSpeed = 100.0          -- m/s (~224 mph): faster than this between two checkpoints is impossible
Config.MinSegmentTime = 1000     -- ms: no two checkpoints closer together than this in time
