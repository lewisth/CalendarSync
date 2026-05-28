#!/usr/bin/env bash
set -euo pipefail

install_dir="/usr/local/bin"
load_agent=0

usage() {
  printf 'Usage: %s [--install-dir PATH] [--load-agent]\n' "$0"
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --install-dir)
      install_dir="$2"
      shift 2
      ;;
    --load-agent)
      load_agent=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      printf 'Unknown option: %s\n' "$1" >&2
      usage >&2
      exit 1
      ;;
  esac
done

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
importer_dir="$repo_root/MacImporter"
binary_path="$importer_dir/.build/release/CalendarImporter"
installed_binary="$install_dir/CalendarImporter"
plist_source="$importer_dir/com.calendarsync.importer.plist"
plist_dest="$HOME/Library/LaunchAgents/com.calendarsync.importer.plist"
config_dir="$HOME/.calendar-importer"
config_path="$config_dir/config.json"

if ! command -v swift >/dev/null 2>&1; then
  printf 'Swift 5.9+ is required. Install Xcode or the Swift toolchain, then rerun this script.\n' >&2
  exit 1
fi

printf 'Building Mac importer...\n'
swift build -c release --package-path "$importer_dir"

printf 'Installing CalendarImporter to %s...\n' "$installed_binary"
if [[ -w "$install_dir" ]]; then
  install -m 755 "$binary_path" "$installed_binary"
else
  sudo install -m 755 "$binary_path" "$installed_binary"
fi

mkdir -p "$config_dir"
if [[ ! -f "$config_path" ]]; then
  printf 'Creating config template at %s...\n' "$config_path"
  cat > "$config_path" <<'JSON'
{
  "aws": {
    "bucketName": "your-calendar-sync-bucket",
    "region": "eu-west-2",
    "accessKey": "",
    "secretKey": "",
    "objectKey": "calendar/events.json"
  },
  "sync": {
    "intervalMinutes": 60,
    "calendarName": "Work Calendar"
  }
}
JSON
else
  printf 'Keeping existing config at %s\n' "$config_path"
fi

mkdir -p "$HOME/Library/LaunchAgents"
printf 'Installing launch agent to %s...\n' "$plist_dest"
sed "s#/usr/local/bin/CalendarImporter#$installed_binary#g" "$plist_source" > "$plist_dest"

if [[ "$load_agent" -eq 1 ]]; then
  if grep -q 'your-calendar-sync-bucket' "$config_path"; then
    printf 'Edit %s before loading the launch agent.\n' "$config_path" >&2
    exit 1
  fi

  launchctl unload "$plist_dest" >/dev/null 2>&1 || true
  launchctl load "$plist_dest"
  printf 'Launch agent loaded.\n'
else
  printf 'Setup complete. After editing %s, load the agent with:\n' "$config_path"
  printf '  launchctl load %s\n' "$plist_dest"
fi
