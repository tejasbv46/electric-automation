const tls = require("tls");
const crypto = require("crypto");

// --- Minimal ASN.1 DER helpers to generate a valid self-signed X.509 cert in pure Node.js ---
function derLength(len) {
  if (len < 0x80) return Buffer.from([len]);
  const bytes = [];
  let n = len;
  while (n > 0) {
    bytes.unshift(n & 0xff);
    n >>= 8;
  }
  return Buffer.from([0x80 | bytes.length, ...bytes]);
}

function derTag(tag, content) {
  const buf = Buffer.isBuffer(content) ? content : Buffer.from(content);
  return Buffer.concat([Buffer.from([tag]), derLength(buf.length), buf]);
}

function derInt(val) {
  let buf = Buffer.isBuffer(val) ? val : Buffer.from([val]);
  while (buf.length > 1 && buf[0] === 0x00 && (buf[1] & 0x80) === 0) {
    buf = buf.subarray(1);
  }
  if (buf[0] & 0x80) buf = Buffer.concat([Buffer.from([0x00]), buf]);
  return derTag(0x02, buf);
}

function derOid(oidBytes) {
  return derTag(0x06, Buffer.from(oidBytes));
}

function generateSelfSignedCert() {
  const { privateKey, publicKey } = crypto.generateKeyPairSync("rsa", {
    modulusLength: 2048,
    publicKeyEncoding: { type: "spki", format: "der" },
    privateKeyEncoding: { type: "pkcs8", format: "pem" },
  });

  // sha256WithRSAEncryption: 1.2.840.113549.1.1.11
  const sigAlg = derTag(
    0x30,
    Buffer.concat([
      derOid([0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 0x01, 0x01, 0x0b]),
      derTag(0x05, Buffer.alloc(0)),
    ]),
  );
  // CN=ELLY-Remote
  const cnAttr = derTag(
    0x30,
    Buffer.concat([derOid([0x55, 0x04, 0x03]), derTag(0x0c, Buffer.from("ELLY-Remote"))]),
  );
  const name = derTag(0x30, derTag(0x31, cnAttr));

  const utc = (d) => {
    const pad = (n) => String(n).padStart(2, "0");
    const yr = String(d.getUTCFullYear()).slice(-2);
    return derTag(
      0x17,
      Buffer.from(
        `${yr}${pad(d.getUTCMonth() + 1)}${pad(d.getUTCDate())}${pad(d.getUTCHours())}${pad(d.getUTCMinutes())}${pad(d.getUTCSeconds())}Z`,
      ),
    );
  };

  const now = new Date(Date.now() - 60_000);
  const exp = new Date(Date.now() + 10 * 365 * 24 * 3600 * 1000);
  const validity = derTag(0x30, Buffer.concat([utc(now), utc(exp)]));
  const serialBytes = crypto.randomBytes(8);
  serialBytes[0] = serialBytes[0] & 0x7f || 0x01;
  const serial = derInt(serialBytes);
  const version = derTag(0xa0, derInt(2)); // v3

  const tbs = derTag(
    0x30,
    Buffer.concat([version, serial, sigAlg, name, validity, name, publicKey]),
  );
  const signer = crypto.createSign("RSA-SHA256");
  signer.update(tbs);
  const signature = signer.sign(privateKey);
  const bitStringSig = derTag(0x03, Buffer.concat([Buffer.from([0x00]), signature]));
  const certDer = derTag(0x30, Buffer.concat([tbs, sigAlg, bitStringSig]));
  const b64 = certDer
    .toString("base64")
    .match(/.{1,64}/g)
    .join("\n");
  const certPem = `-----BEGIN CERTIFICATE-----\n${b64}\n-----END CERTIFICATE-----\n`;

  return { key: privateKey, cert: certPem };
}

// --- Minimal Protobuf Varint & Framing Helpers for Android TV Remote Protocol v2 ---
function encodeVarint(value) {
  const bytes = [];
  let v = value >>> 0;
  while (v >= 0x80) {
    bytes.push((v & 0x7f) | 0x80);
    v >>>= 7;
  }
  bytes.push(v);
  return Buffer.from(bytes);
}

function fieldVarint(fieldNum, val) {
  return Buffer.concat([encodeVarint((fieldNum << 3) | 0), encodeVarint(val)]);
}

