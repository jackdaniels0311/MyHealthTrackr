# MyHealthTrackr

MyHealthTrackr is a full-stack health and nutrition tracking application built as a final-year project. It provides a mobile experience for recording meals, monitoring weight, setting nutrition goals, and receiving personalised meal recommendations.

## Features

- Secure account registration and JWT-based sign-in with refresh tokens
- Personal health profiles, weight goals, calorie targets, macronutrients, and hydration recommendations
- Daily food diary with meal and food-item logging
- Food search and barcode scanning using the Open Food Facts API, plus UK generic foods from McCance and Widdowson's CoFID dataset (contains public sector information licensed under the Open Government Licence v3.0)
- Nutrition label scanning with Google Gemini for products whose barcode isn't found, saved for the next scan
- Saved meals that can be reused and logged quickly
- Weight-history tracking with progress charts
- Personalised AI-generated meal recommendations using Google Gemini
- Meal logging from a photo or a sentence, estimated by Google Gemini and checked before saving
- REST API with validation, user-scoped access control, health checks, and automatic API documentation
- Docker-based deployment with PostgreSQL and Caddy HTTPS reverse proxy support

## Technology Stack

**Mobile application**

- Flutter and Dart
- Material 3 UI
- `fl_chart` for progress visualisation
- `mobile_scanner` for barcode scanning
- Secure token storage with `flutter_secure_storage`

**Backend**

- Python and FastAPI
- PostgreSQL with SQLAlchemy
- Alembic database migrations
- Pydantic request and response validation
- Firebase Authentication (email/password and Google), exchanged for API JWTs
- Open Food Facts and Google Gemini integrations

**Infrastructure**

- Docker and Docker Compose
- Caddy for reverse proxying and automatic HTTPS

## Project Structure

```text
.
├── api/                         # FastAPI backend, database models, services, and migrations
├── myhealthtrackr_application/  # Flutter mobile application
├── docker-compose.yml            # PostgreSQL, API, and Caddy services
├── Caddyfile                    # HTTPS reverse-proxy configuration
└── .env.example                 # Environment variable template
```

## Getting Started

### Prerequisites

- Flutter SDK 3.10 or later
- Docker Desktop or Docker Engine with Docker Compose
- A Google Gemini API key for AI meal recommendations, meal estimates and label scanning
- A public domain and DNS record if HTTPS deployment is required

### Configure the backend

1. Copy the environment template:

   ```bash
   cp .env.example .env
   ```

2. Update `.env` with a strong database password, a random `JWT_SECRET`, and your Gemini API key:

   ```env
   POSTGRES_PASSWORD=replace_with_a_strong_password
   JWT_SECRET=replace_with_a_random_secret_at_least_32_characters_long
   GEMINI_API_KEY=your_gemini_api_key
   FIREBASE_PROJECT_ID=your_firebase_project_id
   ```

   Sign-in needs a Firebase project. See [FIREBASE_SETUP.md](FIREBASE_SETUP.md).

3. Start the database and API services:

   ```bash
   docker compose up -d --build db api
   ```

4. Apply database migrations:

   ```bash
   docker compose exec api alembic upgrade head
   ```

The API is available locally at `http://127.0.0.1:8000`. FastAPI's interactive documentation is available at `/docs`.

### Run the Flutter application

Install dependencies and launch the app:

```bash
cd myhealthtrackr_application
flutter pub get
flutter run --dart-define=API_BASE_URL=http://127.0.0.1:8000
```

For an Android emulator, use `http://10.0.2.2:8000` instead of `127.0.0.1` to reach an API running on the host machine.

For a production or HTTPS deployment, provide the public API URL:

```bash
flutter run --dart-define=API_BASE_URL=https://your-domain.example.com
```

Release builds require an HTTPS API URL to protect authentication traffic.

### Run the complete HTTPS deployment

Set `DOMAIN` in `.env` to a domain that points to the server, then run:

```bash
docker compose up -d --build
```

Caddy handles HTTPS certificates and forwards secure traffic to the internal FastAPI service. Ports `80` and `443` must be available on the server.

## Testing

The API tests need Python 3.11 and fail (rather than skip) if a dependency is missing. They use an in-memory SQLite database and never call Gemini or Open Food Facts:

```bash
cd api
pip install -r requirements-dev.txt
python -m unittest discover -s tests
```

Without a local Python 3.11, run them in the API image instead:

```bash
docker run --rm -v "$PWD/api":/app -w /app --entrypoint sh fyp-api \
  -c "pip install -q -r requirements-dev.txt && python -m unittest discover -s tests"
```

GitHub Actions runs the API tests, `flutter analyze` and `flutter test` on every push and pull request (`.github/workflows/ci.yml`).

Run the Flutter tests:

```bash
cd myhealthtrackr_application
flutter test
```

## Security Notes

- Never commit `.env` or real API keys to source control.
- Use a unique, randomly generated `JWT_SECRET` in every environment.
- Keep PostgreSQL private and expose only the API or HTTPS reverse proxy.
- Use HTTPS for release builds and deployed authentication traffic.
- Login, token refresh, sign-up and meal plan generation are rate limited in memory (`api/app/core/rate_limit.py`). Login allows 10 attempts a minute per client and 20 per 15 minutes per email; meal plans allow 5 per 10 minutes and 30 a day per user. Override with `RATE_LIMIT_*` environment variables (for example `RATE_LIMIT_MEAL_PLAN_DAILY=50/86400`), or set `RATE_LIMIT_ENABLED=false`.

## Project Status

MyHealthTrackr is an academic final-year project and is under active development. Features, API contracts, and deployment configuration may continue to evolve.
