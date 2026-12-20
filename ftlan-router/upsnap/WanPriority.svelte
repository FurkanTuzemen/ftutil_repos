<script lang="ts">
    import { onMount } from 'svelte';
    import { backendUrl, pocketbase } from '$lib/stores/pocketbase';

    const labels = {
        cell: 'Wired 5G',
        cellwifi: 'Wi-Fi 5G',
        wifibak: 'Wi-Fi VDSL',
        wan: 'Wired VDSL'
    };
    type Link = keyof typeof labels;
    type Report = { order: Link[]; active: Link | ''; online: Link[]; radio: string };
    type Sample = { download: number | null; upload: number | null; ping: number | null };
    const fields = ['download', 'upload', 'ping'] as const;
    const captions = { download: 'Download', upload: 'Upload', ping: 'Ping' };
    let samples = $state<Partial<Record<Link, Sample>>>({});
    let testing = $state(false);
    let testNote = $state('');
    let report = $state<Report>();
    let order = $state<Link[]>([]);
    let dirty = $derived(order.join() !== report?.order.join() && !!report);
    let dragging = $state<Link>();
    let saving = $state(false);
    let reading = $state(false);
    let error = $state('');
    let message = $state('');
    let generation = 0;

    function move(link: Link, position: number) {
        if (saving || position < 0 || position >= order.length) return;
        const next = order.filter(item => item !== link);
        next.splice(position, 0, link);
        order = next;
        message = '';
    }

    function format(value: number | null | undefined, field: keyof Sample) {
        if (value == null) return '—';
        if (field === 'ping') return (value < 1 ? '<1' : Math.round(value)) + ' ms';
        return (value < 0.01 ? '<0.01' : value.toFixed(value < 1 ? 2 : 1)) + ' Mbps';
    }

    async function measure() {
        if (testing || !report) return;
        samples = {};
        if (!report.online.length) {
            testNote = 'No online connections to test.';
            return;
        }
        testing = true;
        testNote = 'Testing online connections…';
        try {
            const res = await fetch(backendUrl + 'api/upsnap/wan/measure', {
                method: 'POST',
                headers: { Authorization: $pocketbase.authStore.token },
                cache: 'no-store',
                signal: AbortSignal.timeout(48000)
            });
            if (!res.ok) throw new Error();
            samples = await res.json();
            const partial = report.online.some(link => fields.some(field => samples[link]?.[field] == null));
            testNote = (partial ? 'Partial results' : 'Tested') + ' at ' + new Date().toLocaleTimeString();
        } catch {
            testNote = 'Test unavailable. Try refreshing again.';
        } finally {
            testing = false;
        }
    }

    async function refresh(save = false, runTest = false) {
        if (saving || (!save && reading)) return;
        const id = ++generation;
        saving = save;
        reading = !save;
        if (save) message = '';
        try {
            const res = await fetch(backendUrl + 'api/upsnap/wan', {
                method: save ? 'POST' : 'GET',
                headers: { Authorization: $pocketbase.authStore.token, 'Content-Type': 'application/json' },
                body: save ? JSON.stringify({ order }) : undefined,
                cache: 'no-store',
                signal: AbortSignal.timeout(30000)
            });
            if (!res.ok) throw new Error();
            const data: Report = await res.json();
            if (id !== generation) return;
            if (save && data.order.join() !== order.join()) throw new Error();
            if (!dirty || save) order = [...data.order];
            report = data;
            for (const link of data.order) { if (!data.online.includes(link)) delete samples[link]; }
            if (runTest) void measure();
            error = '';
            if (save) message = 'Order saved. Checking connections…';
            else if (data.active) message = '';
        } catch {
            if (id === generation) {
                error = save ? 'Could not confirm the change. Refresh before retrying.' :
                    'Router unavailable. Last known status may be out of date.';
            }
        } finally {
            if (id === generation) saving = reading = false;
        }
    }

    function status(link: Link) {
        if (!report || error) return 'Unknown';
        if (report.active === link) return 'Active';
        if (report.online.includes(link)) return 'Online';
        if ((link === 'cellwifi' || link === 'wifibak') && report.radio &&
            report.radio !== 'none' && report.radio !== link) return 'Standby';
        return 'Offline';
    }

    onMount(() => {
        refresh(false, true);
        const interval = setInterval(() => { if (!document.hidden) refresh(); }, 12000);
        return () => clearInterval(interval);
    });
