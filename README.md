# vanta-lapraces

Street races for [Vanta Core](https://github.com/Vanta-Core-FiveM/vanta-core). Forked from qb-lapraces.

- **Races page:** `/races` (Vanta UI) lists the tracks with their length, record and last results, and the races
  open on them. From there you create, edit or delete tracks, set up a race, join, leave, start or cancel.
- **Track editor:** drive the route and press `7` to drop a checkpoint where your car is (`8` removes the closest,
  `]` / `[` widen or narrow the gate, `K` saves, `9` twice cancels). Tyre piles and numbered blips mark the gates.
- **Racing:** the host picks laps (0 = a sprint from the start to the last checkpoint) and an entry fee. Racers
  join near the start; the host starts a 10-second countdown. A HUD shows the checkpoint, lap, lap time, best lap
  and total time. The pot is shared 60/30/10 between the first three finishers (split among fewer if fewer
  finish). Each track keeps its best lap.
- **Who can create tracks:** citizenids in `Config.WhitelistedCreators`, admins, or everyone with
  `Config.AnyoneCanCreate`. Anyone can host a race while setup is on (`/togglesetup`). `/cancelrace [track]`
  cancels a race (host or admin).

## Requirements

- [vanta-core](https://github.com/Vanta-Core-FiveM/vanta-core) and [oxmysql](https://github.com/overextended/oxmysql)

## Installation

Put this folder in your `resources` directory and add, after `vanta-core`:

```cfg
ensure vanta-lapraces
```

The `lapraces` table is created on start (`vanta-lapraces.sql`; existing qb-lapraces tracks load as they are). It
also answers to the `qb-lapraces` name. Settings are in `config.lua`.

### For other resources

```lua
exports['vanta-lapraces']:IsInRace()   -- client
exports['vanta-lapraces']:IsInEditor() -- client
```

The client event `vanta-lapraces:client:OpenMenu` opens the races page. A phone racing app can keep using
qb-lapraces's names (`qb-lapraces:server:CreateLapRace`, `SetupRace`, `JoinRace`, `LeaveRace`, `StartRace`,
`CancelRace` and the `GetRaces` / `GetListedRaces` lists): they go through the same checks.

## Security

Clients only ask. The server:

- **records tracks itself:** each checkpoint is the creator's vehicle position and heading on the server, at
  least 15 m from the last; the gate width is clamped; the distance is worked out on the server; names are
  checked and unique;
- **lets only a track's creator or an admin** edit or delete it (and never while a race is open on it);
- **handles the money:** checks laps and the entry fee, takes the fee when you join, refunds it if you leave
  before the start, are too far from the start when it begins, or the race is cancelled or never started, and
  pays prizes from the pot by finishing place;
- **runs the race:** only the host (or an admin) starts it; the countdown and every time are the server's clock;
- **checks every checkpoint:** in order, after the start, from the driver's seat, with the server's position
  within 30 m of it, and not faster than 100 m/s in a straight line from the last one (or under a second). An
  impossible split disqualifies the racer;
- uses parameterised SQL everywhere.

### Changes from qb-lapraces

- **Any lap time, any finish:** `qb-lapraces:server:FinishPlayer` took the total time, laps and best lap from the
  client and wrote them as track records; a cheater could set any record without driving.
- **Tracks were whatever the client sent:** `qb-lapraces:server:SaveRace` saved the checkpoints and distance the
  client sent, with no permission check (only creating the editor was checked).
- **Anyone could change any race:** `qb-lapraces:server:UpdateRaceState` and `UpdateRacerData` set any race's
  started/waiting state and any racer's checkpoint, lap and "finished" from any client.
- `JoinRace` with a race id that doesn't exist, joining or leaving while the host was offline, and `GetTrackData`
  for an unknown race crashed the server's handlers.
- The leaderboards sent every racer's citizenid to every client.
- Removed: a client loop that cut the RPM of every car the player drove (racing or not) above 50 mph in low gears.
- Replaced: qb-phone's racing app with the Vanta races page, and the jQuery / Google Fonts HUD with the Vanta UI.
  No external scripts or CDNs. Added entry fees, prizes and track editing (creator or admin).

## Testing

```sh
lua tools/test_server.lua
node --check html/app.js
```

Runs the server code against fake natives (111 checks: the old events are gone, track creation (permission, name,
server-recorded checkpoints, gate width, spacing, delete closest, parameterised saving), editing and deleting
(creator or admin only, not while open), setup (laps, fee, one per track), joining (distance, fee, once),
leaving and refunds, starting (host only), checkpoints (before the start, order, distance, impossible speed and
disqualification), server times and records, prizes by place, cancelling, timeouts, the qb-phone names, the
client file compiling and every text key). The page renders in a normal browser with sample data
(`html/index.html`, `?hud` for the HUDs).

## Credits

Based on qb-lapraces by Kakarot and the QBCore Framework team; their history is kept in this repository's git log.

## License

GPL-3.0, like qb-lapraces (see LICENSE).
