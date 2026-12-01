async function loadStatsContent() {
    if (!selectedGroup) return;
    const el = document.getElementById('statsContent');
    if (!el) return;

    // Counted and totalled on the server (sql/perf-group-counts.sql), so the
    // numbers stay right past the API's 1,000-row limit.
    const group = selectedGroup;
    const { data: stats, error } = await db.rpc('group_stats', { p_group_id: group.id });
    if (selectedGroup?.id !== group.id) return;  // switched groups meanwhile
    if (error || !stats) {
        if (error) console.error('group_stats error:', error);
        el.innerHTML = '<p style="color:var(--dark-gray);">Could not load statistics.</p>';
        return;
    }

    const currencyOn = groupCurrencyEnabled(group);
    const sym = esc(group.currency_symbol);
    const money = n => Number(n || 0).toFixed(2);
    const memberStats = `
            <div class="info-item"><div class="info-label">Active Members</div><div class="info-value">${Number(stats.active_members) || 0}</div></div>
            <div class="info-item"><div class="info-label">Pending Candidates</div><div class="info-value">${Number(stats.pending_members) || 0}</div></div>`;
    const currencyStats = currencyOn ? `
            <div class="info-item"><div class="info-label">Total Supply</div><div class="info-value">${sym} ${money(stats.total_supply)}</div></div>
            <div class="info-item"><div class="info-label">Total Transactions</div><div class="info-value">${Number(stats.tx_count) || 0}</div></div>
            <div class="info-item"><div class="info-label">Fee Rate</div><div class="info-value">${(Number(group.fee_rate) * 100).toFixed(1)}%</div></div>
            <div class="info-item"><div class="info-label">Daily Income</div><div class="info-value">${sym} ${money(group.daily_income)}</div></div>
            <div class="info-item"><div class="info-label">30 Day Fees</div><div class="info-value">${sym} ${money(stats.fees_30d)}</div></div>
            <div class="info-item"><div class="info-label">30 Day Income</div><div class="info-value">${sym} ${money(stats.income_30d)}</div></div>` : '';
    el.innerHTML = `<div class="stats-grid">${memberStats}${currencyStats}</div>`;
}
