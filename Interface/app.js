(function () {
  'use strict';
  var token = location.hash.slice(1);
  var el = function (id) { return document.getElementById(id); };
  var say = function (text, state) {
    var message = el('message');
    message.textContent = '';
    var indicator = document.createElement('span');
    indicator.className = 'message-indicator';
    message.appendChild(indicator);
    var label = document.createElement('span');
    label.textContent = text;
    message.appendChild(label);
    if (state) { message.setAttribute('data-state', state); }
    else { message.removeAttribute('data-state'); }
  };

  function api(method, path, extra) {
    var headers = Object.assign({ 'X-PCInsight-Token': token }, extra);
    return fetch(path, { method: method, headers: headers }).then(function (r) {
      return r.json().then(function (body) {
        if (!r.ok) { throw new Error(body.error || 'Request failed'); }
        return body;
      });
    });
  }

  el('secure').textContent = window.isSecureContext ? 'Yes (devices not tested yet)' : 'No';

  api('GET', '/api/status').then(function (s) {
    el('server').textContent = 'Passed';
    el('os').textContent = s.windows11 ? 'Yes' : 'No. Results may be incomplete.';
    el('admin').textContent = s.administrator ? 'Yes' : 'No. Some later checks will be unavailable.';
    el('ps').textContent = s.powershell;
    el('folder').textContent = s.reportFolder || 'Unavailable';
    el('scan').disabled = el('health').disabled = el('assess').disabled = el('report').disabled = el('test').disabled = el('stop').disabled = false;
    say('Connected.');
  }).catch(function (e) {
    say('Could not connect: ' + e.message + '. Start PCInsight.bat again and use the page it opens.', 'error');
  });

  function add(parent, tag, text) {
    var node = document.createElement(tag);
    if (text !== undefined) { node.textContent = text; }
    return parent.appendChild(node);
  }

  function statusClass(status) {
    var value = String(status || '').toLowerCase();
    if (value.indexOf('fail') !== -1 || value.indexOf('error') !== -1) { return 'failed'; }
    if (/warning|partial|not|attention|inconclusive|unavailable/.test(value)) { return 'warning'; }
    return '';
  }

  function show(inventory) {
    var root = el('inventory');
    root.textContent = '';
    if (!inventory || !Array.isArray(inventory.sections)) { return; }

    inventory.sections.forEach(function (s, index) {
      var section = add(root, 'details');
      section.className = 'result-section';
      section.open = false;

      var summary = add(section, 'summary');
      add(summary, 'span', s.name).className = 'section-name';
      var collected = s.status === 'Passed' && inventory.reportType !== 'hardware-health';
      var badge = add(summary, 'span', collected ? 'Completed' : s.status);
      badge.className = 'section-status ' + statusClass(s.status);

      var body = add(section, 'div');
      body.className = 'section-body';
      if (s.note) { add(body, 'p', s.note).className = 'section-note'; }

      (s.items || []).forEach(function (item, itemIndex) {
        var detail = add(body, 'details');
        detail.className = 'result-item';
        var itemSummary = add(detail, 'summary');
        var keys = Object.keys(item);
        var heading = keys.length ? String(item[keys[0]]) : ('Details ' + (itemIndex + 1));
        if (item.Verdict) { heading += ': ' + item.Verdict; }
        itemSummary.textContent = heading.length > 72 ? heading.slice(0, 69) + '...' : heading;

        var table = add(detail, 'table');
        table.className = 'result-table';
        keys.forEach(function (key) {
          var row = add(table, 'tr');
          add(row, 'th', key).scope = 'row';
          add(row, 'td', String(item[key]));
        });
      });
    });
  }

  function run(path) {
    el('scan').disabled = el('health').disabled = el('assess').disabled = el('report').disabled = true;
    say('Scanning. This can take up to a minute.', 'working');
    api('POST', path).then(function (r) {
      show(r.inventory);
      say(r.savedTo ? 'Scan finished. Saved to ' + r.savedTo : 'Scan finished, but the report was NOT saved. Check the drive.');
    }).catch(function (e) { say('Scan failed: ' + e.message, 'error'); })
      .then(function () { el('scan').disabled = el('health').disabled = el('assess').disabled = el('report').disabled = false; });
  }
  el('scan').onclick = function () { run('/api/inventory'); };
  el('health').onclick = function () { run('/api/health'); };
  el('assess').onclick = function () { run('/api/assess'); };

  el('report').onclick = function () {
    el('report').disabled = true;
    say('Building the report. This can take a minute.', 'working');
    api('POST', '/api/report').then(function (r) {
      show({ reportType: 'insights', sections: r.insights });
      say(r.savedTo ? 'Report saved. Open this file to read or print it: ' + r.savedTo : 'Report NOT saved. Check the drive.');
    }).catch(function (e) { say('Report failed: ' + e.message, 'error'); })
      .then(function () { el('report').disabled = false; });
  };

  window.pc = { api: api, say: say, add: add };

  el('test').onclick = function () {
    api('POST', '/api/selftest').then(function (r) { say('Saved ' + r.file + ' in ' + r.folder); })
      .catch(function (e) { say('Report not saved: ' + e.message, 'error'); });
  };

  el('stop').onclick = function () {
    api('POST', '/api/shutdown').then(function () {
      el('scan').disabled = el('health').disabled = el('assess').disabled = el('report').disabled = el('test').disabled = el('stop').disabled = true;
      say('PCInsight has stopped. You can close this tab and eject the drive.');
    }).catch(function (e) { say('Could not stop: ' + e.message, 'error'); });
  };

  setInterval(function () { api('GET', '/api/status').catch(function () {}); }, 60000);
}());
