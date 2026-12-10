#!/bin/sh
# Deploy the MyHealthTrackr API to Google Cloud Run, with its database on Neon.
#
# Usage (from the repository root):
#   deploy/cloud-run.sh setup          one-off: enable APIs, image repo, service account
#   deploy/cloud-run.sh secrets        copy JWT_SECRET, GEMINI_API_KEY and the Neon DATABASE_URL_UNPOOLED
#                                      from .env into Secret Manager (run again after changing one)
#   deploy/cloud-run.sh migrate-data   copy the local Docker database into an empty Neon database
#   deploy/cloud-run.sh deploy         build the image, push it and deploy a new revision
#   deploy/cloud-run.sh url            print the service's HTTPS URL
#
# Secrets are read from .env (gitignored) and never printed or committed.
# See CLOUD_SETUP.md for the account set-up that has to happen first.
set -eu

PROJECT_ID="${GCP_PROJECT_ID:-myhealthtrackr-c4d45}"
REGION="${GCP_REGION:-europe-west2}"
SERVICE="myhealthtrackr-api"
REPOSITORY="myhealthtrackr"
SERVICE_ACCOUNT_NAME="myhealthtrackr-api"
SERVICE_ACCOUNT="${SERVICE_ACCOUNT_NAME}@${PROJECT_ID}.iam.gserviceaccount.com"
IMAGE="${REGION}-docker.pkg.dev/${PROJECT_ID}/${REPOSITORY}/api"

cd "$(dirname "$0")/.."

gc() {
  gcloud --project "$PROJECT_ID" --quiet "$@"
}

