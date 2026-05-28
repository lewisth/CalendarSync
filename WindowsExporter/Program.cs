using CalendarExporter;
using CalendarExporter.Services;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;

var builder = Host.CreateApplicationBuilder(args);

builder.Services.AddSingleton<OutlookCalendarReader>();
builder.Services.AddSingleton<S3Uploader>();
builder.Services.AddHostedService<SyncWorker>();

var host = builder.Build();
await host.RunAsync();
