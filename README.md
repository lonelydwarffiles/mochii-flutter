# Mochii Camera Suite

Flutter frontend for the existing Camera-Site Python backend, targeting Web and Android.

## Features
- Material 3 dashboard with a dark, glassmorphism-inspired UI
- Live camera roster powered by `GET /api/stream-status` and authenticated `GET /api/my-cameras`
- Optional handler activity rail powered by `WS /ws/handler`
- Embedded stream surface that points at the backend player path (`/stream.html`)
- Graceful preview mode when the backend is unavailable

## Local development
Use Flutter directly or the same container image used in this PR:

```bash
docker run --rm -v "$PWD":/work -w /work ghcr.io/cirruslabs/flutter:stable flutter pub get
docker run --rm -v "$PWD":/work -w /work ghcr.io/cirruslabs/flutter:stable flutter run -d web-server --web-hostname 0.0.0.0 --dart-define=BACKEND_URL=http://localhost:8000
```

You can also override the stream player origin separately:

```bash
--dart-define=STREAM_BASE_URL=http://localhost:1984
```

## Validation
```bash
docker run --rm -v "$PWD":/work -w /work ghcr.io/cirruslabs/flutter:stable flutter analyze
docker run --rm -v "$PWD":/work -w /work ghcr.io/cirruslabs/flutter:stable flutter test
docker run --rm -v "$PWD":/work -w /work ghcr.io/cirruslabs/flutter:stable flutter build web
```

## Docker
Build the web bundle first, then package it with nginx:

```bash
docker run --rm -v "$PWD":/work -w /work ghcr.io/cirruslabs/flutter:stable flutter build web
docker build -t mochii-camera-suite-web .
```
