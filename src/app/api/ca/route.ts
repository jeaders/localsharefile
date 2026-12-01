import { readFile } from "node:fs/promises";
import { join } from "node:path";

export const dynamic = "force-dynamic";

/**
 * Restituisce la CA locale generata da `npm run cert`.
 * È un certificato pubblico: serve proprio a essere installato sugli altri PC,
 * quindi non richiede token. La chiave privata della CA resta su disco.
 */
export async function GET() {
  try {
    const pem = await readFile(join(process.cwd(), "nodo-ca.pem"), "utf8");
    return new Response(pem, {
      headers: {
        "Content-Type": "application/x-x509-ca-cert",
        "Content-Disposition": 'attachment; filename="nodo-ca.crt"',
        "Cache-Control": "no-store",
      },
    });
  } catch {
    return Response.json(
      { error: "CA assente: esegui `npm run cert` sul computer del server." },
      { status: 404 },
    );
  }
}
