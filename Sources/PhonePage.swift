import CryptoKit
import Foundation

/// The page the phone shows. One piece, with nothing fetched from anywhere else. Words from the Mac are only ever put in as text.
enum PhonePage {
    private static func pin(_ s: String) -> String { "'sha256-" + Data(SHA256.hash(data: Data(s.utf8))).base64EncodedString() + "'" }
    /// Sent with every reply. Only this exact script and style may run, and no other page may hold or read this one.
    static let guards: [(String, String)] = [
        ("Content-Security-Policy", "default-src 'none'; script-src \(pin(script)); style-src \(pin(style)); img-src blob:; connect-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'; require-trusted-types-for 'script'"),
        ("X-Frame-Options", "DENY"), ("X-Content-Type-Options", "nosniff"), ("Cache-Control", "no-store"), ("Referrer-Policy", "same-origin"),
        ("Cross-Origin-Opener-Policy", "same-origin"), ("Cross-Origin-Resource-Policy", "same-origin"), ("Permissions-Policy", "camera=(), microphone=(), geolocation=(), clipboard-read=()"),
    ]
    static let html = Data(("<!DOCTYPE html><html lang=\"en\"><head><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width, initial-scale=1, viewport-fit=cover\"><meta name=\"color-scheme\" content=\"dark\"><meta name=\"theme-color\" content=\"#0b0c10\"><meta name=\"robots\" content=\"noindex\"><title>eve</title><style>" + style + "</style></head><body>" + body + "<script>" + script + "</script></body></html>").utf8)

    static let body = """
    <section id="door"><h1 id="title">eve</h1><p id="number" hidden></p><p id="hello" role="status">Connecting</p></section>
    <main id="room" hidden>
    <figure><img id="screen" alt="Your Mac's screen" hidden><p id="blank">Waiting for the picture</p></figure>
    <div id="side">
    <p id="step" role="status"></p>
    <section id="card" hidden><p id="question"></p><div class="pair"><button id="no" type="button">No</button><button id="yes" type="button">Yes</button></div></section>
    <p id="note" hidden></p>
    <form id="form" autocomplete="off"><input id="words" type="text" maxlength="1000" placeholder="Tell eve what to do" aria-label="Tell eve what to do" enterkeyhint="send" autocapitalize="sentences"><button id="send" type="submit">Send</button></form>
    <button id="stop" type="button">Stop</button>
    </div></main>
    """

