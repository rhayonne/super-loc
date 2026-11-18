import { createClient } from 'npm:@supabase/supabase-js@2.118.0';
import nodemailer from 'npm:nodemailer@10.2.1';

// ─────────────────────────────────────────────────────────────────────────────
// send-quittance — e-mail « Votre quittance / reçu est disponible » (W4-3).
//
// Body : { recetteId: number, mailTo?: string }
//
// Sécurité (même patron que `notify-edl`) :
//  • `verify_jwt = false` au gateway (config.toml) MAIS le JWT est validé ici,
//    à la main (`userClient.auth.getUser()`) → 401 sinon.
//  • Seul le PROPRIÉTAIRE de la ligne (ou un super admin) peut déclencher.
//  • La ligne est lue avec le client de l'appelant (RLS) → 403 si illisible.
//  • Le DESTINATAIRE est dérivé côté serveur (locataire_id de la ligne, sinon
//    les preneurs de l'EDL) — le corps de la requête n'en fournit jamais.
//  • `mailTo` (dev) n'est honoré que s'il égale EXACTEMENT le secret
//    `DEV_TEST_EMAIL`.
//  • Un envoi PAR destinataire (jamais d'adresses des colocataires exposées).
//  • Anti-spam : 1 envoi par ligne et par type de document / 24 h
//    (`claim_quittance_email`, atomique ; libéré si le SMTP échoue).
//  • Tout champ dynamique passe par `esc()`. L'e-mail ne contient NI montant
//    NI coordonnée bancaire : il renvoie vers l'espace Finances.
// ─────────────────────────────────────────────────────────────────────────────

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers':
    'authorization, x-client-info, apikey, content-type',
};

function json(data: unknown, status = 200) {
  return new Response(JSON.stringify(data), {
    status,
    headers: { ...corsHeaders, 'Content-Type': 'application/json' },
  });
}

