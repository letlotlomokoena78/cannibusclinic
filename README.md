# Cannibus store

The checkout uses Ozow's hosted EFT page. The merchant site code, private key,
and API key are read only by the Node.js server; never put these credentials in
HTML, browser JavaScript, or a public repository.

## Run locally

Requirements: Node.js 20+, PostgreSQL, and an Ozow merchant account.

1. Create a PostgreSQL database named `field_found`.
2. Copy `.env.example` to `.env`. Set `DATABASE_URL` and the public base URL.
   To enable local EFT checkout, configure all three Ozow merchant credentials
   from the merchant portal and keep `OZOW_IS_TEST=true` while testing. If the
   credentials are left blank in local development, the admin dashboard works
   but checkout remains disabled. Production requires the Ozow credentials and
   `OZOW_IS_TEST=false`.
3. Install dependencies and start the application:

   ```powershell
   npm install
   npm start
   ```

4. Run `npm run check`, then open `https://localhost:8080` for the customer and
   staff entry page. Customers can continue to `/store.html`; staff can use
   `/admin`. The server creates or upgrades the database schema from
   `schema.sql` at startup. Run
   `npm test` for the order, address, amount, and signature validation tests.
   Ozow cannot send notifications to localhost; use a publicly reachable HTTPS
   test deployment for end-to-end payment tests.
5. Before going live, host the site over HTTPS, set `PUBLIC_BASE_URL` to that
   public origin, set `OZOW_IS_TEST=false`, and configure the corresponding
   success, error/cancel, and notification URLs for the Ozow merchant site.

## Admin dashboard

### Temporary local credentials

For local setup only, create the default Top Management account with:

```powershell
npm run create-default-admin
```

Temporary sign-in credentials:

- `ADMIN-ID`: `TOP-ADMIN`
- `PIN`: `CannibusDev!2026`

This command requires `DATABASE_URL` and `ADMIN_SESSION_SECRET` in `.env` and does
not run in production. If a Top Management account already exists, it leaves the
existing account unchanged. Remove this section and replace or deactivate these
credentials before launching the site.

The private operations dashboard is served at `/admin` (or `/admin.html`).
It includes sales and payment metrics, searchable and filterable orders,
customer delivery details, paid-order fulfillment updates with courier tracking,
product and available-stock management, CSV export, and an audit log of admin
changes. Top Management can also pause new orders, edit the storefront announcement,
and configure the delivery fee and free-delivery threshold. Those shipping values
are checked by the server when calculating each order. New orders reserve stock. Failed, cancelled, or expired payments
release it; successful Ozow verification consumes the reservation.

Admin access requires only an individual `ADMIN-ID` and PIN. PINs are stored as
keyed hashes; sessions use random opaque tokens stored hashed in PostgreSQL and
are held in HttpOnly cookies. Choose a unique, hard-to-guess PIN for each
staff member; sign-in attempts are rate limited.

Configure `ADMIN_SESSION_SECRET` in `.env` or the hosting provider's private
environment as a random value of at least 32 characters:

```powershell
node -e "console.log(require('node:crypto').randomBytes(48).toString('base64url'))"
```

The dashboard offers a public admin access request flow. Applicants provide
identity and contact details, verify a six-digit code sent by email, and wait
for review. Only an authenticated Top Management account may approve or reject
the request from the Admin users panel. Approval creates a least-privilege staff
account and sends a temporary password by configured SMTP; the applicant must
replace that password at first sign-in. Keep `ADMIN_SESSION_SECRET` stable after
accounts are created. Never put the session secret in frontend code or chat.

When upgrading an older database, staff accounts without a current login PIN
are disabled during migration; old activation PINs are not promoted to login
credentials. After creating or restoring a Top Management account, issue each
affected staff member new credentials from the dashboard.

Top Management manually registers each staff account in the dashboard by
choosing their ADMIN-ID and password and selecting a role. Staff sign in with only
those two credentials. Use IDs in the format
6–40 letters, numbers, `.`, `_`, `@`, or `-`, starting with a letter or
number. The password must be at least 12 characters and include uppercase,
lowercase, a number, and a symbol. The member's password is
stored as a keyed hash. Personally provide the credentials to the verified
staff member through a private channel. Do not send credentials by email or
share them publicly.

