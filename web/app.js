/* Presentation only. state.json is a static, unconfigured view model, not a backend API. */
'use strict';
const $ = (selector) => document.querySelector(selector);
const escapeHTML = (value) => String(value ?? '—').replace(/[&<>"']/g, character => ({
  '&': '&amp;',
  '<': '&lt;',
  '>': '&gt;',
  '"': '&quot;',
  "'": '&#39;'
} [character]));
const statusTone = status => ({
  '执行失败': 'error',
  '当前超限': 'error',
  '数据过期': 'warning',
  '预测预警': 'warning',
  '更新中': 'warning'
} [status] || 'neutral');
const amount = (value, digits = 2) => value == null ? '—' : Number(value).toLocaleString('zh-CN', {
  minimumFractionDigits: digits,
  maximumFractionDigits: digits
});
let data;
let drafts = [];
let returnFocus;
const drawer = $('#drawer');
const feedback = (message, tone = 'neutral') => {
  $('#feedback').className = tone;
  $('#feedback').textContent = message;
};

function openDrawer(title, content) {
  if (!drawer.open) returnFocus = document.activeElement;
  $('#drawer-content').innerHTML = `<h2 id="drawer-title">${escapeHTML(title)}</h2>${content}`;
  if (!drawer.open) drawer.showModal();
  $('#close-drawer').focus();
}
$('#close-drawer').onclick = () => drawer.close();
drawer.addEventListener('close', () => returnFocus?.focus({
  preventScroll: true
}));

function renderRows() {
  if (!data) return;
  const query = $('#filter').value.trim().toLowerCase();
  const list = data[$('#list-kind').value].filter(row => `${row.name} ${row.code}`.toLowerCase().includes(query));
  $('#rows').innerHTML = list.length ? list.map(row => `<tr><td><b>${escapeHTML(row.name)}</b><br><span class="secondary">${escapeHTML(row.code)}</span></td><td>${amount(row.quantity,0)}</td><td>${amount(row.value)}</td><td>${row.weight == null ? '—' : amount(row.weight)+'%'}</td><td>${row.change == null ? '—' : (row.change > 0 ? '+' : '')+amount(row.change)+'%'}</td><td>${escapeHTML(row.status || '暂无行情')}${[row.quantity, row.value, row.weight, row.change].some(value => value == null) ? `<br><span class="secondary">— ${escapeHTML(row.missingReason || '相关字段未提供')}</span>` : ''}</td><td><button data-code="${escapeHTML(row.code)}">详情</button></td></tr>`).join('') : `<tr><td colspan="7" class="empty">${query ? '无匹配证券 · 请调整筛选条件' : '暂无数据 · 尚未接入账户与行情'}<br><span class="secondary">缺失值显示为 —，不作为零值参与比较。</span></td></tr>`;
  $('#rows').querySelectorAll('button').forEach(button => button.onclick = () => showDetail(button.dataset.code));
}

function showDetail(code) {
  const row = data[$('#list-kind').value].find(item => item.code === code);
  openDrawer(row.name, `<p class="secondary">${escapeHTML(row.code)} · ${$('#list-kind').selectedOptions[0].text}</p><dl><div><dt>持有数量</dt><dd>${amount(row.quantity,0)}</dd></div><div><dt>市值 / 元</dt><dd>${amount(row.value)}</dd></div><div><dt>数据状态</dt><dd>${escapeHTML(row.status || '暂无行情')}</dd></div></dl><p>风险结果：— 尚未配置</p><p class="secondary">编辑调整草稿不会修改当前持仓。</p><button class="primary" id="edit-draft">编辑调整草稿</button>`);
  $('#edit-draft').onclick = () => editDraft({
    code: row.code,
    name: row.name,
    target: '',
    note: ''
  });
}

