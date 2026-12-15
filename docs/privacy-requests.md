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

## Regular clean-up (interval to be decided by the owner)

- Delete support emails 12 months after the last message, unless a dispute or legal duty
  needs them.
- In RevenueCat, delete customers whose Billfern account no longer exists and who have no
  active subscription or open dispute.
- Keep accounting records (Apple's sales and payment reports) for five years after the end
  of the financial year, apart from everything else. Bokføringsloven, section 13.