</script>

<section class="wan card bg-base-200 shadow-sm" aria-labelledby="wan-title">
    <header>
        <h2 id="wan-title">Internet priority</h2>
        <button class="btn btn-ghost btn-sm" title="Test online links, about 1.25 MiB each" aria-label="Refresh speed and ping"
            disabled={reading || saving || testing} onclick={() => refresh(false, true)}>
            <svg class:spin={testing || reading} viewBox="0 0 24 24" aria-hidden="true">
                <path d="M21 11a9 9 0 1 0-2.7 7M21 4v7h-7"/>
            </svg>
            {testing ? 'Testing…' : 'Refresh'}
        </button>
    </header>
    {#if report}
        <p>Drag or use the arrows. The first available connection takes priority.</p>
        <ol>
            {#each order as link, i (link)}
                {@const condition = status(link)}
                <li class:dragging={dragging === link} class:live={condition === 'Active'}
                    draggable={!saving}
                    ondragstart={(event) => { dragging = link; event.dataTransfer?.setData('text/plain', link); }}
                    ondragend={() => dragging = undefined}
                    ondragover={(event) => { if (dragging) event.preventDefault(); }}
                    ondrop={(event) => { event.preventDefault(); if (dragging) move(dragging, i); dragging = undefined; }}>
                    <svg class="handle" viewBox="0 0 16 24" aria-hidden="true">
                        <path d="M5 6h.1M11 6h.1M5 12h.1M11 12h.1M5 18h.1M11 18h.1" stroke-width="3"/>
                    </svg>
                    <span class="rank">{i+1}</span>
                    <svg class="medium" viewBox="0 0 24 24" aria-hidden="true">
                        {#if link === 'cell' || link === 'wan'}
                            <path d="M3 4h18v13h-5v3H8v-3H3zM7 4v5m3-5v5m4-5v5m3-5v5"/>
                        {:else}
                            <path d="M2 8a16 16 0 0 1 20 0M5 12a11 11 0 0 1 14 0M8.5 16a6 6 0 0 1 7 0M12 20h.01"/>
                        {/if}
                    </svg>
                    <strong>{labels[link]}</strong>
                    <div class="metrics" aria-label={'Performance of ' + labels[link]}>
                        {#each fields as field}
                            <div>
                                <span>{captions[field]}</span>
                                <b>{condition === 'Online' || condition === 'Active'
                                    ? testing ? '…' : format(samples[link]?.[field], field)
                                    : '—'}</b>
                            </div>
                        {/each}
                    </div>
                    <span class="condition" data-state={condition}>{condition}</span>
                    <div class="actions">
                        {#each [-1, 1] as direction}
                            <button class="btn btn-ghost btn-sm btn-square"
                                aria-label={'Move ' + labels[link] + (direction < 0 ? ' up' : ' down')}
                                disabled={saving || i+direction < 0 || i+direction >= order.length}
                                onclick={() => move(link, i+direction)}>
                                <svg viewBox="0 0 24 24" aria-hidden="true">
                                    <path d={direction < 0 ? 'M6 15l6-6 6 6' : 'M6 9l6 6 6-6'}/>
                                </svg>
                            </button>
                        {/each}
                    </div>
                </li>
            {/each}
        </ol>
        <p class="sample-note" aria-live="polite">
            <span>{testNote}</span>
            <span>Quick estimates · about 1.25 MiB per online link per test</span>
        </p>
    {/if}
    <footer>
        <p aria-live="polite" class:text-error={!!error}>
            {error || (saving ? 'Saving order…' : message ||
            (dirty ? 'Unsaved changes' : !report ? 'Checking connections…' : report.order.includes('cellwifi') ?
            'One radio serves both Wi-Fi networks. Switching takes a moment.' : 'Automatic failover is enabled.'))}
        </p>
        {#if report}
            <div class="actions">
                {#if dirty}
                    <button class="btn btn-ghost btn-sm" disabled={saving} onclick={() => { if (report) order = [...report.order]; }}>Reset</button>
                {/if}
                <button class="btn btn-success btn-sm" disabled={!dirty || saving || !!error} onclick={() => refresh(true)}>Save order</button>
            </div>
        {/if}
    </footer>
</section>

<style>
    .wan { padding: 1rem 1.25rem; margin-bottom: 1.25rem; }
    header, footer, li, .actions, .condition { display:flex; align-items:center; }
    header, footer { justify-content:space-between; gap:.75rem; }
    h2 { font-size:1.2rem; font-weight:700; }
    p { font-size:.855rem; line-height:1.4; opacity:.78; }
    ol { list-style:none; display:grid; gap:.35rem; margin:.8rem 0; padding:0; }
    li { gap:.8rem; padding:.36rem .65rem; background:var(--color-base-100); border:1px solid transparent; border-radius:var(--radius-field,.45rem); cursor:grab; }
    .live { border-color:color-mix(in srgb, var(--color-success) 55%,transparent); }
    .dragging { opacity:.4; }
    .rank { font-size:.875rem; font-weight:700; width:1rem; text-align:center; }
    strong { font-size:.95rem; font-weight:600; }
    svg { width:1.12rem; height:1.12rem; fill:none; stroke:currentColor; stroke-width:2; stroke-linecap:round; stroke-linejoin:round; }
    .medium { opacity:.72; }
    .handle { opacity:.45; width:1rem; }
    .metrics { display:grid; grid-template-columns: 1fr 1fr .82fr; gap:.8rem; margin-inline-start:auto; width:min(43%,29rem); }
    .metrics div { display:flex; flex-direction:column; }
    .metrics span { font-size:.72rem; line-height:1.35; opacity:.7; }
    .metrics b { font-variant-numeric:tabular-nums; font-size:.84rem; white-space:nowrap; font-weight:600; }
    .sample-note { display:flex; justify-content:space-between; column-gap:.6rem; flex-wrap:wrap; margin-bottom:.8rem; font-size:.78rem; }
    .condition { min-width:5rem; gap:.45rem; font-size:.8rem; font-weight:550; }
    .condition::before { content:''; width:.5rem; height:.5rem; border-radius:50%; background:currentColor; opacity:.35; }
    .condition[data-state=Active]::before { background:var(--color-success); opacity:1; }
    .condition[data-state=Online]::before { background:var(--color-info); opacity:1; }
    .condition[data-state=Offline]::before { background:var(--color-error); opacity:1; }
    .actions { gap:.25rem; }
    .spin { animation:spin 1.2s linear infinite; }
    @keyframes spin { to { transform:rotate(360deg); } }
    @media (max-width: 780px) {
        li { flex-wrap:wrap; gap:.5rem; }
        .metrics { order:1; width:100%; padding:.15rem .5rem; gap:.35rem; }
        .condition { margin-inline-start:auto; min-width:0; }
    }
    @media (max-width: 560px) {
        .wan { padding:.75rem; }
        .medium,.handle { display:none; }
        li { gap:.36rem; padding:.4rem .2rem; }
        .actions { gap:0; }
        strong { font-size:.84rem; }
        .condition { font-size:.72rem; gap:.25rem; }
        footer { align-items:flex-start; flex-direction:column; }
        footer .actions { align-self:flex-end; }
    }
</style>