function editDraft(draft) {
  openDrawer('调整草稿', `<p class="secondary">仅保留于当前页面，刷新后清除。尚未执行试算。</p><form id="draft-form"><label>证券代码<input name="code" required maxlength="20" value="${escapeHTML(draft.code)}"></label><label>方案名称<input name="name" required maxlength="80" value="${escapeHTML(draft.name)}"></label><label>目标权重 / %<input name="target" type="number" required min="0" max="100" step="0.01" value="${escapeHTML(draft.target)}"></label><label>备注<textarea name="note" maxlength="500">${escapeHTML(draft.note)}</textarea></label><button class="primary">保存草稿</button></form>`);
  $('#draft-form').onsubmit = event => {
    event.preventDefault();
    const fields = new FormData(event.currentTarget);
    const next = {
      id: draft.id ?? Date.now(),
      code: String(fields.get('code')).trim(),
      name: String(fields.get('name')).trim(),
      target: Number(fields.get('target')),
      note: String(fields.get('note'))
    };
    if (!next.code || !next.name) {
      const input = event.currentTarget.elements.namedItem(!next.code ? 'code' : 'name');
      input.setCustomValidity('请输入非空的证券代码或方案名称');
      input.reportValidity();
      input.oninput = () => input.setCustomValidity('');
      return;
    }
    drafts = [...drafts.filter(item => item.id !== next.id), next];
    renderDrafts();
    drawer.close();
    feedback('✓ 调整草稿已保留于当前页面；持仓未改变。');
  };
}

function renderDrafts() {
  $('#proposal-list').innerHTML = drafts.length ? drafts.map(draft => `<div class="proposal"><b>${escapeHTML(draft.name)}</b><p class="secondary">${escapeHTML(draft.code)} · 目标权重 ${amount(draft.target)}%<br>VaR：— 尚未配置 · 未试算</p><button data-edit="${draft.id}">编辑</button> <button data-preview="${draft.id}">预览确认</button></div>`).join('') : '<p class="secondary">暂无调整方案。创建草稿后可在此查看目标配置。</p>';
  $('#proposal-list').querySelectorAll('[data-edit]').forEach(button => button.onclick = () => editDraft(drafts.find(draft => String(draft.id) === button.dataset.edit)));
  $('#proposal-list').querySelectorAll('[data-preview]').forEach(button => button.onclick = () => {
    const draft = drafts.find(item => String(item.id) === button.dataset.preview);
    openDrawer('生成模拟订单前确认', `<p>${escapeHTML(draft.name)}</p><dl><div><dt>对象</dt><dd>${escapeHTML(draft.code)}</dd></div><div><dt>目标权重</dt><dd>${amount(draft.target)}%</dd></div><div><dt>预期结果</dt><dd>生成模拟订单，尚未成交</dd></div></dl><p>下一交易日尝试成交；实际成交后才更新持仓。</p><p class="warning">尚未配置 · 交易服务未接入，当前无法生成模拟订单。</p><p class="secondary">试算及同口径验证尚未完成。</p><button disabled>确认生成模拟订单</button>`);
  });
}