function fieldBytes(fieldNum, buf) {
  const b = Buffer.isBuffer(buf) ? buf : Buffer.from(buf, "utf8");
  return Buffer.concat([encodeVarint((fieldNum << 3) | 2), encodeVarint(b.length), b]);
}

function wrapLengthPrefixed(payload) {
  return Buffer.concat([encodeVarint(payload.length), payload]);
}

function readLengthPrefixedMessages(buffer) {
  const messages = [];
  let offset = 0;
  while (offset < buffer.length) {
    let len = 0;
    let shift = 0;
    let pos = offset;
    let complete = false;
    while (pos < buffer.length) {
      const byte = buffer[pos++];
      len |= (byte & 0x7f) << shift;
      if ((byte & 0x80) === 0) {
        complete = true;
        break;
      }
      shift += 7;
    }
    if (!complete || pos + len > buffer.length) break;
    messages.push(buffer.subarray(pos, pos + len));
    offset = pos + len;
  }
  return { messages, remaining: buffer.subarray(offset) };
}

function extractModulusAndExponentFromCert(certPem) {
  const x509 = new crypto.X509Certificate(certPem);
  const jwk = x509.publicKey.export({ format: "jwk" });
  const n = Buffer.from(jwk.n, "base64url");
  const e = Buffer.from(jwk.e, "base64url");
  return { n, e };
}

class GoogleTvSessionManager {
  constructor(credentialsStore) {
    this.credentialsStore = credentialsStore;
    this.pairingSessions = new Map();
    this.remoteConnections = new Map();
  }

  getClientIdentity(ip) {
    const saved = this.credentialsStore.getGoogleTvIdentity(ip);
    if (saved) return saved;
    const identity = generateSelfSignedCert();
    this.credentialsStore.setGoogleTvIdentity(ip, identity);
    return identity;
  }

  async pairStart(ip, port = 6467) {
    this.pairingSessions.get(ip)?.socket.destroy();
    this.pairingSessions.delete(ip);
    const identity = this.getClientIdentity(ip);
    // request -> ack -> options -> options -> configuration -> ack, then the TV shows the code
    const enc = Buffer.concat([fieldVarint(1, 3), fieldVarint(2, 6)]);
    const link = openLink(ip, port, identity, 10000);
    link.send(
      pairingMessage(10, Buffer.concat([fieldBytes(1, "ELLY"), fieldBytes(2, "ELLY Home")])),
    );
    try {
      await link.expect(11);
      link.send(pairingMessage(20, Buffer.concat([fieldBytes(1, enc), fieldVarint(3, 1)])));
      await link.expect(20);
      link.send(pairingMessage(30, Buffer.concat([fieldBytes(1, enc), fieldVarint(2, 1)])));
      await link.expect(31);
    } catch (err) {
      link.socket.destroy();
      return { ok: false, error: err.message };
    }
    this.pairingSessions.set(ip, { ...link, identity });
    return { ok: true };
  }

  async pairFinish(ip, pinHex) {
    const session = this.pairingSessions.get(ip);
    if (!session)
      return { ok: false, error: "No active Google TV pairing session. Start pairing first." };
    const pin = String(pinHex).trim().toUpperCase();
    if (!/^[0-9A-F]{6}$/.test(pin))
      return { ok: false, error: "Enter the 6 character code shown on the TV." };
    const tvPem = new crypto.X509Certificate(
      session.socket.getPeerCertificate(true).raw,
    ).toString();
    const mine = extractModulusAndExponentFromCert(session.identity.cert);
    const tv = extractModulusAndExponentFromCert(tvPem);
    const secret = crypto
      .createHash("sha256")
      .update(mine.n)
      .update(mine.e)
      .update(tv.n)
      .update(tv.e)
      .update(Buffer.from(pin.slice(2), "hex"))
      .digest();
    // The first two characters are a checksum of the code
    if (secret[0] !== parseInt(pin.slice(0, 2), 16))
      return { ok: false, error: "Wrong code. Check the TV and try again." };
    session.send(pairingMessage(40, fieldBytes(1, secret)));
    try {
      await session.expect(41);
      this.credentialsStore.setGoogleTvPaired(ip, true);
      return { ok: true };
    } catch (err) {
      return { ok: false, error: err.message };
    } finally {
      this.pairingSessions.delete(ip);
      session.socket.end();
    }
  }

