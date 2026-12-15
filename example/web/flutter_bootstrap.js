{{flutter_js}}
{{flutter_build_config}}

// No serviceWorkerSettings: Flutter's flutter_service_worker.js would be
// registered at scope "/" and replace upshot-service-worker.js, which the
// Upshot JS SDK registers there for web push (only one worker per scope).
_flutter.loader.load();