# Reads one KEY=value line from .env without sourcing the file.
env_value() {
  value=$(grep -E "^$1=" .env 2>/dev/null | tail -n 1 | cut -d= -f2-)
  value=${value#\"}; value=${value%\"}
  value=${value#\'}; value=${value%\'}
  printf '%s' "$value"
}

require_env_value() {
  if [ -z "$(env_value "$1")" ]; then
    echo "$1 is missing from .env" >&2
    exit 1
  fi
}

# Neon hands out postgresql://... URLs; SQLAlchemy needs the psycopg driver named.
neon_sqlalchemy_url() {
  url=$(env_value DATABASE_URL_UNPOOLED)
  case "$url" in
    postgresql+psycopg://*) printf '%s' "$url" ;;
    postgresql://*) printf 'postgresql+psycopg://%s' "${url#postgresql://}" ;;
    postgres://*) printf 'postgresql+psycopg://%s' "${url#postgres://}" ;;
    *) echo "DATABASE_URL_UNPOOLED does not look like a Postgres URL" >&2; exit 1 ;;
  esac
}

# Adds a new secret version and destroys the older ones: the free tier
# covers 6 active secret versions per billing account.
put_secret() {
  name=$1
  if ! gc secrets describe "$name" >/dev/null 2>&1; then
    gc secrets create "$name" --replication-policy=automatic >/dev/null
  fi
  printf '%s' "$2" | gc secrets versions add "$name" --data-file=- >/dev/null
  latest=$(gc secrets versions list "$name" --filter='state=ENABLED' --sort-by='~createTime' --format='value(name)' | head -n 1)
  for version in $(gc secrets versions list "$name" --filter='state!=DESTROYED' --format='value(name)'); do
    if [ "$version" != "$latest" ]; then
      gc secrets versions destroy "$version" --secret="$name" >/dev/null
    fi
  done
  gc secrets add-iam-policy-binding "$name" \
    --member="serviceAccount:${SERVICE_ACCOUNT}" \
    --role=roles/secretmanager.secretAccessor >/dev/null
  echo "Stored secret $name (version $latest)"
}

cmd_setup() {
  gc services enable run.googleapis.com artifactregistry.googleapis.com secretmanager.googleapis.com
  if ! gc artifacts repositories describe "$REPOSITORY" --location="$REGION" >/dev/null 2>&1; then
    gc artifacts repositories create "$REPOSITORY" --location="$REGION" \
      --repository-format=docker --description="MyHealthTrackr API images"
  fi
  # Keep only the two newest images so storage stays inside the 0.5 GB free tier.
  policy=$(mktemp)
  cat > "$policy" <<'JSON'
[
  {"name": "keep-two-newest", "action": {"type": "Keep"}, "mostRecentVersions": {"keepCount": 2}},
  {"name": "delete-the-rest", "action": {"type": "Delete"}, "condition": {"tagState": "ANY"}}
]
JSON
  gc artifacts repositories set-cleanup-policies "$REPOSITORY" --location="$REGION" \
    --policy="$policy" --no-dry-run >/dev/null
  rm -f "$policy"
  if ! gc iam service-accounts describe "$SERVICE_ACCOUNT" >/dev/null 2>&1; then
    gc iam service-accounts create "$SERVICE_ACCOUNT_NAME" --display-name="MyHealthTrackr API (Cloud Run)"
  fi
  gcloud auth configure-docker "${REGION}-docker.pkg.dev" --quiet >/dev/null
  echo "Setup done."
}

cmd_secrets() {
  require_env_value JWT_SECRET
  require_env_value GEMINI_API_KEY
  require_env_value DATABASE_URL_UNPOOLED
  put_secret database-url "$(neon_sqlalchemy_url)"
  put_secret jwt-secret "$(env_value JWT_SECRET)"
  put_secret gemini-api-key "$(env_value GEMINI_API_KEY)"
}

cmd_migrate_data() {
  require_env_value DATABASE_URL_UNPOOLED
  neon_url=$(env_value DATABASE_URL_UNPOOLED)
  tables=$(docker run --rm postgres:16 psql "$neon_url" -tAc \
    "select count(*) from information_schema.tables where table_schema = 'public'")
  if [ "$tables" != "0" ]; then
    echo "The Neon database already has $tables tables; refusing to overwrite it." >&2
    exit 1
  fi
  mkdir -p backups
  dump="backups/to-neon-$(date +%Y%m%d-%H%M%S).sql"
  docker compose exec -T db sh -c \
    'pg_dump -U "$POSTGRES_USER" -d "$POSTGRES_DB" --no-owner --no-acl' > "$dump"
  echo "Local database dumped to $dump"
  docker run --rm -i postgres:16 psql "$neon_url" -v ON_ERROR_STOP=1 --single-transaction -q -o /dev/null < "$dump"
  echo "Restored into Neon. Row counts there:"
  docker run --rm postgres:16 psql "$neon_url" -tAc \
    "select (select count(*) from \"User\") as users, (select count(*) from food_logs) as food_logs, (select version_num from alembic_version) as migration"
}

cmd_deploy() {
  require_env_value FIREBASE_PROJECT_ID
  tag="${IMAGE}:$(git rev-parse --short HEAD)-$(date +%Y%m%d%H%M%S)"
  docker buildx build --platform linux/amd64 --tag "$tag" --push api
  gc run deploy "$SERVICE" \
    --image="$tag" \
    --region="$REGION" \
    --service-account="$SERVICE_ACCOUNT" \
    --allow-unauthenticated \
    --no-invoker-iam-check \
    --min-instances=0 \
    --max-instances=1 \
    --cpu=1 \
    --memory=512Mi \
    --concurrency=40 \
    --timeout=60 \
    --cpu-throttling \
    --set-env-vars="FIREBASE_PROJECT_ID=$(env_value FIREBASE_PROJECT_ID),JWT_ALGORITHM=HS256,GEMINI_MODEL=$(env_value GEMINI_MODEL | grep . || echo gemini-2.5-flash)" \
    --set-secrets="DATABASE_URL=database-url:latest,JWT_SECRET=jwt-secret:latest,GEMINI_API_KEY=gemini-api-key:latest"
  cmd_url
}

cmd_url() {
  gc run services describe "$SERVICE" --region="$REGION" --format='value(status.url)'
}

case "${1:-}" in
  setup) cmd_setup ;;
  secrets) cmd_secrets ;;
  migrate-data) cmd_migrate_data ;;
  deploy) cmd_deploy ;;
  url) cmd_url ;;
  *) sed -n '2,13p' "$0"; exit 1 ;;
esac
