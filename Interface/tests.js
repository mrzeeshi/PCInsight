(function () {
  'use strict';
  var pc = window.pc, add = pc.add, phys = document.getElementById('physical'), perf = document.getElementById('perf');
  // Order must match $physicalItems in PCInsight.ps1.
  var items = ['Display', 'Keyboard', 'Touchpad', 'Webcam', 'Microphone', 'Speakers', 'USB ports', 'HDMI', 'Ethernet port', 'Audio jack', 'Charging connector', 'Hinges', 'Screws', 'Screen frame', 'Keyboard wear', 'Cracks', 'Battery swelling'];
  var hints = [
    'Run the screen test above. Fail it for dead pixels, lines or large patches.',
    'Run the keyboard test above. Retry unlit keys in Notepad before failing them.',
    'Use the touchpad box above.',
    'Click Show webcam. Check the picture is clear.',
    'Click Record 5 seconds, then play it back.',
    'Click Left speaker and Right speaker. Listen for the correct side and buzzing.',
    'Plug a USB stick into every port and open it.',
    'Connect a TV or monitor, press Windows+P and choose Duplicate. No HDMI screen: leave Not tested.',
    'Plug in a router cable, run Scan hardware and check Ethernet shows Up.',
    'Plug in earphones and use the speaker buttons.',
    'Connect the charger. Windows should show charging, without cutting out when the plug moves slightly.',
    'Open and close the lid slowly. Look for stiffness, looseness or creaking.',
    'Look underneath for missing or damaged screws.',
    'Look for gaps or lifting around the screen.',
    'Look for faded, loose or missing keys.',
    'Check the corners, lid and areas around ports.',
    'Look for a raised keyboard or touchpad, a bulging base or rocking on a flat table. If found, unplug, stop using it and see a technician.'
  ];
  var states = ['Not tested', 'Passed', 'Failed', 'Attention required', 'Unavailable'];
  var picks = [];
  function button(parent, text, fn) { var b = add(parent, 'button', text); b.onclick = fn; return b; }

  // Display
  var screen = add(document.body, 'div'); screen.className = 'screen'; screen.hidden = true;
  var colors = ['#fff', '#000', '#f00', '#0f0', '#00f'], c = 0;
  function closeScreen() { screen.hidden = true; if (document.fullscreenElement) { document.exitFullscreen(); } }
  screen.onclick = function () { c += 1; if (c === colors.length) { closeScreen(); } else { screen.style.background = colors[c]; } };
  document.addEventListener('fullscreenchange', function () { if (!document.fullscreenElement) { screen.hidden = true; } });
  add(phys, 'p', 'Screen: click to change colour. Look for dead pixels, patches, flicker and light bleed.');
  button(phys, 'Start screen test', function () { c = 0; screen.style.background = colors[0]; screen.hidden = false; screen.requestFullscreen(); });

  // Keyboard
  add(phys, 'p', 'Keyboard: press every key. Hold Fn with F1 to F12 if they change volume or brightness. Do not press Num Lock. Fn and Print Screen may not register; check them by their effect.');
  var codes = 'Escape F1 F2 F3 F4 F5 F6 F7 F8 F9 F10 F11 F12 Delete Backquote Digit1 Digit2 Digit3 Digit4 Digit5 Digit6 Digit7 Digit8 Digit9 Digit0 Minus Equal Backspace Tab KeyQ KeyW KeyE KeyR KeyT KeyY KeyU KeyI KeyO KeyP BracketLeft BracketRight Backslash CapsLock KeyA KeyS KeyD KeyF KeyG KeyH KeyJ KeyK KeyL Semicolon Quote Enter ShiftLeft KeyZ KeyX KeyC KeyV KeyB KeyN KeyM Comma Period Slash ShiftRight ControlLeft MetaLeft AltLeft Space AltRight ControlRight ArrowLeft ArrowUp ArrowDown ArrowRight'.split(' ');
  var keys = {}, listening = false;
  var toggle = button(phys, 'Start keyboard test', function () { listening = !listening; toggle.textContent = listening ? 'Stop keyboard test' : 'Start keyboard test'; toggle.blur(); });
  var count = add(phys, 'span', '0 of ' + codes.length + ' keys'), board = add(phys, 'div'); board.className = 'keys';
  codes.forEach(function (code) { keys[code] = add(board, 'span', code.replace(/^(Key|Digit|Arrow)/, '')); });
  document.addEventListener('keydown', function (e) {
    if (!listening) { return; }
    e.preventDefault();
    if (/^Numpad[0-9]|^NumpadDecimal/.test(e.code) && e.location === 3) {
      pc.say('Number pad input detected. If letters are typing numbers, turn Num Lock off.');
    }
    if (keys[e.code]) { keys[e.code].className = 'hit'; count.textContent = board.querySelectorAll('.hit').length + ' of ' + codes.length + ' keys'; }
  });

  // Touchpad
  var pad = add(phys, 'div', 'Touchpad: move, left click, right click, two-finger scroll and pinch here.'); pad.className = 'pad';
  var seen = {};
  function mark(n) { seen[n] = true; pad.textContent = 'Detected: ' + Object.keys(seen).join(', '); }
  pad.onmousemove = function () { mark('movement'); };
  pad.onclick = function () { mark('left click'); };
  pad.oncontextmenu = function (e) { e.preventDefault(); mark('right click'); };
  pad.addEventListener('wheel', function (e) { e.preventDefault(); mark(e.ctrlKey ? 'pinch' : 'scroll'); }, { passive: false });

  // Camera and microphone
  var video = add(phys, 'video'); video.autoplay = video.muted = true; video.playsInline = true;
  var audio = add(phys, 'audio'); audio.controls = true;
  var stream = null;
  function stopMedia() { if (stream) { stream.getTracks().forEach(function (t) { t.stop(); }); stream = null; video.srcObject = null; } }
  function media(kind, use) {
    stopMedia();
    if (!navigator.mediaDevices) { pc.say('This browser cannot open devices. Use the Windows Camera or Sound Recorder app instead.'); return; }
    navigator.mediaDevices.getUserMedia(kind).then(function (s) { stream = s; use(s); })
      .catch(function (e) { pc.say('Could not open the device (' + e.name + '). Check Windows privacy settings and browser permission.'); });
  }
  button(phys, 'Show webcam', function () { media({ video: true }, function (s) { video.srcObject = s; }); });
  button(phys, 'Record 5 seconds', function () {
    media({ audio: true }, function (s) {
      var parts = [], rec = new MediaRecorder(s);
      rec.ondataavailable = function (e) { parts.push(e.data); };
      rec.onstop = function () { stopMedia(); audio.src = URL.createObjectURL(new Blob(parts, { type: rec.mimeType })); pc.say('Recording ready. Play it back.'); };
      rec.start(); pc.say('Recording. Speak now.'); setTimeout(function () { rec.stop(); }, 5000);
    });
  });
  button(phys, 'Stop camera', stopMedia);
  function tone(pan) {
    var ctx = new AudioContext(), o = ctx.createOscillator(), g = ctx.createGain(), p = ctx.createStereoPanner();
    g.gain.value = 0.15; p.pan.value = pan; o.connect(g); g.connect(p); p.connect(ctx.destination);
    o.start(); o.stop(ctx.currentTime + 1); o.onended = function () { ctx.close(); };
  }
  button(phys, 'Left speaker', function () { tone(-1); });
  button(phys, 'Right speaker', function () { tone(1); });

  add(phys, 'p', 'Inspect each item yourself, then record what you found.');
  var table = add(phys, 'table');
  items.forEach(function (name) {
    var row = add(table, 'tr'), head = add(row, 'th', name); add(head, 'p', hints[picks.length]).className = 'hint';
    var sel = add(add(row, 'td'), 'select'); sel.setAttribute('aria-label', name);
    states.forEach(function (s, i) { add(sel, 'option', s).value = i; });
    picks.push(sel);
  });
  button(phys, 'Save inspection', function () {
    var codesSent = picks.map(function (s) { return s.value; }).join('');
    pc.api('POST', '/api/physical', { 'X-PCInsight-Results': codesSent }).then(function (r) { pc.say(r.savedTo ? 'Saved ' + r.savedTo : 'NOT saved. Check the drive.'); }).catch(function (e) { pc.say(e.message); });
  });

  // Performance
  var out = null, cancel = false;
  function rows(list) {
    list.forEach(function (item) {
      var t = add(out, 'table');
      Object.keys(item).forEach(function (k) { var r = add(t, 'tr'); add(r, 'th', k); add(r, 'td', String(item[k])); });
    });
  }
  function busy(on) { quick.disabled = load.disabled = on; stop.disabled = !on; }
  function fail(e) { busy(false); pc.say('Test failed: ' + e.message); }
  add(perf, 'p', 'Results change with power mode, temperature and other running apps. Plug in the charger first.');
  var quick = button(perf, 'Quick test (memory, disk, processes)', function () {
    busy(true); stop.disabled = true; pc.say('Testing...');
    pc.api('POST', '/api/perf-quick').then(function (r) { out.textContent = ''; rows(r.summary); rows(r.processes); busy(false); pc.say('Quick test finished.'); }).catch(fail);
  });
  var agree = add(add(perf, 'p'), 'label'), box = add(agree, 'input'); box.type = 'checkbox';
  agree.appendChild(document.createTextNode(' The 60-second load test heats the processor. The computer has clear vents and I want to run it.'));
  function finish(why) { pc.api('POST', '/api/perf-finish').then(function (r) { rows([r.result]); busy(false); pc.say(why); }).catch(fail); }
  function step() {
    if (cancel) { finish('Load test cancelled.'); return; }
    pc.api('POST', '/api/perf-step').then(function (r) {
      rows([r.sample]);
      if (r.done) { finish(r.reason); } else { step(); }
    }).catch(fail);
  }
  var load = button(perf, 'Run load test', function () {
    if (!box.checked) { pc.say('Tick the box to allow the load test.'); return; }
    busy(true); cancel = false; out.textContent = ''; pc.say('Load test running...');
    pc.api('POST', '/api/perf-start').then(step).catch(fail);
  });
  var stop = button(perf, 'Cancel load test', function () { cancel = true; pc.say('Stopping after this step...'); });
  stop.disabled = true;
  out = add(perf, 'div');
}());
