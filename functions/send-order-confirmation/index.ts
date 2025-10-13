import axios from "npm:axios@1";

const RESEND_API_KEY = Deno.env.get("RESEND_API_KEY") ?? "";
const SUPABASE_URL = Deno.env.get("SUPABASE_URL");
const SUPABASE_KEY = Deno.env.get("SUPABASE_KEY");

export default async function handler(req) {
  try {
    const body = await req.json();
    if (!body || !body.order_id) {
      return new Response(JSON.stringify({ error: "order_id required" }), { status: 400 });
    }

    const { data: rows } = await axios.get(
      `${SUPABASE_URL}/rest/v1/v_order_details`,
      {
        params: { order_id: `eq.${body.order_id}` },
        headers: { apikey: SUPABASE_KEY, Authorization: `Bearer ${SUPABASE_KEY}`, Accept: "application/json" }
      }
    );

    if (!rows || rows.length === 0) {
      return new Response(JSON.stringify({ error: "order not found" }), { status: 404 });
    }

    const h = rows[0];
    const to = body.to_email ?? h.customer_email;
    const html = `
      <h2>Confirmação do Pedido</h2>
      <p>Pedido: <b>${h.order_id}</b></p>
      <p>Cliente: ${h.customer_name} (${h.customer_email})</p>
      <p>Status: ${h.status}</p>
      <p>Total: R$ ${(h.total_cents / 100).toFixed(2)}</p>
      <hr/><h3>Itens</h3>
      <ul>${rows.map(r => `<li>${r.product_name} (x${r.quantity}) — R$ ${(r.unit_price_cents/100).toFixed(2)} | Subtotal: R$ ${(r.line_total_cents/100).toFixed(2)}</li>`).join("")}</ul>
    `;

    const send = await axios.post(
      "https://api.resend.com/emails",
      { from: "no-reply@seu-dominio.com", to, subject: `Confirmação do Pedido ${h.order_id}`, html },
      { headers: { Authorization: `Bearer ${RESEND_API_KEY}`, "Content-Type": "application/json" } }
    );

    if (send.status >= 300) {
      return new Response(JSON.stringify({ error: "send failed" }), { status: 500 });
    }

    return new Response(JSON.stringify({ ok: true }), { status: 200 });
  } catch (e) {
    return new Response(JSON.stringify({ error: "unexpected", detail: String(e) }), { status: 500 });
  }
}
