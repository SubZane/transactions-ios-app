#!/bin/sh

# Xcode Cloud runs this before every action, in both products. Keeps each app from ever being built with the other
# one's identity or CloudKit container (docs/STAGING.md). The product is told apart by the workflow's scheme, which
# lives in the repo, rather than by the product name Xcode Cloud chooses.
set -eu

# A test action runs as build-for-testing, then test-without-building on a separate runner with only the built test
# products and no project. Nothing is built there, and build-for-testing has already been checked.
if [ "${CI_XCODEBUILD_ACTION:-}" = "test-without-building" ]; then
    echo "Identity check skipped for test-without-building: nothing is built."
    exit 0
fi

scheme="${CI_XCODE_SCHEME:-}"
case "$scheme" in
    "Transactions Staging") app=staging ;;
    "Transactions") app=production ;;
    *)
        echo "Identity check skipped for scheme '$scheme'."
        exit 0
        ;;
esac

project_file="${CI_PROJECT_FILE_PATH:-}"
if [ -z "$project_file" ]; then
    echo "error: CI_PROJECT_FILE_PATH is missing."
    exit 1
fi
project_dir=$(dirname "$project_file")
cloud_engine="$project_dir/Transactions/Data/CloudSync/CloudSyncEngine.swift"

fail() {
    echo "error: Identity check for $app failed: $1"
    exit 1
}

# The effective Release settings of the app target, read by Xcode rather than searched for in the project file.
setting() {
    xcodebuild -showBuildSettings -project "$project_file" -target "$scheme" -configuration Release 2>/dev/null |
        sed -n "s/^ *$1 = //p" | head -1
}

bundle_id=$(setting PRODUCT_BUNDLE_IDENTIFIER)
entitlements_name=$(setting CODE_SIGN_ENTITLEMENTS)
conditions=$(setting SWIFT_ACTIVE_COMPILATION_CONDITIONS)
entitlements="$project_dir/$entitlements_name"

production_container="iCloud.com.lee-norman.transactions"
staging_container="iCloud.com.lee-norman.transactions.staging"

if [ "$app" = staging ]; then
    [ "$bundle_id" = "com.lee-norman.transactions.staging" ] || fail "bundle ID is '$bundle_id'"
    [ "$entitlements_name" = "TransactionsStaging.entitlements" ] || fail "entitlements are '$entitlements_name'"
    case " $conditions " in *" STAGING "*) ;; *) fail "the STAGING compilation condition is missing" ;; esac
    grep -Fq "<string>$staging_container</string>" "$entitlements" || fail "the staging container is not in $entitlements_name"
    ! grep -Fq "<string>$production_container</string>" "$entitlements" || fail "$entitlements_name lists the production container"
    grep -Fq "static let containerIdentifier = \"$staging_container\"" "$cloud_engine" ||
        fail "the staging container is missing in CloudSyncEngine.swift"
else
    [ "$bundle_id" = "com.lee-norman.transactions" ] || fail "bundle ID is '$bundle_id'"
    [ "$entitlements_name" = "Transactions.entitlements" ] || fail "entitlements are '$entitlements_name'"
    case " $conditions " in *" STAGING "*) fail "the app is compiled with STAGING" ;; esac
    grep -Fq "<string>$production_container</string>" "$entitlements" || fail "the production container is not in $entitlements_name"
    ! grep -Fq "<string>$staging_container</string>" "$entitlements" || fail "$entitlements_name lists the staging container"
    grep -Fq "static let containerIdentifier = \"$production_container\"" "$cloud_engine" ||
        fail "the production container is missing in CloudSyncEngine.swift"
fi

echo "Identity check passed for $app: $bundle_id, $entitlements_name."
