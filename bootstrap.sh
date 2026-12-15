#!/bin/sh -eu
cd "$(dirname "$0")"
dc() { docker compose "$@"; }
fj() { dc exec -T -u git forgejo forgejo "$@"; }

if [ "$#" = 1 ] && [ "$1" = restore ]; then
    volumes=$(docker volume ls -q)
    [ -z "$volumes" ] || { echo 'Restore needs an empty Docker host.' >&2; exit 1; }
    dc run --rm -v /var/lib/docker/volumes:/restore restic --no-lock restore latest:/var/lib/docker/volumes --tag paused --target /restore
    exec docker compose up -d --wait forgejo runner caddy
fi
[ "$#" = 0 ] || { echo "Usage: $0 [restore]" >&2; exit 1; }

# Initialize the volume once. Replacing the key would lose every Actions secret.
dc run --rm -T forgejo sh -se <<'SETUP'
    test ! -e /data/gitea/conf/app.ini || { echo "Already installed." >&2; exit 1; }
    key=$(su-exec git forgejo generate secret SECRET_KEY)
    SECRET_KEY="$key" /etc/s6/gitea/setup
SETUP
dc up -d --wait forgejo caddy

repo=$USER/home-server
password=$(fj forgejo-cli actions generate-secret)
fj admin user create --admin --username "$USER" --email "$USER@home.arpa" --password "$password" --must-change-password=false
echo "Forgejo password for $USER: $password"
api() {
    dc exec -T forgejo curl -fsS -o /dev/null -u "$USER:$password" -H 'Content-Type: application/json' \
        "http://127.0.0.1:3000/api/v1/$1" -X "$2" -d "$3"
}
api user/repos POST '{"name":"home-server","private":true}'
api "repos/$repo/branch_protections" POST '{"rule_name":"master","enable_push":true,"enable_status_check":true,"status_check_contexts":["*test (pull_request)"]}'

fj admin user create --username renovate --email renovate@home.arpa --random-password --must-change-password=false >/dev/null
api "repos/$repo/collaborators/renovate" PUT '{"permission":"write"}'
token=$(fj admin user generate-access-token --raw --username renovate --scopes write:repository,write:issue,read:user,read:organization)
api "repos/$repo/actions/secrets/RENOVATE_TOKEN" PUT "{\"data\":\"$token\"}"

backup=$(fj forgejo-cli actions generate-secret)
RESTIC_PASSWORD=$backup dc run --rm -T restic init
echo "Backup password (save off site): $backup"
api "repos/$repo/actions/secrets/RESTIC_PASSWORD" PUT "{\"data\":\"$backup\"}"

# The fixed prefix identifies this runner. Only this repository can use it.
secret=0000000000000001$(fj forgejo-cli actions generate-secret | cut -c17-)
fj forgejo-cli actions register --scope "$repo" --secret "$secret"
echo "$secret" | dc run --rm -T --entrypoint sh runner -c 'umask 077; cat >/data/token'
dc up -d runner
url=$(dc exec -T forgejo printenv FORGEJO__server__ROOT_URL)$repo
git remote add home "$url"
AUTH="Authorization: Basic $(printf %s "$USER:$password" | base64 | tr -d '\n')" \
    git --config-env=http.extraHeader=AUTH push -u home HEAD:master
echo "Follow the first deploy at $url/actions"