If a staff member loses their credentials, they request help directly from Top
Management. After verifying the staff member's identity, Top Management enters
a replacement ADMIN-ID and PIN. This immediately invalidates the old PIN,
active sessions, and any pending sign-in challenges. The staff member signs in
with the new ADMIN-ID and PIN. Keep `ADMIN_SESSION_SECRET` configured so PIN
verification continues to work.
Top Management can also deactivate staff accounts from the staff panel. This
immediately revokes sessions, invalidates the account's PIN, and retains its
audit history. The last active Top Management
account and the currently signed-in account cannot be deactivated. Reactivation
requires issuing new credentials from the same panel.

Access is enforced on the server:

- Website Management can manage products and stock.
- Delivery Management can view paid orders and update delivery/tracking.
- Top Management can access all dashboard areas, export orders, and manage
  staff accounts and replace lost credentials.

Production requires HTTPS so the admin session cookie is secure.

The database does not seed a demo product catalog. Add real products, prices,
images, descriptions, and stock counts through the Top Management or Website
Management dashboard before launch. Product prices and availability are read
from PostgreSQL by both the storefront and the order service; do not enter
sample data as live catalog data.

## Paid-order email notifications

Top Management can configure SMTP host, port, TLS encryption, authentication, username, password, and sender in the dashboard. Encryption `true` uses implicit TLS/SSL (commonly port 465); authentication `true` sends the configured username and password. Set authentication `false` for relays that do not require credentials. The SMTP password is encrypted in PostgreSQL using `ADMIN_SESSION_SECRET` and is never returned to the browser. The legacy `SMTP_HOST`, `SMTP_PORT`, `SMTP_SECURE`, `SMTP_USER`, `SMTP_PASS`, and `SMTP_FROM` environment settings remain available as a fallback. SMTP port 587 normally uses `SMTP_SECURE=false`; implicit TLS commonly uses port 465 with `SMTP_SECURE=true`. Each newly confirmed paid order is emailed to the comma-separated destination recipients saved in the Delivery Addresses panel, with customer details, ordered items, and the fixed delivery destination. Email failures are logged and do not undo a verified payment.

Checkout requires customers to accept the Terms and Conditions and Privacy Policy. The accepted terms version and timestamp are stored with the order. The public About, Privacy Policy, and Terms and Conditions pages are `about.html`, `policy.html`, and `terms.html`; review and update their business and legal wording before launch.

## Checkout flow

1. The browser sends product IDs, quantities, and the delivery address to
   `POST /api/orders` with a checkout idempotency key. The server validates
   input and calculates prices and delivery itself; client-provided totals are
   never trusted. Retrying the same checkout request returns the existing
   order instead of creating duplicates.
2. The order is stored as pending in PostgreSQL. The browser navigates to the
   server-generated Ozow form at `/api/orders/:id/pay`; the server posts the
   signed request to Ozow's hosted payment page.
3. Ozow posts its notification to `POST /api/ozow/notify`. The server checks
   the SHA-512 hash, matches the reference and amount, then verifies the
   transaction against Ozow's `GetTransactionByReference` API using the
   server-only API key before updating the order.
4. Browser return pages query `GET /api/orders/:id` and display only the
   server-verified payment state. Redirects alone do not mark an order paid.

The payment API follows Ozow's published HTTP web-form integration and
notification guidance: <https://ozow.com/integrations>. Confirm the current
merchant integration settings and test/live credentials with Ozow before
launch. `OZOW_API_BASE_URL` can be set to Ozow's staging API host when that is
the host enabled for the merchant account.

## Before accepting live orders

- Add the business's real SKUs, ZAR prices, images, descriptions, and stock
  through the admin dashboard; review the delivery fee and free-delivery threshold.
- Use a production PostgreSQL service, HTTPS hosting, encrypted backups, and
  your platform's secret manager for credentials.
- Configure deployment health checks to use `/healthz` for process liveness
  and `/readyz` for database readiness.
- Add operational notifications/fulfillment and privacy/retention controls for
  customer address data.
- Verify the integration in Ozow test mode, including cancelled, failed,
  duplicate, delayed, and successful notifications, before enabling live mode.
