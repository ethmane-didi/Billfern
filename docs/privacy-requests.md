# Handling privacy requests

Internal routine behind the [privacy policy](privacy/index.html). Requests arrive at
billfernsupport@gmail.com. Reply within one month.

## Delete purchase history (also after the account is gone)

1. Ask only for the **order ID** and **date** of one Billfern Pro purchase, from Apple's
   receipt or the App Store purchase history. Never ask for card details or ID documents.
2. In the RevenueCat **production** project, search for the order ID (exact match,
   production purchases only; it needs the In-App Purchase key).
3. Check that the product and date match. If they don't, ask for another receipt and
   delete nothing.
4. If the subscription is still active, remind the person to cancel it with Apple.
5. Open dispute or legal duty? Keep only what it needs and tell the person why.
6. Otherwise choose **Manage → Delete customer**. Deletion is permanent and runs in the
   background. Search again later to confirm the customer is gone, then reply.
7. Don't copy the order ID or user ID anywhere else. The email thread is deleted 12 months
   after its last message.

An account that still exists is deleted by its owner in the app. If they can't, they must
write from the account's email address.

## Quarterly maintenance

Approved by the owner on 2026-12-15. Do it in the first week of **January, April, July and
October**, starting in January 2027.

1. **Support emails:** in billfernsupport@gmail.com, find threads whose last message is
   over 12 months old (search `older_than:1y`, in Sent, Spam and Archive too). Keep only
   those needed for an open dispute or legal duty. Delete the rest and empty the bin.
2. **RevenueCat records:** in the production project, find customers whose Billfern account
   no longer exists (their App User ID isn't in Supabase's user list) and who have no
   active subscription or open dispute. Delete them with **Manage → Delete customer**.
   Leave every customer whose account still exists.
3. **Deletion requests:** check that every request was finished and answered within a month.
4. **Accounting records:** once a year, in January, delete those kept for more than five
   years after the end of their financial year. Keep the others, apart from everything else
   (bokføringsloven, section 13).
5. **Privacy policy:** check that its providers and periods still match reality, such as
   Supabase's plan. If not, update the text and its date.
6. **Log it** below: date and number of items deleted, never names, emails or IDs.

| Date | Emails deleted | RevenueCat records deleted | Notes |
|---|---|---|---|
