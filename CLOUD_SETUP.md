# Hosting the API on Google Cloud Run and Neon

The API runs on Google Cloud Run (London, `europe-west2`) and its PostgreSQL
database on Neon's free plan (AWS London). Both scale to zero when idle, so the
first request after a quiet spell takes a few seconds (a cold start).

The local Docker setup in `docker-compose.yml` still works for development.

## Free-tier limits (checked 2026-12-10)

| Service | Free each month | How this setup stays inside it |
| --- | --- | --- |
| Cloud Run (request-based billing) | 2 million requests, 180,000 vCPU-seconds, 360,000 GiB-seconds, applied as a spending discount in any region | `--min-instances=0`, `--max-instances=1`, 1 vCPU, 512 MiB, CPU only while handling a request |
| Artifact Registry | 0.5 GB of storage per billing account | A cleanup policy keeps only the two newest images |
| Secret Manager | 6 active secret versions, 10,000 accesses | 3 secrets; `deploy/cloud-run.sh secrets` destroys old versions |
| Neon Free | 100 CU-hours of compute and 1 GB of storage per project; never billed | Compute suspends after 5 idle minutes |

Images are built on the Mac with Docker, so Cloud Build and Cloud Storage are
not used. A budget alert on the billing account warns by email if anything
starts to cost money. Sources: [Cloud Run pricing](https://cloud.google.com/run/pricing),
[Neon plans](https://neon.com/docs/introduction/free-plan),
[Secret Manager pricing](https://cloud.google.com/secret-manager/pricing),
[Artifact Registry pricing](https://cloud.google.com/artifact-registry/pricing).

## One-off account set-up (done by hand)

1. **Neon.** The project is `lingering-sunset-58786806` (Postgres 18, AWS
   London). Install the Neon CLI (`brew install node`, `npm i -g neon@latest`),
   run `neon login`, then link the repo with
   `neon init -y --agent claude-code --org-id org-morning-darkness-51252386 --project-id lingering-sunset-58786806 --no-config`.
   That writes `DATABASE_URL` (pooled) and `DATABASE_URL_UNPOOLED` (direct)
   into `.env`; the deploy script uses the direct one. Docker Compose ignores
   them, so local development still uses the local database.
2. **Google Cloud billing.** At <https://console.cloud.google.com/billing>,
   signed in as the myhealthtrackr account, create a billing account (this asks
   for a card) and link it to the project `myhealthtrackr-c4d45`. Firebase then
   shows the project on the Blaze plan; Firebase Auth stays free.
3. **Budget alert.** In Billing, open **Budgets & alerts**, then **Create
   budget**: all projects, amount £1, alert thresholds at 50%, 90% and 100% of
   actual spend, emailed to billing admins. A budget only warns; the
   `--max-instances=1` limit is what keeps usage small.
4. **Google Cloud CLI.** `brew install --cask gcloud-cli`, then
   `gcloud auth login` and pick the myhealthtrackr account.

## Deploying

```bash
deploy/cloud-run.sh setup          # once
deploy/cloud-run.sh secrets        # once, and after changing a secret in .env
deploy/cloud-run.sh migrate-data   # once, into the empty Neon database
deploy/cloud-run.sh deploy         # every time the API changes
```

Migrations run when the container starts, as they do locally. Logs are in the
Cloud Console under Cloud Run, `myhealthtrackr-api`, **Logs**.

The service URL is <https://myhealthtrackr-api-266810427216.europe-west2.run.app>,
set as the app's production URL in
`myhealthtrackr_application/lib/config/app_config.dart`. iOS builds use it by
default; pass `--dart-define=API_BASE_URL=http://127.0.0.1:8000` to use the
local Docker API instead.

The service is deployed with `--no-invoker-iam-check`. Without it, Cloud Run
tries to verify the app's own `Authorization: Bearer` JWT as a Google token and
rejects the request before it reaches the API. The API does its own auth.
