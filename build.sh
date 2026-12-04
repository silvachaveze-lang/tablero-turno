#!/usr/bin/env sh
# Build para Render (sitio estático): copia la app a public/ y genera config.js
# con las variables de entorno SUPABASE_URL y SUPABASE_KEY.
set -e
if [ -z "$SUPABASE_URL" ] || [ -z "$SUPABASE_KEY" ]; then
  echo "Faltan las variables SUPABASE_URL y/o SUPABASE_KEY" >&2
  exit 1
fi
rm -rf public && mkdir -p public
cp index.html public/index.html
printf 'window.APP_CONFIG = { url: "%s", key: "%s" };\n' "$SUPABASE_URL" "$SUPABASE_KEY" > public/config.js
echo "Build listo en public/"