    static let style = """
    *{box-sizing:border-box;margin:0}
    [hidden]{display:none!important}
    html{-webkit-text-size-adjust:100%}
    body{background:#0b0c10;color:#eceef3;font:17px/1.45 -apple-system,system-ui,Roboto,sans-serif;min-height:100vh;min-height:100dvh;-webkit-tap-highlight-color:transparent}
    #door{min-height:100vh;min-height:100dvh;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:14px;padding:32px;text-align:center}
    #door h1{font-size:28px;font-weight:650}
    #door p{color:#a9afbd;max-width:320px}
    #door #number{font-size:64px;line-height:1.1;font-weight:700;letter-spacing:.12em;margin-right:-.12em;color:#fff;font-variant-numeric:tabular-nums}
    #room{height:100vh;height:100dvh;display:flex;flex-direction:column;gap:12px;padding:max(10px,env(safe-area-inset-top)) max(12px,env(safe-area-inset-right)) max(12px,env(safe-area-inset-bottom)) max(12px,env(safe-area-inset-left))}
    figure{flex:none;min-height:180px;display:flex;align-items:center;justify-content:center;background:#14161c;border-radius:12px;overflow:hidden}
    #screen{display:block;width:100%;max-height:52vh;object-fit:contain}
    #blank{color:#a9afbd;padding:24px;text-align:center}
    #side{flex:1;min-height:0;display:flex;flex-direction:column;gap:12px}
    #step{color:#a9afbd;min-height:1.45em;overflow-wrap:anywhere}
    #step.on{color:#7fd6e8}
    #note{flex:0 1 auto;min-height:0;overflow:auto;white-space:pre-wrap;overflow-wrap:anywhere;background:#171a21;border-radius:12px;padding:12px 14px}
    #card{flex:0 1 auto;min-height:120px;overflow:auto;background:#1f242e;border-radius:14px;padding:14px}
    #question{font-size:19px;font-weight:600;white-space:pre-wrap;overflow-wrap:anywhere;margin-bottom:14px}
    .pair{display:flex;gap:12px}
    .pair button{flex:1}
    form{display:flex;gap:10px;margin-top:auto}
    input{flex:1;min-width:0;height:54px;padding:0 16px;font:inherit;color:#fff;background:#1b1e26;border:1px solid #6b7384;border-radius:14px}
    input::placeholder{color:#a9afbd;opacity:1}
    button{height:54px;padding:0 20px;font:inherit;font-weight:650;color:#fff;background:#343b49;border:0;border-radius:14px;touch-action:manipulation}
    button:active{filter:brightness(1.25)}
    button:disabled{opacity:.5}
    button:focus-visible,input:focus-visible{outline:3px solid #7fd6e8;outline-offset:2px}
    #yes,#send{background:#eceef3;color:#0b0c10}
    #stop{flex:none;width:100%;height:64px;font-size:20px;background:#b3261e}
    @media (orientation:landscape){
    #room{flex-direction:row}
    figure{flex:1.5;min-width:0;min-height:0}
    #screen{max-height:100%;height:100%}
    #side{flex:1;min-width:250px;gap:8px}
    #stop{height:54px}
    }
    """

