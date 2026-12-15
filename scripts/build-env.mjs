import fs from 'node:fs';

const url = process.env.NEXT_PUBLIC_SUPABASE_URL || process.env.SUPABASE_URL || '';
const anonKey = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY || process.env.SUPABASE_ANON_KEY || '';

let html = fs.readFileSync('index.html', 'utf8');
html = html
  .replace(/const DEFAULT_SUPABASE_URL = '.*?';/, `const DEFAULT_SUPABASE_URL = '${url}';`)
  .replace(/const DEFAULT_SUPABASE_ANON_KEY = '.*?';/, `const DEFAULT_SUPABASE_ANON_KEY = '${anonKey}';`);

fs.mkdirSync('dist', { recursive: true });
fs.writeFileSync('dist/index.html', html, 'utf8');
console.log('AnaHadir dist/index.html berhasil dibuild dengan kredensial Supabase.');