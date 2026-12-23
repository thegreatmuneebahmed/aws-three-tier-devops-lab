#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ ${SMOKE_FROM_CONTAINER:-0} == 1 ]]; then
    docker compose exec -T web wget -qO- http://127.0.0.1:8080/ready | grep -F '"status":"ready"'
    docker compose port web 8080 | grep -Ex '127\.0\.0\.1:[1-9][0-9]*'
else
    url="http://127.0.0.1:${DEMO_PORT:-8088}"
    curl --fail --silent --show-error --retry 12 --retry-connrefused "$url/ready" | grep -F '"status":"ready"'
fi
docker compose exec -T app python -m unittest -v
db_ip="$(docker inspect --format '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' "$(docker compose ps -q db)")"
test -n "$db_ip"
docker compose exec -T web sh -ec 'wget -qO- http://app:8080/health | grep -F "\"status\":\"ok\""; ! getent hosts db; nc -z -w 2 app 8080; ! timeout 4 nc -z -w 2 "$1" 5432' sh "$db_ip"
for service in app db; do
    bindings="$(docker inspect --format '{{len .HostConfig.PortBindings}}' "$(docker compose ps -q "$service")")"
    test "$bindings" = 0
done