function renderRisk() {
  const risk = data.risk;
  const hypothetical = $('#series').selectedIndex === 1;
  $('#risk-value').textContent = hypothetical ? '—' : amount(risk.value);
  $('#risk-state').innerHTML = `<b class="${statusTone(risk.status)}">${escapeHTML(hypothetical ? '尚未配置' : risk.status)}</b><p class="secondary">${escapeHTML(hypothetical ? '固定配置后生成假设组合风险序列' : risk.reason)}<br>结果时点：${escapeHTML(risk.asOf)}</p>`;
  const points = hypothetical ? risk.hypothetical : risk.points;
  if (!points?.length) {
    $('#chart').innerHTML = '<div class="chart-empty">暂无风险序列<br>完成数据接入与方法配置后显示趋势</div>';
    return;
  }
  const values = points.filter(point => Number.isFinite(point.value));
  if (!values.length) {
    $('#chart').innerHTML = '<div class="chart-empty">— 序列数据缺失</div>';
    return;
  }
  const low = Math.min(...values.map(point => point.value)),
    high = Math.max(...values.map(point => point.value));
  const y = value => 140 - (value - low) / (high - low || 1) * 100;
  const x = index => 55 + index / Math.max(points.length - 1, 1) * 480;
  let segments = '',
    previous = false;
  points.forEach((point, index) => {
    if (!Number.isFinite(point.value)) {
      previous = false;
      return;
    }
    segments += `${previous ? 'L' : 'M'}${x(index)},${y(point.value)} `;
    previous = true;
  });
  $('#chart').innerHTML = `<svg viewBox="0 0 620 190" role="img" aria-label="${escapeHTML($('#series').value)}趋势，金额单位元"><path d="M55 40H560M55 90H560M55 140H560" stroke="#e3e7ed"/><text x="5" y="40">${amount(high,0)}</text><text x="5" y="145">${amount(low,0)}</text><path d="${segments}" fill="none" stroke="#245bb1" stroke-width="1.5"/>${points.map((point,index) => Number.isFinite(point.value) ? `<circle cx="${x(index)}" cy="${y(point.value)}" r="2.5" fill="#245bb1"/>` : '').join('')}<text x="55" y="177">${escapeHTML(points[0].date)}</text><text x="450" y="177">${escapeHTML(points.at(-1).date)}</text><text x="550" y="${y(values.at(-1).value)-8}">${amount(values.at(-1).value,0)}</text></svg>`;
}

function render() {
  $('#context').innerHTML = `<b>${escapeHTML(data.account)}</b><span class="label">${escapeHTML(data.mode)}</span><span>交易日期 ${escapeHTML(data.date)}</span><span>可见数据截止时点 ${escapeHTML(data.asOf)}</span><span>任务：${escapeHTML(data.task)}</span>`;
  $('#snapshot').textContent = data.snapshot || '— 尚未接入';
  $('#attention').innerHTML = data.alerts.length ? data.alerts.map(alert => `<div class="alert ${alert.kind === 'current' ? 'error' : 'warning'}"><b>${alert.kind === 'current' ? '! 当前超限告警' : '△ 预测超限预警'}</b><p>${escapeHTML(alert.message)}</p></div>`).join('') : `<div class="alert neutral"><b>${data.risk.status === '正常' ? '✓ 正常 · 当前未超限' : '— 风险状态待评估'}</b><p>${escapeHTML(data.risk.reason)}</p></div>`;
  $('#metrics').innerHTML = ['总资产 / 元', '持仓市值 / 元', '可用现金 / 元', '风险结果状态'].map((label, index) => `<div class="metric"><span class="secondary">${label}</span><strong>${index === 3 ? escapeHTML(data.risk.status) : amount(data.metrics[index])}</strong><span class="secondary">${index === 3 ? escapeHTML(data.risk.reason) : '组合快照 · '+escapeHTML(data.date)}</span></div>`).join('');
  renderRows();
  renderRisk();
  renderDrafts();
}
async function load() {
  $('#refresh').disabled = true;
  feedback(data ? '更新中 · 保留上次结果及其时点' : '正在读取工作台状态…');
  try {
    const response = await fetch('state.json', {
      cache: 'no-store'
    });
    if (!response.ok) throw new Error('状态读取失败');
    data = await response.json();
    render();
    feedback('✓ 状态已读取。账户与业务服务尚未接入。');
  } catch (error) {
    feedback('执行失败 · 无法读取工作台状态。请检查本地服务后点击“刷新状态”重试。已有结果保留。', 'error');
  } finally {
    $('#refresh').disabled = false;
  }
}
$('#filter').oninput = renderRows;
$('#list-kind').onchange = renderRows;
$('#series').onchange = () => data && renderRisk();
$('#new-proposal').onclick = () => editDraft({
  code: '',
  name: '',
  target: '',
  note: ''
});
$('#refresh').onclick = load;
document.querySelectorAll('nav a').forEach(link => link.onclick = () => {
  document.querySelectorAll('nav a').forEach(item => item.removeAttribute('aria-current'));
  link.setAttribute('aria-current', 'page');
});
load();
