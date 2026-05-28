using Amazon;
using Amazon.Runtime.CredentialManagement;
using Amazon.S3;
using Amazon.S3.Model;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging;

namespace CalendarExporter.Services;

public class S3Uploader : IDisposable
{
    private readonly ILogger<S3Uploader> _logger;
    private readonly AmazonS3Client _s3Client;
    private readonly string _bucketName;
    private readonly string _objectKey;

    public S3Uploader(ILogger<S3Uploader> logger, IConfiguration config)
    {
        _logger = logger;
        _bucketName = config["AWS:BucketName"]
            ?? throw new InvalidOperationException("AWS:BucketName not configured");
        _objectKey = config.GetValue("AWS:ObjectKey", "calendar/events.json")!;

        var region = RegionEndpoint.GetBySystemName(
            config.GetValue("AWS:Region", "eu-west-2"));

        var accessKey = config["AWS:AccessKey"];
        var secretKey = config["AWS:SecretKey"];
        var profileName = config["AWS:Profile"];

        if (!string.IsNullOrWhiteSpace(profileName))
        {
            var credentialStore = new CredentialProfileStoreChain();
            if (!credentialStore.TryGetAWSCredentials(profileName, out var credentials))
            {
                throw new InvalidOperationException(
                    $"AWS profile '{profileName}' was not found. Check your AWS CLI profile name.");
            }

            _s3Client = new AmazonS3Client(credentials, region);
        }
        else if (!string.IsNullOrEmpty(accessKey) && !string.IsNullOrEmpty(secretKey))
        {
            _s3Client = new AmazonS3Client(accessKey, secretKey, region);
        }
        else
        {
            // Falls back to AWS credential chain (env vars, IAM role, ~/.aws/credentials)
            _s3Client = new AmazonS3Client(region);
        }
    }

    public async Task UploadAsync(string json, CancellationToken ct = default)
    {
        _logger.LogInformation("Uploading to s3://{Bucket}/{Key}", _bucketName, _objectKey);

        var request = new PutObjectRequest
        {
            BucketName = _bucketName,
            Key = _objectKey,
            ContentBody = json,
            ContentType = "application/json",
            ServerSideEncryptionMethod = ServerSideEncryptionMethod.AES256
        };

        try
        {
            var response = await _s3Client.PutObjectAsync(request, ct);
            _logger.LogInformation("Upload complete. ETag: {ETag}", response.ETag);
        }
        catch (AmazonS3Exception ex)
        {
            _logger.LogError(ex, "S3 upload failed: {Message}", ex.Message);
            throw;
        }
    }

    public void Dispose()
    {
        _s3Client?.Dispose();
    }
}
