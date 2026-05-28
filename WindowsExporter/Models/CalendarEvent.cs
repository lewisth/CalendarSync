using System.Text.Json.Serialization;

namespace CalendarExporter.Models;

public class CalendarExport
{
    [JsonPropertyName("exportedAt")]
    public DateTime ExportedAt { get; set; }

    [JsonPropertyName("windowStart")]
    public DateTime WindowStart { get; set; }

    [JsonPropertyName("windowEnd")]
    public DateTime WindowEnd { get; set; }

    [JsonPropertyName("events")]
    public List<CalendarEvent> Events { get; set; } = new();
}

public class CalendarEvent
{
    [JsonPropertyName("id")]
    public string Id { get; set; } = string.Empty;

    [JsonPropertyName("subject")]
    public string Subject { get; set; } = string.Empty;

    [JsonPropertyName("body")]
    public string? Body { get; set; }

    [JsonPropertyName("location")]
    public string? Location { get; set; }

    [JsonPropertyName("start")]
    public DateTime Start { get; set; }

    [JsonPropertyName("end")]
    public DateTime End { get; set; }

    [JsonPropertyName("isAllDay")]
    public bool IsAllDay { get; set; }

    [JsonPropertyName("isRecurring")]
    public bool IsRecurring { get; set; }

    [JsonPropertyName("busyStatus")]
    public string? BusyStatus { get; set; }

    [JsonPropertyName("sensitivity")]
    public string? Sensitivity { get; set; }

    [JsonPropertyName("organizer")]
    public string? Organizer { get; set; }

    [JsonPropertyName("lastModified")]
    public DateTime LastModified { get; set; }
}
