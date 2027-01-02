#!/usr/bin/env bash
# Install OpenMausBot from source at a pinned commit, the way acx-mac runs it.
# Bot data (~/.openmausbot), tunnel credentials, and AI CLI logins are never copied.

set -euo pipefail
shopt -u patsub_replacement 2>/dev/null || true # bash 5.2 treats & in ${x//a/b} as the match

SKILL_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

repo_url="https://github.com/milind-soni/OpenMausBot"
commit="36f373d31a86a1244528e157cfc8c320e5520bf0"
install_dir="$HOME/src/OpenMausBot"
node_version="26.15.1"
pnpm_version="10.33.0"
server_port="8799"
app_port="5199"
public_url=""
tunnel_name=""
label_prefix="dev.openmausbot"
with_launchd=false
load_launchd=true
run_install=true
dry_run=false
explicit_keys=""

usage() {
	cat <<'EOF'
Usage: setup.sh [options]

Clone OpenMausBot at a pinned commit, apply the local pnpm-workspace.yaml patch,
add the justfile, pin Node and pnpm with mise, and run pnpm install.

  --dir DIR           install folder (default: $HOME/src/OpenMausBot)
  --commit SHA        commit to check out (default: 36f373d31a86)
  --repo URL          Git remote (default: https://github.com/milind-soni/OpenMausBot)
  --server-port N     harness port, OMB_PORT (default: 8799)
  --app-port N        Vite web app port, OMB_UI_PORT (default: 5199)
  --public-url URL    public origin for pairing links, such as https://bot.example.com
  --tunnel NAME       Cloudflare tunnel name that serves --public-url
  --launchd           also write launchd agents so the bot starts at login
  --no-load           with --launchd: write and check the plists, but do not load them
  --label-prefix P    launchd label prefix (default: dev.openmausbot)
  --skip-install      do not run mise install or pnpm install
  --dry-run           print the steps and change nothing
  -h, --help          show this help

Run it again to change settings: only the options you pass change .env.local.
EOF
}

log() { printf '==> %s\n' "$*"; }
warn() { printf 'warning: %s\n' "$*" >&2; }
die() {
	printf 'error: %s\n' "$*" >&2
	exit 1
}

run() { # run <command...> - prints the command; runs it unless --dry-run
	printf '+ %s\n' "$*"
	"$dry_run" || "$@"
}

need_value() { [[ $# -ge 2 && -n "$2" ]] || die "$1 needs a value"; }

mark_explicit() { explicit_keys="$explicit_keys $1"; }

while [[ $# -gt 0 ]]; do
	case "$1" in
	--dir) need_value "$@" && install_dir="$2" && shift ;;
	--commit) need_value "$@" && commit="$2" && shift ;;
	--repo) need_value "$@" && repo_url="$2" && shift ;;
	--server-port) need_value "$@" && server_port="$2" && mark_explicit OMB_PORT && shift ;;
	--app-port) need_value "$@" && app_port="$2" && mark_explicit OMB_UI_PORT && shift ;;
	--public-url) [[ $# -ge 2 ]] || die "$1 needs a value"; public_url="${2%/}" && mark_explicit OMB_PUBLIC_URL && shift ;;
	--tunnel) [[ $# -ge 2 ]] || die "$1 needs a value"; tunnel_name="$2" && mark_explicit OMB_TUNNEL_NAME && shift ;;
	--launchd) with_launchd=true ;;
	--no-load) load_launchd=false ;;
	--label-prefix) need_value "$@" && label_prefix="$2" && shift ;;
	--skip-install) run_install=false ;;
	--dry-run) dry_run=true ;;
	-h | --help) usage && exit 0 ;;
	*) die "unknown option: $1 (see --help)" ;;
	esac
	shift
done

for port in "$server_port" "$app_port"; do
	[[ "$port" =~ ^[0-9]+$ ]] || die "port must be a number: $port"
