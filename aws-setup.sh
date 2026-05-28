#!/bin/bash
# aws-setup.sh — Creates a private S3 bucket and a dedicated IAM user for CalendarSync.
#
# Prerequisites: AWS CLI installed and configured with admin credentials.
# Usage: ./aws-setup.sh <bucket-name> <region>
#
# Example: ./aws-setup.sh my-calendar-sync-bucket eu-west-2

set -euo pipefail

BUCKET_NAME="${1:?Usage: $0 <bucket-name> <region>}"
REGION="${2:-eu-west-2}"
IAM_USER="calendar-sync-user"
POLICY_NAME="CalendarSyncS3Access"
OBJECT_PREFIX="calendar/"

echo "=== CalendarSync AWS Setup ==="
echo "Bucket: $BUCKET_NAME"
echo "Region: $REGION"
echo ""

# 1. Create the bucket (private by default)
echo "Creating S3 bucket..."
if [ "$REGION" = "us-east-1" ]; then
    aws s3api create-bucket \
        --bucket "$BUCKET_NAME" \
        --region "$REGION"
else
    aws s3api create-bucket \
        --bucket "$BUCKET_NAME" \
        --region "$REGION" \
        --create-bucket-configuration LocationConstraint="$REGION"
fi

# 2. Block all public access
echo "Blocking public access..."
aws s3api put-public-access-block \
    --bucket "$BUCKET_NAME" \
    --public-access-block-configuration \
    "BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true"

# 3. Enable server-side encryption
echo "Enabling encryption..."
aws s3api put-bucket-encryption \
    --bucket "$BUCKET_NAME" \
    --server-side-encryption-configuration \
    '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"AES256"},"BucketKeyEnabled":true}]}'

# 4. Add lifecycle rule to auto-delete old exports (keep 7 days of history)
echo "Adding lifecycle rule..."
aws s3api put-bucket-lifecycle-configuration \
    --bucket "$BUCKET_NAME" \
    --lifecycle-configuration '{
        "Rules": [{
            "ID": "CleanupOldExports",
            "Status": "Enabled",
            "Filter": {"Prefix": "'"$OBJECT_PREFIX"'"},
            "Expiration": {"Days": 7}
        }]
    }'

# 5. Create IAM user with minimal permissions
echo "Creating IAM user: $IAM_USER"
aws iam create-user --user-name "$IAM_USER" 2>/dev/null || echo "User already exists"

# 6. Create and attach policy
POLICY_DOC=$(cat <<EOF
{
    "Version": "2012-10-17",
    "Statement": [
        {
            "Sid": "CalendarSyncReadWrite",
            "Effect": "Allow",
            "Action": [
                "s3:GetObject",
                "s3:PutObject"
            ],
            "Resource": "arn:aws:s3:::${BUCKET_NAME}/${OBJECT_PREFIX}*"
        }
    ]
}
EOF
)

echo "Creating IAM policy..."
POLICY_ARN=$(aws iam create-policy \
    --policy-name "$POLICY_NAME" \
    --policy-document "$POLICY_DOC" \
    --query 'Policy.Arn' \
    --output text 2>/dev/null || \
    aws iam list-policies --query "Policies[?PolicyName=='$POLICY_NAME'].Arn" --output text)

echo "Attaching policy to user..."
aws iam attach-user-policy \
    --user-name "$IAM_USER" \
    --policy-arn "$POLICY_ARN"

# 7. Create access keys
echo ""
echo "Creating access keys..."
KEYS=$(aws iam create-access-key --user-name "$IAM_USER" --query 'AccessKey.[AccessKeyId,SecretAccessKey]' --output text)
ACCESS_KEY=$(echo "$KEYS" | awk '{print $1}')
SECRET_KEY=$(echo "$KEYS" | awk '{print $2}')

echo ""
echo "=== SETUP COMPLETE ==="
echo ""
echo "Add these to BOTH app configs:"
echo ""
echo "  Access Key: $ACCESS_KEY"
echo "  Secret Key: $SECRET_KEY"
echo "  Bucket:     $BUCKET_NAME"
echo "  Region:     $REGION"
echo "  Object Key: ${OBJECT_PREFIX}events.json"
echo ""
echo "SAVE THESE CREDENTIALS — the secret key won't be shown again."
