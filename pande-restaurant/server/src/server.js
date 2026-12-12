import 'dotenv/config';
import express from 'express';
import cors from 'cors';
import helmet from 'helmet';
import rateLimit from 'express-rate-limit';
import { createServer } from 'node:http';
import { Server } from 'socket.io';
import { createClient } from '@supabase/supabase-js';
import { randomBytes, createHash } from 'node:crypto';
import QRCode from 'qrcode';

const app = express();
const httpServer = createServer(app);
const port = Number(process.env.PORT || 4000);
const allowedOrigins = (process.env.CLIENT_ORIGIN || 'http://localhost:5173')
  .split(',').map((origin) => origin.trim()).filter(Boolean);
const isProduction = process.env.NODE_ENV === 'production';

const supabaseUrl = process.env.SUPABASE_URL;
const serviceKey = process.env.SUPABASE_SERVICE_ROLE_KEY;
const anonKey = process.env.SUPABASE_ANON_KEY;
const supabaseAdmin = supabaseUrl && serviceKey
  ? createClient(supabaseUrl, serviceKey, { auth: { autoRefreshToken: false, persistSession: false } })
  : null;
const supabaseAuth = supabaseUrl && anonKey
  ? createClient(supabaseUrl, anonKey, { auth: { autoRefreshToken: false, persistSession: false } })
  : null;

app.disable('x-powered-by');
app.use(helmet());
app.use(cors({
  origin(origin, callback) {
    if (!origin || allowedOrigins.includes(origin)) return callback(null, true);
    return callback(new Error('Origin not allowed by CORS'));
  },
  credentials: true
}));
app.use(express.json({ limit: '100kb' }));
app.use('/api/', rateLimit({ windowMs: 60_000, limit: 120, standardHeaders: 'draft-7', legacyHeaders: false }));
app.use('/api/public/orders', rateLimit({ windowMs: 60_000, limit: 12, standardHeaders: 'draft-7', legacyHeaders: false }));

const api = express.Router();
const hashToken = (token) => createHash('sha256').update(token).digest('hex');
const fail = (res, status, message) => res.status(status).json({ error: message });

api.get('/health', (_req, res) => res.json({ status: 'ok', service: 'pande-restaurant-api', environment: process.env.NODE_ENV || 'development' }));
api.get('/ready', (_req, res) => {
  const configured = Boolean(supabaseAdmin && supabaseAuth);
  res.status(configured ? 200 : 503).json({ status: configured ? 'ready' : 'configuration_required', databaseConfigured: configured });
});

// Public restaurant details and active catalogue. No private table token data is returned.
api.get('/public/restaurants/:slug', async (req, res) => {
  if (!supabaseAdmin) return fail(res, 503, 'Database is not configured');
  const { data, error } = await supabaseAdmin.from('restaurants')
    .select('id,name,slug,address,phone,currency,timezone')
    .eq('slug', req.params.slug).eq('is_active', true).maybeSingle();
  if (error) return fail(res, 500, 'Could not load restaurant');
  if (!data) return fail(res, 404, 'Restaurant not found');
  const [categories, items] = await Promise.all([
    supabaseAdmin.from('menu_categories').select('id,name,sort_order').eq('restaurant_id', data.id).eq('is_active', true).order('sort_order'),
    supabaseAdmin.from('menu_items').select('id,category_id,name,description,image_path,price_paisa,is_vegetarian,preparation_minutes').eq('restaurant_id', data.id).eq('is_available', true).order('sort_order')
  ]);
  if (categories.error || items.error) return fail(res, 500, 'Could not load menu');
  return res.json({ restaurant: data, categories: categories.data, items: items.data });
});

// QR token resolver. Only a hash is stored in the database; raw tokens are never persisted.
api.get('/public/table/:token', async (req, res) => {
  if (!supabaseAdmin) return fail(res, 503, 'Database is not configured');
  if (!/^[a-f0-9]{64}$/i.test(req.params.token)) return fail(res, 404, 'Table QR not found');
  const { data, error } = await supabaseAdmin.from('restaurant_tables')
    .select('id,table_number,display_name,restaurant_id,restaurants!inner(name,slug,currency,timezone)')
    .eq('qr_token_hash', hashToken(req.params.token)).eq('is_active', true).maybeSingle();
  if (error || !data) return fail(res, 404, 'Table QR not found or inactive');
  return res.json({ table: { id: data.id, table_number: data.table_number, display_name: data.display_name }, restaurant: data.restaurants });
});

async function requireStaff(req, res, next) {
  if (!supabaseAdmin || !supabaseAuth) return fail(res, 503, 'Database authentication is not configured');
  const header = req.headers.authorization || '';
  const token = header.startsWith('Bearer ') ? header.slice(7) : '';
  if (!token) return fail(res, 401, 'Authentication required');
  const { data: authData, error: authError } = await supabaseAuth.auth.getUser(token);
  if (authError || !authData.user) return fail(res, 401, 'Invalid or expired session');
  const { data: roles, error: roleError } = await supabaseAdmin.from('user_roles')
    .select('role,restaurant_id').eq('user_id', authData.user.id);
  if (roleError || !roles?.length) return fail(res, 403, 'Staff role required');
  req.staff = { user: authData.user, roles };
  next();
}

// Owner/manager creates a table. Raw token is returned once for the QR image; only its hash is stored.
api.post('/admin/tables', requireStaff, async (req, res) => {
  const { restaurantId, tableNumber, displayName } = req.body || {};
  if (!restaurantId || !tableNumber || typeof tableNumber !== 'string' || tableNumber.length > 32) {
    return fail(res, 400, 'restaurantId and a tableNumber (max 32 characters) are required');
  }
  const permitted = req.staff.roles.some((r) => r.restaurant_id === restaurantId && ['super_admin', 'owner', 'manager'].includes(r.role));
  if (!permitted) return fail(res, 403, 'You cannot manage tables for this restaurant');
  const rawToken = randomBytes(32).toString('hex');
  const { data, error } = await supabaseAdmin.from('restaurant_tables').insert({
    restaurant_id: restaurantId,
    table_number: tableNumber.trim(),
    display_name: typeof displayName === 'string' ? displayName.trim().slice(0, 80) : null,
    qr_token_hash: hashToken(rawToken)
  }).select('id,table_number,display_name').single();
  if (error) return fail(res, error.code === '23505' ? 409 : 500, error.code === '23505' ? 'Table number already exists' : 'Could not create table');
  const frontendUrl = (process.env.PUBLIC_APP_URL || allowedOrigins[0]).replace(/\/$/, '');
  const qrUrl = `${frontendUrl}/t/${rawToken}`;
  try {
    const qrDataUrl = await QRCode.toDataURL(qrUrl, { errorCorrectionLevel: 'H', margin: 2, width: 480 });
    return res.status(201).json({ table: data, qrUrl, qrDataUrl, token: rawToken });
  } catch {
    return res.status(201).json({ table: data, qrUrl, token: rawToken, warning: 'QR image generation failed; encode qrUrl manually' });
  }
});

app.use('/api', api);
app.use((err, _req, res, _next) => {
  if (err.message === 'Origin not allowed by CORS') return fail(res, 403, err.message);
  console.error(err);
  return fail(res, 500, 'Internal server error');
});

const io = new Server(httpServer, {
  cors: { origin: allowedOrigins, methods: ['GET', 'POST'], credentials: true }
});
io.on('connection', (socket) => {
  socket.emit('system:connected', { message: 'Connected to Pande Restaurant API' });
});

httpServer.listen(port, () => console.log(`Pande Restaurant API listening on ${port}`));
