const dgram = require("dgram");
const http = require("http");

const SSDP_ADDR = "239.255.255.250";
const SSDP_PORT = 1900;

const SEARCH_TARGETS = [
  "ssdp:all",
  "urn:schemas-upnp-org:device:MediaRenderer:1",
  "urn:panasonic-com:service:p00NetworkControl:1",
  "roku:ecp",
];

function parseSsdpHeaders(msg) {
  const lines = msg.split(/\r?\n/);
  const headers = {};
  for (let i = 1; i < lines.length; i++) {
    const idx = lines[i].indexOf(":");
    if (idx > 0) {
      const k = lines[i].slice(0, idx).trim().toLowerCase();
      const v = lines[i].slice(idx + 1).trim();
      headers[k] = v;
    }
  }
  return headers;
}

function fetchDeviceXml(locationUrl, timeoutMs = 1000) {
  return new Promise((resolve) => {
    try {
      const parsed = new URL(locationUrl);
      if (parsed.protocol !== "http:") return resolve(null);
      const req = http.get(locationUrl, { timeout: timeoutMs }, (res) => {
        let body = "";
        res.on("data", (chunk) => {
          if (body.length < 16384) body += chunk.toString("utf8");
        });
        res.on("end", () => {
          const pick = (tag) => {
            const m = body.match(new RegExp(`<${tag}[^>]*>([^<]+)</${tag}>`, "i"));
            return m ? m[1].trim() : undefined;
          };
          resolve({
            friendlyName: pick("friendlyName"),
            manufacturer: pick("manufacturer"),
            modelName: pick("modelName"),
          });
        });
      });
      req.on("error", () => resolve(null));
      req.on("timeout", () => {
        req.destroy();
        resolve(null);
      });
    } catch {
      resolve(null);
    }
  });
}

// Same-brand devices that are not TVs (printers, consoles, speakers, appliances, lighting bridges)
const NON_TV =
  /printer|scanner|soundbar|sound bar|\[av\]|refrigerator|washer|dryer|air ?condition|playstation|\bps[345]\b|xbox|nest |google home|home mini|speaker|hue bridge|philips hue|\bbridge\b|camera|router|\bnas\b/;

function classifyCandidate({ ip, server, st, location, friendlyName, manufacturer, modelName }) {
  const hay =
    `${server || ""} ${st || ""} ${location || ""} ${friendlyName || ""} ${manufacturer || ""} ${modelName || ""}`.toLowerCase();

  if (NON_TV.test(hay)) return null;

  let brand = null;
  let port;

  if (hay.includes("panasonic") || hay.includes("viera") || hay.includes("p00networkcontrol")) {
    brand = "panasonic";
    port = 55000;
  } else if (hay.includes("samsung") || hay.includes("tizen")) {
    brand = "samsung";
    port = 8002;
  } else if (hay.includes("webos")) {
    brand = "lg";
    port = 3000;
  } else if (hay.includes("roku")) {
    brand = "roku";
    port = 8060;
  } else if (hay.includes("bravia") || hay.includes("sony")) {
    brand = "sony";
    port = 80;
  } else if (hay.includes("vizio") || hay.includes("smartcast")) {
    brand = "vizio";
    port = 7345;
  } else if (
    hay.includes("jointspace") ||
    (hay.includes("philips") && /\btv\b|android/.test(hay))
  ) {
    brand = "philips";
    port = 1925;
  } else if (/androidtv|android tv|google tv/.test(hay)) {
    brand = "googletv";
    port = 6466;
  } else if (hay.includes("hisense")) {
    brand = "hisense";
  }

  if (!brand) return null;

  return {
    id: `${brand}-${ip.replace(/\./g, "")}`,
    name: friendlyName || modelName || `${brand.toUpperCase()} Smart TV`,
    brand,
    ipAddress: ip,
    port,
    transport: "gateway",
    source: "ssdp",
    modelName,
  };
}

function discoverSsdp(timeoutMs = 2200) {
  return new Promise((resolve) => {
    const responses = new Map();
    const socket = dgram.createSocket({ type: "udp4", reuseAddr: true });

    socket.on("message", (msg, rinfo) => {
      const headers = parseSsdpHeaders(msg.toString("utf8"));
      const key = `${rinfo.address}|${headers.location || headers.st || ""}`;
      if (!responses.has(key)) {
        responses.set(key, { ip: rinfo.address, ...headers });
      }
    });

    socket.on("error", () => {
      try {
        socket.close();
      } catch {}
      resolve([]);
    });

    socket.bind(0, () => {
      try {
        socket.setBroadcast(true);
        for (const st of SEARCH_TARGETS) {
          const pkt = Buffer.from(
            `M-SEARCH * HTTP/1.1\r\nHOST: ${SSDP_ADDR}:${SSDP_PORT}\r\nMAN: "ssdp:discover"\r\nMX: 2\r\nST: ${st}\r\n\r\n`,
          );
          socket.send(pkt, 0, pkt.length, SSDP_PORT, SSDP_ADDR);
        }
      } catch {}
    });

    setTimeout(async () => {
      try {
        socket.close();
      } catch {}
      const rawList = Array.from(responses.values());
      const enriched = await Promise.all(
        rawList.map(async (item) => {
          const xmlInfo = item.location ? await fetchDeviceXml(item.location) : null;
          return classifyCandidate({ ...item, ...(xmlInfo || {}) });
        }),
      );
      const unique = new Map();
      for (const dev of enriched) {
        if (dev) {
          const k = `${dev.brand}:${dev.ipAddress}`;
          if (!unique.has(k)) unique.set(k, dev);
        }
      }
      resolve(Array.from(unique.values()));
    }, timeoutMs);
  });
}

function buildMdnsPtrQuery(serviceName) {
  const parts = serviceName.split(".").filter(Boolean);
  const nameBufs = [];
  for (const part of parts) {
    const b = Buffer.from(part, "utf8");
    nameBufs.push(Buffer.from([b.length]), b);
  }
  nameBufs.push(Buffer.from([0x00]));
  const header = Buffer.from([
    0x00, 0x00, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
  ]);
  const qtypeClass = Buffer.from([0x00, 0x0c, 0x00, 0x01]); // PTR, IN
  return Buffer.concat([header, ...nameBufs, qtypeClass]);
}

function discoverMdns(timeoutMs = 1800) {
  return new Promise((resolve) => {
    const found = new Map();
    const socket = dgram.createSocket({ type: "udp4", reuseAddr: true });

    socket.on("message", (msg, rinfo) => {
      const text = msg.toString("latin1");
      if (text.includes("androidtvremote2")) {
        found.set(`googletv:${rinfo.address}`, {
          id: `googletv-${rinfo.address.replace(/\./g, "")}`,
          name: "Google TV / Android TV",
          brand: "googletv",
          ipAddress: rinfo.address,
          port: 6466,
          transport: "gateway",
          source: "mdns",
        });
      }
    });

    socket.on("error", () => {
      try {
        socket.close();
      } catch {}
      resolve([]);
    });

    socket.bind(0, () => {
      try {
        const q = buildMdnsPtrQuery("_androidtvremote2._tcp.local");
        socket.send(q, 0, q.length, 5353, "224.0.0.251");
      } catch {}
    });

    setTimeout(() => {
      try {
        socket.close();
      } catch {}
      resolve(Array.from(found.values()));
    }, timeoutMs);
  });
}

module.exports = {
  discoverSsdp,
  discoverMdns,
  classifyCandidate,
};
