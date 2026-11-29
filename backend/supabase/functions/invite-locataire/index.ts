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

/// Échappe le HTML (anti-injection dans le corps des e-mails : full_name,
/// email, phone proviennent d'entrées utilisateur).
function esc(value: unknown): string {
  return String(value ?? '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

/// Mot de passe aléatoire **jamais communiqué** (ni e-mail, ni URL, ni réponse
/// HTTP). Il n'existe que pour que le compte ait un mot de passe inconnu de
/// tous ; la personne en choisit un elle-même via le lien d'activation.
function genPassword(length = 24): string {
  const chars =
    'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnpqrstuvwxyz23456789';
  const bytes = new Uint8Array(length);
  crypto.getRandomValues(bytes);
  let out = '';
  for (let i = 0; i < length; i++) out += chars[bytes[i] % chars.length];
  return out;
}

/// Texte libre venu du client / d'un profil, réduit à une seule ligne et
/// tronqué (jamais d'injection d'en-tête dans l'objet, jamais de pavé dans le
/// corps). L'échappement HTML reste fait à part par `esc()`.
function clean(value: unknown, max: number): string {
  return String(value ?? '')
    .replace(/[\r\n\t]+/g, ' ')
    .replace(/[<>]/g, '')
    .trim()
    .slice(0, max);
}

const MOIS_FR = [
  'janvier', 'février', 'mars', 'avril', 'mai', 'juin', 'juillet', 'août',
  'septembre', 'octobre', 'novembre', 'décembre',
];

/// `2026-12-01` (ISO, date seule ou date-heure) → « 1er décembre 2026 ».
/// Valeur invalide → chaîne vide (la ligne « Date d'entrée » est alors omise).
function formatDateFr(value: unknown): string {
  const m = /^(\d{4})-(\d{2})-(\d{2})/.exec(String(value ?? '').trim());
  if (!m) return '';
  const [y, mo, d] = [Number(m[1]), Number(m[2]), Number(m[3])];
  if (mo < 1 || mo > 12 || d < 1 || d > 31) return '';
  return `${d === 1 ? '1er' : d} ${MOIS_FR[mo - 1]} ${y}`;
}

/// Durée de vie annoncée dans l'e-mail. ⚠️ Doit refléter la config GoTrue
/// (`otp_expiry` / `GOTRUE_MAILER_OTP_EXP`, 3600 s par défaut) : le secret
/// `ACTIVATION_LINK_TTL_SECONDS` sert à garder les deux alignés. Pour 24 h :
/// `otp_expiry = 86400` (config.toml local) / `GOTRUE_MAILER_OTP_EXP=86400`
/// (Coolify) / « Email OTP expiration » (Dashboard cloud) **et** ce secret à
/// `86400` — le défaut ci-dessous reste 3600 tant que GoTrue n'est pas changé.
function linkValidityLabel(): string {
  const raw = parseInt(Deno.env.get('ACTIVATION_LINK_TTL_SECONDS') ?? '3600', 10);
  const sec = Number.isFinite(raw) && raw > 0 ? raw : 3600;
  if (sec % 86400 === 0) {
    const d = sec / 86400;
    return d === 1 ? '24 heures' : `${d} jours`;
  }
  if (sec % 3600 === 0) {
    const h = sec / 3600;
    return h === 1 ? '1 heure' : `${h} heures`;
  }
  return `${Math.max(1, Math.round(sec / 60))} minutes`;
}

/// Origines autorisées pour la base du lien d'activation (`redirectTo`).
///
/// 🔒 Cette base devient le `redirect_to` du lien d'activation : GoTrue y
/// renvoie les **jetons de session** de l'invité. Si l'appelant pouvait choisir
/// librement la base, un gestionnaire malveillant ferait pointer le lien vers
/// son propre domaine et récupérerait les jetons au premier clic (prise de
/// contrôle du compte), le tout via notre SMTP légitime. (Défense en
/// profondeur : GoTrue applique en plus sa propre allowlist
/// `additional_redirect_urls`.) On n'accepte donc que :
///   • l'origine de `APP_URL` ;
///   • les origines listées dans le secret `ALLOWED_REDIRECT_ORIGINS`
///     (séparées par des virgules, ex. `https://rhayonne.github.io`) ;
///   • `localhost` / `127.0.0.1` (dev : `flutter run` sert la racine).
/// Sinon → repli silencieux sur `APP_URL` (le dev ne casse pas, l'attaque
/// échoue).
function resolveAppUrl(redirectTo: unknown): string {
  const fallback = Deno.env.get('APP_URL') || 'https://votre-app.com';
  if (typeof redirectTo !== 'string' || !redirectTo) return fallback;
  let candidate: URL;
  try {
    candidate = new URL(redirectTo);
  } catch {
    return fallback;
  }
  if (candidate.protocol !== 'https:' && candidate.protocol !== 'http:') {
    return fallback;
  }
  // On renvoie toujours l'URL NORMALISÉE (`href`) et jamais la chaîne brute :
  // `new URL` encode `"`, `<`, `>` — sinon une valeur comme
  // `https://origine-autorisée/"><a href="https://evil…` passait le contrôle
  // d'origine puis cassait l'attribut href du bouton dans l'e-mail.
  if (candidate.hostname === 'localhost' || candidate.hostname === '127.0.0.1') {
    return candidate.href;
  }
  const allowed = new Set<string>();
  for (const raw of [
    // Origine de production du front (GitHub Pages, cf. deploy.yml) — par
    // défaut pour ne pas casser les liens si les secrets ne sont pas posés.
    'https://rhayonne.github.io',
    Deno.env.get('APP_URL') ?? '',
    ...(Deno.env.get('ALLOWED_REDIRECT_ORIGINS') ?? '').split(','),
  ]) {
    try {
      if (raw.trim()) allowed.add(new URL(raw.trim()).origin);
    } catch { /* entrée invalide ignorée */ }
  }
  if (candidate.protocol === 'https:' && allowed.has(candidate.origin)) {
    return candidate.href;
  }
  console.warn('redirectTo refusé (origine non autorisée) :', candidate.origin);
  return fallback;
}

/// Génère le lien d'activation **à usage unique** (jeton GoTrue de type
/// `recovery`) pour un compte EXISTANT. Retourne `action_link`
/// (`<API>/auth/v1/verify?token=…&type=recovery&redirect_to=<app>`) ou `null`.
///
/// Pourquoi `recovery` : le compte est déjà créé et confirmé (`createUser` +
/// `email_confirm`), donc `invite`/`signup` échouent (« déjà enregistré ») ;
/// `magiclink` ouvrirait une session SANS demander de mot de passe (l'app ne
/// verrait pas `passwordRecovery`). `recovery` est à usage unique, expire
/// (`otp_expiry`) et chaque nouvelle génération écrase la précédente (le
/// « renvoi » invalide donc l'ancien lien). Il émet côté app l'évènement
/// `passwordRecovery`, qui — pour un compte `needs_completion` — mène à
/// `/completer-inscription`.
///
/// 🔒 Le lien ne doit JAMAIS apparaître dans une réponse HTTP ni un journal :
/// quiconque le détient active le compte. Il ne part que par e-mail.
async function generateActivationLink(
  // deno-lint-ignore no-explicit-any
  supabase: any,
  email: string,
  appUrl: string,
): Promise<string | null> {
  const { data, error } = await supabase.auth.admin.generateLink({
    type: 'recovery',
    email,
    options: { redirectTo: appUrl },
  });
  const link: unknown = data?.properties?.action_link;
  if (error || typeof link !== 'string' || !link) {
    console.error('generateLink:', error?.message ?? 'action_link manquant');
    return null;
  }
  return link;
}

type EmailKind = 'invite' | 'reminder' | 'reset';

type ActivationEmail = {
  /// Adresse effective de livraison (e-mail du compte, ou boîte de test dev).
  to: string;
  /// Nom du destinataire (le locataire).
  fullName: string;
  /// Lien à usage unique — l'UNIQUE secret du message.
  activationLink: string;
  kind: EmailKind;
  phone?: string;
  /// Nom complet de la personne qui invite (lu côté serveur).
  bailleurNom?: string;
  immeubleNom?: string;
  chambreNom?: string;
  /// ISO `AAAA-MM-JJ` (déjà validé/formaté par [formatDateFr] → [dateEntreeFr]).
  dateEntreeFr?: string;
};

async function sendActivationEmail(
  m: ActivationEmail,
): Promise<{ sent: boolean; smtpError?: string; subject: string }> {
  const host = Deno.env.get('SMTP_HOST') ?? '';
  const port = parseInt(Deno.env.get('SMTP_PORT') ?? '587', 10);
  const user = Deno.env.get('SMTP_USER') ?? '';
  const pass = Deno.env.get('SMTP_PASS') ?? '';
  const from = Deno.env.get('SMTP_FROM') ?? `HabitaFrance <${user}>`;
  const secure = port === 465;

  const displayName = m.fullName || m.to;
  const bailleur = clean(m.bailleurNom, 80);

  // Objet : une seule ligne, sans contenu libre non nettoyé.
  const subject = m.kind === 'reset'
    ? 'Réinitialisation de votre accès — HabitaFrance'
    : bailleur
    ? `${m.kind === 'reminder' ? 'Rappel : ' : ''}${bailleur} vous invite sur HabitaFrance — activez votre compte`
    : `${m.kind === 'reminder' ? 'Rappel : ' : ''}Bienvenue sur HabitaFrance — activez votre compte`;

  if (!host || !user || !pass) {
    // Ne pas divulguer les valeurs de configuration SMTP dans la réponse.
    console.error('SMTP non configuré (host/user/pass manquant).');
    return { sent: false, smtpError: 'SMTP non configuré.', subject };
  }

  const nameSafe = esc(displayName);
  const phoneSafe = esc(m.phone);
  const bailleurSafe = esc(bailleur);
  const validity = linkValidityLabel();

  // Bloc « le bien » : n'affiche que ce qui est fourni.
  const immeuble = clean(m.immeubleNom, 120);
  const chambre = clean(m.chambreNom, 120);
  const entree = clean(m.dateEntreeFr, 40);
  const bienRows = [
    immeuble ? `<li><strong>Logement :</strong> ${esc(immeuble)}</li>` : '',
    chambre ? `<li><strong>Chambre :</strong> ${esc(chambre)}</li>` : '',
    // La date transmise est celle de l'ÉTAT DES LIEUX (la date de début du
    // bail n'est pas encore connue à l'invitation) : l'appeler « Date d'entrée
    // prévue » annonçait une entrée le jour de l'EDL alors que le bail peut
    // commencer plus tard.
    entree ? `<li><strong>Date de l'état des lieux :</strong> ${esc(entree)}</li>` : '',
  ].filter(Boolean).join('');
  const bienBlock = bienRows
    ? `<p style="margin-bottom: 4px;">Détails de votre location :</p>
       <ul style="margin-top: 4px; padding-left: 20px;">${bienRows}</ul>`
    : '';

  const intro = m.kind === 'reset'
    ? `
        <h2 style="color: #006685;">Réinitialisation de votre accès</h2>
        <p>Bonjour <strong>${nameSafe}</strong>,</p>
        <p>
          Une réinitialisation de mot de passe a été demandée pour votre compte
          <strong>HabitaFrance</strong> (<em>${esc(m.to)}</em>).
        </p>
      `
    : `
        <h2 style="color: #006685;">Bienvenue sur HabitaFrance, ${nameSafe} !</h2>
        <p>
          ${bailleur
            ? `<strong>${bailleurSafe}</strong> vous a invité(e) sur`
            : 'Votre propriétaire vous a invité(e) sur'}
          <strong>HabitaFrance</strong> et vous a créé un compte.
        </p>
        ${bienBlock}
        ${m.phone ? `<p><strong>Téléphone enregistré :</strong> ${phoneSafe}</p>` : ''}
      `;

  const buttonLabel = m.kind === 'reset'
    ? 'Définir mon nouveau mot de passe'
    : 'Activer mon compte et choisir mon mot de passe';

  const footer = m.kind === 'reset'
    ? `Ce lien est à usage unique et valable ${esc(validity)}.
       Si vous n'avez pas demandé cette réinitialisation, ignorez cet e-mail — votre mot de passe actuel reste inchangé.`
    : `Ce lien est <strong>personnel, à usage unique</strong> et valable ${esc(validity)}.
       Passé ce délai (ou s'il ne fonctionne plus), demandez à ${bailleur ? bailleurSafe : 'votre propriétaire'}
       de vous renvoyer l'invitation, ou utilisez « Mot de passe oublié » sur la page de connexion.<br>
       Si vous n'attendiez pas cet e-mail, vous pouvez l'ignorer en toute sécurité.`;

  // Aucun mot de passe dans ce message : le lien est le seul secret, et c'est
  // la personne qui choisit son mot de passe sur la page d'arrivée.
  const html = `
    <div style="font-family: sans-serif; max-width: 600px; margin: 0 auto; color: #1a1a2e;">
      ${intro}
      <p>
        Cliquez sur le bouton ci-dessous pour activer votre compte. Vous serez
        invité(e) à <strong>choisir votre propre mot de passe</strong>.
      </p>
      <a href="${esc(m.activationLink)}"
         style="display: inline-block; background: #006685; color: white;
                padding: 14px 28px; border-radius: 8px; text-decoration: none;
                margin: 16px 0; font-weight: 600;">
        ${buttonLabel}
      </a>
      <p style="color: #666; font-size: 13px; margin-top: 32px;">
        ${footer}
      </p>
    </div>
  `;

  try {
    const transporter = nodemailer.createTransport({
      host,
      port,
      secure,
      auth: { user, pass },
    });

    // Destinataire sous forme d'objet : jamais de chaîne `Nom <adresse>`
    // construite à la main — un `fullName` du type `x <a@b>, y` y ajouterait
    // des destinataires (injection d'en-tête).
    await transporter.sendMail({
      from,
      to: { name: displayName.replace(/[\r\n<>,;"]/g, ' ').slice(0, 120), address: m.to },
      subject,
      html,
    });
    return { sent: true, subject };
  } catch (err) {
    const msg = err instanceof Error ? err.message : String(err);
    console.error('SMTP error:', msg);
    return { sent: false, smtpError: msg, subject };
  }
}

// deno-lint-ignore no-explicit-any
async function markEmailStatus(supabase: any, userId: string): Promise<void> {
  await supabase
    .from('Users_Client')
    .update({
      invitation_email_sent: true,
      invitation_sent_at: new Date().toISOString(),
    })
    .eq('id', userId);
}

function isAlreadyRegistered(msg: string): boolean {
  return (
    msg.includes('already been registered') ||
    msg.includes('already registered') ||
    msg.includes('already exists') ||
    msg.includes('déjà enregistré')
  );
}

type Caller = {
  id: string;
  email: string | null;
  code: string | null;
  active: boolean;
  entrepriseId: number | null;
  fullName: string;
};

/// Identifie l'appelant à partir de son JWT (validé côté service role → non
/// falsifiable) et lit son profil. Retourne une `Response` 401 si le jeton est
/// absent/invalide.
// deno-lint-ignore no-explicit-any
async function getCaller(supabase: any, req: Request): Promise<Caller | Response> {
  const authHeader = req.headers.get('Authorization') ?? '';
  const token = authHeader.replace(/^Bearer\s+/i, '').trim();
  if (!token) return json({ error: 'Authentification requise.' }, 401);
  const { data: caller, error: authErr } = await supabase.auth.getUser(token);
  if (authErr || !caller?.user) {
    return json({ error: 'Jeton invalide ou expiré.' }, 401);
  }
  const { data: profile } = await supabase
    .from('Users_Client')
    .select('full_name, active, entreprise_id, User_Types_Reference!type_user_id(code)')
    .eq('id', caller.user.id)
    .maybeSingle();
  return {
    id: caller.user.id,
    email: caller.user.email ?? null,
    // deno-lint-ignore no-explicit-any
    code: (profile as any)?.User_Types_Reference?.code ?? null,
    // deno-lint-ignore no-explicit-any
    active: (profile as any)?.active === true,
    // deno-lint-ignore no-explicit-any
    entrepriseId: (profile as any)?.entreprise_id ?? null,
    // deno-lint-ignore no-explicit-any
    fullName: (profile as any)?.full_name ?? '',
  };
}

/// Vérifie que l'appelant est authentifié, **actif**, et possède un rôle
/// autorisé à gérer des comptes (proprietaire / admin_groupe / super_admin).
/// Retourne le `Caller`, sinon une `Response` d'erreur (401/403).
///
/// 🔒 `active` est exigé : un propriétaire qui vient de s'inscrire (compte en
/// attente d'activation, modèle payant) a déjà un JWT valide — sans ce
/// contrôle il pouvait créer des comptes et réinitialiser des mots de passe.
// deno-lint-ignore no-explicit-any
async function requireManager(supabase: any, req: Request): Promise<Caller | Response> {
  const caller = await getCaller(supabase, req);
  if (caller instanceof Response) return caller;
  if (!caller.active) {
    return json({ error: 'Compte inactif.' }, 403);
  }
  if (!['proprietaire', 'admin_groupe', 'super_admin'].includes(caller.code ?? '')) {
    return json({ error: 'Action réservée aux gestionnaires de comptes.' }, 403);
  }
  return caller;
}

/// Nom complet d'un profil (lu côté serveur, service role). `''` si inconnu.
// deno-lint-ignore no-explicit-any
async function profileName(supabase: any, userId: string): Promise<string> {
  const { data } = await supabase
    .from('Users_Client')
    .select('full_name')
    .eq('id', userId)
    .maybeSingle();
  // deno-lint-ignore no-explicit-any
  return (data as any)?.full_name ?? '';
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: corsHeaders });
  }

  try {
    const body = await req.json();
    const {
      fullName,
      email,
      phone,
      dateOfBirth,
      proprietaireId,
      resend,
      del,
      userId: existingUserId,
      redirectTo,
      mailTo,
      test,
      emailType,
      // Contexte de l'invitation (facultatif, texte libre venu du client →
      // nettoyé/tronqué/échappé avant d'entrer dans l'e-mail).
      immeubleNom,
      chambreNom,
      dateEntree,
    } = body;
    const dateEntreeFr = formatDateFr(dateEntree);

    // Redirection d'e-mail (mailTo) — en DEV, le client envoie l'adresse de la
    // boîte de test (ADDR_MAIL_CONFIRMATION) pour ne pas écrire aux locataires
    // réels. Pour éviter qu'un appelant détourne le lien d'activation
    // vers une adresse arbitraire, le serveur n'honore `mailTo` QUE s'il
    // correspond EXACTEMENT à l'adresse de test configurée côté serveur
    // (secret `DEV_TEST_EMAIL`). En PROD ce secret est absent / le client
    // n'envoie pas de mailTo → le lien part toujours vers l'e-mail réel.
    const devTestEmail = (Deno.env.get('DEV_TEST_EMAIL') ?? '').trim().toLowerCase();
    const rawMailTo = (typeof mailTo === 'string' && mailTo) ? mailTo.trim() : '';
    const overrideOk = devTestEmail !== '' && rawMailTo.toLowerCase() === devTestEmail;
    const recipient = overrideOk ? rawMailTo : email;


    // Racine de l'app (redirect_to du lien d'activation). Fournie par le client
    // (.env URL_EMAIL_CONFIRMATION_*), mais **validée** contre une allowlist
    // d'origines (voir resolveAppUrl) — repli sur le secret APP_URL.
    const appUrl = resolveAppUrl(redirectTo);

    const supabase = createClient(
      Deno.env.get('SUPABASE_URL') ?? '',
      Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '',
    );

    // ── Test mode (envoi d'e-mail de diagnostic — RÉSERVÉ AU SUPER ADMIN) ──────
    // Auparavant ouvert sans authentification (`verify_jwt: false`), ce mode
    // était abusé par des appels externes. Désormais on exige le JWT d'un
    // compte **super_admin actif** (vérifié côté service role, non falsifiable).
    if (test === true) {
      const startedAt = Date.now();
      const caller = await getCaller(supabase, req);
      if (caller instanceof Response) return caller;
      if (caller.code !== 'super_admin' || !caller.active) {
        return json({ ok: false, error: 'Réservé au super admin.' }, 403);
      }

      // Mode test = super_admin authentifié → on honore mailTo sans restriction.
      const to = rawMailTo || email;
      if (!to) return json({ ok: false, error: 'email (ou mailTo) requis pour le test.' }, 400);

      // emailType : 'reset' → e-mail de réinitialisation ; sinon → activation.
      // Aucun compte n'est créé/modifié, donc AUCUN jeton réel n'est généré :
      // le bouton pointe sur la racine de l'app (lien de démonstration, sans
      // valeur d'authentification). Le vrai lien n'est jamais renvoyé ici.
      const kind: EmailKind = emailType === 'reset' ? 'reset' : 'invite';
      const link = appUrl;

      const { sent, smtpError, subject } = await sendActivationEmail({
        to,
        fullName: fullName ?? 'Test HabitaFrance',
        activationLink: link,
        kind,
        phone,
        bailleurNom: caller.fullName,
        immeubleNom,
        chambreNom,
        dateEntreeFr,
      });

      return json({
        ok: sent,
        test: true,
        emailType: emailType ?? 'invite',
        recipient: to,
        subject,
        activationLink: link,
        activationLinkIsPlaceholder: true,
        smtpConfigured: !!(Deno.env.get('SMTP_HOST') && Deno.env.get('SMTP_USER') && Deno.env.get('SMTP_PASS')),
        requestedBy: caller.email,
        durationMs: Date.now() - startedAt,
        timestamp: new Date().toISOString(),
        ...(smtpError ? { smtpError } : {}),
      }, sent ? 200 : 502);
    }

    // ── Resend mode ──────────────────────────────────────────────────────────
    // Génère un NOUVEAU lien d'activation à usage unique (aucun mot de passe
    // n'est envoyé) et le renvoie ; l'ancien lien cesse de fonctionner.
    //
    // 🔒 Correctif 2026-11 (prise de contrôle de compte) : auparavant l'appelant
    // fournissait **à la fois** `userId` et `email`, et le mot de passe
    // temporaire partait vers `email`. N'importe quel propriétaire (même
    // inactif) pouvait donc réinitialiser le mot de passe de n'importe quel
    // compte et le recevoir dans SA boîte. Désormais :
    //   • l'adresse de destination est l'e-mail RÉEL du compte (auth.users) —
    //     le champ `email` du corps est ignoré (seul `mailTo` == DEV_TEST_EMAIL
    //     peut rediriger, en dev) ;
    //   • l'appelant doit avoir autorité sur la cible :
    //       super_admin  → tout compte ;
    //       admin_groupe → membre locataire/propriétaire de SON entreprise, ou
    //                      locataire qu'il a lui-même invité ;
    //       proprietaire → uniquement un locataire qu'il a invité.
    if (resend === true) {
      const caller = await requireManager(supabase, req);
      if (caller instanceof Response) return caller;
      if (typeof existingUserId !== 'string' || !existingUserId) {
        return json({ error: 'userId est obligatoire.' }, 400);
      }

      const { data: targetAuth, error: targetErr } =
        await supabase.auth.admin.getUserById(existingUserId);
      const targetEmail: string = targetAuth?.user?.email ?? '';
      if (targetErr || !targetEmail) {
        return json({ error: 'Utilisateur introuvable.' }, 404);
      }

      const { data: targetProfile } = await supabase
        .from('Users_Client')
        .select('full_name, entreprise_id, invited_by_proprietaire_id, User_Types_Reference!type_user_id(code)')
        .eq('id', existingUserId)
        .maybeSingle();
      // deno-lint-ignore no-explicit-any
      const tp = targetProfile as any;
      const targetCode: string = tp?.User_Types_Reference?.code ?? '';
      const isInviter = !!tp && tp.invited_by_proprietaire_id === caller.id;
      // Un « inviteur » ne peut renvoyer que tant que l'invitation est en
      // attente (compte pas encore activé) — pas réinitialiser à volonté le mot
      // de passe d'un locataire qui a déjà choisi le sien.
      const pendingInvite = targetAuth?.user?.user_metadata?.needs_completion !== false;

      let allowed = false;
      if (caller.code === 'super_admin') {
        allowed = true;
      } else if (caller.code === 'admin_groupe') {
        const sameCompany = caller.entrepriseId != null &&
          tp?.entreprise_id === caller.entrepriseId &&
          ['locataire', 'proprietaire'].includes(targetCode);
        allowed = sameCompany || (isInviter && pendingInvite && targetCode === 'locataire');
      } else if (caller.code === 'proprietaire') {
        allowed = isInviter && pendingInvite && targetCode === 'locataire';
      }
      if (!allowed || existingUserId === caller.id) {
        return json(
          { error: "Vous n'avez pas autorité sur ce compte." },
          403,
        );
      }

      const resolvedName: string = tp?.full_name ?? '';
      const resendTo = overrideOk ? rawMailTo : targetEmail;

      // Invitation en attente : on fait tourner le mot de passe (aléatoire,
      // jamais communiqué). Cela invalide d'un coup les ANCIENS liens hérités
      // `?email=…&temp=…` (mot de passe en clair) déjà envoyés à ce compte.
      // Compte déjà activé (super_admin / admin_groupe) : on ne touche ni au
      // mot de passe ni aux métadonnées — c'est une simple réinitialisation.
      if (pendingInvite) {
        // Comptes créés avant `invited_by_name` : on complète à l'occasion du
        // renvoi, avec le propriétaire qui a invité (jamais le super admin qui
        // renvoie). `user_metadata` est FUSIONNÉ par GoTrue (vérifié par curl) :
        // les clés déjà présentes (dont `invited_by_name`) sont conservées.
        const hasInviterName =
          !!targetAuth?.user?.user_metadata?.invited_by_name;
        const inviterName = !hasInviterName && tp?.invited_by_proprietaire_id
          ? clean(await profileName(supabase, tp.invited_by_proprietaire_id), 80)
          : '';
        const { error: updErr } = await supabase.auth.admin.updateUserById(
          existingUserId,
          {
            password: genPassword(),
            user_metadata: {
              needs_completion: true,
              ...(inviterName ? { invited_by_name: inviterName } : {}),
            },
          },
        );
        if (updErr) {
          console.error('resend updateUserById:', updErr.message);
          return json({ error: 'Réinitialisation impossible.' }, 400);
        }
      }

      // Nouveau lien à usage unique : écrase le précédent (un seul jeton de
      // récupération actif par compte) → l'ancien e-mail cesse de fonctionner.
      const link = await generateActivationLink(supabase, targetEmail, appUrl);
      if (!link) return json({ error: "Génération du lien impossible." }, 500);

      // Nom du bailleur : celui qui a invité le compte (sinon l'appelant).
      const bailleurId: string = tp?.invited_by_proprietaire_id ?? caller.id;
      const bailleurNom = bailleurId === caller.id
        ? caller.fullName
        : await profileName(supabase, bailleurId);

      const { sent: emailSent, smtpError } = await sendActivationEmail({
        to: resendTo,
        fullName: resolvedName,
        activationLink: link,
        kind: pendingInvite ? 'reminder' : 'reset',
        bailleurNom,
        immeubleNom,
        chambreNom,
        dateEntreeFr,
      });
      if (emailSent) await markEmailStatus(supabase, existingUserId);

      return json({ emailSent, ...(smtpError ? { smtpError } : {}) });
    }

    // ── Delete mode (annuler une invitation en attente) ──────────────────────
    // Supprime le compte d'un locataire **invité mais pas encore activé**.
    // RÉSERVÉ : super_admin, admin_groupe (même entreprise) ou le propriétaire
    // qui a émis l'invitation (invited_by_proprietaire_id). On refuse de
    // supprimer un compte déjà activé ou lié à des contrats (etat_de_lieux).
    if (del === true) {
      const caller = await requireManager(supabase, req);
      if (caller instanceof Response) return caller;
      if (typeof existingUserId !== 'string' || !existingUserId) {
        return json({ error: 'userId est obligatoire.' }, 400);
      }
      const callerId = caller.id;

      const { data: targetProfile } = await supabase
        .from('Users_Client')
        .select('invited_by_proprietaire_id, entreprise_id, User_Types_Reference!type_user_id(code)')
        .eq('id', existingUserId)
        .maybeSingle();
      if (!targetProfile) return json({ error: 'Utilisateur introuvable.' }, 404);
      // deno-lint-ignore no-explicit-any
      const targetCode: string = (targetProfile as any)?.User_Types_Reference?.code ?? '';

      // Refuse la suppression d'un compte déjà activé (needs_completion=false).
      const { data: targetAuth } = await supabase.auth.admin.getUserById(existingUserId);
      // deno-lint-ignore no-explicit-any
      const needsCompletion = (targetAuth as any)?.user?.user_metadata?.needs_completion;
      if (needsCompletion === false) {
        return json(
          { error: 'Ce compte est déjà activé ; il ne peut pas être supprimé ici.' },
          400,
        );
      }

      // Sécurité : aucun contrat (etat_de_lieux) lié au locataire.
      const { count } = await supabase
        .from('etat_de_lieux')
        .select('id', { count: 'exact', head: true })
        .eq('locataire_id', existingUserId);
      if (count && count > 0) {
        return json(
          { error: 'Ce compte est associé à des contrats — suppression impossible.' },
          400,
        );
      }

      // Autorisation fine.
      // deno-lint-ignore no-explicit-any
      const targetEntreprise = (targetProfile as any).entreprise_id;
      const isSuper = caller.code === 'super_admin';
      const isSameEntreprise =
        caller.code === 'admin_groupe' && caller.entrepriseId != null &&
        caller.entrepriseId === targetEntreprise &&
        ['locataire', 'proprietaire'].includes(targetCode);
      // deno-lint-ignore no-explicit-any
      const isInviter = (targetProfile as any).invited_by_proprietaire_id === callerId &&
        targetCode === 'locataire';
      if (!isSuper && !isSameEntreprise && !isInviter) {
        return json(
          { error: 'Vous ne pouvez supprimer que les invitations que vous avez émises.' },
          403,
        );
      }

      const { error: delErr } = await supabase.auth.admin.deleteUser(existingUserId);
      if (delErr) {
        console.error('delete invitation:', delErr.message);
        return json({ error: 'Suppression impossible.' }, 500);
      }
      return json({ deleted: true });
    }

    // ── Create mode ────────────────────────────────────────────────────────
    // RÉSERVÉ aux gestionnaires authentifiés ET actifs : sans ce contrôle,
    // n'importe qui pouvait créer des comptes (service role) avec des données
    // arbitraires.
    const caller = await requireManager(supabase, req);
    if (caller instanceof Response) return caller;
    if (typeof fullName !== 'string' || !fullName.trim() ||
        typeof email !== 'string' || !email.trim()) {
      return json({ error: 'fullName et email sont obligatoires.' }, 400);
    }

    // Mot de passe aléatoire que PERSONNE ne connaît (ni e-mail, ni réponse).
    const { data: createdData, error: createErr } =
      await supabase.auth.admin.createUser({
        email,
        password: genPassword(),
        email_confirm: true,
        user_metadata: {
          full_name: fullName,
          type_code: 'locataire',
          needs_completion: true,
          // Qui a créé le profil : affiché sur /completer-inscription
          // (« <Nom> a créé un profil pour vous »). Lu côté serveur depuis le
          // profil de l'APPELANT authentifié — jamais une valeur du corps de la
          // requête. Le rôle permet d'écrire « Un administrateur » (et non le
          // nom) quand c'est le super admin ; absent sur les comptes anciens.
          ...(clean(caller.fullName, 80)
            ? { invited_by_name: clean(caller.fullName, 80) }
            : {}),
          ...(caller.code ? { invited_by_role: caller.code } : {}),
          ...(phone ? { phone } : {}),
          ...(dateOfBirth ? { date_of_birth: dateOfBirth } : {}),
        },
      });

    if (createErr) {
      const msg: string = createErr.message ?? '';
      if (!isAlreadyRegistered(msg)) console.error('createUser:', msg);
      return json(
        {
          error: isAlreadyRegistered(msg)
            ? 'Un compte avec cet e-mail existe déjà.'
            : 'Création du compte impossible.',
        },
        400,
      );
    }

    const newUserId: string | undefined = createdData?.user?.id;

    // Attendre la création de la ligne Users_Client via trigger
    await new Promise((resolve) => setTimeout(resolve, 400));

    // 🔒 L'« inviteur » est l'appelant authentifié — jamais une valeur libre du
    // corps (sinon on rattachait le compte à un autre propriétaire, qui en
    // héritait la lecture via `proprietaire_can_read_linked_locataires`).
    // Seul le super admin peut inviter « au nom » d'un propriétaire.
    const inviterId =
      caller.code === 'super_admin' && typeof proprietaireId === 'string' && proprietaireId
        ? proprietaireId
        : caller.id;
    if (newUserId) {
      await supabase
        .from('Users_Client')
        .update({ invited_by_proprietaire_id: inviterId })
        .eq('id', newUserId);
    }

    const link = await generateActivationLink(supabase, email, appUrl);
    if (!link) {
      // Compte créé mais lien impossible : on le dit (le bouton « Renvoyer »
      // régénérera un lien) plutôt que d'envoyer un e-mail sans lien valide.
      return json({
        userId: newUserId,
        emailSent: false,
        smtpError: "Génération du lien d'activation impossible.",
      });
    }

    // Bailleur = celui à qui le compte est rattaché (l'appelant, ou le
    // propriétaire « au nom » duquel un super admin invite) — lu en base.
    const bailleurNom = inviterId === caller.id
      ? caller.fullName
      : await profileName(supabase, inviterId);

    const { sent: emailSent, smtpError } = await sendActivationEmail({
      to: recipient,
      fullName,
      activationLink: link,
      kind: 'invite',
      phone,
      bailleurNom,
      immeubleNom,
      chambreNom,
      dateEntreeFr,
    });
    if (newUserId && emailSent) await markEmailStatus(supabase, newUserId);

    return json({ userId: newUserId, emailSent, ...(smtpError ? { smtpError } : {}) });
  } catch (err) {
    // Pas de détail interne dans la réponse (journal côté serveur seulement).
    console.error('invite-locataire error:', err);
    return json({ error: 'Erreur interne.' }, 500);
  }
});
