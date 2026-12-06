import nodemailer, { type Transporter } from 'nodemailer';
import { getEmailConfig } from './env';

let transporter: Transporter | null = null;

function getTransporter(): Transporter {
  if (!transporter) {
    const config = getEmailConfig();
    transporter = nodemailer.createTransport({
      host: config.host,
      port: config.port,
      // 465 = implicit TLS; 587/2525 = STARTTLS upgrade.
      secure: config.port === 465,
      auth: { user: config.user, pass: config.pass },
      // Fail fast (instead of hanging for minutes) when the host blocks the
      // port, e.g. hosts that block outgoing 25/465/587: use 2525 there.
      connectionTimeout: 15_000,
      greetingTimeout: 10_000,
      socketTimeout: 30_000,
    });
  }
  return transporter;
}

export async function sendEmail(options: { to: string; subject: string; html: string; text: string }) {
  const { fromAddress, fromName } = getEmailConfig();
  await getTransporter().sendMail({
    from: { name: fromName, address: fromAddress },
    ...options,
  });
}

export async function verifySmtpConnection(): Promise<void> {
  await getTransporter().verify();
}

/** Escapes text before it is placed in email HTML (names and notes are user-supplied). */
export function escapeHtml(value: string): string {
  return value
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

/** Strips line breaks so user text cannot add lines to a subject header. */
function oneLine(value: string): string {
  return value.replace(/[\r\n]+/g, ' ').trim();
}

// ---------------------------------------------------------------------------
// Branded layout. Table-based with inline styles so it renders the same in
// Gmail, Outlook and Apple Mail; every caller passes already-escaped HTML.
// ---------------------------------------------------------------------------
const BRAND = {
  teal: '#0D9488',
  navy: '#0F172A',
  text: '#334155',
  muted: '#64748B',
  border: '#E2E8F0',
  surface: '#F8FAFC',
};

export interface BrandedEmail {
  /** Hidden preview line shown by inbox lists. Plain text. */
  preheader: string;
  heading: string;
  /** Paragraphs of escaped HTML. */
  paragraphs: string[];
  code?: string;
  codeNote?: string;
  callout?: { label: string; color: string; html: string };
  footer: string;
}

export function brandedEmailHtml(mail: BrandedEmail): string {
  const p = (html: string) =>
    `<p style="margin:0 0 16px;font-size:15px;line-height:24px;color:${BRAND.text};">${html}</p>`;
  const code = mail.code
    ? `<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="margin:8px 0 20px;">
        <tr><td align="center" style="padding:18px;background:${BRAND.surface};border:1px solid ${BRAND.border};border-radius:12px;">
          <div style="font-family:'SFMono-Regular',Consolas,'Liberation Mono',monospace;font-size:34px;font-weight:700;letter-spacing:10px;color:${BRAND.navy};">${escapeHtml(mail.code)}</div>
          ${mail.codeNote ? `<div style="margin-top:8px;font-size:13px;color:${BRAND.muted};">${escapeHtml(mail.codeNote)}</div>` : ''}
        </td></tr>
      </table>`
    : '';
  const callout = mail.callout
    ? `<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="margin:0 0 20px;">
        <tr><td style="padding:14px 16px;background:${BRAND.surface};border-left:4px solid ${mail.callout.color};border-radius:6px;">
          <div style="font-size:12px;font-weight:700;letter-spacing:1px;color:${mail.callout.color};">${escapeHtml(mail.callout.label)}</div>
          <div style="margin-top:6px;font-size:15px;line-height:22px;color:${BRAND.text};">${mail.callout.html}</div>
        </td></tr>
      </table>`
    : '';
  return `<!DOCTYPE html>
<html lang="en">
<head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><meta name="color-scheme" content="light"><title>${escapeHtml(mail.heading)}</title></head>
<body style="margin:0;padding:0;background:#EEF2F6;">
  <div style="display:none;max-height:0;overflow:hidden;opacity:0;">${escapeHtml(mail.preheader)}</div>
  <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background:#EEF2F6;padding:24px 12px;">
    <tr><td align="center">
      <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="max-width:520px;background:#FFFFFF;border-radius:16px;overflow:hidden;font-family:-apple-system,'Segoe UI',Roboto,Helvetica,Arial,sans-serif;">
        <tr><td style="background:${BRAND.navy};padding:20px 28px;">
          <table role="presentation" cellpadding="0" cellspacing="0"><tr>
            <td style="width:36px;height:36px;background:${BRAND.teal};border-radius:10px;text-align:center;vertical-align:middle;font-size:20px;font-weight:800;color:#FFFFFF;">K</td>
            <td style="padding-left:12px;font-size:20px;font-weight:700;letter-spacing:0.5px;color:#FFFFFF;">Kivora</td>
          </tr></table>
        </td></tr>
        <tr><td style="padding:28px 28px 8px;">
          <h1 style="margin:0 0 16px;font-size:22px;line-height:30px;color:${BRAND.navy};">${escapeHtml(mail.heading)}</h1>
          ${mail.paragraphs.slice(0, 1).map(p).join('')}
          ${code}${callout}
          ${mail.paragraphs.slice(1).map(p).join('')}
        </td></tr>
        <tr><td style="padding:0 28px 24px;">
          <div style="border-top:1px solid ${BRAND.border};padding-top:16px;font-size:12px;line-height:18px;color:${BRAND.muted};">
            ${escapeHtml(mail.footer)}<br>Kivora &middot; Attendance and membership for your organization.
          </div>
        </td></tr>
      </table>
    </td></tr>
  </table>
</body>
</html>`;
}

function codeMail(opts: {
  subject: string;
  heading: string;
  intro: string;
  code: string;
  expiresInMinutes: number;
  after: string;
  footer: string;
}) {
  const expiry = `This code expires in ${opts.expiresInMinutes} minutes and can be used once.`;
  return {
    subject: opts.subject,
    text: `${opts.heading}\n\n${opts.intro}\n\n${opts.code}\n\n${expiry}\n\n${opts.after}\n\n${opts.footer}`,
    html: brandedEmailHtml({
      preheader: `${opts.intro} ${expiry}`,
      heading: opts.heading,
      paragraphs: [escapeHtml(opts.intro), escapeHtml(opts.after)],
      code: opts.code,
      codeNote: expiry,
      footer: opts.footer,
    }),
  };
}

export function verificationEmail(code: string, expiresInMinutes: number) {
  return codeMail({
    subject: 'Your Kivora verification code',
    heading: 'Verify your email address',
    intro: 'Enter this code in the Kivora app to confirm your email address:',
    code,
    expiresInMinutes,
    after: 'Never share this code. Kivora staff will never ask you for it.',
    footer: "If you didn't create a Kivora account, you can ignore this email.",
  });
}

export function passwordResetEmail(code: string, expiresInMinutes: number) {
  return codeMail({
    subject: 'Your Kivora password reset code',
    heading: 'Reset your password',
    intro: 'Enter this code in the Kivora app, then choose a new password:',
    code,
    expiresInMinutes,
    after: 'Never share this code. Kivora staff will never ask you for it.',
    footer: 'If you did not request a password reset, ignore this email. Your password has not changed.',
  });
}

export function appLockResetEmail(code: string, expiresInMinutes: number) {
  return codeMail({
    subject: 'Your Kivora app lock PIN reset code',
    heading: 'Reset your app lock PIN',
    intro: 'Someone asked to reset the app lock PIN on a device signed in to your Kivora account. Enter this code in the app to set a new PIN:',
    code,
    expiresInMinutes,
    after: 'Your account password is not affected.',
    footer: 'If this was not you, ignore this email and consider changing your password.',
  });
}

export function welcomeEmail(fullName: string | null | undefined) {
  const name = oneLine(fullName ?? '');
  const greeting = name ? `Welcome to Kivora, ${name}!` : 'Welcome to Kivora!';
  const steps = [
    'Ask your branch admin for the branch invite code.',
    'Open Kivora, tap "Join a branch" and enter the code.',
    'Once approved, check in from the home screen and follow your schedule.',
  ];
  return {
    subject: 'Welcome to Kivora',
    text: `${greeting}\n\nYour email address is verified and your account is ready.\n\n${steps.map((s, i) => `${i + 1}. ${s}`).join('\n')}\n\nYou received this email because you created a Kivora account.`,
    html: brandedEmailHtml({
      preheader: 'Your account is ready. Here is how to get started.',
      heading: greeting,
      paragraphs: [
        'Your email address is verified and your account is ready.',
        steps.map((s, i) => `<strong>${i + 1}.</strong> ${escapeHtml(s)}`).join('<br>'),
      ],
      footer: 'You received this email because you created a Kivora account.',
    }),
  };
}

export type MembershipDecision = 'approved' | 'rejected' | 'needs_information';

export function membershipDecisionEmail(status: MembershipDecision, branchName: string, reason?: string | null) {
  const name = oneLine(branchName) || 'your branch';
  const note = reason?.trim() || '';
  const copy = {
    approved: {
      title: 'Your membership was approved',
      color: '#10B981',
      label: 'APPROVED',
      body: `You are now a member of ${name}. Open the Kivora app to check in and view your schedule.`,
    },
    rejected: {
      title: 'Update on your membership request',
      color: '#EF4444',
      label: 'NOT APPROVED',
      body: `Your request to join ${name} was not approved.`,
    },
    needs_information: {
      title: 'More information needed',
      color: '#F59E0B',
      label: 'MORE INFORMATION NEEDED',
      body: `${name} needs more information before deciding on your request. Open the Kivora app for details.`,
    },
  }[status];

  const text = `${copy.body}${note ? `\n\nNote from the branch manager: ${note}` : ''}`;
  const html = brandedEmailHtml({
    preheader: copy.body,
    heading: copy.title,
    paragraphs: [
      `Here is the decision on your request to join ${escapeHtml(name)}.`,
      note ? `<strong>Note from the branch manager:</strong> ${escapeHtml(note)}` : '',
    ].filter(Boolean),
    callout: { label: copy.label, color: copy.color, html: escapeHtml(copy.body) },
    footer: 'You are receiving this because you asked to join a branch on Kivora.',
  });
  return { subject: `Kivora: ${copy.title} (${name})`, text, html };
}
