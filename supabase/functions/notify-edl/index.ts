import { createClient } from 'npm:@supabase/supabase-js@2.118.0';
import nodemailer from 'npm:nodemailer@10.2.1';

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

/// Échappe le HTML pour empêcher l'injection de balises/scripts dans le corps
/// des e-mails (les champs `locataireNom`, `comodo`, `texte`, noms d'immeuble…
/// proviennent d'entrées utilisateur).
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

/// Prénom = premier mot du nom complet (vide si inconnu).
function firstName(full: unknown): string {
  return String(full ?? '').trim().split(/\s+/)[0] ?? '';
}

/// 'YYYY-MM-DD' (colonne `date`) → 'JJ/MM/AAAA' sans passer par `Date`
/// (évite tout décalage de fuseau). Autre format → chaîne vide.
function frDate(value: unknown): string {
  const m = /^(\d{4})-(\d{2})-(\d{2})/.exec(String(value ?? ''));
  return m ? `${m[3]}/${m[2]}/${m[1]}` : '';
}

/// Objet d'e-mail : construit avec des noms saisis par des utilisateurs → on
/// retire tout saut de ligne (injection d'en-têtes) et on borne la longueur.
function cleanSubject(value: string): string {
  return value.replace(/[\r\n\u2028\u2029]+/g, ' ').trim().slice(0, 200);
}

/// Base de l'application pour les liens (secret `APP_URL`, comme
/// `invite-locataire` / `notify-activation`). Absent ou non http(s) → pas de lien.
function appBaseUrl(): string {
  const raw = (Deno.env.get('APP_URL') ?? '').trim().replace(/\/+$/, '');
  return /^https?:\/\//i.test(raw) ? raw : '';
}

/// Texte ajouté aux e-mails « à signer » quand le compte du locataire n'est pas
/// encore activé (déjà échappé : constante).
function pendingAccountHtml(bailleur: string): string {
  const who = bailleur.trim() ? esc(bailleur.trim()) : 'votre bailleur';
  return `<br><br><strong>Vous avez reçu un e-mail d'invitation pour activer votre compte ` +
    `HabitaFrance : activez-le d'abord, puis connectez-vous pour signer.</strong>` +
    `<br>Si le lien de cette invitation a expiré, demandez à ${who} de vous la renvoyer.`;
}

/// Gabarit commun des e-mails destinés à un locataire / au bailleur.
/// Tous les champs dynamiques (prénom, noms, bien, date) sont échappés ici ;
/// `introHtml` doit déjà être échappé par l'appelant (il contient des balises).
function renderMail(opts: {
  heading: string;
  firstName: string;
  introHtml: string;
  rows: Array<[string, string]>;
  outroHtml?: string;
  ctaLabel?: string;
  /// Pas de bouton / lien vers l'app (compte non activé : voir l'appelant).
  noCta?: boolean;
}): string {
  const base = opts.noCta ? '' : appBaseUrl();
  const rows = opts.rows
    .filter(([, v]) => v && v.trim() !== '')
    .map(([k, v]) =>
      `<tr><td style="padding:4px 12px 4px 0;color:#666;vertical-align:top">${esc(k)}</td>` +
      `<td style="padding:4px 0"><strong>${esc(v)}</strong></td></tr>`)
    .join('');
  const cta = base
    ? `<p style="margin:28px 0 8px">
         <a href="${esc(base + '/')}"
            style="background:#006685;color:#ffffff;text-decoration:none;padding:12px 22px;border-radius:6px;display:inline-block;font-weight:bold">
           ${esc(opts.ctaLabel ?? 'Ouvrir HabitaFrance')}
         </a>
       </p>
       <p style="color:#666;font-size:12px;margin:0">
         Ou copiez ce lien dans votre navigateur : ${esc(base + '/')}
       </p>`
    : '';
  const name = opts.firstName.trim();
  return `
    <div style="font-family: sans-serif; max-width: 600px; margin: 0 auto; color: #1a1a2e;">
      <h2 style="color: #006685;">${esc(opts.heading)}</h2>
      <p>${name ? `Bonjour ${esc(name)},` : 'Bonjour,'}</p>
      <p>${opts.introHtml}</p>
      ${rows ? `<table style="border-collapse:collapse;margin:12px 0">${rows}</table>` : ''}
      ${opts.outroHtml ? `<p>${opts.outroHtml}</p>` : ''}
      ${cta}
      <p style="color: #666; font-size: 13px; margin-top: 32px;">
        Notification automatique — HabitaFrance.
      </p>
    </div>
  `;
}

