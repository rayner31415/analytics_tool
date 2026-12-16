# Stage 1: Build Flutter Web release bundle
FROM ghcr.io/cirruslabs/flutter:stable AS build

ARG CORE_DJANGO_URL=/django/api
ARG ANALYTICS_FASTAPI_URL=/analytics

WORKDIR /src

COPY pubspec.yaml pubspec.lock ./
RUN flutter pub get

COPY . .

RUN flutter build web --release \
    --dart-define=CORE_DJANGO_URL=${CORE_DJANGO_URL} \
    --dart-define=ANALYTICS_FASTAPI_URL=${ANALYTICS_FASTAPI_URL}

# Stage 2: Serve static SPA + reverse proxy to Django and FastAPI
FROM nginx:1.27-alpine

COPY nginx.conf /etc/nginx/conf.d/default.conf
COPY --from=build /src/build/web /usr/share/nginx/html

EXPOSE 80

CMD ["nginx", "-g", "daemon off;"]

