// AÏCHA SERVICES — serveur de notifications push (Cloudflare Worker, gratuit).
//
// Variables à créer dans Cloudflare (Worker → Settings → Variables and Secrets) :
//   SERVICE_ACCOUNT   (Secret)  : tout le contenu du fichier JSON de la clé
//                                 « compte de service » Firebase
//   SUPER_UIDS        (Text)    : UID du Super Admin (plusieurs : séparés par des virgules)
//
// L'application envoie : { action, title, body, data, ... } avec l'en-tête
// Authorization: Bearer <jeton Firebase de l'utilisateur>.
//   action = 'to_staff' : prévenir l'équipe d'une boutique (shopId)
//   action = 'to_user'  : prévenir un client (uid, kind = 'orders' | 'messages')
//   action = 'to_topic' : nouveautés / promotions (shops = ['all'] ou ids)

const CORS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'Content-Type, Authorization',
  'Access-Control-Allow-Methods': 'POST, GET, OPTIONS',
};

export default {
  // Chaque soir (voir wrangler.toml) : rappel des rendez-vous du lendemain.
  async scheduled(event, env, ctx) {
    ctx.waitUntil(runReminders(env).catch((e) => console.log('rappels : ' + e.message)));
  },

  async fetch(req, env, ctx) {
    if (req.method === 'OPTIONS') return new Response(null, { headers: CORS });
    if (req.method === 'GET') {
      return new Response('AICHA SERVICES notifications : OK', { headers: CORS });
    }
    if (req.method !== 'POST') return json({ error: 'method' }, 405);
    try {
      if (!env.SERVICE_ACCOUNT) throw httpErr(500, 'SERVICE_ACCOUNT manquant');
      const sa = JSON.parse(env.SERVICE_ACCOUNT);
      const projectId = sa.project_id;
      const idToken = (req.headers.get('Authorization') || '').replace(/^Bearer\s+/i, '');
      const uid = await verifyIdToken(idToken, projectId);
      const body = await req.json();
      const access = await getAccessToken(sa);

      const supers = (env.SUPER_UIDS || '').split(',').map((s) => s.trim()).filter(Boolean);
      const isSuper = supers.includes(uid) || (await getDoc(access, projectId, `admins/${uid}`)) !== null;
      const staffDoc = isSuper ? null : await getDoc(access, projectId, `staff/${uid}`);
      const staff = staffDoc ? fields(staffDoc) : null;
      const staffActive = !!staff && staff.active !== false;

      const message = {
        notification: { title: cut(body.title, 100), body: cut(body.body, 300) },
        data: cleanData(body.data),
        android: { priority: 'high', notification: { sound: 'default' } },
      };

      let sent = 0;
      if (body.action === 'to_staff') {
        const shopId = body.shopId || 'main';
        if (!isSuper) {
          if (staffActive) {
            // Un membre de l'équipe prévient seulement sa propre boutique.
            if ((staff.shopId || 'main') !== shopId) throw httpErr(403, 'interdit');
          } else {
            // Un client prévient l'équipe seulement pour SA commande ou SA discussion.
            await checkClientLink(access, projectId, uid, shopId, body.data || {});
          }
        }
        const shop = topicSafe(shopId);
        sent += await send(access, projectId, {
          ...message,
          condition: `'staff_${shop}' in topics || 'staff_all' in topics`,
        });
      } else if (body.action === 'to_user') {
        if (!isSuper && !staffActive) {
          // Un client peut prévenir uniquement un membre de l'équipe
          // (discussion attribuée à un agent) ou le Super Admin,
          // et seulement pour SA commande ou SA discussion.
          const target = await getDoc(access, projectId, `staff/${body.uid}`);
          if (!target && !supers.includes(body.uid)) throw httpErr(403, 'interdit');
          const tShop = target ? (fields(target).shopId || 'main') : null;
          await checkClientLink(access, projectId, uid, tShop, body.data || {});
        }
        const userDoc = await getDoc(access, projectId, `users/${body.uid}`);
        if (!userDoc) return json({ ok: true, sent: 0 });
        const user = fields(userDoc);
        const prefs = user.notif || {};
        if (body.kind && prefs[body.kind] === false) return json({ ok: true, skipped: true });
        const tokens = Array.isArray(user.fcmTokens) ? user.fcmTokens.slice(-10) : [];
        for (const token of tokens) sent += await send(access, projectId, { ...message, token });
      } else if (body.action === 'to_topic') {
        let shops = Array.isArray(body.shops) && body.shops.length ? body.shops : ['all'];
        if (!isSuper) {
          if (!staffActive) throw httpErr(403, 'interdit');
          const perms = staff.perms || {};
          if (staff.role !== 'manager' && perms.promos !== true) throw httpErr(403, 'interdit');
          shops = [staff.shopId];
        }
        const topics = shops.includes('all')
          ? ['promos_all']
          : shops.slice(0, 5).map((s) => 'promos_' + topicSafe(s));
        sent += await send(access, projectId, {
          ...message,
          condition: topics.map((t) => `'${t}' in topics`).join(' || '),
        });
      } else if (body.action === 'reset_password') {
        // Super Admin uniquement : nouveau mot de passe pour un utilisateur.
        if (!isSuper) throw httpErr(403, 'interdit');
        const pwd = String(body.password || '');
        if (!body.uid || pwd.length < 6) throw httpErr(400, 'mot de passe trop court');
        const r = await fetch(
          `https://identitytoolkit.googleapis.com/v1/projects/${projectId}/accounts:update`,
          {
            method: 'POST',
            headers: { Authorization: `Bearer ${access}`, 'Content-Type': 'application/json' },
            body: JSON.stringify({ localId: String(body.uid), password: pwd }),
          }
        );
        if (!r.ok) throw httpErr(500, 'réinitialisation impossible (' + r.status + ')');
        return json({ ok: true });
      } else if (body.action === 'incoming_call' || body.action === 'call_ended') {
        // Appel par internet : faire sonner (ou arrêter) les téléphones appelés.
        const callDoc = await getDoc(access, projectId, `calls/${body.callId}`);
        if (!callDoc) throw httpErr(404, 'appel introuvable');
        const c = fields(callDoc);
        const participant =
          c.callerId === uid || c.clientId === uid || c.answeredBy === uid ||
          isSuper || (staffActive && staff.shopId === c.shopId);
        if (!participant) throw httpErr(403, 'interdit');
        if (body.action === 'incoming_call' && c.callerId !== uid) throw httpErr(403, 'interdit');
        const data = {
          type: body.action,
          callId: String(body.callId),
          callerId: String(c.callerId || ''),
          callerName: cut(c.callerName, 80),
          conversationId: String(c.conversationId || ''),
          shopId: String(c.shopId || ''),
          timestamp: String(Date.now()),
        };
        const dataMsg = { data, android: { priority: 'high', ttl: '45s' } };
        const targets = [];
        if (c.callerRole === 'shop' || c.callerRole === 'team') {
          targets.push(c.clientId);
        } else if (c.calleeId) {
          targets.push(c.calleeId);
        }
        for (const t of targets) {
          const u = await getDoc(access, projectId, `users/${t}`);
          const tokens = u && Array.isArray(fields(u).fcmTokens) ? fields(u).fcmTokens.slice(-10) : [];
          for (const token of tokens) sent += await send(access, projectId, { ...dataMsg, token });
        }
        if (c.callerRole === 'client') {
          const shop = topicSafe(c.shopId || 'main');
          // Pas encore attribuée : toute l'équipe de la boutique + Super Admin.
          // Attribuée : l'agent (ci-dessus) + le Super Admin.
          const cond = !c.calleeId || body.action === 'call_ended'
            ? `'staff_${shop}' in topics || 'staff_all' in topics`
            : `'staff_all' in topics`;
          sent += await send(access, projectId, { ...dataMsg, condition: cond });
        }
      } else if (body.action === 'room_call' || body.action === 'room_ended') {
        // Réunion de l'équipe : faire sonner (ou arrêter) les membres.
        const roomDoc = await getDoc(access, projectId, `rooms/${body.roomId}`);
        if (!roomDoc) throw httpErr(404, 'réunion introuvable');
        const r = fields(roomDoc);
        if (r.hostId !== uid && !isSuper) throw httpErr(403, 'interdit');
        const data = {
          type: body.action === 'room_call' ? 'incoming_call' : 'call_ended',
          callId: 'room:' + String(body.roomId),
          callerName: cut((r.video ? '🎥 ' : '👥 ') + (r.title || 'Réunion') + ' · ' + (r.hostName || ''), 80),
          timestamp: String(Date.now()),
        };
        const members = Array.isArray(r.members) ? r.members.slice(0, 30) : [];
        for (const m of members) {
          if (m === uid) continue;
          const u = await getDoc(access, projectId, `users/${m}`);
          const tokens = u && Array.isArray(fields(u).fcmTokens) ? fields(u).fcmTokens.slice(-10) : [];
          for (const token of tokens) {
            sent += await send(access, projectId, { data, android: { priority: 'high', ttl: '45s' }, token });
          }
        }
      } else if (body.action === 'ice') {
        // Relais d'appel Cloudflare (TURN) : identifiants temporaires (24 h).
        if (!env.TURN_KEY_ID || !env.TURN_KEY_TOKEN) return json({ iceServers: [] });
        if (turnCache && turnCache.exp > Date.now()) return json({ iceServers: turnCache.servers });
        const r = await fetch(
          `https://rtc.live.cloudflare.com/v1/turn/keys/${env.TURN_KEY_ID}/credentials/generate-ice-servers`,
          {
            method: 'POST',
            headers: { Authorization: `Bearer ${env.TURN_KEY_TOKEN}`, 'Content-Type': 'application/json' },
            body: JSON.stringify({ ttl: 86400 }),
          }
        );
        if (!r.ok) throw httpErr(500, 'relais indisponible (' + r.status + ')');
        const j = await r.json();
        const servers = Array.isArray(j.iceServers) ? j.iceServers : (j.iceServers ? [j.iceServers] : []);
        turnCache = { servers, exp: Date.now() + 6 * 3600 * 1000 };
        return json({ iceServers: servers });
      } else if (body.action === 'ai_template') {
        // Mise en page de devis / factures proposée par l'IA (Workers AI, gratuit).
        // Ne reçoit qu'une description : jamais de prix, montants ni clients.
        if (!isSuper && !(staffActive && staff.role === 'manager')) throw httpErr(403, 'interdit');
        if (!env.AI) throw httpErr(501, 'IA non configurée');
        const sys =
          'Tu es un assistant de mise en page de factures. Réponds UNIQUEMENT par un objet JSON ' +
          'avec ces clés : style (classique|moderne|professionnel|minimaliste|personnalise), ' +
          'color (couleur #RRGGBB), logoPos (gauche|droite|centre|aucun), ' +
          'tableStyle (grille|lignes|zebre), header (phrase courte, 80 caractères max), ' +
          'footer (phrase courte, 120 caractères max), showSignature (true ou false). ' +
          "N'invente aucun prix, montant, numéro, taxe ni nom de client.";
        const out = await env.AI.run('@cf/meta/llama-3.1-8b-instruct', {
          messages: [
            { role: 'system', content: sys },
            { role: 'user', content: cut(body.prompt, 600) },
          ],
          max_tokens: 300,
        });
        const text = String((out && (out.response || out.result)) || '');
        const m = text.match(/\{[\s\S]*\}/);
        if (!m) throw httpErr(502, 'réponse IA illisible');
        let j;
        try { j = JSON.parse(m[0]); } catch (_) { throw httpErr(502, 'réponse IA illisible'); }
        const pick = (v, list, d) => (list.includes(v) ? v : d);
        return json({
          ok: true,
          template: {
            style: pick(j.style, ['classique', 'moderne', 'professionnel', 'minimaliste', 'personnalise'], 'personnalise'),
            color: /^#[0-9a-fA-F]{6}$/.test(String(j.color || '')) ? j.color : '#1E8B09',
            logoPos: pick(j.logoPos, ['gauche', 'droite', 'centre', 'aucun'], 'gauche'),
            tableStyle: pick(j.tableStyle, ['grille', 'lignes', 'zebre'], 'grille'),
            header: cut(j.header, 80),
            footer: cut(j.footer, 120),
            showSignature: j.showSignature !== false,
          },
        });
      } else if (body.action === 'ai_reviews') {
        // Analyse des avis clients (Workers AI, gratuit). Reçoit des moyennes
        // et des commentaires sans nom ni téléphone de client.
        if (!isSuper && !(staffActive && staff.role === 'manager')) throw httpErr(403, 'interdit');
        if (!env.AI) throw httpErr(501, 'IA non configurée');
        const comments = (Array.isArray(body.comments) ? body.comments : [])
          .slice(0, 60).map((c) => '- ' + cut(c, 200)).join('\n');
        const sys =
          "Tu es un conseiller qualité pour une boutique d'impression, personnalisation et " +
          'formation au Mali. On te donne les notes moyennes des clients (sur 5) pour : ' +
          'prise en charge par les agents, qualité du service, délai de livraison, ' +
          'puis des commentaires. Réponds en français simple, sans jargon, avec : ' +
          '1) 3 points forts, 2) 3 problèmes principaux, 3) 5 actions concrètes et faciles ' +
          'à appliquer, de la plus urgente à la moins urgente. Phrases courtes. ' +
          "N'invente aucun chiffre qui n'est pas dans les données.";
        const out = await env.AI.run('@cf/meta/llama-3.1-8b-instruct', {
          messages: [
            { role: 'system', content: sys },
            { role: 'user', content: cut(body.summary, 1500) + '\nCommentaires :\n' + comments },
          ],
          max_tokens: 700,
        });
        const text = String((out && (out.response || out.result)) || '').trim();
        if (!text) throw httpErr(502, 'réponse IA vide');
        return json({ ok: true, text: cut(text, 4000) });
      } else if (body.action === 'test_call') {
        // Appel test vers les téléphones de l'utilisateur lui-même.
        if (body.check) return json({ ok: true });
        // Envoi 8 s plus tard (le temps de verrouiller l'écran), même si
        // l'application est déjà passée en arrière-plan.
        const later = (async () => {
          await new Promise((r) => setTimeout(r, 8000));
          const u = await getDoc(access, projectId, `users/${uid}`);
          const tokens = u && Array.isArray(fields(u).fcmTokens) ? fields(u).fcmTokens.slice(-10) : [];
          const data = {
            type: 'incoming_call',
            callId: 'test-' + Date.now(),
            callerName: 'Test Aïcha Services',
            timestamp: String(Date.now()),
          };
          for (const token of tokens) {
            await send(access, projectId, { data, android: { priority: 'high', ttl: '45s' }, token });
          }
        })();
        if (ctx && ctx.waitUntil) ctx.waitUntil(later);
        return json({ ok: true, scheduled: true });
      } else {
        throw httpErr(400, 'action inconnue');
      }
      return json({ ok: true, sent });
    } catch (e) {
      return json({ error: String((e && e.message) || e) }, (e && e.status) || 500);
    }
  },
};

