import axios from "npm:axios@1";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL");
const SUPABASE_KEY = Deno.env.get("SUPABASE_KEY");

function toCsv(rows) {
  const cols = ["order_id","customer_name","customer_email","status","product_sku","product_name","quantity","unit_price_cents","line_total_cents","total_cents"];
  const header = cols.join(",");
  const body = rows.map(r =>
    [r.order_id, `"${(r.customer_name??"").replaceAll('"','""')}"`, r.customer_email, r.status, r.product_sku, `"${(r.product_name??"").replaceAll('"','""')}"`, r.quantity, r.unit_price_cents, r.line_total_cents, r.total_cents].join(",")
  ).join("\n");
  return header + "\n" + body + "\n";
}

export default async function handler(req) {
  try {
    const { order_id, upload } = await req.json();
    if (!order_id) {
      return new Response(JSON.stringify({ error: "order_id required" }), { status: 400 });
    }

    const { data: rows } = await axios.get(
      `${SUPABASE_URL}/rest/v1/v_order_details`,
      {
        params: { order_id: `eq.${order_id}` },
        headers: { apikey: SUPABASE_KEY, Authorization: `Bearer ${SUPABASE_KEY}`, Accept: "application/json" }
      }
    );

    if (!rows || rows.length === 0) {
      return new Response(JSON.stringify({ error: "order not found" }), { status: 404 });
    }

    const csv = toCsv(rows);

    if (!upload) {
      return new Response(csv, {
        status: 200,
        headers: { "Content-Type": "text/csv; charset=utf-8", "Content-Disposition": `attachment; filename="order_${order_id}.csv"` }
      });
    }

    await axios.post(
      `${SUPABASE_URL}/storage/v1/bucket`,
      { name: "exports", public: false },
      { headers: { apikey: SUPABASE_KEY, Authorization: `Bearer ${SUPABASE_KEY}`, "Content-Type": "application/json" } }
    );

    const path = `orders/order_${order_id}.csv`;
    const up = await fetch(
      `${SUPABASE_URL}/storage/v1/object/exports/${path}`,
      {
        method: "PUT",
        headers: { apikey: SUPABASE_KEY, Authorization: `Bearer ${SUPABASE_KEY}`, "Content-Type": "text/csv; charset=utf-8" },
        body: new TextEncoder().encode(csv)
      }
    );
    if (!up.ok) {
      return new Response(JSON.stringify({ error: "upload failed", detail: await up.text() }), { status: 500 });
    }

    const sign = await axios.post(
      `${SUPABASE_URL}/storage/v1/object/sign/exports/${path}`,
      { expiresIn: 600 },
      { headers: { apikey: SUPABASE_KEY, Authorization: `Bearer ${SUPABASE_KEY}`, "Content-Type": "application/json" } }
    );

    return new Response(JSON.stringify({ ok: true, signedUrl: `${SUPABASE_URL}${sign.data.signedUrl}` }), { status: 200, headers: { "Content-Type": "application/json" } });
  } catch (e) {
    return new Response(JSON.stringify({ error: "unexpected", detail: String(e) }), { status: 500 });
  }
}
