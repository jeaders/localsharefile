import http from "node:http";
import https from "node:https";
import net from "node:net";
import { spawn, spawnSync } from "node:child_process";
import { existsSync, readFileSync } from "node:fs";
import os from "node:os";
import { join } from "node:path";

const DEV = process.argv.includes("--dev");
// Porta interna di Next: solo loopback, non è mai un indirizzo da condividere.
const APP_PORT = Number(process.env.NODO_APP_PORT ?? 3100);
// Porta pubblica HTTPS: è l'indirizzo da aprire sugli altri PC.
const PROXY_PORT = Number(process.env.NODO_HTTPS_PORT ?? 3443);
// Porta pubblica HTTP: non serve l'app, risponde solo con un redirect a HTTPS.
const HTTP_PORT = Number(process.env.NODO_HTTP_PORT ?? 3000);
const NEXT_HOST = "127.0.0.1";
const PROXY_HOST = "0.0.0.0";

const CERT_FILE = join(process.cwd(), "localhost-cert.pem");
const KEY_FILE = join(process.cwd(), "localhost-key.pem");

function ensureCertificates(): void {
  if (existsSync(CERT_FILE) && existsSync(KEY_FILE)) return;
  console.log("[NODO] Certificato TLS assente: lo genero ora...");
  const result = spawnSync("bash", [join(process.cwd(), "scripts", "gen-cert.sh")], {
    stdio: "inherit",
  });
  if (result.status !== 0 || !existsSync(CERT_FILE) || !existsSync(KEY_FILE)) {
    console.error("[NODO] Generazione fallita. Rilancia manualmente: npm run cert");
    process.exit(1);
  }
}

function normalizeIp(value: string | undefined): string {
  if (!value) return "unknown";
  return value.startsWith("::ffff:") ? value.slice(7) : value;
}

function startNext(): void {
  const args = DEV
    ? ["./node_modules/next/dist/bin/next", "dev", "-H", NEXT_HOST, "-p", String(APP_PORT)]
    : ["./node_modules/next/dist/bin/next", "start", "-H", NEXT_HOST, "-p", String(APP_PORT)];

  const child = spawn(process.execPath, args, { stdio: "inherit", env: { ...process.env } });

  // Se il proxy esce per un errore (porta occupata) non deve lasciare in giro
  // il Next che ha avviato: senza questo restava un processo orfano.
  process.on("exit", () => {
    if (!child.killed) child.kill("SIGTERM");
  });

  const shutdown = () => {
    child.kill("SIGTERM");
    process.exit(0);
  };

  process.on("SIGINT", shutdown);
  process.on("SIGTERM", shutdown);

  child.on("exit", (code) => {
    if (code !== null && code !== 0) {
      console.error(`[NODO] Next.js terminato con codice ${code}`);
    }
    process.exit(code ?? 0);
  });
}

ensureCertificates();

const options = {
  key: readFileSync(KEY_FILE),
  cert: readFileSync(CERT_FILE),
};

const proxy = https.createServer(options, (req, res) => {
  // X-Forwarded-For è impostato da noi: il server può fidarsi perché l'unica
  // via d'ingresso è questo proxy (Next ascolta solo su 127.0.0.1).
  const headers: http.OutgoingHttpHeaders = {
    ...req.headers,
    host: `${NEXT_HOST}:${APP_PORT}`,
    "x-forwarded-for": normalizeIp(req.socket.remoteAddress),
    "x-forwarded-proto": "https",
    "x-forwarded-host": req.headers.host ?? "",
  };

  const proxyReq = http.request(
    {
      hostname: NEXT_HOST,
      port: APP_PORT,
      path: req.url ?? "/",
      method: req.method,
      headers,
    },
    (proxyRes) => {
      res.writeHead(proxyRes.statusCode ?? 502, proxyRes.headers);
      proxyRes.pipe(res);
    },
  );

  proxyReq.on("error", (error) => {
    console.error("[NODO] proxy error:", error.message);
    if (!res.headersSent) res.writeHead(502, { "Content-Type": "text/plain; charset=utf-8" });
    res.end("Il server HTTP non è ancora pronto. Riprova tra qualche secondo.");
  });

  req.pipe(proxyReq);
});

