import { z } from 'zod';
import { parseBody } from '@/lib/server/email-verification';
import { handleError, json, preflight, readJson } from '@/lib/server/http';
import { membershipDecisionEmail, sendEmail } from '@/lib/server/mailer';
import { requireUser, rpcError } from '@/lib/server/supabase';

export const runtime = 'nodejs';
export const OPTIONS = preflight;

const schema = z.object({
  requestId: z.string().uuid('Invalid request ID.'),
  status: z.enum(['approved', 'rejected', 'needs_information']),
  reviewNote: z.string().trim().max(1000).optional(),
});

interface ReviewResult {
  id: string;
  status: 'approved' | 'rejected' | 'needs_information';
  branch_name: string | null;
  applicant_email: string | null;
}

// The decision runs as the signed-in manager, so the database checks that they
// manage the request's branch. The applicant is then emailed the outcome.
export async function POST(request: Request) {
  try {
    const { client } = await requireUser(request);
    const { requestId, status, reviewNote } = parseBody(schema, await readJson(request));

    const { data, error } = await client.rpc('review_membership_request', {
      p_request_id: requestId,
      p_decision: status,
      p_reason: reviewNote ?? null,
    });
    if (error) throw rpcError(error);
    const result = data as ReviewResult;

    let emailSent = false;
    if (result.applicant_email) {
      try {
        await sendEmail({
          to: result.applicant_email,
          ...membershipDecisionEmail(result.status, result.branch_name ?? 'your branch', reviewNote),
        });
        emailSent = true;
      } catch (mailError) {
        // The decision is already saved and the applicant has an in-app notification.
        console.warn('[email] Decision email failed', mailError);
      }
    }

    return json(request, { message: `Request ${result.status}.`, status: result.status, requestId, emailSent });
  } catch (error) {
    return handleError(request, error);
  }
}
