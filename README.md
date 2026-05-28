# CalendarSync

Syncs your Exchange/Outlook calendar to Apple Calendar via a private S3 bucket, bypassing Intune device enrolment.

```
┌─────────────────┐         ┌──────────┐         ┌─────────────────┐
│  Windows PC     │         │   AWS    │         │  Mac Mini       │
│                 │  JSON   │          │  JSON   │                 │
│  Outlook ──►    │ ──────► │  S3      │ ──────► │  ──► Apple      │
│  COM Interop    │  hourly │ (private)│  hourly │      Calendar   │
│                 │         │          │         │                 │
└─────────────────┘         └──────────┘         └─────────────────┘
```

## How It Works

1. **Windows Exporter** (C#) reads your Outlook calendar via COM interop, serialises events to JSON, and uploads to a private S3 bucket — every hour.
2. **Mac Importer** (Swift) downloads the JSON from S3 and creates/updates/deletes events in a dedicated Apple Calendar — every hour.
3. Events deleted in Outlook are removed from Apple Calendar on the next sync cycle.

## Prerequisites

- **Windows PC**: .NET 8 SDK, Outlook desktop app (must be running)
- **Mac Mini**: Xcode 15+ (or Swift 5.9+ toolchain)
- **AWS**: An AWS account with CLI access

---

## 1. AWS Setup

Run the helper script from any machine with the AWS CLI configured:

```bash
chmod +x aws-setup.sh
./aws-setup.sh my-calendar-sync-bucket eu-west-2
```

This creates:
- A private S3 bucket with encryption and public access blocked
- An IAM user with minimal permissions (read/write to `calendar/*` only)
- Access keys to paste into both app configs

Save the credentials it outputs — you'll need them for both apps.

---

## 2. Windows Exporter Setup

### Build and Install

```powershell
.\setup-windows.ps1
```

This publishes the exporter to `C:\CalendarSync` and creates `C:\CalendarSync\appsettings.json` if it does not already exist.

### Configure

After running the setup script, edit `C:\CalendarSync\appsettings.json` (or set environment variables):

```json
{
  "AWS": {
    "BucketName": "my-calendar-sync-bucket",
    "Region": "eu-west-2",
    "Profile": "my-aws-profile",
    "AccessKey": "",
    "SecretKey": "",
    "ObjectKey": "calendar/events.json"
  },
  "Sync": {
    "IntervalMinutes": 60,
    "DaysAhead": 30,
    "CalendarName": ""
  }
}
```

- `Profile`: the AWS CLI profile to use. Leave blank if you are using `AccessKey` and `SecretKey`, or the default AWS credential chain. If set, it takes priority over access keys.
- `CalendarName`: leave empty for default calendar, or set to a specific calendar name.
- `IntervalMinutes`: sync frequency (default 60).

### Run

```powershell
dotnet run -c Release
```

### Run as a Windows Service (optional)

To run at startup without a visible window:

```powershell
# Run PowerShell as Administrator
.\setup-windows.ps1 -InstallService
```

After editing `C:\CalendarSync\appsettings.json`, start it with:

```powershell
Start-Service -Name CalendarExporter
```

Or rerun the setup script with `-InstallService -StartService`. You can also use Task Scheduler to run it at logon.

---

## 3. Mac Importer Setup

### Build and Install

```bash
chmod +x setup-mac.sh
./setup-mac.sh
```

This installs `CalendarImporter` to `/usr/local/bin`, creates `~/.calendar-importer/config.json` if it does not already exist, and installs the launchd agent plist.

### Configure

The setup script creates `~/.calendar-importer/config.json` if it does not already exist. Edit it:

```json
{
  "aws": {
    "bucketName": "my-calendar-sync-bucket",
    "region": "eu-west-2",
    "accessKey": "AKIA...",
    "secretKey": "...",
    "objectKey": "calendar/events.json"
  },
  "sync": {
    "intervalMinutes": 60,
    "calendarName": "Work Calendar"
  }
}
```

- `calendarName`: the name of the calendar that will be created in Apple Calendar.

### Grant Calendar Access

On first run, macOS will prompt you to allow calendar access. You can also pre-grant it:

**System Settings → Privacy & Security → Calendars → CalendarImporter → Allow**

### Run

```bash
# Continuous (hourly sync)
.build/release/CalendarImporter

# One-shot (sync once and exit)
.build/release/CalendarImporter --once
```

### Run as a Background Agent (recommended)

```bash
# Load it after editing ~/.calendar-importer/config.json
launchctl load ~/Library/LaunchAgents/com.calendarsync.importer.plist
```

Or run setup and load the agent in one go after the config is ready:

```bash
./setup-mac.sh --load-agent
```

To check logs:

```bash
tail -f /tmp/calendar-importer.log
```

To stop:

```bash
launchctl unload ~/Library/LaunchAgents/com.calendarsync.importer.plist
```

---

## How Sync IDs Work

Each Outlook event gets a stable SHA-256 hash derived from its `GlobalAppointmentID` + start time. This hash is stored in the Apple Calendar event's notes field as `[SyncID:HASH]`. This allows the importer to:

- Detect which events already exist (skip re-creating them)
- Update events whose details have changed
- Delete events that are no longer in the export (cancelled/removed meetings)

Recurring event instances each get their own unique ID since the start time differs.

---

## Security Notes

- The S3 bucket is private with all public access blocked.
- Server-side encryption (AES-256) is enabled.
- The IAM user has minimal permissions — only `GetObject` and `PutObject` on the `calendar/` prefix.
- Credentials are stored locally on each machine (not transmitted beyond AWS).
- No corporate data flows through any third-party service — only your AWS account.
- Consider enabling bucket versioning if you want an audit trail.

---

## Troubleshooting

| Issue | Fix |
|-------|-----|
| "Outlook is not running" | The COM interop requires Outlook to be open. Start Outlook first. |
| S3 access denied | Check IAM credentials and bucket name in config. |
| Calendar access denied on Mac | System Settings → Privacy & Security → Calendars → enable CalendarImporter |
| Events not appearing | Check logs. Run importer with `--once` to see output immediately. |
| Duplicate events | The sync ID mechanism should prevent this. If it happens, delete the "Work Calendar" in Apple Calendar and let the importer recreate it. |
| COM apartment error | The exporter handles STA threading, but if you see this, ensure you're running .NET 8+. |
