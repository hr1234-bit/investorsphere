// Sends waiting InvestorSphere email alerts. The database calls this every five minutes when something is waiting.
// The email says only what kind of update is waiting. No titles, names, figures or documents leave the platform.
import nodemailer from 'npm:nodemailer@7';

const SITE = 'https://hr1234-bit.github.io/investorsphere/';
const FROM = 'hr@swetark.com';
const KINDS = ['Test', 'Account security', 'KYI and KYC', 'Approved opportunities', 'Participation documents', 'Valuation updates', 'Monthly health reports', 'Quarterly SWOT reports', 'Yearly risk reports', 'Material events and critical risks', 'Income and maturity', 'Liquidity and exit', 'Meetings, messages and education',
  // 13 and above go to the administrator
  'A new investor sign-up', 'An investor request or reply', 'A grievance', 'A message from the public website', 'KYC documents to review'];

const mail = (kinds: number[]) => {
  const team = kinds.some((k) => k > 12), test = kinds.includes(0), list = kinds.filter((k) => k > 0).map((k) => KINDS[k]).filter(Boolean);
  const lead = test && !list.length ? 'This is a test. Email alerts from Swetark InvestorSphere are working.' : team ? 'New work is waiting in the InvestorSphere admin portal:' : 'You have a new update in Swetark InvestorSphere about:';
  const link = SITE + (team || (test && !list.length) ? 'admin' : 'account'), action = team || (test && !list.length) ? 'Open the admin portal' : 'Sign in to read it';
  const foot = 'For your privacy, this email does not include any details. Swetark never asks for your password or code by email. ' + (team ? 'To stop these emails, open Settings in the admin portal.' : 'To stop these emails, sign in, open Notifications and untick "Email me about updates".');
  return {
    subject: test && !list.length ? 'Test alert from Swetark InvestorSphere' : team ? 'New work in the InvestorSphere admin portal' : 'New update in Swetark InvestorSphere',
    text: [lead, ...list.map((x) => '- ' + x), '', `${action}: ${link}`, '', foot].join('\n'),
    html: `<div style="background:#f3f5f9;padding:28px 12px;font-family:Arial,sans-serif;color:#1b2540"><div style="max-width:520px;margin:0 auto;background:#ffffff;border:1px solid #dfe4ee"><div style="background:#0a1840;color:#ffffff;padding:18px 24px;font-size:18px;font-weight:bold">Swetark InvestorSphere</div><div style="padding:24px;font-size:15px;line-height:1.6"><p style="margin:0 0 12px">${lead}</p>${list.length ? `<ul style="margin:0 0 18px;padding-left:20px">${list.map((x) => `<li>${x}</li>`).join('')}</ul>` : ''}<p style="margin:0 0 20px"><a href="${link}" style="display:inline-block;background:#12307c;color:#ffffff;text-decoration:none;padding:11px 20px;font-weight:bold">${action}</a></p><p style="margin:0;font-size:12px;color:#5b6680">${foot.replace(/"/g, '&quot;')}</p></div></div></div>`,
  };
};

const serviceKey = () => {
  try { const k = JSON.parse(Deno.env.get('SUPABASE_SECRET_KEYS') || '{}').default; if (k) return k; } catch { /* older projects */ }
  return Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') || '';
};
const rpc = async (name: string, body: unknown) => {
  const key = serviceKey(), headers: Record<string, string> = { apikey: key, 'Content-Type': 'application/json' };
  if (key.startsWith('eyJ')) headers.Authorization = 'Bearer ' + key;
  const r = await fetch(`${Deno.env.get('SUPABASE_URL')}/rest/v1/rpc/${name}`, { method: 'POST', headers, body: JSON.stringify(body) });
  if (!r.ok) throw new Error(`${name} ${r.status}`);
  const t = await r.text(); return t ? JSON.parse(t) : null;
};

Deno.serve(async (req: Request) => {
  const k = req.headers.get('x-alert-key') || '';
  if (req.method !== 'POST' || !/^[0-9a-f]{64}$/.test(k)) return new Response('Not allowed', { status: 401 });
  let due: { batch: string; email: string; categories: number[] }[];
  try { due = await rpc('claim_alerts', { k }); } catch (e) { console.error(String(e)); return new Response('Not allowed', { status: 401 }); }
  if (!due.length) return Response.json({ sent: 0, failed: 0 });
  const pass = (Deno.env.get('ALERT_MAIL_PASSWORD') || '').replace(/\s/g, '');
  const post = nodemailer.createTransport({ host: 'smtp.gmail.com', port: 465, secure: true, auth: { user: FROM, pass }, connectionTimeout: 15000, greetingTimeout: 15000, socketTimeout: 20000 });
  let sent = 0, failed = 0;
  for (const d of due) {
    let ok = true, why: string | null = null;
    try {
      if (!pass) throw new Error('The mail password is not set in Supabase');
      await post.sendMail({ from: { name: 'Swetark InvestorSphere', address: FROM }, to: d.email, ...mail(d.categories) });
    } catch (e) {
      const c = (e as { code?: string }).code; ok = false;
      why = c === 'EAUTH' ? 'Google refused the mail password' : !pass ? (e as Error).message : 'The email could not be sent (' + (c || 'unknown') + ')';
      console.error(why);
    }
    ok ? sent++ : failed++;
    try { await rpc('finish_alerts', { k, b: d.batch, ok, why }); } catch (e) { console.error(String(e)); }
  }
  return Response.json({ sent, failed });
});
