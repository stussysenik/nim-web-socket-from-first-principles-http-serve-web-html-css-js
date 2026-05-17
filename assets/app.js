// app.js — WebSocket client for the presentation gallery
// Connects to the Nim server, handles slide navigation,
// cursor sharing, echo demo, and frame inspection.

(function () {
  'use strict';

  const WS_URL = `ws://${location.host}`;
  const RECONNECT_DELAY = 1500;
  const MAX_RECONNECT_DELAY = 10000;

  let ws = null;
  let currentSlide = 0;
  let totalSlides = 6;
  let reconnectTimer = null;
  let reconnectAttempts = 0;
  let myCursorColor = null;

  // DOM elements
  const slideContainer = document.getElementById('slide-container');
  const slideCounter = document.getElementById('slide-counter');
  const prevBtn = document.getElementById('prev-btn');
  const nextBtn = document.getElementById('next-btn');
  const connStatus = document.getElementById('connection-status');
  const userCount = document.getElementById('user-count');

  // ---- Connection management ----

  function setStatus(state) {
    connStatus.className = state;
    switch (state) {
      case 'connected': connStatus.textContent = 'Connected'; break;
      case 'disconnected': connStatus.textContent = 'Disconnected'; break;
      case 'connecting': connStatus.textContent = 'Connecting...'; break;
    }
  }

  function connect() {
    if (ws && (ws.readyState === WebSocket.OPEN || ws.readyState === WebSocket.CONNECTING)) {
      return;
    }

    setStatus('connecting');
    try {
      ws = new WebSocket(WS_URL);
    } catch (e) {
      scheduleReconnect();
      return;
    }

    ws.binaryType = 'arraybuffer';

    ws.onopen = function () {
      setStatus('connected');
      reconnectAttempts = 0;
      loadSlide(currentSlide);
    };

    ws.onmessage = function (event) {
      handleMessage(event.data);
    };

    ws.onclose = function () {
      setStatus('disconnected');
      cleanupCursors();
      scheduleReconnect();
    };

    ws.onerror = function () {
      // onclose will follow
    };
  }

  function scheduleReconnect() {
    if (reconnectTimer) return;
    const delay = Math.min(RECONNECT_DELAY * Math.pow(1.5, reconnectAttempts), MAX_RECONNECT_DELAY);
    reconnectAttempts++;
    reconnectTimer = setTimeout(function () {
      reconnectTimer = null;
      connect();
    }, delay);
  }

  // ---- Message handling ----

  function handleMessage(data) {
    try {
      const msg = JSON.parse(data);
      switch (msg.type) {
        case 'slide':
          setSlide(msg.index);
          break;
        case 'cursors':
          renderCursors(msg.cursors);
          break;
        case 'echo':
          appendEcho(msg.text);
          break;
        case 'stats':
          userCount.textContent = msg.users + ' user' + (msg.users !== 1 ? 's' : '') + ' online';
          break;
      }
    } catch (e) {
      // Binary or non-JSON — could be a binary frame demo
      console.log('Non-JSON message received');
    }
  }

  function send(msg) {
    if (ws && ws.readyState === WebSocket.OPEN) {
      ws.send(JSON.stringify(msg));
    }
  }

  // ---- Slide management ----

  function setSlide(index) {
    if (index === currentSlide) return;
    currentSlide = index;
    loadSlide(index);
  }

  function loadSlide(index) {
    slideContainer.innerHTML = '<div style="padding:20px;color:#606080;">Loading...</div>';

    const slidePath = '/slides/' + ('0' + (index + 1)).slice(-2) + '-';
    const names = ['handshake', 'echo', 'binary', 'heartbeat', 'frames', 'cursors'];
    const path = '/slides/' + ('0' + (index + 1)).slice(-2) + '-' + names[index % names.length];

    fetch(path)
      .then(function (res) {
        if (!res.ok) throw new Error('Slide not found');
        return res.text();
      })
      .then(function (html) {
        slideContainer.innerHTML = '<div class="slide-content">' + html + '</div>';
        slideCounter.textContent = (index + 1) + ' / ' + totalSlides;
        initSlide(index);
      })
      .catch(function () {
        slideContainer.innerHTML = '<div class="slide-content"><h1>Slide ' + (index + 1) + '</h1><p>Content unavailable.</p></div>';
        slideCounter.textContent = (index + 1) + ' / ' + totalSlides;
      });
  }

  function initSlide(index) {
    switch (index + 1) {
      case 2: initEchoSlide(); break;
      case 6: initCursorSlide(); break;
    }
  }

  // ---- Slide 2: Echo Chamber ----

  function initEchoSlide() {
    const input = document.getElementById('echo-input');
    if (!input) return;

    input.addEventListener('keydown', function (e) {
      if (e.key === 'Enter') {
        e.preventDefault();
        const text = input.value.trim();
        if (text) {
          send({ type: 'echo', text: text });
          input.value = '';
        }
      }
    });
  }

  function appendEcho(text) {
    const output = document.getElementById('echo-output');
    if (!output) return;
    const div = document.createElement('div');
    div.className = 'echo-line';
    div.textContent = text;
    output.appendChild(div);
    output.scrollTop = output.scrollHeight;
  }

  // ---- Slide 6: Cursor Sharing ----

  function initCursorSlide() {
    const canvas = document.getElementById('cursor-canvas');
    if (!canvas) return;

    // Generate a color for this client
    const hue = Math.floor(Math.random() * 360);
    myCursorColor = 'hsl(' + hue + ', 70%, 55%)';

    canvas.addEventListener('mousemove', function (e) {
      const rect = canvas.getBoundingClientRect();
      const x = ((e.clientX - rect.left) / rect.width) * 100;
      const y = ((e.clientY - rect.top) / rect.height) * 100;
      send({ type: 'cursor', x: Math.round(x * 100) / 100, y: Math.round(y * 100) / 100, color: myCursorColor });
    });
  }

  function renderCursors(cursors) {
    const canvas = document.getElementById('cursor-canvas');
    if (!canvas) return;

    // Remove old cursor elements
    const existing = canvas.querySelectorAll('.cursor-dot, .cursor-label');
    for (var i = 0; i < existing.length; i++) {
      existing[i].remove();
    }

    for (var j = 0; j < cursors.length; j++) {
      var c = cursors[j];
      var dot = document.createElement('div');
      dot.className = 'cursor-dot';
      dot.style.left = c.x + '%';
      dot.style.top = c.y + '%';
      dot.style.background = c.color || '#5af';
      canvas.appendChild(dot);

      var label = document.createElement('div');
      label.className = 'cursor-label';
      label.style.left = c.x + '%';
      label.style.top = c.y + '%';
      label.textContent = c.id || 'User';
      canvas.appendChild(label);
    }
  }

  function cleanupCursors() {
    const canvas = document.getElementById('cursor-canvas');
    if (!canvas) return;
    const existing = canvas.querySelectorAll('.cursor-dot, .cursor-label');
    for (var i = 0; i < existing.length; i++) {
      existing[i].remove();
    }
  }

  // ---- Navigation ----

  function navigate(direction) {
    send({ type: 'navigate', direction: direction });
  }

  prevBtn.addEventListener('click', function () { navigate('prev'); });
  nextBtn.addEventListener('click', function () { navigate('next'); });

  document.addEventListener('keydown', function (e) {
    if (e.key === 'ArrowLeft') {
      e.preventDefault();
      navigate('prev');
    } else if (e.key === 'ArrowRight') {
      e.preventDefault();
      navigate('next');
    }
  });

  // ---- Init ----
  loadSlide(0);
  connect();
})();