// ---------- utilitaires ----------
function json(obj, status = 200) {
  return new Response(JSON.stringify(obj), {
    status,
    headers: { ...CORS, 'Content-Type': 'application/json' },
  });
}
function httpErr(status, message) {
  const e = new Error(message);
  e.status = status;
  return e;
}
function cut(s, n) {
  return String(s || '').slice(0, n);
}
function topicSafe(s) {
  return String(s).replace(/[^a-zA-Z0-9\-_.~%]/g, '_');
}
function cleanData(d) {
  const out = {};
  if (d && typeof d === 'object') {
    for (const [k, v] of Object.entries(d)) out[String(k)] = cut(v, 500);
  }
  return out;
}

// Base64 URL
function b64url(bytes) {
  let bin = '';
  for (const b of bytes) bin += String.fromCharCode(b);
  return btoa(bin).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}
function b64urlStr(str) {
  return b64url(new TextEncoder().encode(str));
}
function b64urlDecode(s) {
  s = s.replace(/-/g, '+').replace(/_/g, '/');
  while (s.length % 4) s += '=';
  return Uint8Array.from(atob(s), (c) => c.charCodeAt(0));
}

// ---------- vérification du jeton Firebase de l'utilisateur ----------
let jwks = null;
let jwksAt = 0;
async function verifyIdToken(token, projectId) {
  if (!token || token.split('.').length !== 3) throw httpErr(401, 'jeton manquant');
  const [h, p, s] = token.split('.');
  let header, payload;
  try {
    header = JSON.parse(new TextDecoder().decode(b64urlDecode(h)));
    payload = JSON.parse(new TextDecoder().decode(b64urlDecode(p)));
  } catch (_) {
    throw httpErr(401, 'jeton illisible');
  }
  const now = Math.floor(Date.now() / 1000);
  if (
    payload.aud !== projectId ||
    payload.iss !== `https://securetoken.google.com/${projectId}` ||
    !payload.sub ||
    payload.exp < now
  ) {
    throw httpErr(401, 'jeton invalide');
  }
  if (!jwks || Date.now() - jwksAt > 3600 * 1000) {
    const r = await fetch(
      'https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com'
    );
    jwks = (await r.json()).keys || [];
    jwksAt = Date.now();
  }
  const jwk = jwks.find((k) => k.kid === header.kid);
  if (!jwk) throw httpErr(401, 'clé inconnue');
  const key = await crypto.subtle.importKey(
    'jwk',
    jwk,
    { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' },
    false,
    ['verify']
  );
  const ok = await crypto.subtle.verify(
    'RSASSA-PKCS1-v1_5',
    key,
    b64urlDecode(s),
    new TextEncoder().encode(`${h}.${p}`)
  );
  if (!ok) throw httpErr(401, 'signature invalide');
  return payload.sub;
}

// ---------- jeton d'accès Google (compte de service) ----------
let cachedToken = null;
let turnCache = null;
async function getAccessToken(sa) {
  if (cachedToken && cachedToken.exp > Date.now() + 60000) return cachedToken.token;
  const now = Math.floor(Date.now() / 1000);
  const header = b64urlStr(JSON.stringify({ alg: 'RS256', typ: 'JWT' }));
  const claim = b64urlStr(
    JSON.stringify({
      iss: sa.client_email,
      scope:
        'https://www.googleapis.com/auth/firebase.messaging https://www.googleapis.com/auth/datastore https://www.googleapis.com/auth/identitytoolkit',
      aud: 'https://oauth2.googleapis.com/token',
      iat: now,
      exp: now + 3600,
    })
  );
  const pem = sa.private_key.replace(/-----[^-]+-----/g, '').replace(/\s+/g, '');
  const der = Uint8Array.from(atob(pem), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey(
    'pkcs8',
    der,
    { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' },
    false,
    ['sign']
  );
  const sig = await crypto.subtle.sign(
    'RSASSA-PKCS1-v1_5',
    key,
    new TextEncoder().encode(`${header}.${claim}`)
  );
  const jwt = `${header}.${claim}.${b64url(new Uint8Array(sig))}`;
  const r = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: `grant_type=urn%3Aietf%3Aparams%3Aoauth%3Agrant-type%3Ajwt-bearer&assertion=${jwt}`,
  });
  const j = await r.json();
  if (!j.access_token) throw httpErr(500, 'connexion Google impossible : ' + JSON.stringify(j));
  cachedToken = { token: j.access_token, exp: Date.now() + (j.expires_in || 3600) * 1000 };
  return j.access_token;
}

// ---------- Firestore (lecture) ----------
async function getDoc(access, projectId, path) {
  const r = await fetch(
    `https://firestore.googleapis.com/v1/projects/${projectId}/databases/(default)/documents/${path}`,
    { headers: { Authorization: `Bearer ${access}` } }
  );
  if (r.status === 404) return null;
  if (!r.ok) throw httpErr(500, 'lecture Firestore impossible (' + r.status + ')');
  return r.json();
}
function value(v) {
  if (!v || typeof v !== 'object') return undefined;
  if ('stringValue' in v) return v.stringValue;
  if ('booleanValue' in v) return v.booleanValue;
  if ('integerValue' in v) return Number(v.integerValue);
  if ('doubleValue' in v) return v.doubleValue;
  if ('nullValue' in v) return null;
  if ('timestampValue' in v) return v.timestampValue;
  if ('arrayValue' in v) return (v.arrayValue.values || []).map(value);
  if ('mapValue' in v) {
    const o = {};
    for (const [k, x] of Object.entries(v.mapValue.fields || {})) o[k] = value(x);
    return o;
  }
  return undefined;
}
// Un client ne peut prévenir l'équipe que pour sa propre commande
// (data.orderId) ou sa propre discussion (data.conversationId).
// shopId = null : n'importe quelle boutique (prévenir le Super Admin).
async function checkClientLink(access, projectId, uid, shopId, data) {
  const orderId = typeof data.orderId === 'string' ? data.orderId : '';
  const convId = typeof data.conversationId === 'string' ? data.conversationId : '';
  const safe = (id) => /^[A-Za-z0-9_-]{1,128}$/.test(id);
  if (orderId && safe(orderId)) {
    const d = await getDoc(access, projectId, `orders/${orderId}`);
    const o = d ? fields(d) : null;
    if (o && o.buyerId === uid && (shopId === null || (o.shopId || 'main') === shopId)) return;
  }
  if (convId && safe(convId)) {
    const d = await getDoc(access, projectId, `conversations/${convId}`);
    const c = d ? fields(d) : null;
    if (c && c.clientId === uid && (shopId === null || (c.shopId || 'main') === shopId)) return;
  }
  throw httpErr(403, 'interdit');
}

function fields(doc) {
  return value({ mapValue: { fields: doc.fields || {} } });
}

// ---------- Firebase Cloud Messaging ----------
async function send(access, projectId, message) {
  const r = await fetch(`https://fcm.googleapis.com/v1/projects/${projectId}/messages:send`, {
    method: 'POST',
    headers: { Authorization: `Bearer ${access}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({ message }),
  });
  return r.ok ? 1 : 0;
}

// ---------- Rappels automatiques des rendez-vous (tâche planifiée) ----------
// Les rendez-vous de demain (heure du Mali = UTC) : notification au client qui a
// un compte (une seule fois, champ reminderSentAt), et un récapitulatif à l'équipe.
async function runReminders(env) {
  if (!env.SERVICE_ACCOUNT) return;
  const sa = JSON.parse(env.SERVICE_ACCOUNT);
  const projectId = sa.project_id;
  const access = await getAccessToken(sa);
  const now = new Date();
  const start = Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), now.getUTCDate() + 1);
  const end = start + 24 * 3600 * 1000;
  const r = await fetch(
    `https://firestore.googleapis.com/v1/projects/${projectId}/databases/(default)/documents:runQuery`,
    {
      method: 'POST',
      headers: { Authorization: `Bearer ${access}`, 'Content-Type': 'application/json' },
      body: JSON.stringify({
        structuredQuery: {
          from: [{ collectionId: 'orders' }],
          where: {
            compositeFilter: {
              op: 'AND',
              filters: [
                { fieldFilter: { field: { fieldPath: 'appointmentAt' }, op: 'GREATER_THAN_OR_EQUAL', value: { integerValue: String(start) } } },
                { fieldFilter: { field: { fieldPath: 'appointmentAt' }, op: 'LESS_THAN', value: { integerValue: String(end) } } },
              ],
            },
          },
          limit: 300,
        },
      }),
    }
  );
  if (!r.ok) throw new Error('lecture des rendez-vous impossible (' + r.status + ')');
  const rows = await r.json();
  const perShop = {};
  for (const row of rows) {
    if (!row.document) continue;
    const o = fields(row.document);
    if (o.status === 'livree' || o.status === 'annulee') continue;
    const shop = o.shopId || 'main';
    perShop[shop] = (perShop[shop] || 0) + 1;
    if (o.reminderSentAt || !o.buyerId) continue;
    const at = new Date(Number(o.appointmentAt));
    const hm = String(at.getUTCHours()).padStart(2, '0') + ':' + String(at.getUTCMinutes()).padStart(2, '0');
    const userDoc = await getDoc(access, projectId, `users/${o.buyerId}`);
    if (userDoc) {
      const user = fields(userDoc);
      const prefs = user.notif || {};
      if (prefs.orders !== false) {
        const tokens = Array.isArray(user.fcmTokens) ? user.fcmTokens.slice(-10) : [];
        const orderId = row.document.name.split('/').pop();
        for (const token of tokens) {
          await send(access, projectId, {
            token,
            notification: {
              title: 'Rappel : rendez-vous demain',
              body: cut(`Demain à ${hm} chez AÏCHA SERVICES${o.description ? ' — ' + o.description : ''}.`, 300),
            },
            data: { type: 'order', orderId },
            android: { priority: 'high', notification: { sound: 'default' } },
          });
        }
      }
    }
    // Marquer le rappel comme envoyé (le compte de service passe outre les règles).
    await fetch(
      `https://firestore.googleapis.com/v1/${row.document.name}?updateMask.fieldPaths=reminderSentAt`,
      {
        method: 'PATCH',
        headers: { Authorization: `Bearer ${access}`, 'Content-Type': 'application/json' },
        body: JSON.stringify({ fields: { reminderSentAt: { integerValue: String(Date.now()) } } }),
      }
    );
  }
  for (const [shop, n] of Object.entries(perShop)) {
    await send(access, projectId, {
      notification: { title: 'Rendez-vous de demain', body: `${n} rendez-vous prévu(s) demain. Ouvrez le Tableau du jour.` },
      data: { type: 'calendar' },
      android: { priority: 'high', notification: { sound: 'default' } },
      condition: `'staff_${topicSafe(shop)}' in topics`,
    });
  }
}
