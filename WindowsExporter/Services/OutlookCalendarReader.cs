using System.Runtime.InteropServices;
using CalendarExporter.Models;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging;
using Outlook = Microsoft.Office.Interop.Outlook;

namespace CalendarExporter.Services;

public class OutlookCalendarReader : IDisposable
{
    private readonly ILogger<OutlookCalendarReader> _logger;
    private readonly int _daysAhead;
    private readonly string? _calendarName;
    private Outlook.Application? _outlookApp;

    public OutlookCalendarReader(ILogger<OutlookCalendarReader> logger, IConfiguration config)
    {
        _logger = logger;
        _daysAhead = config.GetValue("Sync:DaysAhead", 30);
        _calendarName = config.GetValue<string>("Sync:CalendarName");
    }

    public CalendarExport ReadCalendar()
    {
        var now = DateTime.UtcNow;
        var windowStart = DateTime.Today;
        var windowEnd = windowStart.AddDays(_daysAhead);

        _logger.LogInformation("Reading Outlook calendar from {Start} to {End}", windowStart, windowEnd);

        var events = new List<CalendarEvent>();

        try
        {
            // Connect to running Outlook instance or start one
            try
            {
                _outlookApp = (Outlook.Application)Marshal.GetActiveObject("Outlook.Application");
                _logger.LogInformation("Connected to running Outlook instance");
            }
            catch (COMException)
            {
                _outlookApp = new Outlook.Application();
                _logger.LogInformation("Started new Outlook instance");
            }

            var ns = _outlookApp.GetNamespace("MAPI");
            Outlook.MAPIFolder calendarFolder;

            if (!string.IsNullOrWhiteSpace(_calendarName))
            {
                // Search for a named calendar
                var root = ns.GetDefaultFolder(Outlook.OlDefaultFolders.olFolderCalendar);
                calendarFolder = FindCalendarFolder(root, _calendarName) ?? root;
                _logger.LogInformation("Using calendar: {Name}", calendarFolder.Name);
            }
            else
            {
                calendarFolder = ns.GetDefaultFolder(Outlook.OlDefaultFolders.olFolderCalendar);
                _logger.LogInformation("Using default calendar");
            }

            var items = calendarFolder.Items;
            items.Sort("[Start]", false);
            items.IncludeRecurrences = true;

            // Filter to our date window using Outlook's DASL/Restrict syntax
            var filter = $"[Start] >= '{windowStart:g}' AND [Start] <= '{windowEnd:g}'";
            var restricted = items.Restrict(filter);

            _logger.LogInformation("Found {Count} items in date range", restricted.Count);

            foreach (var item in restricted)
            {
                if (item is Outlook.AppointmentItem appt)
                {
                    try
                    {
                        events.Add(new CalendarEvent
                        {
                            Id = ComputeStableId(appt),
                            Subject = appt.Subject ?? "(No Subject)",
                            Body = TruncateBody(appt.Body),
                            Location = appt.Location,
                            Start = appt.Start.ToUniversalTime(),
                            End = appt.End.ToUniversalTime(),
                            IsAllDay = appt.AllDayEvent,
                            IsRecurring = appt.IsRecurring,
                            BusyStatus = appt.BusyStatus.ToString(),
                            Sensitivity = appt.Sensitivity.ToString(),
                            Organizer = appt.Organizer,
                            LastModified = appt.LastModificationTime.ToUniversalTime()
                        });
                    }
                    catch (COMException ex)
                    {
                        _logger.LogWarning(ex, "Failed to read appointment, skipping");
                    }
                    finally
                    {
                        Marshal.ReleaseComObject(appt);
                    }
                }
            }

            Marshal.ReleaseComObject(restricted);
            Marshal.ReleaseComObject(items);
            Marshal.ReleaseComObject(calendarFolder);
            Marshal.ReleaseComObject(ns);
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Error reading Outlook calendar");
            throw;
        }

        _logger.LogInformation("Exported {Count} events", events.Count);

        return new CalendarExport
        {
            ExportedAt = now,
            WindowStart = windowStart,
            WindowEnd = windowEnd,
            Events = events
        };
    }

    /// <summary>
    /// Creates a stable ID from the appointment's GlobalAppointmentID + start time.
    /// This handles recurring event instances which share the same EntryID.
    /// </summary>
    private static string ComputeStableId(Outlook.AppointmentItem appt)
    {
        var raw = appt.GlobalAppointmentID ?? appt.EntryID;
        var composite = $"{raw}_{appt.Start:O}";
        using var sha = System.Security.Cryptography.SHA256.Create();
        var hash = sha.ComputeHash(System.Text.Encoding.UTF8.GetBytes(composite));
        return Convert.ToHexString(hash)[..32];
    }

    private static string? TruncateBody(string? body)
    {
        if (string.IsNullOrWhiteSpace(body)) return null;
        return body.Length > 2000 ? body[..2000] + "..." : body;
    }

    private Outlook.MAPIFolder? FindCalendarFolder(Outlook.MAPIFolder parent, string name)
    {
        foreach (Outlook.MAPIFolder folder in parent.Folders)
        {
            if (folder.Name.Equals(name, StringComparison.OrdinalIgnoreCase))
                return folder;
        }
        return null;
    }

    public void Dispose()
    {
        if (_outlookApp != null)
        {
            Marshal.ReleaseComObject(_outlookApp);
            _outlookApp = null;
        }
    }
}
