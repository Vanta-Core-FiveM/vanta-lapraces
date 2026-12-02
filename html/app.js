// vanta-lapraces page: the track editor HUD, the race HUD and the races page (/races).
// Names come from players, so everything is escaped; every button is a request the server checks.
(() => {
    const IN_GAME = typeof window.GetParentResourceName === 'function';
    const $ = (id) => document.getElementById(id);
    const esc = (t) => String(t ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
    const num = (n) => (Number.isFinite(Number(n)) ? Number(n) : 0);
    const post = (name, data) => IN_GAME
        ? fetch(`https://${GetParentResourceName()}/${name}`, { method: 'POST', body: JSON.stringify(data || {}) }).then((r) => r.json()).catch(() => ({}))
        : Promise.resolve(window.RacesPreview(name, data || {}));
    const clock = (ms) => {
        const s = Math.max(0, num(ms) / 1000);
        const m = Math.floor(s / 60);
        return `${m}:${(s - m * 60).toFixed(2).padStart(5, '0')}`;
    };
    const secs = (t) => (typeof t === 'number' ? clock(t * 1000) : esc(t));
    const holder = (h) => (Array.isArray(h) ? h.join(' ') : h || '');

    // ── HUDs ──────────────────────────────────────────────────────────────────
    function editor(d) {
        const el = $('editor');
        el.classList.toggle('is-hidden', !d);
        if (!d) return;
        el.innerHTML = `
            <h4>${esc(d.name)}</h4>
            <div class="hud__row"><span>Checkpoints</span><strong>${num(d.count)} (min ${num(d.min)})</strong></div>
            <div class="hud__row"><span>Gate width</span><strong>${num(d.tire).toFixed(1)} m</strong></div>
            <div class="hud__keys">
                <span><kbd>7</kbd>Add checkpoint</span>
                <span><kbd>8</kbd>Delete the closest</span>
                <span><kbd>]</kbd><kbd>[</kbd>Wider / narrower gate</span>
                <span><kbd>K</kbd>Save the track</span>
                <span><kbd>9</kbd>Cancel (press twice)</span>
            </div>`;
    }

    function race(d) {
        const el = $('race');
        el.classList.toggle('is-hidden', !d);
        if (!d) return;
        el.innerHTML = `
            <h4>${esc(d.name)}</h4>
            <div class="hud__big">${d.started ? clock(d.total_time) : 'Waiting'}</div>
            <div class="hud__row"><span>Checkpoint</span><strong>${num(d.checkpoint)} / ${num(d.total)}</strong></div>
            <div class="hud__row"><span>Lap</span><strong>${num(d.laps) === 0 ? 'Sprint' : `${num(d.lap)} / ${num(d.laps)}`}</strong></div>
            <div class="hud__row"><span>This lap</span><strong>${clock(d.lapTime)}</strong></div>
            <div class="hud__row"><span>Best lap</span><strong>${d.best ? clock(d.best) : '—'}</strong></div>`;
    }

    // ── page ──────────────────────────────────────────────────────────────────
    const state = { data: null, setup: null };

    function message(text) {
        const el = $('msg');
        el.textContent = text || '';
        el.classList.toggle('is-hidden', !text);
    }

    function trackHtml(t) {
        const l = t.Lobby;
        const rec = t.Records && t.Records.Time ? `Record ${secs(t.Records.Time)} · ${esc(holder(t.Records.Holder))}` : 'No record yet';
        const actions = [];
        if (!l && state.data.SetupAllowed) actions.push(`<button type="button" class="v-btn" data-act="setupForm" data-id="${esc(t.RaceId)}">Set up a race</button>`);
        if (l && !l.Started && !t.Mine) actions.push(`<button type="button" class="v-btn v-btn--primary" data-act="join" data-id="${esc(t.RaceId)}">Join${l.BuyIn ? ` ($${num(l.BuyIn).toLocaleString('en-US')})` : ''}</button>`);
        if (l && t.Mine) actions.push(`<button type="button" class="v-btn" data-act="leave" data-id="${esc(t.RaceId)}">Leave</button>`);
        if (l && t.Hosting && !l.Started) actions.push(`<button type="button" class="v-btn v-btn--primary" data-act="start" data-id="${esc(t.RaceId)}">Start</button>`);
        if (l && t.Hosting) actions.push(`<button type="button" class="v-btn v-btn--danger" data-act="cancel" data-id="${esc(t.RaceId)}">Cancel race</button>`);
        if (!l && t.CanEdit) {
            actions.push(`<button type="button" class="v-btn" data-act="edit" data-id="${esc(t.RaceId)}">Edit</button>`);
            actions.push(`<button type="button" class="v-btn v-btn--danger" data-act="delete" data-id="${esc(t.RaceId)}">Delete</button>`);
        }
        const setup = state.setup === t.RaceId ? `
            <form class="track__setup" data-setup="${esc(t.RaceId)}">
                <div class="v-field"><label>Laps (0 = sprint)</label><input class="v-input" name="laps" type="number" min="0" max="${num(state.data.MaxLaps)}" value="1"></div>
                <div class="v-field"><label>Entry fee</label><input class="v-input" name="buyIn" type="number" min="0" max="${num(state.data.MaxBuyIn)}" value="0"></div>
                <button type="submit" class="v-btn v-btn--primary">Open race</button>
            </form>` : '';
        const board = (t.LastLeaderboard || []).length ? `
            <details><summary>Last race</summary><ol>${t.LastLeaderboard.map((b) => `<li>${esc(holder(b.Holder))} · ${secs(b.TotalTime)}</li>`).join('')}</ol></details>` : '';
        const lobby = l ? `<div class="track__lobby">${l.Started ? 'Racing' : 'Open'} · ${num(l.Laps) === 0 ? 'sprint' : `${num(l.Laps)} laps`} · pot $${num(l.Pot).toLocaleString('en-US')} · host ${esc(l.Host)} · ${(l.Racers || []).map((r) => esc(holder(r.name))).join(', ') || 'no racers yet'}</div>` : '';
        return `
            <article class="track">
                <div class="track__top"><strong>${esc(t.RaceName)}</strong><span class="v-chip">${(num(t.Distance) / 1000).toFixed(2)} km</span></div>
                <div class="track__meta">${num(t.Checkpoints)} checkpoints · ${rec}${t.CreatorName ? ` · by ${esc(t.CreatorName)}` : ''}</div>
                ${lobby}
                <div class="track__actions">${actions.join('')}</div>
                ${setup}${board}
            </article>`;
    }

    function render() {
        const d = state.data;
        if (!d) return;
        $('create').classList.toggle('is-hidden', !d.CanCreate);
        $('tracks').innerHTML = (d.Tracks || []).map(trackHtml).join('') || '<p class="page__empty">No tracks yet.</p>';
    }

    async function act(action, data) {
        message('');
        const res = await post('action', { action, ...data });
        if (res && res.closed) return;
        if (res && res.data) state.data = res.data;
        if (res && res.ok === false) message('That didn\'t work, see the notification.');
        state.setup = null;
        render();
    }

    $('tracks').addEventListener('click', (e) => {
        const b = e.target.closest('[data-act]');
        if (!b) return;
        const id = b.dataset.id;
        if (b.dataset.act === 'setupForm') { state.setup = state.setup === id ? null : id; return render(); }
        act(b.dataset.act, { raceId: id });
    });
    $('tracks').addEventListener('submit', (e) => {
        const f = e.target.closest('[data-setup]');
        if (!f) return;
        e.preventDefault();
        act('setup', { raceId: f.dataset.setup, laps: f.elements.laps.value, buyIn: f.elements.buyIn.value });
    });
    $('create').addEventListener('submit', (e) => {
        e.preventDefault();
        const name = $('trackName').value.trim();
        if (name) act('create', { name });
    });
    document.querySelector('[data-close]').addEventListener('click', () => post('close'));
    window.addEventListener('keydown', (e) => {
        if (e.key === 'Escape' && !$('page').classList.contains('is-hidden')) post('close');
    });

    window.addEventListener('message', (e) => {
        const m = e.data || {};
        if (m.action === 'editor') editor(m.data);
        else if (m.action === 'race') race(m.data);
        else if (m.action === 'open') { state.data = m.data; state.setup = null; message(''); $('trackName').value = ''; render(); $('page').classList.remove('is-hidden'); }
        else if (m.action === 'update' && m.data) { state.data = m.data; render(); }
        else if (m.action === 'close') $('page').classList.add('is-hidden');
    });

    if (IN_GAME) {
        post('vantaAccent').then((d) => { if (d && /^#[0-9a-f]{3,8}$/i.test(d.accent || '')) document.documentElement.style.setProperty('--v-accent', d.accent); });
    }

    // ── browser preview: sample data (?hud for the HUDs) ──────────────────────
    if (!IN_GAME) {
        document.body.style.background = 'linear-gradient(180deg, #4b5563, #1f2937)';
        const data = {
            CanCreate: true, SetupAllowed: true, MaxLaps: 10, MaxBuyIn: 50000,
            Tracks: [
                { RaceId: 'LR-1234', RaceName: 'Vinewood Loop', Distance: 4210, Checkpoints: 14, Records: { Time: 92.41, Holder: ['Jordan', 'Vale'] }, CreatorName: 'Jordan Vale', CanEdit: true,
                    Lobby: { Laps: 3, BuyIn: 500, Pot: 1500, Started: false, Host: 'Sam Cruz', Racers: [{ name: ['Sam', 'Cruz'] }, { name: ['Ana', '<b>Lee</b>'] }] }, Mine: true, Hosting: false,
                    LastLeaderboard: [{ Holder: ['Sam', 'Cruz'], TotalTime: 280.1 }, { Holder: ['Ana', 'Lee'], TotalTime: 'DNF' }] },
                { RaceId: 'LR-5678', RaceName: 'Docks Sprint', Distance: 2750, Checkpoints: 9, Records: {}, CanEdit: false },
            ],
        };
        window.RacesPreview = (name) => (name === 'action' ? { ok: true, data } : {});
        if (location.search === '?hud') {
            editor({ name: 'New Track', count: 4, tire: 3, min: 3 });
            race({ name: 'Vinewood Loop', checkpoint: 5, total: 14, lap: 2, laps: 3, started: true, lapTime: 31420, total_time: 123900, best: 91870 });
            $('race').style.left = '300px';
        } else {
            window.postMessage({ action: 'open', data }, '*');
        }
    }
})();
