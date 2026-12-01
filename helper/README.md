# NODO Input Helper

Piccolo programma che gira **sul PC che condivide lo schermo** e permette di
muovere il **vero mouse** e usare la **vera tastiera** di sistema da remoto.

Il browser da solo NON può farlo (restrizione di sicurezza). Questo helper riceve
gli stessi eventi via WebRTC e li inietta a livello di sistema operativo: è ciò
che rende NODO paragonabile a TeamViewer (aprire cartelle, cambiare finestre,
scorciatoie, trascinamenti, doppio clic, rotella).

## Avvio

`npm run server` lo avvia automaticamente (e `npm run server:stop` lo ferma).
Per avviarlo da solo:

```bash
npm run helper:install   # dipendenze + compilazione iniettore nativo
npm run helper           # in ascolto su http://127.0.0.1:8899
```

Output atteso:

```
[NODO-HELPER] In ascolto su http://127.0.0.1:8899
[NODO-HELPER] Schermo rilevato: 1440x900 punti
[NODO-HELPER] Input di sistema REALE attivo.
```

## Iniezione input: perché non nut.js

Su macOS l'iniezione avviene con un **binario nostro** scritto in Swift/CoreGraphics
(`native/nodo-input.swift`, compilato in `nodo-input` da `build-native.sh`).

Motivo: la libreria `@nut-tree-fork/nut-js` dipende da un binario precompilato che su
alcune macchine viene **rifiutato dalla policy di sistema** (`library load disallowed by
system policy`); il suo import resta appeso e l'helper non risponde più. Il binario di
NODO usa solo CoreGraphics, si compila con `swiftc` (Command Line Tools) e parte in
millisecondi.

Su Windows e Linux resta nut.js, che lì funziona senza problemi.

Il binario resta in ascolto su stdin: una riga JSON per evento, nessun processo nuovo
per ogni movimento del mouse.

## Permesso obbligatorio su macOS

Senza questo passaggio l'helper parte, risponde, ma macOS **scarta** gli eventi:
il mouse non si muove e non si digita nulla.

1. Apri **Impostazioni di Sistema → Privacy e Sicurezza → Accessibilità**
2. Clicca il lucchetto e sblocca
3. Aggiungi (o abilita) l'app da cui lanci NODO:
   - **Terminale** se lanci `npm run server` / `npm run helper`
   - **iTerm / Warp / VS Code** se usi quelli
4. Riavvia il server (l'helper riparte con lui)

Verifica:

```bash
TOKEN=$(cat data/nodo-token)
curl -s -H "X-Nodo-Token: $TOKEN" http://127.0.0.1:8899/selftest
```

`"trusted": true` = permesso concesso. Con `false` l'app mostra l'avviso nella
scheda «Schermo Reale (WebRTC)».

Serve anche il permesso **Registrazione schermo** per il browser che condivide:
senza, il video resta nero.

## Controllo totale: condividi l'intero schermo

Le coordinate viaggiano normalizzate (0..1) e vengono mappate sulla risoluzione
reale del display. Se nel selettore scegli **una finestra** invece dell'intero
schermo, i click finiscono nel punto sbagliato: l'app te lo segnala. Scegli
sempre **Schermo intero**.

## Sicurezza

L'helper può controllare l'intera macchina, quindi:

- accetta richieste **solo da origini locali/private** (`localhost`, `127.0.0.1`,
  `10.x`, `192.168.x`, `172.16-31.x`); qualsiasi altro sito viene rifiutato con 403;
- richiede il **token condiviso** di NODO nell'header `X-Nodo-Token`, letto da
  `data/nodo-token` (o da `NODO_TOKEN`). Senza token risponde 401;
- ascolta solo su `127.0.0.1`, quindi non è raggiungibile dalla rete.

## Endpoint

| Metodo | Percorso | Auth | Descrizione |
|---|---|---|---|
| `GET` | `/health` | — | stato, backend, risoluzione dello schermo |
| `GET` | `/selftest` | token | verifica del permesso Accessibilità e posizione cursore |
| `POST` | `/input` | token | evento mouse/tastiera (`mousemove`, `mousedown`, `mouseup`, `click`, `dblclick`, `wheel`, `keydown`, `keyup`, `text`) |

## Windows / Linux

Stessa procedura, con nut.js al posto del binario CoreGraphics. Su Windows
l'iniezione funziona senza permessi particolari. Su Linux serve l'accesso a
X11 (Wayland può bloccare l'iniezione).
