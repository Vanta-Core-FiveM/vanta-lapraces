local Translations = {
    error = {
        already_editing = 'You are already making a track',
        already_hosting = 'You are already hosting a race',
        already_in_race = 'You are already in a race',
        bad_buyin = 'The entry fee must be between $0 and $%{max}',
        bad_laps = 'Laps must be between 0 (sprint) and %{max}',
        bad_name = 'Give the track a name of up to 30 characters',
        disqualified = 'Disqualified: that was impossibly fast',
        name_taken = 'There is already a track with this name',
        need_checkpoints = 'A track needs at least %{amount} checkpoints',
        need_vehicle = 'You must be in a vehicle',
        no_money = 'You need $%{amount} for the entry fee',
        not_authorized = 'You are not allowed to do this',
        not_host = 'Only the host can start the race',
        race_not_exist = 'This race does not exist',
        race_open = 'A race is open on this track',
        race_running = 'The race is already running',
        setup_off = 'No races can be set up right now',
        too_close = 'Too close to the last checkpoint',
        too_far_start = 'You are too far from the start',
        too_many_checkpoints = 'This track has the most checkpoints it can have',
    },
    success = {
        finished = 'Finished in %{time}s, place %{place}',
        new_record = 'New record on %{name}: %{time}s',
        prize = 'Place %{place}: you won $%{amount}',
        race_deleted = 'Track %{name} deleted',
        race_saved = 'Track %{name} saved',
        setup_on = 'Races can be set up again',
    },
    info = {
        checkpoint = 'Checkpoint %{number}',
        confirm_cancel = 'Press [9] again to cancel the editor',
        editor_cancelled = 'Track editor cancelled',
        gate_left = 'Checkpoint L',
        gate_right = 'Checkpoint R',
        go = 'GO!',
        race_cancelled = 'The race was cancelled, entry fees returned',
        racer_finished = '%{name} finished in place %{place}',
        racer_joined = '%{name} joined your race',
        starts_in = 'The race starts in %{seconds} seconds',
    },
    commands = {
        cancelrace = 'Cancel an open or running race (host or admin)',
        togglesetup = 'Turn race setup on / off (track creators)',
    },
}

Lang = Lang or Locale:new({
    phrases = Translations,
    warnOnMissing = true
})
