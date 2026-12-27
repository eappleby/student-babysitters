// Student Babysitters. Sending through a Gmail account, for the time before
// CloudMailin is set up. _mail.js decides which of the two is used.
//
// Gmail has no plain web address to post a message to with an app password,
// so this speaks SMTP to smtp.gmail.com over TLS, one message to a connection.

const HOST = "smtp.gmail.com";
const enc = new TextEncoder();
const b64 = (text) => { let s = ""; for (const b of enc.encode(text)) s += String.fromCharCode(b); return btoa(s); };
const wrap = (s) => s.replace(/.{76}/g, "$&\r\n");
const ADDRESS = /^[^\s<>"@\\]+@[^\s<>"@\\]+$/;

/** The message as Gmail takes it. Every part that varies is base64, so nothing in it can end the message or add a header. */
export function mime({ from, to, subject, html, plain, headers = {} }) {
  const mark = "sbs" + crypto.randomUUID().replace(/-/g, "");
  const part = (type, body) => "--" + mark + "\r\nContent-Type: " + type + "; charset=utf-8\r\nContent-Transfer-Encoding: base64\r\n\r\n" + wrap(b64(body)) + "\r\n";
  // A subject goes in short encoded words, split between characters.
  const words = [];
  let word = "";
  for (const c of subject) { if (enc.encode(word + c).length > 42) { words.push(word); word = ""; } word += c; }
  words.push(word);
  return "From: Student Babysitters <" + from + ">\r\nTo: <" + to + ">\r\nSubject: " + words.map((w) => "=?UTF-8?B?" + b64(w) + "?=").join("\r\n ") +
    "\r\nDate: " + new Date().toUTCString().replace("GMT", "+0000") + "\r\nMessage-ID: <" + crypto.randomUUID() + "@" + from.split("@")[1] + ">" +
    Object.entries(headers).map(([k, v]) => "\r\n" + k + ": " + String(v).replace(/[\r\n]/g, "")).join("") +
    "\r\nMIME-Version: 1.0\r\nContent-Type: multipart/alternative; boundary=\"" + mark + "\"\r\n\r\n" + part("text/plain", plain) + part("text/html", html) + "--" + mark + "--\r\n";
}

/** Sends one message. Throws with Gmail's own words when it is refused. env.CONNECT stands in for the network in tests. */
export async function sendGmail(env, { to, subject, html, plain, headers }) {
  const from = String(env.GMAIL_USER).trim();
  // Google shows the password in four groups with spaces between them.
  const pass = String(env.GMAIL_APP_PASSWORD).replace(/\s+/g, "");
  if (!ADDRESS.test(from) || !ADDRESS.test(to)) throw new Error("That is not an address Gmail can use.");
  const connect = env.CONNECT || (await import("cloudflare:sockets")).connect;
  const socket = connect({ hostname: HOST, port: 465 }, { secureTransport: "on", allowHalfOpen: false });
  const writer = socket.writable.getWriter();
  const reader = socket.readable.getReader();
  const text = new TextDecoder();
  let got = "";
  /** Writes a line and waits for the answer, which may run over several lines. */
  const say = async (line, want) => {
    if (line !== null) await writer.write(enc.encode(line + "\r\n"));
    for (;;) {
      const done = got.match(/^(?:\d{3}-.*\r\n)*(\d{3}) (.*)\r\n/);
      if (done) {
        got = got.slice(done[0].length);
        if (!done[1].startsWith(want)) throw new Error("Gmail answered " + done[1] + " " + done[2]);
        return;
      }
      const { value, done: over } = await reader.read();
      if (over) throw new Error("Gmail hung up.");
      got += text.decode(value, { stream: true });
    }
  };
  let timer;
  try {
    await Promise.race([
      (async () => {
        await say(null, "220");
        await say("EHLO studentbabysitters.com", "250");
        await say("AUTH PLAIN " + b64("\0" + from + "\0" + pass), "235");
        await say("MAIL FROM:<" + from + ">", "250");
        await say("RCPT TO:<" + to + ">", "25");
        await say("DATA", "354");
        await say(mime({ from, to, subject, html, plain, headers }) + ".", "250");
        await writer.write(enc.encode("QUIT\r\n")).catch(() => {});
      })(),
      new Promise((_, no) => { timer = setTimeout(() => no(new Error("Gmail did not answer in time.")), 15000); }),
    ]);
  } finally {
    clearTimeout(timer);
    Promise.resolve(socket.close()).catch(() => {});
  }
}