    static let script = """
    'use strict';
    (() => {
      const $ = id => document.getElementById(id), nap = ms => new Promise(r => setTimeout(r, ms));
      let open = false, over = false, shown = '', seen = 0, picture = '', stepUntil = 0;
      const end = why => {
        over = true; open = false; $('room').hidden = true; $('door').hidden = false; $('number').hidden = true;
        $('screen').removeAttribute('src'); if (picture) { URL.revokeObjectURL(picture); picture = ''; }
        $('title').textContent = 'eve'; $('hello').textContent = why;
      };
      const call = async (path, what) => {
        const c = new AbortController(), t = setTimeout(() => c.abort(), path === '/state' || path === '/screen' ? 4000 : 9000);
        try {
          const r = await fetch(path, { method: 'POST', credentials: 'same-origin', cache: 'no-store', redirect: 'error', signal: c.signal,
            headers: { 'Content-Type': 'application/json', 'X-Eve': 'phone' }, body: JSON.stringify(what || {}) });
          if (path === '/screen' && r.status === 200) return { status: 200, shot: await r.blob(), no: Number(r.headers.get('X-Shot')) || 0 };
          return { status: r.status, o: r.status === 204 ? {} : await r.json() };
        } finally { clearTimeout(t); }
      };
      const off = 'Phone control is off. Turn it on again from eve on your Mac.';

      // An old picture or question must not look live. It comes back by itself after a short gap in the Wi-Fi.
      const lost = yes => {
        if (over || yes === $('room').hidden) return;
        $('room').hidden = yes; $('door').hidden = !yes; $('number').hidden = true; $('title').textContent = "Can't reach your Mac"; $('hello').textContent = 'Phone control may be off. If it is, turn it on again from eve.';
        if (yes) { shown = ''; $('card').hidden = true; seen = 0; $('screen').hidden = true; $('blank').hidden = false; }
      };
      const state = async () => {
        let bad = 0;
        while (!over) {
          if (document.hidden) { await nap(300); continue; }
          try {
            const r = await call('/state');
            if (r.status === 401 || r.status === 403) return end(off);
            if (r.status === 200) { bad = 0; lost(false); show(r.o); }
          } catch (e) { if (!document.hidden) { if (++bad >= 40) return end(off); if (bad >= 2) lost(true); } }
          await nap(700);
        }
      };
      const show = o => {
        const ask = o.ask;
        if (Date.now() > stepUntil) { $('step').textContent = o.step || (o.busy ? 'Working' : 'Ready'); $('step').className = o.busy ? 'on' : ''; }
        $('note').hidden = !o.note || !!ask; if ($('note').textContent !== (o.note || '')) $('note').textContent = o.note || '';
        const id = ask ? ask.id : '';
        if (id !== shown) {
          shown = id; $('card').hidden = !ask; $('question').textContent = ask ? ask.text : '';
          // A tap already on its way must not land on a question that has just appeared.
          $('yes').disabled = $('no').disabled = true;
          if (ask) setTimeout(() => { if (shown === id) $('yes').disabled = $('no').disabled = false; }, 700);
        }
      };
      const say = s => { $('step').textContent = s; stepUntil = Date.now() + 1800; };
      const answer = async yes => {
        const id = shown; if (!id) return; $('yes').disabled = $('no').disabled = true;
        try { const r = await call('/answer', { id, yes }); say(r.status === 200 && r.o.ok ? (yes ? 'Yes sent' : 'No sent') : 'That question has gone'); }
        catch (e) { say("That didn't reach your Mac"); if (shown === id) $('yes').disabled = $('no').disabled = false; }
      };
      const screen = async () => {
        while (!over) {
          if (document.hidden) { await nap(300); continue; }
          let wait = 330;
          try {
            const r = await call('/screen', { seen });
            if (over) return;
            if (r.shot && !document.hidden) {
              const u = URL.createObjectURL(r.shot), was = picture; seen = r.no; picture = u; $('screen').src = u; $('screen').hidden = false; $('blank').hidden = true;
              if (was) setTimeout(() => URL.revokeObjectURL(was), 1000);
            } else if (r.status === 423) {
              seen = 0; $('screen').hidden = true; $('screen').removeAttribute('src'); $('blank').hidden = false; $('blank').textContent = 'The picture is hidden for now'; wait = 1000;
            } else if (r.status !== 204) wait = 1500;
          } catch (e) { wait = 1500; }
          await nap(wait);
        }
      };
      const enter = () => { open = true; $('door').hidden = true; $('room').hidden = false; state(); screen(); };

      $('yes').addEventListener('click', () => answer(true));
      $('no').addEventListener('click', () => answer(false));
      $('stop').addEventListener('click', async () => { say('Stopping'); try { await call('/stop'); say('Stopped'); } catch (e) { say("That didn't reach your Mac. Try again"); } });
      $('form').addEventListener('submit', async e => {
        e.preventDefault(); const w = $('words').value.trim(); if (!w || !open) return;
        $('send').disabled = true;
        try {
          const r = await call('/ask', { words: w });
          if (r.status === 200 && r.o.ok) { $('words').value = ''; $('words').blur(); say('Sent'); } else say(r.status === 429 ? 'Wait a moment, then send again' : "That didn't work. Try again");
        } catch (x) { say("That didn't reach your Mac. Try again"); }
        $('send').disabled = false;
      });

      (async () => {
        const code = location.hash.slice(1).split('.')[0];
        history.replaceState(null, '', '/');       // the code leaves the address bar and the history
        try {
          if (!code) {
            const r = await call('/state');
            return r.status === 200 ? enter() : end('To use this page, scan the code eve shows on your Mac.');
          }
          const r = await call('/pair', { code });
          if (r.status !== 200) return end("That code didn't work. Get a new one from eve on your Mac.");
          $('title').textContent = 'Check the number'; $('number').textContent = r.o.number; $('number').hidden = false; $('hello').textContent = 'If your Mac shows the same number, click Yes there.';
          let bad = 0;
          while (!over) {
            await nap(900);
            try {
              const w = await call('/wait');
              if (w.status !== 200) return end("Your Mac didn't let this phone in.");
              if (w.o.in) return enter();
            } catch (e) { if (++bad >= 4) return end("Your Mac didn't let this phone in."); }
          }
        } catch (e) { end(off); }
      })();
    })();
    """
}