done
[[ -z "$public_url" || "$public_url" =~ ^https?://[^/]+$ ]] || die "--public-url must be an origin such as https://bot.example.com"
install_dir="${install_dir%/}"
# launchd needs absolute paths for WorkingDirectory and --justfile.
[[ "$install_dir" == /* ]] || install_dir="$PWD/$install_dir"

check_tools() {
	local tool missing=""
	for tool in git curl mise just; do
		command -v "$tool" >/dev/null 2>&1 || missing="$missing $tool"
	done
	[[ -z "$missing" ]] || die "install these first:$missing (for example: brew install git mise just)"
	if [[ -n "$tunnel_name" ]] && ! command -v cloudflared >/dev/null 2>&1; then
		warn "cloudflared is not installed; the tunnel will not start (brew install cloudflared)"
	fi
}

clone_checkout() {
	if [[ ! -e "$install_dir" ]]; then
		log "Clone $repo_url into $install_dir"
		run mkdir -p "$(dirname "$install_dir")"
		# Blobless clone: full history for git log, file contents fetched on demand.
		run git clone --filter=blob:none --no-checkout "$repo_url" "$install_dir"
		run git -C "$install_dir" checkout -q -B openmausbot-local "$commit"
		return
	fi
	git -C "$install_dir" rev-parse --git-dir >/dev/null 2>&1 || die "$install_dir exists and is not a Git checkout"
	local head resolved
	head="$(git -C "$install_dir" rev-parse HEAD)"
	# Resolve --commit in the checkout, so a short SHA matches the full HEAD on every run.
	resolved="$(git -C "$install_dir" rev-parse --verify -q "$commit^{commit}" 2>/dev/null || true)"
	[[ "$resolved" == "$head" ]] || die "$install_dir is at ${head:0:12}, not ${commit:0:12}. Pick another --dir or pass --commit $head"
	log "Use the existing checkout at $install_dir (${head:0:12})"
}

apply_patch() {
	local patch="$SKILL_DIR/files/pnpm-workspace.patch"
	if "$dry_run" && [[ ! -d "$install_dir/.git" ]]; then
		printf '+ git apply %s\n' "$patch"
	elif git -C "$install_dir" apply --reverse --check "$patch" 2>/dev/null; then
		log "pnpm-workspace.yaml patch is already applied"
	else
		git -C "$install_dir" apply --check "$patch" || die "pnpm-workspace.yaml patch does not apply at this commit"
		log "Apply pnpm-workspace.yaml patch"
		run git -C "$install_dir" apply "$patch"
	fi
}

copy_files() {
	log "Add the justfile, mise.toml, and docs/local-vm-runtimes.md"
	run cp "$SKILL_DIR/files/justfile" "$install_dir/justfile"
	run mkdir -p "$install_dir/docs" "$install_dir/.just"
	run cp "$SKILL_DIR/files/local-vm-runtimes.md" "$install_dir/docs/local-vm-runtimes.md"
	if "$dry_run"; then
		printf '+ write %s/mise.toml (node %s, pnpm %s)\n' "$install_dir" "$node_version" "$pnpm_version"
	else
		printf '[tools]\nnode = "%s"\npnpm = "%s"\n' "$node_version" "$pnpm_version" >"$install_dir/mise.toml"
	fi
	run mise trust --quiet "$install_dir/mise.toml"

	# Keep the local files out of `git status`, so only the patch shows as a change.
	local exclude="$install_dir/.git/info/exclude" entry
	for entry in /justfile /mise.toml /.env.local /.just/ /docs/local-vm-runtimes.md; do
		if "$dry_run"; then
			printf '+ add %s to .git/info/exclude\n' "$entry"
		elif ! grep -qxF "$entry" "$exclude" 2>/dev/null; then
			printf '%s\n' "$entry" >>"$exclude"
		fi
	done
}

set_env_key() { # set_env_key <file> <key> <value> - replaces or appends KEY=value
	local file="$1" key="$2" value="$3" tmp
	# Write a temp file next to it, then rename: a reader never sees a half-written file.
	tmp="$(mktemp "$file.XXXXXX")"
	awk -v k="$key" -v v="$value" '
		$0 ~ "^"k"=" { print k"="v; done=1; next }
		{ print }
		END { if (!done) print k"="v }
	' "$file" >"$tmp"
	chmod 600 "$tmp"
	mv -f "$tmp" "$file"
}

write_env() {
	local env_file="$install_dir/.env.local" key value fresh=false
	if [[ ! -f "$env_file" ]]; then
		fresh=true
		log "Write .env.local from env.local.example"
		run cp "$SKILL_DIR/files/env.local.example" "$env_file"
		run chmod 600 "$env_file"
	fi
	for key in OMB_PORT OMB_UI_PORT OMB_PUBLIC_URL OMB_TUNNEL_NAME; do
		"$fresh" || [[ " $explicit_keys " == *" $key "* ]] || continue
		case "$key" in
		OMB_PORT) value="$server_port" ;;
		OMB_UI_PORT) value="$app_port" ;;
		OMB_PUBLIC_URL) value="$public_url" ;;
		OMB_TUNNEL_NAME) value="$tunnel_name" ;;
		esac
		if "$dry_run"; then
			printf '+ set %s=%s in .env.local\n' "$key" "$value"
		else
			set_env_key "$env_file" "$key" "$value"
		fi
	done
}

install_deps() {
	"$run_install" || return 0
	log "Install Node $node_version and pnpm $pnpm_version with mise"
	run mise install --cd "$install_dir"
	log "pnpm install (about 3 GB of node_modules; this takes a few minutes)"
	run mise exec --cd "$install_dir" -- pnpm install --frozen-lockfile
}

env_value() { # env_value <key> - reads the current value from .env.local
	[[ -f "$install_dir/.env.local" ]] || return 0
	# Strip one pair of surrounding quotes, as just's dotenv loader does.
	sed -n "s/^$1=//p" "$install_dir/.env.local" | tail -1 | sed -e 's/^"\(.*\)"$/\1/' -e "s/^'\(.*\)'$/\1/"
}

agent_loaded() { launchctl print "gui/$(id -u)/$label_prefix.$1" >/dev/null 2>&1; }

stop_agent() { # stop_agent <name> - unloads the agent and waits until launchd has removed it
	# The job can exit on its own between agent_loaded and this call, so bootout may fail with
	# "No such process". The wait loop below checks that the agent is gone either way.
	run launchctl bootout "gui/$(id -u)/$label_prefix.$1" || true
	"$dry_run" && return 0
	# bootout returns while the job still exits, and a bootstrap before it is gone fails with
	# "Input/output error". launchd kills a job that ignores SIGTERM after 20 s (ExitTimeOut).
	local waited=0
	while agent_loaded "$1"; do
		((waited < 30)) || die "launchd still has $label_prefix.$1 after 30 s; run setup again"
		sleep 1
		waited=$((waited + 1))
	done
}

effective_value() { # effective_value <key> <option value> - the value .env.local holds after write_env
	if [[ " $explicit_keys " == *" $1 "* || ! -f "$install_dir/.env.local" ]]; then
		printf '%s' "$2"
	else
		env_value "$1"
	fi
}

check_ports_free() {
	# Check before any file changes, so a refused run leaves the install as it was.
	# A dry run checks too, but only warns, so it can report a busy port without changing anything.
	"$with_launchd" && "$load_launchd" || return 0
	local busy=false
	# On a re-run our own agents hold some ports; setup_launchd replaces them. Allow only those listeners.
	local name ours="" port harness webhook listener
	for name in server app; do
		ours="$ours $(launchctl print "gui/$(id -u)/$label_prefix.$name" 2>/dev/null | awk '$1 == "pid" && $2 == "=" { print $3; exit }' || true)"
	done
	harness="$(effective_value OMB_PORT "$server_port")"
	# The harness also listens for webhooks, on OMB_PORT + 1 unless .env.local sets OMB_WEBHOOK_PORT.
	webhook="$(env_value OMB_WEBHOOK_PORT)"
	for port in "$harness" "${webhook:-$((harness + 1))}" "$(effective_value OMB_UI_PORT "$app_port")"; do
		for listener in $(lsof -t -nP -iTCP:"$port" -sTCP:LISTEN 2>/dev/null); do
			started_by "$listener" "$ours" && continue
			local msg="port $port is in use. Stop the bot that uses it (just down, or launchctl bootout for its agents) or pick other ports, then run again"
			"$dry_run" || die "$msg"
			warn "$msg"
			busy=true
			break
		done
	done
	"$busy" && warn "a real run with these options would stop here"
	return 0
}

started_by() { # started_by <pid> <ancestor pids> - true when one of the pids is the process or its ancestor
	local pid="$1"
	while [[ -n "$pid" && "$pid" -gt 1 ]]; do
		[[ " $2 " == *" $pid "* ]] && return 0
		pid="$(ps -o ppid= -p "$pid" 2>/dev/null | tr -d ' ')"
	done
	return 1
}

xml_escape() {
	local v="$1"
	v="${v//&/&amp;}"
	v="${v//</&lt;}"
	printf '%s' "${v//>/&gt;}"
}

render_plist() { # render_plist <name> <recipe> <out>
	local text label just_bin install home search_path
	# Escape into variables first: SkillSpector cannot parse $(...) nested inside ${var//...}.
	label="$(xml_escape "$label_prefix.$1")"
	just_bin="$(xml_escape "$(command -v just)")"
	install="$(xml_escape "$install_dir")"
	home="$(xml_escape "$HOME")"
	search_path="$(xml_escape "$launchd_path")"
	text="$(cat "$SKILL_DIR/launchd/openmausbot.plist.template")"
	text="${text//@LABEL@/$label}"
	text="${text//@NAME@/$1}"
	text="${text//@RECIPE@/$2}"
	text="${text//@JUST@/$just_bin}"
	text="${text//@INSTALL_DIR@/$install}"
	text="${text//@HOME@/$home}"
	text="${text//@PATH@/$search_path}"
	printf '%s\n' "$text" >"$3"
}

setup_launchd() {
	"$with_launchd" || return 0
	local mise_shims="${MISE_DATA_DIR:-$HOME/.local/share/mise}/shims"
	local extra="" tool name recipe out entry port agents="$HOME/Library/LaunchAgents" uid
	for tool in mise just cloudflared; do
		command -v "$tool" >/dev/null 2>&1 && extra="$extra:$(dirname "$(command -v "$tool")")"
	done
	local dir dirs
	launchd_path=""
	# With Homebrew tools, several entries name /opt/homebrew/bin; keep each folder once, in order.
	IFS=':' read -ra dirs <<<"$mise_shims$extra:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
	for dir in "${dirs[@]}"; do
		[[ ":$launchd_path:" == *":$dir:"* ]] || launchd_path="${launchd_path:+$launchd_path:}$dir"
	done

	local services="server:server-fg app:app-fg"
	local tunnel
	tunnel="$tunnel_name"
	"$dry_run" || tunnel="$(env_value OMB_TUNNEL_NAME)"
	[[ -n "$tunnel" ]] && services="$services tunnel:tunnel-fg"

	uid="$(id -u)"
	for entry in $services; do
		name="${entry%%:*}"
		recipe="${entry#*:}"
		out="$install_dir/.just/launchd/$label_prefix.$name.plist"
		if "$dry_run"; then
			printf '+ write %s (just %s)\n' "$out" "$recipe"
		else
			mkdir -p "$(dirname "$out")"
			render_plist "$name" "$recipe" "$out"
			plutil -lint -s "$out" || die "invalid plist: $out"
		fi
	done
	log "launchd plists are in $install_dir/.just/launchd"
	"$load_launchd" || return 0

	run mkdir -p "$agents"
	for name in server app tunnel; do
		if agent_loaded "$name"; then
			stop_agent "$name"
		fi
		if [[ " $services " != *" $name:"* ]]; then
			# The tunnel was turned off: remove its old agent so it does not come back at login.
			run rm -f "$agents/$label_prefix.$name.plist" "$install_dir/.just/launchd/$label_prefix.$name.plist"
			continue
		fi
		run cp "$install_dir/.just/launchd/$label_prefix.$name.plist" "$agents/"
		run launchctl bootstrap "gui/$uid" "$agents/$label_prefix.$name.plist"
	done
	log "Loaded. Logs: $install_dir/.just/{server,app,tunnel}.log"
}

check_tools
check_ports_free
clone_checkout
apply_patch
copy_files
write_env
install_deps
setup_launchd

cat <<EOF

OpenMausBot is installed in $install_dir.
Next: fill in .env.local, set up the tunnel credentials, and sign in to the AI CLIs
(see the openmausbot-setup skill).
EOF
if "$with_launchd" && "$load_launchd"; then
	cat <<EOF
launchd runs the bot now and at each login. Do not also run just serve.
After you change .env.local, run this script again with --launchd to restart the agents.

  launchctl bootout gui/\$(id -u)/$label_prefix.server   # stop; also .app and .tunnel
EOF
else
	cat <<EOF
Then start it:

  cd "$install_dir" && just serve     # harness and web app in the background
  just tunnel                         # optional, in another terminal (or just up for both)
  just down                           # stop all three
EOF
fi
