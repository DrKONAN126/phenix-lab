import assert from 'node:assert/strict';
import { readdir, readFile } from 'node:fs/promises';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = fileURLToPath(new URL('../', import.meta.url));
const html = await readFile(join(root, 'dist', 'index.html'), 'utf8');
const config = await readFile(join(root, 'dist', 'supabase-config.js'), 'utf8');
const schema = await readFile(join(root, 'supabase', 'schema.sql'), 'utf8');
const inlineScripts = [...html.matchAll(/<script(?:\s[^>]*)?>([\s\S]*?)<\/script>/gi)]
  .map(match => match[1].trim())
  .filter(Boolean);
assert.equal(inlineScripts.length, 1, 'Expected one application script');
assert.doesNotThrow(() => new Function(inlineScripts[0]), 'Application script must parse');

assert.match(html, /const IMPORTED_PATIENTS=\[\];/, 'Patient data must not be embedded in the app');
assert.doesNotMatch(html, /Comptes de démonstration|phenix2026|0504343117|KOFFI/, 'Demo credentials and sample patient details must not be present');
assert.doesNotMatch(html, /localStorage\.(getItem|setItem)\(['"]phenixlab_db/, 'Application data must not use per-browser storage');
assert.match(html, /signInWithPassword/, 'Shared authentication must use Supabase Auth');
assert.match(html, /emailRedirectTo:AUTH_REDIRECT_URL/, 'Signup confirmation must return to the published app URL');
assert.equal((html.match(/emailRedirectTo:AUTH_REDIRECT_URL/g) || []).length, 3, 'Both signup flows and confirmation resends must use the published app URL');
assert.match(html, /const AUTH_REDIRECT_URL='https:\/\/drkonan126\.github\.io\/phenix-lab\/'/);
assert.match(html, /auth\.resend\(\{type:'signup',email,options:\{emailRedirectTo:AUTH_REDIRECT_URL\}\}\)/, 'Users must be able to request a fresh confirmation link');
assert.match(html, /error_code/);
assert.match(html, /otp_expired/);
assert.match(html, /Renvoyer le lien de confirmation/);
assert.match(html, /onAuthStateChange\(\(event\)=>\{if\(event==='PASSWORD_RECOVERY'\)/, 'Password recovery links must be handled');
assert.match(html, /resetPasswordForEmail\(email,\{redirectTo:AUTH_REDIRECT_URL\}\)/, 'Users must be able to request password recovery');
assert.match(html, /updateUser\(\{password\}\)/, 'Recovery must save the new password');
assert.match(html, /id="passwordRecovery"/);
assert.match(html, /Mot de passe oublié/);
assert.match(html, /cabinet_records/, 'Shared records must be loaded and saved remotely');
assert.match(config, /https:\/\/phaqwidjauilgtdxenhr\.supabase\.co/);
assert.match(config, /sb_publishable_/);
assert.doesNotMatch(config, /(?:service_role|secret|password)\s*[:=]\s*['"]/i, 'Browser config must not contain a private key');
assert.match(schema, /alter table public\.cabinet_members enable row level security/i);
assert.match(schema, /alter table public\.cabinet_records enable row level security/i);
assert.match(schema, /cabinet_can_write/);
assert.match(schema, /phenix-attachments/);

async function walk(dir) {
  const entries = await readdir(dir, { withFileTypes: true });
  return (await Promise.all(entries.map(async entry => {
    const path = join(dir, entry.name);
    return entry.isDirectory() ? walk(path) : [path];
  }))).flat();
}
const files = await walk(root);
assert.ok(files.every(path => !/\.(xls|xlsx|csv|docx|bak)$/i.test(path)), 'Private workbooks and exports must not be in the package');
console.log('PASS: syntax, empty patient seed, auth/sync config, RLS, private attachments, and repository data hygiene');

