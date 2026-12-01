import { spawn } from "node:child_process";
import fs from "node:fs";
import http from "node:http";
import os from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const root = path.resolve(
  path.dirname(fileURLToPath(import.meta.url)),
  "../app/static",
);
const browser =
  process.env.CHROME_BIN ||
  (process.platform === "darwin"
    ? "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
    : "chromium");
const logs = {
  requests: {},
  actions: [],
  streams: { home: 0, sonarr: 0, radarr: 0 },
  closed: { home: 0, sonarr: 0, radarr: 0 },
};
const entities = [
  {
    entity_id: "fan.bedroom",
    state: "on",
    attributes: {
      friendly_name: "Bedroom fan",
      percentage: 33,
      percentage_step: 33,
      supported_features: 1,
    },
  },
  {
    entity_id: "fan.lounge",
    state: "off",
    attributes: {
      friendly_name: "Lounge fan",
      percentage: 0,
      percentage_step: 33,
      supported_features: 1,
    },
  },
  {
    entity_id: "light.ledwall",
    state: "on",
    attributes: {
      friendly_name: "LEDWALL",
      brightness: 135,
      rgb_color: [220, 80, 10],
      supported_color_modes: ["rgb"],
      color_mode: "rgb",
    },
  },
  {
    entity_id: "sensor.temperature",
    state: "22",
    attributes: {
      friendly_name: "Bedroom temperature",
      unit_of_measurement: "°C",
    },
  },
];
const metadata = {
  areas: {
    "fan.bedroom": "Bedroom",
    "fan.lounge": "Lounge",
    "light.ledwall": "Bedroom",
    "sensor.temperature": "Bedroom",
  },
  devices: {
    "fan.bedroom": {
      id: "fan1",
      name: "Bedroom fan",
      room: "Bedroom",
      model: "3-speed",
    },
    "fan.lounge": {
      id: "fan2",
      name: "Lounge fan",
      room: "Lounge",
      model: "3-speed",
    },
    "light.ledwall": {
      id: "led1",
      name: "LEDWALL",
      room: "Bedroom",
      model: "LED",
    },
  },
  roomIcons: { Bedroom: "mdi:bed-king", Lounge: "mdi:sofa" },
};
const session = {
  name: "sim",
  admin: true,
  pages: { overview: true, home: true, media: true, apps: true },
  credentials: { homeassistant: true, sonarr: true, radarr: true },
  favorites: [],
  rooms: {},
  hand: "right",
  theme: "carbon",
  accent: "mint",
  show_unavailable: false,
  app_favorites: [],
  app_visits: {},
};
const mockCatalog = [
  {
    id: "jellyfin",
    name: "Jellyfin",
    category: "Media",
    url: "http://127.0.0.1:65534",
    page: "media",
  },
  {
    id: "immich",
    name: "Immich",
    category: "Photos",
    url: "http://127.0.0.1:65534",
    page: "apps",
  },
  {
    id: "paperless",
    name: "Paperless",
    category: "Documents",
    url: "http://127.0.0.1:65534",
    page: "apps",
  },
];
// The alternate household exercises capabilities and room assignments
// without using the names, models, or entity mix of the initial fixture.
if (process.env.HAVEN_SMOKE_FIXTURE === "capabilities") {
  entities.splice(
    0,
    entities.length,
    {
      entity_id: "climate.atrium",
      state: "cool",
      attributes: {
        friendly_name: "Air conditioning",
        current_temperature: 24.5,
        temperature: 23,
        min_temp: 16,
        max_temp: 31,
        target_temp_step: 1.5,
        supported_features: 1,
      },
    },
    {
      entity_id: "cover.patio",
      state: "open",
      attributes: {
        friendly_name: "Patio shade",
        current_position: 42,
        supported_features: 3,
      },
    },
    {
      entity_id: "switch.pump",
      state: "on",
      attributes: { friendly_name: "Irrigation", device_class: "switch" },
    },
    {
      entity_id: "light.gate",
      state: "on",
      attributes: {
        friendly_name: "Gate light",
        brightness: 210,
        supported_color_modes: ["color_temp"],
        color_temp_kelvin: 3000,
        min_color_temp_kelvin: 2000,
        max_color_temp_kelvin: 6500,
      },
    },
    {
      entity_id: "sensor.energy",
      state: "8.2",
      attributes: { friendly_name: "Solar today", unit_of_measurement: "kWh" },
    },
    {
      entity_id: "sensor.humidity",
      state: "63",
      attributes: { friendly_name: "Humidity", unit_of_measurement: "%" },
    },
    {
      entity_id: "media_player.speakers",
      state: "playing",
      attributes: { friendly_name: "Speakers" },
    },
    {
      entity_id: "scene.evening",
      state: "scening",
      attributes: { friendly_name: "Evening" },
    },
  );
  const groups = {
    "climate.atrium": ["atrium-unit", "Atrium", "Air conditioning"],
    "cover.patio": ["patio-shade", "Terrace", "Patio shade"],
    "switch.pump": ["pump", "Garden", "Irrigation"],
    "light.gate": ["gate", "Garden", "Gate light"],
    "sensor.energy": ["solar", "Garden", "Solar today"],
    "sensor.humidity": ["climate-sensor", "Atrium", "Humidity"],
    "media_player.speakers": ["speakers", "Atrium", "Speakers"],
    "scene.evening": ["scene", "Terrace", "Evening"],
  };
  metadata.areas = {};
  metadata.devices = {};
  metadata.roomIcons = {
    Atrium: "mdi:home",
    Terrace: "mdi:balcony",
    Garden: "mdi:walk",
  };
  for (const [entity, [id, room, name]] of Object.entries(groups)) {
    metadata.areas[entity] = room;
    metadata.devices[entity] = { id, room, name, model: "" };
  }
}
if (process.env.HAVEN_SMOKE_FIXTURE === "details") {
  entities.splice(
    0,
    entities.length,
    {
      entity_id: "fan.ventilation",
      state: "on",
      attributes: {
        friendly_name: "Ventilation",
        percentage: 67,
        percentage_step: 33,
        preset_mode: "Normal",
        preset_modes: [
          "Normal",
          "Breeze 1",
          "Breeze 2",
          "Breeze 3",
          "Quiet",
          "Strong",
          "Extra long custom natural airflow mode",
        ],
        oscillating: false,
        supported_features: 11,
      },
    },
    {
      entity_id: "switch.ventilation_aux",
      state: "off",
      attributes: { friendly_name: "Vertical movement" },
    },
    {
      entity_id: "select.ventilation_profile",
      state: "Auto",
      attributes: {
        friendly_name: "Operating profile",
        options: ["Auto", "Eco", "Sleep", "Performance"],
      },
    },
    {
      entity_id: "switch.garden",
      state: "on",
      attributes: { friendly_name: "Outdoor lights" },
    },
    {
      entity_id: "fan.continuous",
      state: "on",
      attributes: {
        friendly_name: "Continuous ventilation",
        percentage: 51,
        supported_features: 1,
      },
    },
  );
  metadata.areas = {};
  metadata.devices = {};
  metadata.roomIcons = {};
  const attach = (id, device, room, name) => {
    metadata.areas[id] = room;
    metadata.devices[id] = { id: device, room, name, model: "" };
  };
  for (const entity of entities)
    attach(
      entity.entity_id,
      entity.entity_id === "switch.garden"
        ? "garden-light"
        : entity.entity_id === "fan.continuous"
          ? "continuous-fan"
          : "ventilation-system",
      entity.entity_id === "switch.garden" ? "Garden" : "North room",
      entity.entity_id === "switch.garden"
        ? "Outdoor lights"
        : entity.entity_id === "fan.continuous"
          ? "Continuous ventilation"
          : "Ventilation",
    );
  const readings = [
    ["status", "Indoor Atmosphere Indoor Atmosphere Status", "on", ""],
    [
      "ambient_light",
      "Indoor Atmosphere Indoor Atmosphere Ambient Light",
      "0.19999998807907104",
      "lx",
    ],
    [
      "voltage",
      "Indoor Atmosphere Ambient Light Voltage",
      "0.08799999952316284",
      "V",
    ],
    ["co2", "Indoor Atmosphere CO2", "1495.6666259765625", "ppm"],
    [
      "ssid",
      "Indoor Atmosphere Connected SSID",
      "Long-Network-Name-With-Extra-Details-And-Special-Chars",
      "",
    ],
    ["particulates", "Indoor Atmosphere Dust PM2.5", "34.0000000001", "µg/m³"],
    ["air_quality", "Indoor Atmosphere Air quality", "good", ""],
    ["humidity", "Indoor Atmosphere Humidity", "62.599999999", "%"],
    [
      "temperature",
      "Indoor Atmosphere Temperature",
      "23.100000381469727",
      "°C",
    ],
    ["battery", "Indoor Atmosphere Battery", "99.999999999", "%"],
    ["fine", "Indoor Atmosphere Fine reading", "0.000000001", "A"],
    ["pressure", "Indoor Atmosphere Pressure", "1013.299999999", "hPa"],
    ["voc", "Indoor Atmosphere VOC index", "125.499999999", ""],
    [
      "last_seen",
      "Indoor Atmosphere Last seen",
      "A-long-non-numeric-string-without-spaces",
      "",
    ],
    ["signal", "Indoor Atmosphere Signal", "-60.499999999", "dBm"],
    ["small", "Indoor Atmosphere Very small measurement", "0.00007821234", ""],
  ];
  for (const [id, name, state, unit] of readings) {
    const entityId = "sensor." + id;
    entities.push({
      entity_id: entityId,
      state,
      attributes: {
        friendly_name: name,
        ...(unit ? { unit_of_measurement: unit } : {}),
      },
    });
    attach(entityId, "environment-monitor", "North room", "Indoor Atmosphere");
  }
}
if (process.env.HAVEN_SMOKE_STRESS) {
  for (let index = 0; index < 250; index++) {
    const entityID = "switch.simulated_" + String(index).padStart(3, "0");
    const area = index % 2 ? "Bedroom" : "Lounge";
    entities.push({
      entity_id: entityID,
      state: "off",
      attributes: { friendly_name: "Simulated switch " + index },
    });
    metadata.areas[entityID] = area;
    metadata.devices[entityID] = {
      id: "simulated-" + index,
      name: "Simulated switch " + index,
      room: area,
      model: "Virtual fixture",
    };
  }
}
const fileNames = {
  "/": "index.html",
  "/app.js": "app.js",
  "/styles.css": "styles.css",
};
const streams = new Set();
const server = http.createServer((req, res) => {
  const url = new URL(req.url, "http://localhost");
  const p = url.pathname;
  logs.requests[p] = (logs.requests[p] || 0) + 1;
  if (p === "/api/session" || p === "/api/catalog") {
    res.writeHead(200, { "Content-Type": "application/json" });
    res.end(JSON.stringify(p === "/api/session" ? session : mockCatalog));
    return;
  }
  if (p === "/api/users") {
    res.writeHead(200, { "Content-Type": "application/json" });
    res.end(
      JSON.stringify([
        { name: "sim", enabled: true, admin: true, pages: session.pages },
        {
          name: "visitor",
          enabled: true,
          admin: false,
          pages: { overview: true, home: true },
        },
      ]),
    );
    return;
  }
  if (p === "/api/profile/apps") {
    let body = "";
    req.on("data", (chunk) => (body += chunk));
    req.on("end", () => {
      session.app_favorites = JSON.parse(body).favorites;
      res.writeHead(200, { "Content-Type": "application/json" });
      res.end('{"ok":true}');
    });
    return;
  }
  if (p.startsWith("/api/apps/") && p.endsWith("/launch")) {
    const id = p.split("/")[3];
    session.app_visits[id] = (session.app_visits[id] || 0) + 1;
    res.writeHead(200, { "Content-Type": "application/json" });
    res.end(JSON.stringify({ launches: session.app_visits[id] }));
    return;
  }
  if (p === "/api/profile/home") {
    let body = "";
    req.on("data", (chunk) => (body += chunk));
    req.on("end", () => {
      const preferences = JSON.parse(body);
      session.hand = preferences.hand;
      session.show_unavailable = preferences.show_unavailable;
      res.writeHead(200, { "Content-Type": "application/json" });
      res.end('{"ok":true}');
    });
    return;
  }
  if (p === "/api/ha/action") {
    let data = "";
    req.on("data", (x) => (data += x));
    req.on("end", () => {
      logs.actions.push(JSON.parse(data));
      res.writeHead(200, { "Content-Type": "application/json" });
      res.end('{"ok":true}');
    });
    return;
  }
  if (p === "/api/ha/events" || p.startsWith("/api/arr/events/")) {
    const key =
      p === "/api/ha/events"
        ? "home"
        : p.endsWith("/sonarr")
          ? "sonarr"
          : "radarr";
    logs.streams[key]++;
    res.writeHead(200, {
      "Content-Type": "text/event-stream",
      "Cache-Control": "no-store",
    });
    const send = (name, data) => {
      if (!res.destroyed)
        res.write(
          "event: " + name + "\ndata: " + JSON.stringify(data) + "\n\n",
        );
    };
    const timers = [];
    const after = (ms, fn) => timers.push(setTimeout(fn, ms));
    if (key === "home") {
      after(80, () => send("snapshot", { entities }));
      after(130, () => send("metadata", metadata));
      after(1450, () =>
        send("delta", {
          changes: [
            {
              ...entities[0],
              attributes: { ...entities[0].attributes, percentage: 66 },
            },
          ],
          removed: [],
        }),
      );
    } else {
      after(120, () =>
        send("queue", {
          totalRecords: 1,
          records: [
            {
              id: 1,
              title: key + " test item",
              status: "queued",
              size: 100,
              sizeleft: 90,
            },
          ],
        }),
      );
      after(900, () =>
        send("queue", {
          totalRecords: 1,
          records: [
            {
              id: 1,
              title: key + " test item",
              status: "downloading",
              size: 100,
              sizeleft: 20,
            },
          ],
        }),
      );
    }
    streams.add(res);
    req.on("close", () => {
      logs.closed[key]++;
      streams.delete(res);
      timers.forEach(clearTimeout);
    });
    return;
  }
  if (p in fileNames) {
    const name = fileNames[p];
    res.writeHead(200, {
      "Content-Type": name.endsWith(".js")
        ? "application/javascript"
        : name.endsWith(".css")
          ? "text/css"
          : "text/html",
    });
    if (name === "app.js")
      res.end(
        fs.readFileSync(path.join(root, name), "utf8") +
          "\nwindow.__havenSim={state,move,homeDevices,auth,sensorValue};" +
          "\nconst __originalTile=homeTile;window.__tileRenders=0;homeTile=function(device){window.__tileRenders++;return __originalTile(device);};" +
          "\nconst __originalRender=renderHomeEvent;window.__renderDurations=[];renderHomeEvent=function(...args){const start=performance.now();const result=__originalRender(...args);window.__renderDurations.push(performance.now()-start);return result;};",
      );
    else fs.createReadStream(path.join(root, name)).pipe(res);
    return;
  }
  res.writeHead(404);
  res.end();
});
await new Promise((r) => server.listen(0, "127.0.0.1", r));
const temp = fs.mkdtempSync(path.join(os.tmpdir(), "haven-final-sim."));
const profile = path.join(temp, "chrome");
const chrome = spawn(
  browser,
  [
    "--headless=new",
    "--disable-gpu",
    "--no-first-run",
    "--no-default-browser-check",
    "--remote-debugging-port=0",
    "--user-data-dir=" + profile,
    "about:blank",
  ],
  { stdio: "ignore" },
);
let ws;
try {
  const portFile = path.join(profile, "DevToolsActivePort");
  for (let i = 0; i < 120 && !fs.existsSync(portFile); i++) await sleep(100);
  if (!fs.existsSync(portFile)) throw Error("Chrome startup failed");
  const port = Number(fs.readFileSync(portFile, "utf8").split("\n")[0]);
  const tabs = await (
    await fetch("http://127.0.0.1:" + port + "/json/list")
  ).json();
  ws = new WebSocket(tabs.find((t) => t.type === "page").webSocketDebuggerUrl);
  await new Promise((res, rej) => {
    ws.addEventListener("open", res, { once: true });
    ws.addEventListener("error", rej, { once: true });
  });
  let id = 0;
  const requests = new Map();
  const exceptions = [];
  ws.addEventListener("message", (event) => {
    const msg = JSON.parse(event.data);
    if (msg.method === "Runtime.exceptionThrown")
      exceptions.push(
        msg.params.exceptionDetails.exception?.description ||
          msg.params.exceptionDetails.text,
      );
    if (msg.id && requests.has(msg.id)) {
      const [ok, bad] = requests.get(msg.id);
      requests.delete(msg.id);
      msg.error ? bad(Error(msg.error.message)) : ok(msg.result);
    }
  });
  const call = (method, params = {}) =>
    new Promise((ok, bad) => {
      const ident = ++id;
      requests.set(ident, [ok, bad]);
      ws.send(JSON.stringify({ id: ident, method, params }));
    });
  const evaljs = async (expression) => {
    const x = await call("Runtime.evaluate", {
      expression,
      returnByValue: true,
      awaitPromise: true,
    });
    if (x.exceptionDetails)
      throw Error(
        x.exceptionDetails.exception?.description || x.exceptionDetails.text,
      );
    return x.result.value;
  };
  await call("Page.enable");
  await call("Runtime.enable");
  // Headless Linux exposes no fine pointer even at desktop widths.
  // Model a mouse when the simulator switches to a desktop viewport.
  await call("Page.addScriptToEvaluateOnNewDocument", {
    source: `(() => {
      const original = window.matchMedia.bind(window);
      window.matchMedia = (query) => {
        const actual = original(query);
        if (!/pointer: *fine/.test(query)) return actual;
        return new Proxy(actual, {
          get(target, key) {
            if (key === "matches") return window.innerWidth >= 900;
            const value = Reflect.get(target, key, target);
            return typeof value === "function" ? value.bind(target) : value;
          }
        });
      };
    })();`,
  });
  await call("Emulation.setDeviceMetricsOverride", {
    width: 390,
    height: 844,
    deviceScaleFactor: 1,
    mobile: true,
    screenWidth: 390,
    screenHeight: 844,
  });
  await call("Page.navigate", {
    url: "http://127.0.0.1:" + server.address().port + "/#home",
  });
  for (let attempt = 0; attempt < 40; attempt++) {
    const loaded = await evaljs(
      'document.querySelectorAll("#home-grid [data-card-id]").length',
    );
    if (loaded >= 3) break;
    await sleep(100);
  }
  await sleep(120);
  if (process.env.HAVEN_SMOKE_FIXTURE === "details") {
    await sleep(260);
    const check = async (label) => {
      const layout = await evaljs(`(() => {
        const sheet=document.querySelector(".device-sheet");
        if(!sheet) return null;
        const rect=sheet.getBoundingClientRect();
        const nodes=[...sheet.querySelectorAll(".reading-value,.reading-label,.fan-preset,.fan-oscillation,.fan-oscillation-toggle")];
        return {
          width:innerWidth,
          sheetWidth:rect.width,
          overflow:document.documentElement.scrollWidth>innerWidth,
          escaped:nodes.filter(node=>node.getBoundingClientRect().right>rect.right+2||
            node.getBoundingClientRect().left<rect.left-2).map(x=>x.className),
          textClipped:nodes.filter(node=>node.scrollWidth>node.clientWidth+2).map(x=>x.className),
          grid:getComputedStyle(document.querySelector(".readings-grid")||sheet).gridTemplateColumns,
          visibleReadings:sheet.querySelectorAll(".reading").length,
        };
      })()`);
      if (
        !layout ||
        layout.overflow ||
        layout.escaped.length ||
        layout.textClipped.length
      )
        throw Error(label + " overflow: " + JSON.stringify(layout));
      return layout;
    };
    await evaljs(
      "document.querySelector('[data-card-id=\"environment-monitor\"] .tile-open').click()",
    );
    await sleep(80);
    const sensor = await evaljs(`(() => {
      const labels=[...document.querySelectorAll(".reading-label")].map(x=>x.textContent);
      const numbers=[...document.querySelectorAll(".reading-value")].map(x=>x.textContent.trim());
      return {labels,numbers, count:document.querySelectorAll(".reading").length,
        header:document.querySelector(".device-sheet-identity h2")?.textContent,
        sheetWidth:document.querySelector(".device-sheet").getBoundingClientRect().width};
    })()`);
    if (
      sensor.count !== 6 ||
      sensor.header !== "Indoor Atmosphere" ||
      sensor.labels.some((x) => x.includes("Indoor Atmosphere")) ||
      !sensor.numbers.includes("0.2lx") ||
      !sensor.numbers.some((x) => x.includes("1,495.667"))
    )
      throw Error("Sensor labels and numbers: " + JSON.stringify(sensor));
    const preservedIdentifier = await evaljs(
      'window.__havenSim.sensorValue({state:"00042",attributes:{}}).value',
    );
    if (preservedIdentifier !== "00042")
      throw Error("Numeric-looking identifier lost its leading zeroes");
    const mobileSensor = await check("sensor 390px");
    if (process.env.HAVEN_SMOKE_SCREENSHOTS) {
      const shot = await call("Page.captureScreenshot", {
        format: "jpeg",
        quality: 72,
      });
      fs.writeFileSync(
        path.join(
          process.env.HAVEN_SMOKE_SCREENSHOTS,
          "detail-sensor-mobile.jpg",
        ),
        Buffer.from(shot.data, "base64"),
      );
    }
    await evaljs('document.querySelector("[data-expand-readings]").click()');
    await sleep(50);
    const expanded = await evaljs(`({
      count:document.querySelectorAll(".reading").length,
      values:[...document.querySelectorAll(".reading-value")].map(x=>x.textContent.trim()),
      expanded:document.querySelector("[data-expand-readings]")?.getAttribute("aria-expanded"),
      focused:document.activeElement?.dataset.expandReadings==="true",
    })`);
    if (
      expanded.count !== 16 ||
      expanded.expanded !== "true" ||
      !expanded.focused ||
      !expanded.values.some((x) => x.includes("Long-Network-Name")) ||
      !expanded.values.some((x) => x.includes("0.088"))
    )
      throw Error("Expanded readings broken: " + JSON.stringify(expanded));
    await check("expanded sensor");
    const metadataDetails = await evaljs(`(() => {
      const details=document.querySelector(".device-organisation");
      details.querySelector("summary").click();
      return {expanded:details.open,room:!!document.getElementById("room-name"),
        save:!!details.querySelector("[data-save-room]")};
    })()`);
    if (
      !metadataDetails.expanded ||
      !metadataDetails.room ||
      !metadataDetails.save
    )
      throw Error("Organise view not accessible");
    await evaljs('document.querySelector("[data-close]").click()');
    await evaljs(
      "document.querySelector('[data-card-id=\"ventilation-system\"] .tile-open').click()",
    );
    await sleep(60);
    const fan = await evaljs(`(() => {
      const modes=[...document.querySelectorAll(".fan-preset")];
      const osc=document.querySelector(".fan-oscillation");
      const rect=osc?.getBoundingClientRect();
      return {modes:modes.length,
        active:modes.filter(x=>x.getAttribute("aria-pressed")==="true").length,
        styled:modes.every(x=>getComputedStyle(x).backgroundColor!=="rgba(0, 0, 0, 0)"),
        oscillationWidth:rect?.width,
        oscillationHeight:rect?.height,
        oscillationText:osc?.textContent.trim(),
        overflow:document.documentElement.scrollWidth>innerWidth,
      };
    })()`);
    if (
      fan.modes !== 7 ||
      fan.active !== 1 ||
      !fan.styled ||
      fan.oscillationWidth < 240 ||
      fan.oscillationHeight < 50 ||
      fan.overflow
    )
      throw Error("Fan control broken: " + JSON.stringify(fan));
    await check("fan mobile");
    if (process.env.HAVEN_SMOKE_SCREENSHOTS) {
      const shot = await call("Page.captureScreenshot", {
        format: "jpeg",
        quality: 72,
      });
      fs.writeFileSync(
        path.join(process.env.HAVEN_SMOKE_SCREENSHOTS, "detail-fan-mobile.jpg"),
        Buffer.from(shot.data, "base64"),
      );
    }
    await evaljs(
      "document.querySelector('[data-ha-preset=\"Quiet\"]').click()",
    );
    await evaljs('document.querySelector("[data-ha-oscillate]").click()');
    await sleep(100);
    if (
      !logs.actions.some(
        (x) => x.action === "preset_mode" && x.preset_mode === "Quiet",
      ) ||
      !logs.actions.some(
        (x) => x.action === "oscillate" && x.oscillating === true,
      )
    )
      throw Error("Preset or oscillation did not dispatch action");
    await call("Emulation.setDeviceMetricsOverride", {
      width: 320,
      height: 740,
      deviceScaleFactor: 1,
      mobile: true,
      screenWidth: 320,
      screenHeight: 740,
    });
    await sleep(90);
    const narrowFan = await check("fan 320px");
    await evaljs('document.querySelector("[data-close]").click()');
    await evaljs(
      "document.querySelector('[data-card-id=\"continuous-fan\"] .tile-open').click()",
    );
    const continuousFan = await evaljs(`({
      slider:!!document.querySelector('.device-sheet [data-control="fan_percentage"]'),
      fakeSpeeds:document.querySelectorAll('.device-sheet .fan-speed').length,
    })`);
    if (!continuousFan.slider || continuousFan.fakeSpeeds)
      throw Error(
        "Continuous fan incorrectly fabricated discrete speed levels",
      );
    await check("continuous fan 320px");
    await evaljs('document.querySelector("[data-close]").click()');
    await evaljs(
      "document.querySelector('[data-card-id=\"environment-monitor\"] .tile-open').click()",
    );
    const narrowSensor = await check("sensor 320px");
    await call("Emulation.setDeviceMetricsOverride", {
      width: 1366,
      height: 850,
      deviceScaleFactor: 1,
      mobile: false,
      screenWidth: 1366,
      screenHeight: 850,
    });
    await sleep(80);
    const desktopSensor = await check("sensor desktop");
    if (process.env.HAVEN_SMOKE_SCREENSHOTS) {
      const shot = await call("Page.captureScreenshot", {
        format: "jpeg",
        quality: 72,
      });
      fs.writeFileSync(
        path.join(
          process.env.HAVEN_SMOKE_SCREENSHOTS,
          "detail-sensor-desktop.jpg",
        ),
        Buffer.from(shot.data, "base64"),
      );
    }
    await evaljs('document.querySelector("[data-close]").click()');
    await evaljs(
      `document.querySelector('[data-card-id="ventilation-system"] .tile-open').click()`,
    );
    await check("fan desktop");
    if (process.env.HAVEN_SMOKE_SCREENSHOTS) {
      const shot = await call("Page.captureScreenshot", {
        format: "jpeg",
        quality: 72,
      });
      fs.writeFileSync(
        path.join(
          process.env.HAVEN_SMOKE_SCREENSHOTS,
          "detail-fan-desktop.jpg",
        ),
        Buffer.from(shot.data, "base64"),
      );
    }
    if (exceptions.length)
      throw Error("JavaScript exceptions " + JSON.stringify(exceptions));
    console.log(
      JSON.stringify(
        {
          passed: true,
          fixture: "details",
          sensor,
          mobileSensor,
          expanded,
          fan,
          narrowFan,
          narrowSensor,
          desktopSensor,
          exceptions: 0,
        },
        null,
        2,
      ),
    );
  } else if (process.env.HAVEN_SMOKE_FIXTURE === "capabilities") {
    await sleep(300);
    const variety = await evaljs(
      '({rooms:[...document.querySelectorAll(".room-pill")].map(x=>x.textContent.trim()),kinds:[...document.querySelectorAll("#home-grid [data-card-id]")].map(x=>[...x.classList].find(c=>c.startsWith("control-card--"))),tiles:document.querySelectorAll("#home-grid [data-card-id]").length,overflow:document.documentElement.scrollWidth>innerWidth,readings:document.querySelectorAll(".context-reading").length,roomInfo:document.querySelector(".room-intro p")?.textContent})',
    );
    for (const room of ["Atrium", "Garden", "Terrace"])
      if (!variety.rooms.some((label) => label.includes(room)))
        throw Error("Missing generic room " + room);
    for (const kind of [
      "control-card--fan",
      "control-card--cover",
      "control-card--light",
      "control-card--switch",
      "control-card--sensor",
      "control-card--media",
    ])
      if (!variety.kinds.includes(kind))
        throw Error("Missing capability surface " + kind);
    if (
      variety.overflow ||
      variety.tiles !== 8 ||
      variety.readings < 2 ||
      variety.roomInfo !== "3 rooms"
    )
      throw Error("Capability fixture failed: " + JSON.stringify(variety));
    const capabilityChecks = await evaljs(`(() => {
      const cover = document.querySelector('[data-card-id="patio-shade"]');
      const climate = document.querySelector('[data-card-id="atrium-unit"]');
      const scene = document.querySelector('[data-card-id="scene"]');
      return {
        cover: [...cover.querySelectorAll("[data-ha-action]")].map(x => x.dataset.haAction),
        temperatures: [...climate.querySelectorAll("[data-ha-temp]")].map(x => Number(x.dataset.haTemp)),
        scene: !!scene.querySelector('[data-ha-action="turn_on"]'),
      };
    })()`);
    if (
      JSON.stringify(capabilityChecks.cover) !==
        JSON.stringify(["open_cover", "close_cover"]) ||
      JSON.stringify(capabilityChecks.temperatures) !==
        JSON.stringify([21.5, 24.5]) ||
      !capabilityChecks.scene
    )
      throw Error(
        "Unsupported capability shown or controls missing: " +
          JSON.stringify(capabilityChecks),
      );
    if (process.env.HAVEN_SMOKE_SCREENSHOTS) {
      const shot = await call("Page.captureScreenshot", {
        format: "jpeg",
        quality: 55,
      });
      fs.writeFileSync(
        path.join(
          process.env.HAVEN_SMOKE_SCREENSHOTS,
          "capabilities-mobile.jpg",
        ),
        Buffer.from(shot.data, "base64"),
      );
    }
    await call("Emulation.setDeviceMetricsOverride", {
      width: 1366,
      height: 850,
      deviceScaleFactor: 1,
      mobile: false,
      screenWidth: 1366,
      screenHeight: 850,
    });
    await evaljs('window.__havenSim.move("home")');
    await sleep(170);
    const desktopVariety = await evaljs(
      '({overflow:document.documentElement.scrollWidth>innerWidth,tiles:document.querySelectorAll("#home-grid [data-card-id]").length})',
    );
    if (desktopVariety.overflow || desktopVariety.tiles !== 8)
      throw Error("Desktop capability fixture failed");
    if (process.env.HAVEN_SMOKE_SCREENSHOTS) {
      const shot = await call("Page.captureScreenshot", {
        format: "jpeg",
        quality: 55,
      });
      fs.writeFileSync(
        path.join(
          process.env.HAVEN_SMOKE_SCREENSHOTS,
          "capabilities-desktop.jpg",
        ),
        Buffer.from(shot.data, "base64"),
      );
    }
    if (exceptions.length)
      throw Error("JS exception " + JSON.stringify(exceptions));
    console.log(
      JSON.stringify(
        {
          passed: true,
          fixture: "capabilities",
          mobile: variety,
          desktop: desktopVariety,
          exceptions: 0,
        },
        null,
        2,
      ),
    );
  } else {
    const first = await evaljs(
      '(()=>{const cards=[...document.querySelectorAll("#home-grid [data-card-id]")];const fan=cards.find(c=>c.textContent.includes("Bedroom fan"));window.__unchangedCard=cards.find(c=>c.textContent.includes("Lounge fan"));window.__shell=document.querySelector(".sidebar");fan?.querySelectorAll("button[data-ha-percentage]")[1]?.focus();return {page:window.__havenSim.state.page,cards:cards.length,fanOff:fan?.querySelectorAll("[data-ha-percentage]").length,selected:fan?.querySelector("[data-ha-percentage].active")?.dataset.haPercentage,renders:window.__tileRenders,overflow:document.documentElement.scrollWidth>innerWidth}})()',
    );
    if (
      first.page !== "home" ||
      first.cards < 3 ||
      first.fanOff !== 4 ||
      first.selected !== "33" ||
      first.overflow
    )
      throw Error(
        "initial mobile/home fan controls invalid " + JSON.stringify(first),
      );
    if (process.env.HAVEN_SMOKE_SCREENSHOTS) {
      const shot = await call("Page.captureScreenshot", {
        format: "jpeg",
        quality: 45,
      });
      fs.writeFileSync(
        path.join(process.env.HAVEN_SMOKE_SCREENSHOTS, "home-mobile.jpg"),
        Buffer.from(shot.data, "base64"),
      );
    }
    await sleep(1300);
    const second = await evaljs(
      '(()=>{const card=[...document.querySelectorAll("#home-grid [data-card-id]")].find(c=>c.textContent.includes("Bedroom fan"));return {changed:window.__havenSim.state.entities.find(x=>x.entity_id==="fan.bedroom").attributes.percentage,unchanged:window.__unchangedCard?.isConnected,identical:window.__unchangedCard===[...document.querySelectorAll("#home-grid [data-card-id]")].find(c=>c.textContent.includes("Lounge fan")),shellSame:window.__shell===document.querySelector(".sidebar"),focused:document.activeElement?.dataset.haPercentage,renders:window.__tileRenders,renderMs:window.__renderDurations.at(-1),overflow:document.documentElement.scrollWidth>innerWidth}})()',
    );
    if (
      second.changed !== 66 ||
      !second.identical ||
      !second.shellSame ||
      second.focused !== "33" ||
      second.renders - first.renders > 2 ||
      second.overflow
    )
      throw Error("targeted update failed " + JSON.stringify(second));
    const focus = await evaljs(
      '(()=>{const c=[...document.querySelectorAll("#home-grid [data-card-id]")].find(x=>x.textContent.includes("Bedroom fan"));const b=c.querySelectorAll("[data-ha-percentage]")[0];b.click();return {label:b.getAttribute("aria-label"),offCount:[...c.querySelectorAll("[data-ha-percentage]")].filter(x=>x.dataset.haPercentage==="0").length,powerCount:c.querySelectorAll(".tile-power").length}})()',
    );
    if (focus.offCount !== 1 || focus.powerCount !== 0)
      throw Error("fan has redundant power control " + JSON.stringify(focus));
    await sleep(200);
    if (
      !logs.actions.some(
        (a) =>
          a.action === "percentage" &&
          a.percentage === 0 &&
          a.entity === "fan.bedroom",
      )
    )
      throw Error("fan Off did not issue zero percentage command");
    await evaljs('window.__havenSim.move("media")');
    await sleep(350);
    await evaljs('document.querySelector("[data-media-filter]")?.focus()');
    await sleep(800);
    const media = await evaljs(
      "({page:window.__havenSim.state.page,sonarr:window.__havenSim.state.arr.sonarr?.records?.[0]?.status,radarr:window.__havenSim.state.arr.radarr?.records?.[0]?.status,focused:document.activeElement?.dataset.mediaFilter,overflow:document.documentElement.scrollWidth>innerWidth})",
    );
    if (
      media.page !== "media" ||
      media.sonarr !== "downloading" ||
      media.radarr !== "downloading" ||
      media.focused !== "All" ||
      media.overflow
    )
      throw Error("media push/focus invalid " + JSON.stringify(media));
    if (process.env.HAVEN_SMOKE_SCREENSHOTS) {
      const shot = await call("Page.captureScreenshot", {
        format: "jpeg",
        quality: 45,
      });
      fs.writeFileSync(
        path.join(process.env.HAVEN_SMOKE_SCREENSHOTS, "media-mobile.jpg"),
        Buffer.from(shot.data, "base64"),
      );
    }
    await call("Emulation.setDeviceMetricsOverride", {
      width: 320,
      height: 740,
      deviceScaleFactor: 1,
      mobile: true,
      screenWidth: 320,
      screenHeight: 740,
    });
    await sleep(180);
    const narrow = await evaljs(
      "({width:innerWidth,overflow:document.documentElement.scrollWidth>innerWidth})",
    );
    if (narrow.overflow) throw Error("mobile overflow at 320px");
    await evaljs('window.__havenSim.move("apps")');
    await sleep(180);
    if (logs.closed.sonarr < 1 || logs.closed.radarr < 1)
      throw Error("media stream still open away from media");
    await call("Emulation.setDeviceMetricsOverride", {
      width: 1366,
      height: 850,
      deviceScaleFactor: 1,
      mobile: false,
      screenWidth: 1366,
      screenHeight: 850,
    });
    await call("Emulation.setEmulatedMedia", {
      features: [
        { name: "pointer", value: "fine" },
        { name: "hover", value: "hover" },
      ],
    });
    await evaljs('window.__havenSim.move("home")');
    await sleep(450);
    const desktop = await evaljs(
      '({width:innerWidth,overflow:document.documentElement.scrollWidth>innerWidth,rooms:document.querySelectorAll(".room-pill").length,tiles:document.querySelectorAll("#home-grid [data-card-id]").length})',
    );
    if (desktop.width !== 1366 || desktop.overflow || desktop.tiles < 3)
      throw Error("desktop layout failed " + JSON.stringify(desktop));
    const keyboardEnabled = await evaljs(
      'window.matchMedia("(pointer: fine)").matches',
    );
    if (!keyboardEnabled) throw Error("desktop keyboard mode did not activate");
    const press = async (key, code, virtual) => {
      await call("Input.dispatchKeyEvent", {
        type: "keyDown",
        key,
        code,
        windowsVirtualKeyCode: virtual,
        nativeVirtualKeyCode: virtual,
        text: key.length === 1 ? key : "",
      });
      await call("Input.dispatchKeyEvent", {
        type: "keyUp",
        key,
        code,
        windowsVirtualKeyCode: virtual,
        nativeVirtualKeyCode: virtual,
      });
    };
    await press("4", "Digit4", 52);
    await sleep(90);
    if ((await evaljs("window.__havenSim.state.page")) !== "apps")
      throw Error("desktop page shortcut 4 did not open Applications");
    await press("2", "Digit2", 50);
    await sleep(90);
    if ((await evaljs("window.__havenSim.state.page")) !== "home")
      throw Error("desktop page shortcut 2 did not open Smart Home");
    await press("/", "Slash", 191);
    await sleep(60);
    if ((await evaljs("document.activeElement?.id")) !== "home-search")
      throw Error("desktop search shortcut did not focus device search");
    await press("Escape", "Escape", 27);
    await evaljs("document.activeElement?.blur()");
    const opened = await evaljs(
      '(()=>{const opener=document.querySelector(".home-tile .tile-open");opener?.click();return {open:!!document.querySelector(".overlay [role=dialog]"),focused:document.querySelector(".overlay [role=dialog]")?.contains(document.activeElement)}})()',
    );
    if (!opened.open || !opened.focused)
      throw Error("device details did not focus the modal dialog");
    await press("Escape", "Escape", 27);
    const returned = await evaljs(
      '({closed:!document.querySelector(".overlay"),focused:document.activeElement?.matches(".home-tile .tile-open")})',
    );
    if (!returned.closed || !returned.focused)
      throw Error("Escape did not restore focus to the device tile");

    if (process.env.HAVEN_SMOKE_SCREENSHOTS) {
      const shot = await call("Page.captureScreenshot", {
        format: "jpeg",
        quality: 55,
      });
      fs.writeFileSync(
        path.join(process.env.HAVEN_SMOKE_SCREENSHOTS, "home-desktop.jpg"),
        Buffer.from(shot.data, "base64"),
      );
    }
    await evaljs('window.__havenSim.move("apps")');
    await evaljs(
      'document.querySelector("[data-app-favorite=paperless]")?.click()',
    );
    await sleep(100);
    const appFav = await evaljs(
      '({favorite:window.__havenSim.state.me.app_favorites.includes("paperless"),first:document.querySelector("#apps-results [data-app-launch]")?.dataset.appLaunch})',
    );
    if (!appFav.favorite || appFav.first !== "paperless")
      throw Error("app favourite sorting failed: " + JSON.stringify(appFav));
    await evaljs(
      '(()=>{const link=document.querySelector("[data-app-launch=immich]");link.addEventListener("click",e=>e.preventDefault(),{once:true});link.click()})()',
    );
    await sleep(90);
    if (process.env.HAVEN_SMOKE_SCREENSHOTS) {
      const shot = await call("Page.captureScreenshot", {
        format: "jpeg",
        quality: 50,
      });
      fs.writeFileSync(
        path.join(process.env.HAVEN_SMOKE_SCREENSHOTS, "apps-desktop.jpg"),
        Buffer.from(shot.data, "base64"),
      );
    }
    await evaljs('window.__havenSim.move("overview")');
    const appOverview = await evaljs(
      '({first:document.querySelector("#page-content [data-app-launch]")?.dataset.appLaunch,visit:window.__havenSim.state.me.app_visits.immich})',
    );
    if (appOverview.first !== "paperless" || appOverview.visit !== 1)
      throw Error(
        "overview app activity sorting failed: " + JSON.stringify(appOverview),
      );
    if (process.env.HAVEN_SMOKE_SCREENSHOTS) {
      const shot = await call("Page.captureScreenshot", {
        format: "jpeg",
        quality: 50,
      });
      fs.writeFileSync(
        path.join(process.env.HAVEN_SMOKE_SCREENSHOTS, "overview-desktop.jpg"),
        Buffer.from(shot.data, "base64"),
      );
    }
    await call("Emulation.setDeviceMetricsOverride", {
      width: 390,
      height: 844,
      deviceScaleFactor: 1,
      mobile: true,
      screenWidth: 390,
      screenHeight: 844,
    });
    await evaljs('window.__havenSim.move("settings")');
    const settingsLayout = await evaljs(
      '({forms:document.querySelectorAll(".panel").length,connections:document.querySelectorAll(".cred-card").length,overflow:document.documentElement.scrollWidth>innerWidth})',
    );
    if (
      settingsLayout.forms < 4 ||
      settingsLayout.connections !== 3 ||
      settingsLayout.overflow
    )
      throw Error("Settings layout failed: " + JSON.stringify(settingsLayout));
    if (process.env.HAVEN_SMOKE_SCREENSHOTS) {
      const shot = await call("Page.captureScreenshot", {
        format: "jpeg",
        quality: 52,
      });
      fs.writeFileSync(
        path.join(process.env.HAVEN_SMOKE_SCREENSHOTS, "settings-mobile.jpg"),
        Buffer.from(shot.data, "base64"),
      );
    }
    await evaljs('window.__havenSim.move("admin")');
    await sleep(130);
    const adminLayout = await evaljs(
      '({form:!!document.getElementById("create-user"),accounts:document.querySelectorAll(".user-row").length,overflow:document.documentElement.scrollWidth>innerWidth})',
    );
    if (!adminLayout.form || adminLayout.accounts !== 2 || adminLayout.overflow)
      throw Error(
        "Account administration layout failed: " + JSON.stringify(adminLayout),
      );
    if (process.env.HAVEN_SMOKE_SCREENSHOTS) {
      const shot = await call("Page.captureScreenshot", {
        format: "jpeg",
        quality: 52,
      });
      fs.writeFileSync(
        path.join(process.env.HAVEN_SMOKE_SCREENSHOTS, "accounts-mobile.jpg"),
        Buffer.from(shot.data, "base64"),
      );
    }
    await evaljs('window.__havenSim.move("settings")');
    await evaljs('document.querySelectorAll("button[data-hand]")[1].click()');
    await sleep(100);
    await evaljs('window.__havenSim.move("home")');
    await sleep(250);
    const oneHand = await evaljs(
      '(()=>{const rect=document.querySelector(".home-thumb-dock")?.getBoundingClientRect();return {hand:document.documentElement.dataset.hand,left:rect?.left,overflow:document.documentElement.scrollWidth>innerWidth}})()',
    );
    if (oneHand.hand !== "left" || oneHand.left >= 195 || oneHand.overflow)
      throw Error(
        "left-hand thumb controls unusable: " + JSON.stringify(oneHand),
      );
    for (const p of [
      "/api/ha/areas",
      "/api/ha/devices",
      "/api/ha/room-icons",
      "/api/ha/entities",
      "/api/arr/sonarr",
      "/api/arr/radarr",
    ])
      if (logs.requests[p])
        throw Error(
          "unexpected polling/obsolete API: " + p + " " + logs.requests[p],
        );
    if (exceptions.length)
      throw Error("JS exception " + JSON.stringify(exceptions));
    if (process.env.HAVEN_SMOKE_SCREENSHOTS) {
      await evaljs("window.__havenSim.auth()");
      const authLayout = await evaljs(
        '({form:!!document.getElementById("auth-form"),brand:!!document.querySelector(".auth-brand .brand-name"),overflow:document.documentElement.scrollWidth>innerWidth})',
      );
      if (!authLayout.form || !authLayout.brand || authLayout.overflow)
        throw Error("Sign-in layout failed: " + JSON.stringify(authLayout));
      const shot = await call("Page.captureScreenshot", {
        format: "jpeg",
        quality: 52,
      });
      fs.writeFileSync(
        path.join(process.env.HAVEN_SMOKE_SCREENSHOTS, "sign-in-mobile.jpg"),
        Buffer.from(shot.data, "base64"),
      );
    }
    console.log(
      JSON.stringify(
        {
          passed: true,
          first,
          second,
          focus,
          media,
          narrow,
          desktop,
          oneHand,
          appFav,
          appOverview,
          requests: logs.requests,
          opened: logs.streams,
          closed: logs.closed,
          actions: logs.actions,
          exceptions: 0,
        },
        null,
        2,
      ),
    );
  }
} catch (error) {
  console.error("SIM FAILURE", error.stack);
  process.exitCode = 1;
} finally {
  ws?.close();
  chrome.kill();
  server.close();
  setTimeout(
    () => fs.rmSync(temp, { recursive: true, force: true }),
    400,
  ).unref();
}
