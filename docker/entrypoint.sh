#!/bin/sh
set -eu

cat << "EOL"
-------------------------------------
       ______              ___
      / ____/__  _________/ (_)_  ______ ___
     / /_  / _ \/ ___/ __  / / / / / __ `__ \
    / __/ /  __/ /  / /_/ / / /_/ / / / / / /
   /_/    \___/_/   \__,_/_/\__,_/_/ /_/ /_/

      _____
     / ___/___  ______   _____  _____
     \__ \/ _ \/ ___/ | / / _ \/ ___/
    ___/ /  __/ /   | |/ /  __/ /
   /____/\___/_/    |___/\___/_/
Brought to you by ferdium.org
EOL

DATA_DIR="${DATA_DIR:-/data}"

if [ ! -d "${DATA_DIR}" ]; then
    mkdir -p "${DATA_DIR}"
fi

if [ ! -w "${DATA_DIR}" ]; then
    echo "**** ERROR: ${DATA_DIR} is not writable by UID $(id -u). The /data volume must be owned by UID 1000 (for example: chown -R 1000:1000 <host data dir>) ****" >&2
    exit 1
fi

export HOME=/tmp/ferdium-home
mkdir -p /tmp/ferdium-home /tmp/ferdium-server/uploads /tmp/ferdium-server/recipe /tmp/ferdium-server/sessions

# Update recipes from official git repository

# We need to set NODE_ENV to development to install devDependencies
SAVE_NODE_ENV="${NODE_ENV:-}"
NODE_ENV=development

RECIPES_DIR="/app/build/recipes"
git config --global --add safe.directory "${RECIPES_DIR}"

if [ ! -d "${RECIPES_DIR}/.git" ]; then
    echo '**** Generating recipes for first run ****'
    git clone --depth 1 --branch main https://github.com/ferdium/ferdium-recipes.git "${RECIPES_DIR}"
else
    echo '**** Updating recipes ****'
    cd "${RECIPES_DIR}"
    git pull --rebase --autostash
    cd /app
fi

cd "${RECIPES_DIR}"
CI=true pnpm install --store-dir /tmp/pnpm-store
pnpm package
cd /app

# Restore NODE_ENV
if [ -n "${SAVE_NODE_ENV}" ]; then
    NODE_ENV="${SAVE_NODE_ENV}"
else
    unset NODE_ENV
fi

key_file="${DATA_DIR}/FERDIUM_APP_KEY.txt"

print_app_key_message() {
    app_key=$1
    printf '**** App key is %s. ' "${app_key}"
    printf 'You can modify `%s` to update the app key ****\n' "${key_file}"
}

generate_app_key() {
    node -e 'const crypto = require("node:crypto"); const key = crypto.randomBytes(25).toString("base64").replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, ""); process.stdout.write(key.slice(0, 32));'
}

# Create APP key if needed
if [ -n "${APP_KEY:-}" ]; then
    print_app_key_message "${APP_KEY}"
elif [ -f "${key_file}" ]; then
    APP_KEY=$(cat "${key_file}")
    print_app_key_message "${APP_KEY}"
else
    echo '**** Generating Ferdium-server app key for first run ****'
    APP_KEY=$(generate_app_key)
    umask 077
    printf '%s\n' "${APP_KEY}" > "${key_file}"
    print_app_key_message "${APP_KEY}"
fi
export APP_KEY

# -------------------------------------
# Create JWT public/private keys if needed

# Check if JWT_USE_PEM is true
if [ "${JWT_USE_PEM:-false}" = "true" ]; then
  # Define file paths for public and private keys
  publicKeyFile="${DATA_DIR}/FERDIUM_JWT_PUBLIC_KEY.pem"
  privateKeyFile="${DATA_DIR}/FERDIUM_JWT_PRIVATE_KEY.pem"
  # Check if public and private key files exist
  if [ ! -f "$publicKeyFile" ] || [ ! -f "$privateKeyFile" ]; then
      echo "Generating public and private keys..."

      # Use Node.js to generate the keys
      rm -f "${DATA_DIR}/public.pem" "${DATA_DIR}/private.pem"
      (cd /app/build && node ace jwt:generate-keys "${DATA_DIR}")
      mv "${DATA_DIR}/public.pem" "${publicKeyFile}"
      mv "${DATA_DIR}/private.pem" "${privateKeyFile}"

      echo "Public and private keys generated successfully."
  else
      echo "Using existing public and private keys."
  fi
  JWT_PUBLIC_KEY=$(cat "${publicKeyFile}")
  JWT_PRIVATE_KEY=$(cat "${privateKeyFile}")
  export JWT_PUBLIC_KEY
  export JWT_PRIVATE_KEY
else
    echo "JWT_USE_PEM is not set to true. Skipping JWT certificate generation."
fi
# End of JWT public/private keys
# -------------------------------------

# Run the script to migrate from AdonisJS v4 to v5
sh /app/scripts/adonisjs-4-to-5.sh

cd /app/build
node ace migration:run --force

exec node server.js
