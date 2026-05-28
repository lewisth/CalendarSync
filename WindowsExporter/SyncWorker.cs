using System.Text.Json;
using CalendarExporter.Services;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;

namespace CalendarExporter;

public class SyncWorker : BackgroundService
{
    private readonly ILogger<SyncWorker> _logger;
    private readonly OutlookCalendarReader _reader;
    private readonly S3Uploader _uploader;
    private readonly TimeSpan _interval;

    private static readonly JsonSerializerOptions JsonOptions = new()
    {
        WriteIndented = true,
        PropertyNamingPolicy = JsonNamingPolicy.CamelCase
    };

    public SyncWorker(
        ILogger<SyncWorker> logger,
        IConfiguration config,
        OutlookCalendarReader reader,
        S3Uploader uploader)
    {
        _logger = logger;
        _reader = reader;
        _uploader = uploader;
        var minutes = config.GetValue("Sync:IntervalMinutes", 60);
        _interval = TimeSpan.FromMinutes(minutes);
    }

    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        _logger.LogInformation("Calendar Exporter started. Syncing every {Interval} minutes", _interval.TotalMinutes);

        // Run immediately on start, then on timer
        while (!stoppingToken.IsCancellationRequested)
        {
            try
            {
                await RunSyncAsync(stoppingToken);
            }
            catch (Exception ex)
            {
                _logger.LogError(ex, "Sync cycle failed. Will retry in {Interval} minutes", _interval.TotalMinutes);
            }

            try
            {
                await Task.Delay(_interval, stoppingToken);
            }
            catch (TaskCanceledException)
            {
                break;
            }
        }

        _logger.LogInformation("Calendar Exporter stopping");
    }

    private async Task RunSyncAsync(CancellationToken ct)
    {
        _logger.LogInformation("Starting sync cycle at {Time}", DateTime.Now);

        // COM interop must run on an STA thread
        var export = await Task.Run(() =>
        {
            Thread.CurrentThread.SetApartmentState(ApartmentState.Unknown);
            Thread.CurrentThread.SetApartmentState(ApartmentState.STA);
            return _reader.ReadCalendar();
        }, ct);

        var json = JsonSerializer.Serialize(export, JsonOptions);

        await _uploader.UploadAsync(json, ct);

        _logger.LogInformation("Sync complete. {Count} events exported", export.Events.Count);
    }
}
