# Pande Restaurant – Deployment-ready foundation

This repository is the deployable foundation for the Pande Restaurant QR ordering platform.

## What is included now

- React + Vite frontend with API/database readiness indicators
- Express API with production CORS allow-list, Helmet security headers and rate limiting
- Supabase server/client configuration
- Health endpoints: `/api/health` and `/api/ready`
- Public restaurant/menu read endpoint: `GET /api/public/restaurants/:slug`
- Table QR token resolver: `GET /api/public/table/:token`
- Authenticated owner/manager table creation endpoint: `POST /api/admin/tables`
- QR image generation; only a SHA-256 token hash is stored in the database
- Supabase SQL schema, RLS policies, storage bucket and seed data
- Vercel SPA rewrite configuration and Render Blueprint

Not yet implemented: full customer cart/checkout, order creation, KDS workflows, staff screens, payment provider verification, WhatsApp messages, inventory consumption and review submission. Do not advertise these as live until later stages are completed and tested.

## Stack

- Frontend: React 18 + Vite
- API: Node.js 20+ + Express + Socket.IO
- Database/Auth/Storage: Supabase
- Frontend hosting: Vercel
- API hosting: Render
- Currency/timezone defaults: NPR / Asia-Kathmandu

## A. Create and configure Supabase

1. Create a new project at https://supabase.com/dashboard.
2. Open **SQL Editor**.
3. Run `supabase/schema.sql` once on this new project.
4. Run `supabase/seed.sql`.
5. Open **Project Settings → API** and copy:
   - Project URL
   - anon/publishable key
   - service_role/secret key (server only)
6. In **Authentication → Users**, create your owner user.
7. Copy the user's UUID and run this SQL, replacing both placeholders:

```sql
insert into public.profiles (id, full_name, email)
values ('OWNER-AUTH-USER-UUID', 'Restaurant Owner', 'owner@example.com')
on conflict (id) do update set full_name = excluded.full_name, email = excluded.email;

insert into public.user_roles (user_id, restaurant_id, role)
select 'OWNER-AUTH-USER-UUID', id, 'owner'::public.app_role
from public.restaurants where slug = 'pande-restaurant'
on conflict (user_id, restaurant_id, role) do nothing;
```

Keep the service role key private. Never put it in a `VITE_` variable, browser code, Git, screenshots or public issue reports.

## B. Run locally

Requirements: Node.js 20+ and npm.

Terminal 1:

```bash
cd server
cp .env.example .env
npm install
npm run dev
```

Terminal 2:

```bash
cd client
cp .env.example .env
npm install
npm run dev
```

Set values in `server/.env`:

```env
NODE_ENV=development
PORT=4000
CLIENT_ORIGIN=http://localhost:5173
PUBLIC_APP_URL=http://localhost:5173
SUPABASE_URL=https://YOUR_PROJECT_ID.supabase.co
SUPABASE_ANON_KEY=YOUR_SUPABASE_ANON_KEY
SUPABASE_SERVICE_ROLE_KEY=YOUR_PRIVATE_SERVICE_ROLE_KEY
```

Set values in `client/.env`:

```env
VITE_SUPABASE_URL=https://YOUR_PROJECT_ID.supabase.co
VITE_SUPABASE_ANON_KEY=YOUR_SUPABASE_ANON_KEY
VITE_API_BASE_URL=http://localhost:4000/api
```

Check:

- Frontend: http://localhost:5173
- API health: http://localhost:4000/api/health
- API readiness: http://localhost:4000/api/ready

`/api/ready` should return HTTP 200 and `{"status":"ready","databaseConfigured":true}` after the server credentials are set.

## C. Deploy backend to Render

1. Push the project folder to a GitHub repository.
2. In Render, choose **New → Blueprint** and connect the repository. Render reads `render.yaml`.
3. The API service uses `server/` as its root directory.
4. In Render → service → Environment, set:
   - `CLIENT_ORIGIN` = your deployed Vercel origin, e.g. `https://pande-restaurant.vercel.app` (no trailing slash)
   - `PUBLIC_APP_URL` = same Vercel origin
   - `SUPABASE_URL` = Supabase Project URL
   - `SUPABASE_ANON_KEY` = Supabase anon/publishable key
   - `SUPABASE_SERVICE_ROLE_KEY` = private service role key
   - `NODE_ENV` = `production`
5. Deploy. Render health check uses `/api/health`.
6. Test `https://YOUR-RENDER-SERVICE.onrender.com/api/health` and `/api/ready`.

Free Render instances may sleep when idle and can have cold starts. Confirm current plan availability and limits in Render before relying on it for live restaurant service.

## D. Deploy frontend to Vercel

1. In Vercel, choose **Add New → Project** and import the GitHub repository.
2. Set **Root Directory** to `client`.
3. Framework preset: Vite.
4. Build command: `npm run build`.
5. Output directory: `dist`.
6. Add environment variables:
   - `VITE_SUPABASE_URL` = Supabase Project URL
   - `VITE_SUPABASE_ANON_KEY` = Supabase anon/publishable key
   - `VITE_API_BASE_URL` = `https://YOUR-RENDER-SERVICE.onrender.com/api`
7. Deploy.
8. Copy the final Vercel domain and set it as `CLIENT_ORIGIN` and `PUBLIC_APP_URL` in Render, then redeploy the API.

`client/vercel.json` includes an SPA fallback so React routes can load on refresh.

## E. Verify deployment

1. Open the Vercel URL. API status should show `online`.
2. Database should show `configured` when Render's `/api/ready` endpoint is healthy.
3. Visit the Render `/api/health` URL directly.
4. Visit `/api/public/restaurants/pande-restaurant` on the API. It should return restaurant information and the seeded categories (items initially empty).
5. Confirm that the browser network panel has no CORS errors.
6. Confirm that no service-role key appears in frontend source or browser network requests.

## F. Create a table QR (API)

Sign in using Supabase Auth in a future staff UI, then call the endpoint with the user's access token:

```bash
curl -X POST "https://YOUR-RENDER-SERVICE.onrender.com/api/admin/tables" \
  -H "Authorization: Bearer YOUR_SUPABASE_ACCESS_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"restaurantId":"YOUR_RESTAURANT_UUID","tableNumber":"01","displayName":"Table 01"}'
```

The endpoint returns a QR data URL and raw token once. Store/print the QR image securely. The database stores only the token hash. The table resolver endpoint accepts the raw token at `/api/public/table/:token`.

Note: QR currently resolves the table but customer ordering UI is a later stage. The generated URL opens the SPA; the `/t/:token` customer flow will be wired in Stage 2.

## Security and operational notes

- RLS is enabled on application tables. Anonymous users cannot read table token hashes or staff/order/payment data.
- Table creation checks the signed-in Supabase user and owner/manager role.
- Public order creation is not enabled yet. Stage 2/3 will add a server-validated order endpoint that re-reads current menu prices and calculates totals server-side.
- Payment status must only be updated after provider-side verification.
- `wifi_password` is currently stored in restaurant settings. Before enabling customer Wi-Fi display, move this secret to a separate server-managed setting or store it encrypted; do not expose all settings via public API.
- Add a custom domain, backups, monitoring and a paid always-on API plan before high-volume production use.
- Free-tier services have quotas, sleep/inactivity rules and no uptime guarantee. Review provider terms and limits.

## Stage 1/Deployment scope

This codebase can be built and deployed as a secure application foundation. It is not yet the complete restaurant point-of-sale system. Complete Stages 2–8 and run end-to-end tests before using it to accept real customer orders or payments.