/// Échappe le HTML (noms d'immeuble/chambre/locataire = entrées utilisateur).
function esc(value: unknown): string {
  return String(value ?? '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

async function sendEmail(
  to: string,
  subject: string,
  html: string,
): Promise<{ sent: boolean; smtpError?: string }> {
  const host = Deno.env.get('SMTP_HOST') ?? '';
  const port = parseInt(Deno.env.get('SMTP_PORT') ?? '587', 10);
  const user = Deno.env.get('SMTP_USER') ?? '';
  const pass = Deno.env.get('SMTP_PASS') ?? '';
  const from = Deno.env.get('SMTP_FROM') ?? `HabitaFrance <${user}>`;
  const secure = port === 465;
  if (!host || !user || !pass) {
    return { sent: false, smtpError: 'SMTP non configuré.' };
  }
  try {
    const transporter = nodemailer.createTransport({
      host, port, secure, auth: { user, pass },
    });
    await transporter.sendMail({ from, to, subject, html });
    return { sent: true };
  } catch (err) {
    return { sent: false, smtpError: err instanceof Error ? err.message : String(err) };
  }
}

function firstName(full: unknown): string {
  return String(full ?? '').trim().split(/\s+/)[0] ?? '';
}

/// Objet : sans saut de ligne (injection d'en-têtes), longueur bornée.
function cleanSubject(value: string): string {
  return value.replace(/[\r\n\u2028\u2029]+/g, ' ').trim().slice(0, 200);
}

/// Base de l'application (secret `APP_URL`) ; absent / non http(s) → pas de lien.
function appBaseUrl(): string {
  const raw = (Deno.env.get('APP_URL') ?? '').trim().replace(/\/+$/, '');
  return /^https?:\/\//i.test(raw) ? raw : '';
}

const MOIS_FR = [
  'janvier', 'février', 'mars', 'avril', 'mai', 'juin', 'juillet', 'août',
  'septembre', 'octobre', 'novembre', 'décembre',
];

/// 'YYYY-MM-DD' → « décembre 2026 » (sans `Date` : aucun décalage de fuseau).
function moisFr(value: unknown): string {
  const m = /^(\d{4})-(\d{2})-/.exec(String(value ?? ''));
  if (!m) return '';
  const idx = parseInt(m[2], 10) - 1;
  return idx >= 0 && idx < 12 ? `${MOIS_FR[idx]} ${m[1]}` : '';
}

type DocType = 'quittance' | 'recu' | 'depot';

/// Miroir de la RPC `notify_quittance_disponible` : quelle pièce la ligne
/// ouvre-t-elle ? `null` = aucune (remboursement, décompte, rien d'encaissé).
function docTypeOf(r: {
  sens: string | null;
  notes: string | null;
  statut: string | null;
  montant: number | string | null;
  montant_recu: number | string | null;
}): DocType | null {
  if (r.sens !== 'recevoir') return null;
  const notes = (r.notes ?? '').trim();
  let nature: 'loyer' | 'depot';
  if (/^d[ée]p[ôo]t de garantie/i.test(notes)) nature = 'depot';
  else if (notes === '') nature = 'loyer';
  else return null;
  const recu = r.montant_recu == null ? null : Number(r.montant_recu);
  if (!(r.statut === 'recu' || (recu ?? 0) > 0)) return null;
  if (nature === 'depot') return 'depot';
  const montant = Number(r.montant ?? 0);
  return r.statut === 'recu' && (recu == null || recu >= montant - 0.004)
    ? 'quittance'
    : 'recu';
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: corsHeaders });
  }
  try {
    const { recetteId, mailTo } = await req.json();
    const rid = Number(recetteId);
    if (!Number.isInteger(rid) || rid <= 0) {
      return json({ error: 'recetteId requis.' }, 400);
    }

    // ── Authentification obligatoire ───────────────────────────────────────
    const authHeader = req.headers.get('Authorization') ?? '';
    const token = authHeader.replace(/^Bearer\s+/i, '').trim();
    if (!token) return json({ error: 'Authentification requise.' }, 401);

    const supabase = createClient(
      Deno.env.get('SUPABASE_URL') ?? '',
      Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '',
    );
    // Client scellé au JWT de l'appelant → lectures soumises à la RLS.
    const userClient = createClient(
      Deno.env.get('SUPABASE_URL') ?? '',
      Deno.env.get('SUPABASE_ANON_KEY') ?? '',
      { global: { headers: { Authorization: authHeader } } },
    );
    const { data: caller, error: authErr } = await userClient.auth.getUser();
    if (authErr || !caller?.user) {
      return json({ error: 'Jeton invalide ou expiré.' }, 401);
    }

    // ── Contrôle d'accès : la ligne doit être lisible par l'appelant (RLS). ─
    const { data: authRow } = await userClient
      .from('Recettes')
      .select('id')
      .eq('id', rid)
      .maybeSingle();
    if (!authRow) return json({ error: 'Accès refusé à cette ligne.' }, 403);

    // Lecture complète (service role) pour construire l'e-mail.
    const { data: r } = await supabase
      .from('Recettes')
      .select(
        'id, owner_id, locataire_id, etat_de_lieux_id, immeuble_id, chambre_id, ' +
        'montant, montant_recu, statut, sens, notes, date_echeance',
      )
      .eq('id', rid)
      .maybeSingle();
    if (!r) return json({ error: 'Ligne introuvable.' }, 404);

    // ── Rôle : propriétaire de la ligne OU super admin. ────────────────────
    let allowed = r.owner_id === caller.user.id;
    if (!allowed) {
      const { data: me } = await supabase
        .from('Users_Client')
        .select('active, User_Types_Reference!type_user_id(code)')
        .eq('id', caller.user.id)
        .maybeSingle();
      // deno-lint-ignore no-explicit-any
      const m = me as any;
      allowed = m?.active !== false &&
        m?.User_Types_Reference?.code === 'super_admin';
    }
    if (!allowed) return json({ error: 'Action réservée au bailleur.' }, 403);

    const docType = docTypeOf(r);
    if (!docType) {
      return json({ error: 'Cette ligne ne donne pas droit à un document.' }, 400);
    }

    // ── Destinataires : TOUJOURS dérivés de la ligne (jamais du client). ───
    let tenantIds: string[] = [];
    if (r.locataire_id) {
      tenantIds = [r.locataire_id];
    } else if (r.etat_de_lieux_id) {
      const { data: preneurs } = await supabase
        .from('etat_de_lieux_preneurs')
        .select('locataire_id')
        .eq('etat_de_lieux_id', r.etat_de_lieux_id);
      tenantIds = (preneurs ?? [])
        .map((p: { locataire_id: string | null }) => p.locataire_id)
        .filter((x: string | null): x is string => !!x);
    }
    let recipients: Array<{
      id: string;
      email: string;
      full_name: string | null;
      pending: boolean;
    }> = [];
    if (tenantIds.length) {
      const { data: us } = await supabase
        .from('Users_Client')
        .select('id, email, full_name')
        .in('id', tenantIds);
      recipients = (us ?? [])
        .filter((u: { email: string | null }) => !!u.email)
        .map((u: { id: string; email: string; full_name: string | null }) => ({
          ...u,
          pending: false,
        }));
      for (const rc of recipients) {
        const { data: au } = await supabase.auth.admin.getUserById(rc.id);
        rc.pending = au?.user?.user_metadata?.needs_completion === true;
      }
    }
    if (!recipients.length) {
      return json({ sent: false, smtpError: 'aucun destinataire à notifier.' });
    }

    // DEV : une seule livraison, dans la boîte de test (DEV_TEST_EMAIL).
    const devTestEmail = (Deno.env.get('DEV_TEST_EMAIL') ?? '').trim().toLowerCase();
    const rawMailTo = (typeof mailTo === 'string' && mailTo) ? mailTo.trim() : '';
    const overrideOk = devTestEmail !== '' && rawMailTo.toLowerCase() === devTestEmail;
    if (overrideOk) {
      recipients = [{ ...recipients[0], email: rawMailTo }];
    }

    // ── Anti-spam : 1 envoi / ligne / type de document / 24 h. ─────────────
    const { data: claimed, error: claimErr } = await supabase.rpc(
      'claim_quittance_email',
      { p_recette_id: rid, p_doc_type: docType },
    );
    if (claimErr) {
      console.error('send-quittance claim error:', claimErr);
      return json({ error: 'Erreur interne.' }, 500);
    }
    if (claimed !== true) {
      return json({ sent: false, skipped: 'déjà envoyé (24 h)' });
    }

    // ── Contenu (sans montant ni coordonnée bancaire). ─────────────────────
    const [{ data: ch }, { data: imm }, { data: owner }] = await Promise.all([
      r.chambre_id
        ? supabase.from('Chambres').select('room_name').eq('id', r.chambre_id).maybeSingle()
        : Promise.resolve({ data: null }),
      r.immeuble_id
        ? supabase.from('Immeubles').select('name').eq('id', r.immeuble_id).maybeSingle()
        : Promise.resolve({ data: null }),
      supabase.from('Users_Client').select('full_name').eq('id', r.owner_id).maybeSingle(),
    ]);
    // deno-lint-ignore no-explicit-any
    const bien = [(imm as any)?.name, (ch as any)?.room_name]
      .filter((x) => x).join(' · ');
    // deno-lint-ignore no-explicit-any
    const bailleur: string = (owner as any)?.full_name ?? '';
    const mois = moisFr(r.date_echeance);
    const doc = docType === 'depot'
      ? 'reçu de dépôt de garantie'
      : docType === 'quittance'
        ? `quittance${mois ? ` de ${mois}` : ''}`
        : `reçu de paiement${mois ? ` de ${mois}` : ''}`;
    const subject = cleanSubject(
      `Votre ${doc} est disponible${bien ? ` — ${bien}` : ''}`,
    );
    const base = appBaseUrl();

    const seen = new Set<string>();
    let sentAny = false;
    let lastErr: string | undefined;
    for (const rc of recipients) {
      const key = rc.email.toLowerCase();
      if (seen.has(key)) continue;
      seen.add(key);
      const name = firstName(rc.full_name);
      // Compte non activé : pas de lien (la connexion est impossible).
      const cta = base && !rc.pending
        ? `<p style="margin:28px 0 8px">
             <a href="${esc(base + '/')}"
                style="background:#006685;color:#ffffff;text-decoration:none;padding:12px 22px;border-radius:6px;display:inline-block;font-weight:bold">
               Ouvrir mon espace Finances
             </a>
           </p>
           <p style="color:#666;font-size:12px;margin:0">
             Ou copiez ce lien dans votre navigateur : ${esc(base + '/')}
           </p>`
        : '';
      const pendingNote = rc.pending
        ? `<p><strong>Activez d'abord votre compte HabitaFrance</strong> avec l'e-mail ` +
          `d'invitation que vous avez reçu${bailleur ? ` (sinon, demandez à ${esc(bailleur)} de vous le renvoyer)` : ''}.</p>`
        : '';
      const html = `
        <div style="font-family: sans-serif; max-width: 600px; margin: 0 auto; color: #1a1a2e;">
          <h2 style="color: #006685;">Document disponible</h2>
          <p>${name ? `Bonjour ${esc(name)},` : 'Bonjour,'}</p>
          <p>Votre <strong>${esc(doc)}</strong>${bien ? ` pour <strong>${esc(bien)}</strong>` : ''}
             est disponible dans votre espace <strong>Finances</strong>.</p>
          ${pendingNote}
          ${cta}
          <p style="color: #666; font-size: 13px; margin-top: 32px;">
            Notification automatique — HabitaFrance.
          </p>
        </div>
      `;
      const res = await sendEmail(rc.email, subject, html);
      sentAny = sentAny || res.sent;
      if (res.smtpError) lastErr = res.smtpError;
    }

    // Aucun e-mail parti : on libère la réservation (le bailleur peut réessayer).
    if (!sentAny) {
      await supabase.rpc('release_quittance_email', {
        p_recette_id: rid,
        p_doc_type: docType,
      });
    }
    return json({ sent: sentAny, ...(lastErr ? { smtpError: lastErr } : {}) });
  } catch (err) {
    console.error('send-quittance error:', err);
    return json({ error: 'Erreur interne.' }, 500);
  }
});