// Il traffico WebSocket (hot reload in sviluppo) viaggia in tunnel diretto.
proxy.on("upgrade", (req, socket, head) => {
  const upstream = net.connect(APP_PORT, NEXT_HOST, () => {
    const headerLines = Object.entries(req.headers)
      .map(([name, value]) => `${name}: ${Array.isArray(value) ? value.join(", ") : value}`)
      .join("\r\n");
    upstream.write(`${req.method} ${req.url} HTTP/1.1\r\n${headerLines}\r\n\r\n`);
    if (head?.length) upstream.write(head);
    upstream.pipe(socket);
    socket.pipe(upstream);
  });

  upstream.on("error", () => socket.destroy());
  socket.on("error", () => upstream.destroy());
});

/** Risposta unica per ogni indirizzo sbagliato: 301 verso l'HTTPS giusto. */
function redirectToHttps(req: http.IncomingMessage, res: http.ServerResponse): void {
  const host = (req.headers.host ?? "").replace(/:\d+$/, "") || "localhost";
  const target = `https://${host}:${PROXY_PORT}${req.url ?? "/"}`;
  res.writeHead(301, { Location: target, "Cache-Control": "no-store" });
  res.end(`NODO usa HTTPS: ${target}\n`);
}

/**
 * Una porta che parla due protocolli: TLS verso `tlsServer`, HTTP in chiaro
 * verso `plainServer`. Il primo byte di un handshake TLS è sempre 0x16
 * (record "handshake"), quindi basta sbirciarlo per smistare la connessione.
 *
 * Serve per due motivi: un browser a cui si digita "IP:porta" prova prima
 * HTTP (una porta solo-TLS chiude la connessione e resta una pagina bianca) e
 * chi apre `https://localhost:3000` trova il certificato invece di un
 * ERR_SSL_PROTOCOL_ERROR.
 */
function listenUnified(
  port: number,
  tlsServer: https.Server,
  plainServer: http.Server,
  options: { required?: boolean; onListening?: () => void } = {},
): void {
  const server = net.createServer((socket) => {
    socket.on("error", () => socket.destroy());
    socket.once("readable", () => {
      const first = socket.read(1) as Buffer | null;
      if (!first || first.length === 0) {
        socket.destroy();
        return;
      }
      socket.unshift(first);
      if (first[0] === 0x16) {
        tlsServer.emit("connection", socket);
      } else {
        plainServer.emit("connection", socket);
      }
    });
  });

  server.on("error", (error) => {
    const message = (error as Error).message;
    if (options.required) {
      // Senza la porta HTTPS non c'è nessun NODO raggiungibile: meglio
      // fermarsi con un messaggio chiaro che restare "avviati" a metà.
      console.error(`[NODO] Porta ${port} non disponibile (${message}).`);
      console.error("[NODO] Chiudi il processo che la occupa (per esempio `npm run dev`) e riavvia.");
      process.exit(1);
    }
    console.warn(`[NODO] Porta ${port} occupata (${message}): salto il redirect su ${port}.`);
    console.warn(`[NODO] L'app resta raggiungibile su https://<ip>:` + PROXY_PORT);
  });

  server.listen(port, PROXY_HOST, options.onListening);
}

listenUnified(PROXY_PORT, proxy, http.createServer(redirectToHttps), {
  required: true,
  onListening: () => {
  const urls = Object.entries(os.networkInterfaces())
    .flatMap(([, list]) => list ?? [])
    .filter((info) => info.family === "IPv4" || (info.family as unknown) === 4)
    .filter((info) => !info.internal)
    .map((info) => `https://${info.address}:${PROXY_PORT}`);

    console.log(`[NODO] Proxy HTTPS sulla porta ${PROXY_PORT} (modalità ${DEV ? "sviluppo" : "produzione"})`);
    console.log(`[NODO] Porta ${HTTP_PORT}: nessuna app, solo redirect a HTTPS`);
    console.log("[NODO] Apri uno di questi indirizzi dagli altri dispositivi:");
    for (const url of urls) console.log("  -", url);
    console.log("[NODO] Avviso del certificato? Installa nodo-ca.pem una volta sola (vedi README).");
  },
});

// La vecchia porta HTTP risponde 301 anche in TLS: chi digita
// "https://localhost:3000" riceve il redirect che lo porta all'app.
// È un servizio di cortesia: se la porta è occupata (per esempio da `npm run
// dev`) si limita a un avviso, l'app resta su HTTPS.
listenUnified(HTTP_PORT, https.createServer(options, redirectToHttps), http.createServer(redirectToHttps));

startNext();
