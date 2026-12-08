# Data breach response procedure

> Draft operational procedure. The reporting deadlines below are included as requested by the product owner and must be verified by Egyptian privacy counsel before publication or operational reliance.

## Record immediately

Create an incident record and preserve the original timestamps. Record:

1. **What data may be involved:** account identifiers, email addresses, profile names and photos, gender/age declaration, product images, delivery and pickup addresses, phone numbers, location coordinates, messages, order/payment references, device tokens, consent records, and admin access logs. Mark only the categories supported by evidence.
2. **How many people may be affected:** confirmed count, estimated count, affected user IDs, and the method used to calculate the count. Avoid copying unnecessary personal data into the incident report.
3. **When it started and was detected:** earliest known exposure, detection time, time zone, duration, and whether the exposure is ongoing or its start time is unknown.
4. **What happened:** affected systems, tables, storage buckets, Edge Functions, credentials, access paths, suspected cause, and evidence sources.
5. **What was done:** containment, credential rotation, access revocation, configuration changes, restoration, evidence preservation, and the person responsible for each action.
6. **Communications and decisions:** who was notified, when, by which channel, what was communicated, and the rationale for decisions not to notify.
7. **Follow-up:** remediation owner, due dates, validation evidence, and lessons learned.

## Initial response checklist

- Restrict the exposed access path without destroying logs or evidence.
- Preserve relevant Supabase, application, provider, and infrastructure logs.
- Identify affected data categories and users; distinguish confirmed facts from estimates.
- Rotate exposed credentials and invalidate compromised sessions or tokens where appropriate.
- Record every action with an actor and timestamp.
- Have the owner and qualified counsel determine notification obligations and approve external messages.

## Draft notification targets — owner/legal approval required

This project brief specifies a target of notifying the Personal Data Protection Center within **72 hours** of becoming aware of a suspected breach, and affected users within **3 working days**. These deadlines and the applicability/triggering event must be verified by Egyptian privacy counsel before the procedure is treated as legal guidance.