  async sendKey(ip, keyCode, port = 6466) {
    return this.sendRemote(
      ip,
      port,
      fieldBytes(10, Buffer.concat([fieldVarint(1, keyCode), fieldVarint(2, 3)])),
    );
  }

  // RemoteAppLinkLaunchRequest is field 90 of RemoteMessage
  async launchApp(ip, appLink, port = 6466) {
    return this.sendRemote(ip, port, fieldBytes(90, fieldBytes(1, String(appLink))));
  }

  async sendRemote(ip, port, finalMessage) {
    if (!this.credentialsStore.isGoogleTvPaired(ip)) {
      return { ok: false, needsPairing: true, error: "Google TV requires PIN pairing first." };
    }
    const link = openLink(ip, port, this.getClientIdentity(ip), 6000);
    let features = 611; // ping, key, power, volume, app link
    try {
      // The TV leads: configure, set active, then start
      for (;;) {
        const msg = await link.next();
        if (msg.has(1)) {
          features &= Number(parseFields(msg.get(1)).get(1) || 0);
          const info = Buffer.concat([
            fieldVarint(3, 1),
            fieldBytes(4, "1"),
            fieldBytes(5, "com.elly.app"),
            fieldBytes(6, "1.0.0"),
          ]);
          link.send(fieldBytes(1, Buffer.concat([fieldVarint(1, features), fieldBytes(2, info)])));
        } else if (msg.has(2)) {
          link.send(fieldBytes(2, fieldVarint(1, features)));
        } else if (msg.has(8)) {
          link.send(fieldBytes(9, fieldVarint(1, Number(parseFields(msg.get(8)).get(1) || 0))));
        } else if (msg.has(3)) {
          throw new Error("Google TV rejected the connection.");
        } else if (msg.has(40)) {
          break;
        }
      }
      link.send(finalMessage);
      await new Promise((r) => setTimeout(r, 150));
      return { ok: true };
    } catch (err) {
      return { ok: false, error: err.message };
    } finally {
      link.socket.end();
    }
  }
}

function pairingMessage(field, body) {
  return Buffer.concat([fieldVarint(1, 2), fieldVarint(2, 200), fieldBytes(field, body)]);
}

// Reads the top-level protobuf fields of one message
function parseFields(buf) {
  const out = new Map();
  let i = 0;
  const varint = () => {
    let v = 0,
      m = 1,
      b;
    do {
      b = buf[i++];
      v += (b & 0x7f) * m;
      m *= 128;
    } while (b & 0x80);
    return v;
  };
  while (i < buf.length) {
    const tag = varint();
    if ((tag & 7) === 0) out.set(Math.floor(tag / 8), varint());
    else if ((tag & 7) === 2) {
      const n = varint();
      out.set(Math.floor(tag / 8), buf.subarray(i, i + n));
      i += n;
    } else break;
  }
  return out;
}

// One TLS connection with a message queue, so no reply is lost or read twice
function openLink(host, port, identity, timeoutMs) {
  const socket = tls.connect({
    host,
    port,
    key: identity.key,
    cert: identity.cert,
    rejectUnauthorized: false,
  });
  const queue = [];
  let rx = Buffer.alloc(0),
    wake = null,
    failed = null;
  const fail = (e) => {
    failed = failed || e;
    wake?.();
  };
  socket.on("data", (chunk) => {
    const read = readLengthPrefixedMessages(Buffer.concat([rx, chunk]));
    rx = read.remaining;
    queue.push(...read.messages.map(parseFields));
    wake?.();
  });
  socket.on("error", fail);
  socket.on("close", () => fail(new Error("TV closed the connection.")));
  const next = async () => {
    const timer = setTimeout(
      () => fail(new Error(`Google TV did not respond on ${host}:${port}`)),
      timeoutMs,
    );
    while (!queue.length && !failed)
      await new Promise((r) => {
        wake = r;
      });
    clearTimeout(timer);
    if (queue.length) return queue.shift();
    throw failed;
  };
  const expect = async (field) => {
    const msg = await next();
    if (msg.get(2) !== 200 || !msg.has(field)) throw new Error("TV rejected pairing.");
  };
  return { socket, next, expect, send: (p) => socket.write(wrapLengthPrefixed(p)) };
}

module.exports = {
  GoogleTvSessionManager,
  generateSelfSignedCert,
  wrapLengthPrefixed,
  readLengthPrefixedMessages,
};
