<?php
/**
 * Exports the web app's data (../transactions-app) to JSON for the iOS app's import (docs/PLAN.md, chapter 6).
 *
 * Usage, on the server or on a downloaded copy of the database:
 *   php export_webapp.php /path/to/database-server.sqlite > housebalance-export.json
 *
 * Only reads the database. E-mail addresses and auth ids are left out: the import doesn't need them.
 * Transaction types are normalised: older rows can say "deposit" for what is now a withdrawal.
 */

if ($argc < 2) {
    fwrite(STDERR, "Usage: php export_webapp.php /path/to/database.sqlite > export.json\n");
    exit(1);
}

$path = $argv[1];
if (!is_readable($path)) {
    fwrite(STDERR, "Can't read the database: $path\n");
    exit(1);
}

try {
    $pdo = new PDO('sqlite:' . $path, null, null, [
        PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION,
        PDO::ATTR_DEFAULT_FETCH_MODE => PDO::FETCH_ASSOC,
    ]);
    // Read-only: the export never changes the web app's data.
    $pdo->exec('PRAGMA query_only = ON');

    $users = array_map(fn ($row) => [
        'id' => (int) $row['id'],
        'firstname' => $row['firstname'],
        'surname' => $row['surname'],
    ], $pdo->query('SELECT id, firstname, surname FROM users ORDER BY id')->fetchAll());

    $categories = array_map(fn ($row) => [
        'id' => (int) $row['id'],
        'name' => $row['name'],
        'type' => normaliseType($row['type']),
        'color' => $row['color'],
    ], $pdo->query('SELECT id, name, type, color FROM categories ORDER BY id')->fetchAll());

    $transactions = array_map(fn ($row) => [
        'id' => (int) $row['id'],
        'user_id' => (int) $row['user_id'],
        'category_id' => $row['category_id'] === null ? null : (int) $row['category_id'],
        'type' => normaliseType($row['type']),
        'amount' => (int) $row['amount'],
        'description' => $row['description'],
        'transaction_date' => $row['transaction_date'],
        'created_at' => $row['created_at'],
    ], $pdo->query(
        'SELECT id, user_id, category_id, type, amount, description, transaction_date, created_at
         FROM transactions ORDER BY id'
    )->fetchAll());
} catch (PDOException $error) {
    fwrite(STDERR, 'Export failed: ' . $error->getMessage() . "\n");
    exit(1);
}

$export = [
    'format' => 'housebalance-webapp-export',
    'version' => 1,
    'exported_at' => gmdate('Y-m-d\TH:i:s\Z'),
    'users' => $users,
    'categories' => $categories,
    'transactions' => $transactions,
];

echo json_encode($export, JSON_PRETTY_PRINT | JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES), "\n";

// Summary on stderr, to compare with the app after the import.
$totals = [];
foreach ($transactions as $transaction) {
    $userID = $transaction['user_id'];
    $totals[$userID] ??= ['expenses' => 0, 'withdrawals' => 0, 'count' => 0];
    $totals[$userID][$transaction['type'] === 'expense' ? 'expenses' : 'withdrawals'] += $transaction['amount'];
    $totals[$userID]['count']++;
}
fwrite(STDERR, sprintf("Exported %d users, %d categories, %d transactions.\n", count($users), count($categories), count($transactions)));
foreach ($users as $user) {
    $total = $totals[$user['id']] ?? ['expenses' => 0, 'withdrawals' => 0, 'count' => 0];
    fwrite(STDERR, sprintf(
        "  %s: %d transactions, expenses %d kr, withdrawals %d kr, net %d kr\n",
        $user['firstname'], $total['count'], $total['expenses'], $total['withdrawals'], $total['expenses'] - $total['withdrawals']
    ));
}

/** "deposit" is the old name for a withdrawal. */
function normaliseType(string $type): string
{
    return $type === 'deposit' ? 'withdrawal' : $type;
}
