#!/bin/sh

# Xcode Cloud runs this before every action. Keeps the staging product from ever being archived with production
# identity or CloudKit configuration (docs/PLAN.md, 5.1). Same check as Reseppi's.
set -eu

if [ "${CI_PRODUCT:-}" != "Transactions Staging" ]; then
    exit 0
fi

project_file="${CI_PROJECT_FILE_PATH:-}"
if [ -z "$project_file" ]; then
    echo "error: CI_PROJECT_FILE_PATH is missing for the staging build."
    exit 1
fi

project_dir=$(dirname "$project_file")
project_json="$project_file/project.xcproj"
entitlements="$project_dir/TransactionsStaging.entitlements"
cloud_engine="$project_dir/Transactions/Data/CloudSync/CloudSyncEngine.swift"

require_text() {
    file="$1"
    expected="$2"
    description="$3"
    if ! grep -Fq "$expected" "$file"; then
        echo "error: Staging safety check failed: $description"
        exit 1
    fi
}

require_text "$project_json" '"PRODUCT_BUNDLE_IDENTIFIER": "com.lee-norman.transactions.staging"' \
    "staging bundle identifier is missing"
require_text "$project_json" '"SWIFT_ACTIVE_COMPILATION_CONDITIONS": "STAGING $(inherited)"' \
    "STAGING compilation condition is missing"
require_text "$project_json" '"CODE_SIGN_ENTITLEMENTS": "TransactionsStaging.entitlements"' \
    "staging entitlements are not selected"
require_text "$entitlements" '<string>iCloud.com.lee-norman.transactions.staging</string>' \
    "staging CloudKit entitlement is missing"
require_text "$cloud_engine" 'static let containerIdentifier = "iCloud.com.lee-norman.transactions.staging"' \
    "staging CloudKit container is missing in code"

echo "Staging safety check passed: isolated bundle ID and CloudKit container."