/// Notifie par e-mail un événement EDL.
/// Body : { edlId, event: 'accepte' | 'addition' | 'a_signer' | 'bail_a_signer'
///          | 'bail_signe', locataireNom?, mailTo?, comodo?, texte? }
/// - 'accepte' / 'addition' → e-mail au **propriétaire** (résolu depuis l'EDL).
/// - 'a_signer' → e-mail au(x) **locataire(s)** (privatif → locataire_id ;
///   commune → preneurs), après finalisation par le propriétaire (refusé 403 à
///   un locataire).
/// - 'bail_a_signer' → e-mail à **l'autre partie** du bail (le locataire si
///   l'appelant est côté bailleur, sinon le propriétaire), SEULEMENT si
///   l'appelant a signé et que l'autre non.
/// - 'bail_signe' → e-mail à l'autre partie quand les **deux** ont signé.
/// Les destinataires sont résolus côté serveur (service role) → non falsifiable.
Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: corsHeaders });
  }
  try {
    const { edlId, event, locataireNom, mailTo, comodo, texte } =
      await req.json();
    if (!edlId) return json({ error: 'edlId requis.' }, 400);

    // ── Authentification obligatoire ───────────────────────────────────────
    // Sans ce contrôle, n'importe qui pouvait déclencher des e-mails (avec un
    // contenu arbitraire) vers les utilisateurs en énumérant les `edlId`.
    const authHeader = req.headers.get('Authorization') ?? '';
    const token = authHeader.replace(/^Bearer\s+/i, '').trim();
    if (!token) return json({ error: 'Authentification requise.' }, 401);

    const supabase = createClient(
      Deno.env.get('SUPABASE_URL') ?? '',
      Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '',
    );

    // Client scellé au JWT de l'appelant → les lectures respectent la RLS.
    const userClient = createClient(
      Deno.env.get('SUPABASE_URL') ?? '',
      Deno.env.get('SUPABASE_ANON_KEY') ?? '',
      { global: { headers: { Authorization: authHeader } } },
    );
    const { data: caller, error: authErr } = await userClient.auth.getUser();
    if (authErr || !caller?.user) {
      return json({ error: 'Jeton invalide ou expiré.' }, 401);
    }

    // Contrôle d'accès : on lit l'EDL avec le client de l'appelant (RLS). S'il
    // n'a pas le droit de voir cet EDL, la lecture renvoie null → 403. On ne
    // peut donc notifier que sur un EDL auquel on a réellement accès.
    const { data: edlAuth } = await userClient
      .from('etat_de_lieux')
      .select('id')
      .eq('id', edlId)
      .maybeSingle();
    if (!edlAuth) {
      return json({ error: 'Accès refusé à cet état des lieux.' }, 403);
    }

    // EDL + propriétaire + immeuble (lecture service role pour les e-mails).
    const { data: edl } = await supabase
      .from('etat_de_lieux')
      .select(
        'id, type_edl, proprietaire_id, immeuble_id, chambre_id, locataire_id, ' +
        'partie, date_etat_lieux, date_debut_bail, ' +
        'bail_proprietaire_signature_url, bail_locataire_signature_url, ' +
        'bail_proprietaire_signed_at, bail_locataire_signed_at',
      )
      .eq('id', edlId)
      .maybeSingle();
    if (!edl) return json({ error: 'EDL introuvable.' }, 404);

    const { data: owner } = await supabase
      .from('Users_Client')
      .select('email, full_name')
      .eq('id', edl.proprietaire_id)
      .maybeSingle();

    let immeubleName = '';
    if (edl.immeuble_id) {
      const { data: imm } = await supabase
        .from('Immeubles')
        .select('name')
        .eq('id', edl.immeuble_id)
        .maybeSingle();
      immeubleName = imm?.name ?? '';
    }
    let chambreName = '';
    if (edl.chambre_id) {
      const { data: ch } = await supabase
        .from('Chambres')
        .select('room_name')
        .eq('id', edl.chambre_id)
        .maybeSingle();
      chambreName = ch?.room_name ?? '';
    }
    // « Résidence Les Tilleuls · Chambre Rue » (parties communes : immeuble seul).
    const bienLabel = [immeubleName, chambreName].filter((x) => x).join(' · ');

    // Redirection mailTo (DEV) honorée uniquement si elle correspond EXACTEMENT
    // à l'adresse de test configurée côté serveur (secret DEV_TEST_EMAIL).
    const devTestEmail = (Deno.env.get('DEV_TEST_EMAIL') ?? '').trim().toLowerCase();
    const rawMailTo = (typeof mailTo === 'string' && mailTo) ? mailTo.trim() : '';
    const overrideOk = devTestEmail !== '' && rawMailTo.toLowerCase() === devTestEmail;

    // ── Événements destinés au(x) locataire(s) et/ou à l'autre partie du bail.
    // Destinataires TOUJOURS résolus côté serveur depuis l'EDL et le rôle de
    // l'appelant (non falsifiable) : le corps de la requête n'en fournit aucun.
    //   privatif → locataire_id ; commune → preneurs.
    if (event === 'a_signer' || event === 'bail_a_signer' || event === 'bail_signe') {
      let tenantIds: string[] = [];
      if (edl.partie === 'commune') {
        const { data: preneurs } = await supabase
          .from('etat_de_lieux_preneurs')
          .select('locataire_id')
          .eq('etat_de_lieux_id', edlId);
        tenantIds = (preneurs ?? [])
          .map((p: { locataire_id: string | null }) => p.locataire_id)
          .filter((x: string | null): x is string => !!x);
      } else if (edl.locataire_id) {
        tenantIds = [edl.locataire_id];
      }
      const callerIsTenant = tenantIds.includes(caller.user.id);

      // `a_signer` = demande du bailleur au locataire : un locataire n'a pas à
      // s'envoyer cet e-mail (ni à le faire envoyer à ses colocataires).
      if (event === 'a_signer' && callerIsTenant) {
        return json({ error: 'Action réservée au bailleur.' }, 403);
      }

      // Destinataire = l'AUTRE partie : locataire(s) si l'appelant est côté
      // bailleur, propriétaire si l'appelant est locataire.
      const toTenants = !callerIsTenant;
      const sigP = !!edl.bail_proprietaire_signature_url;
      const sigL = !!edl.bail_locataire_signature_url;
      if (event === 'bail_a_signer') {
        const callerSigned = toTenants ? sigP : sigL;
        const recipientSigned = toTenants ? sigL : sigP;
        if (!callerSigned) return json({ sent: false, skipped: 'appelant non signataire' });
        if (recipientSigned) return json({ sent: false, skipped: 'déjà signé' });
      } else if (event === 'bail_signe') {
        if (!sigP || !sigL) return json({ sent: false, skipped: 'bail non signé des deux parties' });
        // Pas de règle « dernier signataire » : `*_signed_at` est posé par
        // l'horloge du client (décalage possible) et, si les deux signent quasi
        // en même temps, chacun doit recevoir l'e-mail de l'autre.
      }

      let recipients: Array<{
        id?: string;
        email: string;
        full_name: string | null;
        pending?: boolean;
      }> = [];
      if (toTenants) {
        if (tenantIds.length) {
          const { data: us } = await supabase
            .from('Users_Client')
            .select('id, email, full_name')
            .in('id', tenantIds);
          recipients = (us ?? []).filter((u: { email: string | null }) => !!u.email);
          // Compte pas encore activé (invitation jamais ouverte) ? Lu côté
          // serveur dans auth.users (service role), jamais depuis le client.
          for (const r of recipients) {
            const { data: au } = await supabase.auth.admin.getUserById(r.id as string);
            r.pending = au?.user?.user_metadata?.needs_completion === true;
          }
        }
      } else if (owner?.email) {
        recipients = [{ email: owner.email, full_name: owner.full_name ?? null }];
      }
      if (!recipients.length) {
        return json({ sent: false, smtpError: 'aucun destinataire à notifier.' });
      }
      // DEV : une seule livraison, dans la boîte de test (prénom du 1er
      // destinataire ; son état d'activation suit, pour tester les deux textes).
      if (overrideOk) {
        recipients = [{
          email: rawMailTo,
          full_name: recipients[0].full_name,
          pending: recipients[0].pending,
        }];
      }

      // Nom de l'appelant (l'autre partie, du point de vue du destinataire).
      const { data: me } = await supabase
        .from('Users_Client')
        .select('full_name')
        .eq('id', caller.user.id)
        .maybeSingle();
      const callerName = me?.full_name ?? '';
      const bailleurName = owner?.full_name ?? '';

      const isSortie = edl.type_edl === 'sortie';
      const tLabel = isSortie ? 'de sortie' : "d'entrée";
      const dateRaw = isSortie ? edl.date_etat_lieux : (edl.date_debut_bail ?? edl.date_etat_lieux);
      const dateLabel = isSortie ? 'Date de sortie' : "Date d'entrée";
      const bienHtml = bienLabel ? `<strong>${esc(bienLabel)}</strong>` : 'votre logement';
      const otherParty = toTenants ? bailleurName : callerName;

      let subject: string;
      let heading: string;
      let introHtml: string;
      let outroHtml: string | undefined;
      let ctaLabel: string;
      if (event === 'a_signer') {
        heading = 'État des lieux à signer';
        subject = `État des lieux à signer${bienLabel ? ` — ${bienLabel}` : ''}`;
        introHtml =
          `${bailleurName ? `Votre bailleur <strong>${esc(bailleurName)}</strong>` : 'Votre bailleur'} ` +
          `attend votre signature sur l'état des lieux ${tLabel} de ${bienHtml}. ` +
          `Il ne reste plus qu'à le <strong>relire et le signer</strong>.`;
        outroHtml = `Connectez-vous à HabitaFrance, rubrique <strong>« État des lieux »</strong>, ` +
          `pour consulter le document et l'accepter.`;
        ctaLabel = 'Consulter et signer';
      } else if (event === 'bail_a_signer') {
        heading = 'Bail à signer';
        subject = `Bail à signer${bienLabel ? ` — ${bienLabel}` : ''}`;
        introHtml =
          `${otherParty ? `<strong>${esc(otherParty)}</strong>` : 'L\'autre partie'} ` +
          `a signé le bail de ${bienHtml}. Il ne manque plus que <strong>votre signature</strong>.`;
        outroHtml = `Ouvrez l'état des lieux concerné pour relire le bail et y apposer votre signature.`;
        ctaLabel = 'Signer le bail';
      } else {
        heading = 'Bail signé par les deux parties';
        subject = `Bail signé${bienLabel ? ` — ${bienLabel}` : ''}`;
        introHtml =
          `Le bail de ${bienHtml} est désormais <strong>signé par les deux parties</strong>` +
          `${otherParty ? ` (dernière signature : <strong>${esc(otherParty)}</strong>)` : ''}.`;
        // On n'annonce pas des échéances qui n'existent pas (génération
        // impossible : date de début, loyer ou durée manquants).
        const { count: nbEcheances } = await supabase
          .from('Recettes')
          .select('id', { count: 'exact', head: true })
          .eq('etat_de_lieux_id', edlId);
        outroHtml = (nbEcheances ?? 0) > 0
          ? `Les échéances (dépôt de garantie et loyers) sont disponibles dans la rubrique ` +
            `<strong>« Finances »</strong>.`
          : `Les échéances seront créées dès que la fiche du bail sera complète ` +
            `(date de début, loyer et durée).`;
        ctaLabel = (nbEcheances ?? 0) > 0 ? 'Voir mes échéances' : 'Ouvrir HabitaFrance';
      }

      const rows: Array<[string, string]> = [
        [toTenants ? 'Bailleur' : 'Locataire', otherParty],
        ['Bien', bienLabel],
        [dateLabel, frDate(dateRaw)],
      ];

      // 🔒 Un envoi PAR destinataire (prénom personnalisé) : un seul `To:` avec
      // toutes les adresses exposait les e-mails des colocataires entre eux.
      const seen = new Set<string>();
      let sentAny = false;
      let lastErr: string | undefined;
      for (const rcpt of recipients) {
        const key = rcpt.email.toLowerCase();
        if (seen.has(key)) continue;
        seen.add(key);
        // 🔒 Destinataire au compte NON ACTIVÉ (needs_completion) : se connecter
        // est impossible tant qu'il n'a pas choisi son mot de passe. On renvoie
        // donc vers l'e-mail d'invitation qu'il a déjà reçu — SANS générer ici
        // de lien d'activation : `generateLink({type:'recovery'})` n'autorise
        // qu'un jeton actif par compte, il INVALIDERAIT le lien de l'invitation
        // (ou du dernier « Renvoyer ») encore en possession de la personne, et
        // un second lien « à usage unique » dans une notification est aussi une
        // surface d'attaque en plus. Pas de bouton non plus (il pointerait vers
        // une page de connexion inutilisable). Pour un nouveau lien : « Renvoyer »
        // dans Locataires invités côté bailleur.
        // `bail_signe` exclu : le document est signé des deux côtés, « pour
        // signer » serait faux (et un colocataire non activé peut recevoir cet
        // e-mail quand un autre colocataire a signé la colonne unique du bail).
        const pendingAccount = rcpt.pending === true && event !== 'bail_signe';
        const html = renderMail({
          heading,
          firstName: firstName(rcpt.full_name),
          introHtml: pendingAccount
            ? introHtml + pendingAccountHtml(bailleurName)
            : introHtml,
          rows,
          outroHtml: pendingAccount ? undefined : outroHtml,
          ctaLabel,
          noCta: pendingAccount,
        });
        const r = await sendEmail(rcpt.email, cleanSubject(subject), html);
        sentAny = sentAny || r.sent;
        if (r.smtpError) lastErr = r.smtpError;
      }
      return json({ sent: sentAny, ...(lastErr ? { smtpError: lastErr } : {}) });
    }

    // En dev (mailTo == adresse de test configurée), redirige vers la boîte de test.
    const recipient = overrideOk ? rawMailTo : owner?.email;
    if (!recipient) return json({ error: 'e-mail propriétaire introuvable.' }, 404);

    const typeLabel = edl.type_edl === 'sortie' ? 'de sortie' : "d'entrée";
    const who = locataireNom ? `<strong>${esc(locataireNom)}</strong>` : 'Le locataire';
    const ownerName = esc(owner?.full_name ?? '');
    const immeubleSafe = esc(immeubleName);

    let subject: string;
    let html: string;

    if (event === 'addition') {
      // Avenant fait par le locataire après finalisation.
      subject = `Nouvel avenant à un état des lieux${immeubleName ? ` — ${immeubleName}` : ''}`;
      html = `
        <div style="font-family: sans-serif; max-width: 600px; margin: 0 auto; color: #1a1a2e;">
          <h2 style="color: #006685;">Nouvel avenant</h2>
          <p>Bonjour ${ownerName},</p>
          <p>
            ${who} a ajouté un élément à l'état des lieux ${typeLabel}
            ${immeubleName ? `de <strong>${immeubleSafe}</strong>` : ''}.
          </p>
          ${comodo ? `<p><strong>Comodo :</strong> ${esc(comodo)}</p>` : ''}
          ${texte ? `<p><strong>Observation :</strong> ${esc(texte)}</p>` : ''}
          <p>Connectez-vous à HabitaFrance et ouvrez l'état des lieux concerné,
             onglet <strong>« Avenants »</strong>, pour consulter l'ajout
             (photo éventuelle incluse).</p>
          <p style="color: #666; font-size: 13px; margin-top: 32px;">
            Notification automatique — HabitaFrance.
          </p>
        </div>
      `;
    } else {
      subject = `État des lieux accepté${immeubleName ? ` — ${immeubleName}` : ''}`;
      html = `
        <div style="font-family: sans-serif; max-width: 600px; margin: 0 auto; color: #1a1a2e;">
          <h2 style="color: #006685;">État des lieux accepté</h2>
          <p>Bonjour ${ownerName},</p>
          <p>
            ${who} a <strong>accepté et signé</strong> l'état des lieux ${typeLabel}
            ${immeubleName ? `de <strong>${immeubleSafe}</strong>` : ''}.
          </p>
          <p>Connectez-vous à HabitaFrance pour consulter le document signé.</p>
          <p style="color: #666; font-size: 13px; margin-top: 32px;">
            Notification automatique — HabitaFrance.
          </p>
        </div>
      `;
    }

    const { sent, smtpError } = await sendEmail(recipient, cleanSubject(subject), html);
    return json({ sent, ...(smtpError ? { smtpError } : {}) });
  } catch (err) {
    console.error('notify-edl error:', err);
    return json({ error: 'Erreur interne.' }, 500);
  }
});
